-- Issue #648: store the add-product wizard's front photo and label photo
-- (docs/superpowers/specs/2026-12-24-community-verification-design.md, D6:
-- the label photo is the evidence every check compares against).
--
-- 1. The `product-photos` Storage bucket. It is public: anyone with a
--    photo's link can open it, because the product page shows the photos to
--    every user. Nobody can list it (no select policy on storage.objects).
--    5 MB per object, image types only. The app downscales and strips
--    metadata before upload (report_image_bytes.dart).
-- 2. Products are public, so a stored photo path must not hold a user id
--    (#645). Each account uploads into its own folder, named by a random
--    uuid kept in public.product_photo_folders, which clients cannot read or
--    write. product_photo_folder() returns the caller's folder and creates it
--    on first use.
-- 3. storage.objects: a signed-in user (the app signs every install in
--    anonymously, which is the `authenticated` role) may upload one level
--    deep into its own folder of this bucket, and nowhere else, up to a
--    daily cap (product_photos_daily_cap(), 100 per UTC day, design 4.3 rule
--    9). Like report_images_daily_cap() it is a soft limit: uploads still in
--    flight are not counted yet. No update or delete policy: clients cannot
--    replace or delete a photo (only the service role can).
-- 4. The photo path guard. For client requests (a request.jwt.claims setting
--    whose role is not service_role), products.image_url and
--    products.label_photo_path on insert, and image_url / label_photo_path in
--    a new revision's changes, must be null or `<folder>/<file>` naming an
--    object the caller uploaded to its own folder of this bucket, like the
--    report-image guard (#582). The service role, the SQL editor and
--    migrations (no JWT) are not checked. Corrections are checked when they
--    are filed, so applying an accepted one (decide_product_revision, under
--    the deciding voter's session) is not checked again.
--
-- products.image_url keeps full URLs for rows the service role wrote; a
-- photo uploaded through the app is stored as its object path, and the app
-- turns that path into the bucket's public URL.
--
-- Idempotent: safe to re-run in the SQL Editor.

-- 1. Folders ----------------------------------------------------------------

create table if not exists public.product_photo_folders (
  user_id uuid primary key references auth.users(id) on delete cascade,
  folder uuid not null unique default gen_random_uuid(),
  created_at timestamptz not null default now()
);

alter table public.product_photo_folders enable row level security;
revoke all on table public.product_photo_folders from anon, authenticated;

-- The caller's photo folder, created on first use. 42501 without a session.
create or replace function public.product_photo_folder()
returns uuid
language plpgsql
security definer set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  v_folder uuid;
begin
  if caller_id is null then
    raise exception 'product_photo_folder requires a signed-in session'
      using errcode = '42501';
  end if;
  insert into public.product_photo_folders (user_id)
  values (caller_id)
  on conflict (user_id) do nothing;
  select f.folder into v_folder
    from public.product_photo_folders f
    where f.user_id = caller_id;
  return v_folder;
end;
$$;

revoke execute on function public.product_photo_folder() from public, anon;
grant execute on function public.product_photo_folder() to authenticated;

-- The caller's folder as text, or null before product_photo_folder() made
-- it. For the storage insert policy: SECURITY DEFINER because clients cannot
-- read product_photo_folders.
create or replace function public.current_product_photo_folder()
returns text
language sql
stable
security definer set search_path = ''
as $$
  select f.folder::text
  from public.product_photo_folders f
  where f.user_id = (select auth.uid());
$$;

revoke execute on function public.current_product_photo_folder() from public, anon;
grant execute on function public.current_product_photo_folder() to authenticated;

-- 2. Daily upload cap --------------------------------------------------------

-- DAILY UPLOAD CAP: the product photos one user may upload per UTC day
-- (design 4.3 rule 9). To change it, `create or replace` this function with
-- a new number in a new migration, and in supabase/schema.sql.
create or replace function public.product_photos_daily_cap()
returns integer
language sql
immutable
set search_path = ''
as $$
  select 100;
$$;

-- How many product photos the calling user uploaded since 00:00 UTC today.
-- SECURITY DEFINER: a client cannot select storage.objects of this bucket,
-- so a plain subquery in the policy would always count 0. A soft limit, as
-- report_image_uploads_today() explains.
create or replace function public.product_photo_uploads_today()
returns bigint
language sql
stable
security definer set search_path = ''
as $$
  select count(*)
  from storage.objects
  where bucket_id = 'product-photos'
    and owner_id = (select auth.uid()::text)
    and created_at >= (date_trunc('day', now() at time zone 'utc') at time zone 'utc');
$$;

revoke execute on function public.product_photos_daily_cap() from public, anon;
grant execute on function public.product_photos_daily_cap() to authenticated;
revoke execute on function public.product_photo_uploads_today() from public, anon;
grant execute on function public.product_photo_uploads_today() to authenticated;

-- 3. Path guard --------------------------------------------------------------

-- Raises 42501 unless p_path is null, the request is not a client's, or
-- p_path is `<the caller's folder>/<file>` (one file name of [A-Za-z0-9._-],
-- no `..`, no URL, no subfolder) naming an object the caller owns in the
-- product-photos bucket. Internal: no EXECUTE for clients.
create or replace function public.assert_own_product_photo(p_path text)
returns void
language plpgsql
stable
set search_path = ''
as $$
declare
  _claims jsonb;
  _uid text;
begin
  if p_path is null then
    return;
  end if;
  -- Tolerate a malformed request.jwt.claims setting (as
  -- guard_feedback_reports_image_path does).
  begin
    _claims := current_setting('request.jwt.claims', true)::jsonb;
  exception when others then
    _claims := null;
  end;
  if _claims is null or coalesce(_claims ->> 'role', '') = 'service_role' then
    return;
  end if;

  _uid := auth.uid()::text;
  if _uid is null
     or p_path !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[A-Za-z0-9_-][A-Za-z0-9._-]*$'
     or strpos(p_path, '..') > 0
     or not exists (
       select 1 from public.product_photo_folders f
       where f.user_id::text = _uid
         and f.folder::text = split_part(p_path, '/', 1)
     )
     or not exists (
       select 1 from storage.objects o
       where o.bucket_id = 'product-photos'
         and o.name = p_path
         and o.owner_id = _uid
     )
  then
    raise exception 'a photo path must name a photo the caller uploaded to its own product-photos folder'
      using errcode = '42501';
  end if;
end;
$$;

revoke execute on function public.assert_own_product_photo(text) from public, anon, authenticated;

create or replace function public.guard_products_photo_paths()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
begin
  perform public.assert_own_product_photo(new.image_url);
  perform public.assert_own_product_photo(new.label_photo_path);
  return new;
end;
$$;

create or replace function public.guard_product_revisions_photo_paths()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
begin
  perform public.assert_own_product_photo(new.changes ->> 'image_url');
  perform public.assert_own_product_photo(new.changes ->> 'label_photo_path');
  return new;
end;
$$;

revoke execute on function public.guard_products_photo_paths() from public, anon, authenticated;
revoke execute on function public.guard_product_revisions_photo_paths() from public, anon, authenticated;

drop trigger if exists products_guard_photo_paths on public.products;
create trigger products_guard_photo_paths
  before insert on public.products
  for each row execute function public.guard_products_photo_paths();

drop trigger if exists product_revisions_guard_photo_paths on public.product_revisions;
create trigger product_revisions_guard_photo_paths
  before insert on public.product_revisions
  for each row execute function public.guard_product_revisions_photo_paths();

-- 4. The bucket ---------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'product-photos',
  'product-photos',
  true,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif']
)
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- 5. storage.objects policy ---------------------------------------------------

drop policy if exists "product_photos_owner_insert" on storage.objects;
create policy "product_photos_owner_insert" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'product-photos'
    and (storage.foldername(name))[1] = (select public.current_product_photo_folder())
    and array_length(storage.foldername(name), 1) = 1
    and public.product_photo_uploads_today() < public.product_photos_daily_cap()
  );

notify pgrst, 'reload schema';
