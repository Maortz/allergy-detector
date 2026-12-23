-- Issue #582: store the image a user attaches to a product report
-- (report-issue.md §7.3).
--
-- 1. feedback_reports.image_path: the object path inside the private
--    `report-images` Storage bucket (`<auth.uid()>/<file>`), null when the
--    report has no image. A path, not a URL: the bucket is private, so a
--    moderator opens the image through the dashboard or a signed URL.
-- 2. The private `report-images` bucket: 5 MB per object, image types only.
--    The app downscales the picked photo (at most 1600 px, quality 85) before
--    upload, so a real report image is far below the limit.
-- 3. storage.objects policies:
--    - any signed-in user (the app signs every install in anonymously, which is
--      the `authenticated` role) may upload into its own `<auth.uid()>/` folder
--      of this bucket, and nowhere else;
--    - only admins (public.is_admin(), issue #449) may read the images;
--    - nobody but the service role may update or delete them (no policy).
--
-- Idempotent: safe to re-run in the SQL Editor.

alter table public.feedback_reports
  add column if not exists image_path text;

comment on column public.feedback_reports.image_path is
  'Object path in the private report-images Storage bucket (<auth.uid()>/<file>); null when the report has no image (issue #582).';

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

drop policy if exists "report_images_owner_insert" on storage.objects;
create policy "report_images_owner_insert" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'report-images'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
  );

drop policy if exists "report_images_admin_read" on storage.objects;
create policy "report_images_admin_read" on storage.objects
  for select to authenticated
  using (bucket_id = 'report-images' and public.is_admin());

-- PostgREST caches the schema; reload it so the new column is picked up.
notify pgrst, 'reload schema';
