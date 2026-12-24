-- Issue #582: store the image a user attaches to a product report
-- (report-issue.md §7.3).
--
-- 1. feedback_reports.image_path: the object path inside the private
--    `report-images` Storage bucket (`<auth.uid()>/<file>`), null when the
--    report has no image. A path, not a URL: the bucket is private, so a
--    moderator opens the image through the dashboard or a signed URL.
-- 2. image_path is guarded (review of #606): a client may only store the path
--    of an object it uploaded itself, in its own folder, and may never change
--    it afterwards; and only admins can read the column through the API.
-- 3. The private `report-images` bucket: 5 MB per object, image types only.
--    The app downscales the picked photo (at most 1600 px, quality 85) before
--    upload, so a real report image is far below the limit.
-- 4. A per-user daily upload cap (report_images_daily_cap(), default 20). It
--    is a soft limit: parallel uploads can overshoot it (see below).
-- 5. storage.objects policies:
--    - any signed-in user (the app signs every install in anonymously, which is
--      the `authenticated` role) may upload into its own `<auth.uid()>/` folder
--      of this bucket, and nowhere else, up to the daily cap;
--    - only admins (public.is_admin(), issue #449) may read the images;
--    - nobody but the service role may update or delete them (no policy).
--
-- Idempotent: safe to re-run in the SQL Editor.

alter table public.feedback_reports
  add column if not exists image_path text;

comment on column public.feedback_reports.image_path is
  'Object path in the private report-images Storage bucket (<auth.uid()>/<file>); null when the report has no image (issue #582).';

-- ---------------------------------------------------------------------------
-- image_path guard.
--
-- feedback_reports has no row level security yet (issue #607), so without this
-- trigger any client could store, or later rewrite, a path that points at
-- another reporter's image or at an arbitrary URL. For client requests (a
-- request.jwt.claims setting whose role is not service_role):
--   - INSERT: image_path is null, or exactly `<auth.uid()>/<file>` (one file
--     name of [A-Za-z0-9._-], no `..`, no URL, no subfolder) naming an object
--     this user owns in the report-images bucket;
--   - UPDATE: image_path cannot change at all.
-- Trusted callers (the service role, the SQL editor and migrations, which send
-- no JWT) are not checked. Independent of RLS: a later RLS migration (#607)
-- adds policies on top of this trigger and must not drop it.
create or replace function public.guard_feedback_reports_image_path()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
declare
  _claims jsonb;
  _uid text;
begin
  -- Tolerate a malformed/non-JSON request.jwt.claims setting (same pattern
  -- as guard_profiles_is_admin).
  begin
    _claims := current_setting('request.jwt.claims', true)::jsonb;
  exception when others then
    _claims := null;
  end;

  if _claims is null or coalesce(_claims ->> 'role', '') = 'service_role' then
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if new.image_path is distinct from old.image_path then
      raise exception 'image_path can only be changed by the service role'
        using errcode = '42501';
    end if;
    return new;
  end if;

  if new.image_path is null then
    return new;
  end if;

  _uid := auth.uid()::text;
  if _uid is null
     or split_part(new.image_path, '/', 1) <> _uid
     or new.image_path !~ '^[^/]+/[A-Za-z0-9_-][A-Za-z0-9._-]*$'
     or strpos(new.image_path, '..') > 0
     or not exists (
       select 1 from storage.objects o
       where o.bucket_id = 'report-images'
         and o.name = new.image_path
         and o.owner_id = _uid
     )
  then
    raise exception 'image_path must name an image the reporter uploaded to its own report-images folder'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

drop trigger if exists feedback_reports_guard_image_path on public.feedback_reports;
create trigger feedback_reports_guard_image_path
  before insert or update on public.feedback_reports
  for each row execute function public.guard_feedback_reports_image_path();

-- image_path holds the reporter's auth uid (the same id as profiles, favorites
-- and reviews), so client roles may not read it: select is granted per column,
-- without image_path. A column added to feedback_reports later is not readable
-- by anon/authenticated until it is added to this grant. Admins read the paths
-- through feedback_report_image_paths() below; the dashboard sees everything.
revoke select on public.feedback_reports from anon, authenticated;
grant select (id, product_id, type, message, submitted_at, resolved)
  on public.feedback_reports to anon, authenticated;

-- The reports that have an image, with its path. Admins only (42501 for
-- everyone else). SECURITY DEFINER so it can read the column the grant above
-- withholds.
create or replace function public.feedback_report_image_paths()
returns table (report_id uuid, image_path text)
language plpgsql
stable
security definer set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'only admins can read report image paths'
      using errcode = '42501';
  end if;
  return query
    select r.id, r.image_path
    from public.feedback_reports r
    where r.image_path is not null
    order by r.submitted_at desc;
end;
$$;

revoke execute on function public.feedback_report_image_paths() from public, anon;
grant execute on function public.feedback_report_image_paths() to authenticated;

-- ---------------------------------------------------------------------------
-- The bucket.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'report-images',
  'report-images',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif']
)
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- ---------------------------------------------------------------------------
-- DAILY UPLOAD CAP: a soft limit on the report images one user may upload per
-- UTC day (see report_image_uploads_today() for how far it can be passed).
-- Default 20. To change it, `create or replace` this function with a new
-- number in a new migration, and in supabase/schema.sql.
create or replace function public.report_images_daily_cap()
returns integer
language sql
immutable
set search_path = ''
as $$
  select 20;
$$;

-- How many report images the calling user uploaded since 00:00 UTC today.
-- SECURITY DEFINER: under RLS a non-admin cannot select storage.objects, so a
-- plain subquery in the policy would always count 0.
--
-- The cap is a SOFT limit. Each upload is counted when its insert is checked,
-- and uploads still in flight are not counted yet, so a burst of parallel
-- uploads can pass the cap by a large factor before the count catches up: in a
-- local test with the cap at 20, one user's 60 parallel uploads had 36 (and,
-- on a second run, 29) accepted, and a per-user advisory lock taken in this
-- function did not prevent it. Hosted Storage is slower, so the window there
-- may be wider. What the cap does bound is sustained abuse: once the uploads
-- of the UTC day are counted, every further upload that day is refused. The
-- other limits are the bucket's 5 MB per object and image type allow-list
-- (which checks the declared Content-Type, not the bytes), the per-IP rate
-- limit Supabase Auth puts on anonymous sign-ins (each user is an anonymous
-- session), and removing unwanted objects, which needs the service role (a
-- cleanup job is tracked in #610).
create or replace function public.report_image_uploads_today()
returns bigint
language sql
stable
security definer set search_path = ''
as $$
  select count(*)
  from storage.objects
  where bucket_id = 'report-images'
    and owner_id = (select auth.uid()::text)
    and created_at >= (date_trunc('day', now() at time zone 'utc') at time zone 'utc');
$$;

revoke execute on function public.report_images_daily_cap() from public, anon;
grant execute on function public.report_images_daily_cap() to authenticated;
revoke execute on function public.report_image_uploads_today() from public, anon;
grant execute on function public.report_image_uploads_today() to authenticated;

-- ---------------------------------------------------------------------------
-- storage.objects policies.
drop policy if exists "report_images_owner_insert" on storage.objects;
create policy "report_images_owner_insert" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'report-images'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
    and public.report_image_uploads_today() < public.report_images_daily_cap()
  );

drop policy if exists "report_images_admin_read" on storage.objects;
create policy "report_images_admin_read" on storage.objects
  for select to authenticated
  using (bucket_id = 'report-images' and public.is_admin());

-- PostgREST caches the schema; reload it so the new column is picked up.
notify pgrst, 'reload schema';
