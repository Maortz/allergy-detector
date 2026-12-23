# Issue #582: store the picked report image

**Goal:** the photo a user attaches to a product report (report-issue.md
§7.3) is stored instead of silently dropped: uploaded to Supabase Storage, and
its path saved on the `feedback_reports` row.

**Branch:** `agent/issue-582-report-image-storage` (off `origin/master`).

## Decisions

- **Private bucket `report-images`**, 5 MB per object, image MIME types only
  (`image/jpeg`, `image/png`, `image/webp`, `image/heic`, `image/heif`).
  Reporter photos can show people or homes, so nothing is public.
- **Path, not URL:** `feedback_reports.image_path text` holds
  `<auth.uid()>/<microseconds>.<ext>`. A private bucket has no stable public
  URL; moderators open the object in the dashboard or by signed URL.
- **Policies on `storage.objects`:**
  - `report_images_owner_insert`: `authenticated` (every install signs in
    anonymously) may insert only into `report-images` under its own
    `auth.uid()` folder.
  - `report_images_admin_read`: `authenticated` may select only when
    `public.is_admin()`.
  - No update/delete policy, so no client can overwrite or remove an image.
- **Upload before insert; upload failure fails the submit** (§5.5 error
  toast, form kept, no row). No session: `StateError`, same outcome. A
  non-image file: `ArgumentError` before any request.
- **Downscale at pick:** `maxWidth/maxHeight 1600`, `imageQuality 85` in
  `FeedbackScreen._pickImage`, far below 5 MB with labels still readable.
- `FeedbackService` takes an optional `currentUserId` callback (default: the
  client's current user) so tests do not need to mint a session.
- `schema_parity.dart` compares only the public schema and skips
  `storage.objects` policies, so a new tool test keeps the storage SQL in
  `schema.sql` and the migration identical.

## Tasks

1. Migration `supabase/migrations/20261223000000_add_report_images.sql`
   (idempotent: `add column if not exists`, bucket `on conflict do update`,
   `drop policy if exists` before each `create policy`, `notify pgrst`).
2. `supabase/schema.sql`: `image_path` column in `feedback_reports`; a
   "Report images" section at the end with the same bucket and policies.
3. `FeedbackService.submitFeedback({..., XFile? image})`: upload, then insert
   with `'image_path': ?imagePath`. `imageBucket` constant.
4. `productReportRoute`: pass the picked image through.
5. `FeedbackScreen._pickImage`: downscale parameters.
6. Tests:
   - `app/test/unit/services/feedback_service_image_test.dart`: upload URL
     (`/storage/v1/object/report-images/<uid>/<n>.jpeg`, `x-upsert: false`,
     content type), the insert body's `image_path`, a web file with no
     extension (mimeType), a failed upload (no insert), no session and a
     non-image file (no request at all), and no image (no `image_path` key).
   - `app/test/widgets/screens/product_details_report_test.dart`: the route
     hands the picked `XFile` to the service.
   - `app/test/tool/report_images_schema_test.dart`: schema.sql and the
     migration agree on the column, bucket and policies; no update/delete
     policy; `FeedbackService.imageBucket` matches.
   - `app/test/helpers/recording_feedback_service.dart`: records `images`.
7. Docs: moderation guide "Report Images"; report-issue.md §7.3 resolved;
   index.md row 18 only.

## Verify

From `<repo>/app`, one command at a time:
`flutter pub get`, `flutter analyze --no-fatal-infos`,
`flutter test --exclude-tags golden`, the CI E2E-mode test list,
`flutter test --tags golden` (no UI change, nothing regenerated),
`flutter build web --no-tree-shake-icons`.

Database, on a **scratch** stack only (the shared one on 54321 must not be
reset): copy `<repo>/supabase` to a scratch directory, give it its own
`project_id` and ports (553xx), `supabase start --workdir <scratch>`, then
`SUPABASE_WORKDIR=<scratch> <repo>/scripts/e2e/check-schema-parity.sh`, then
check the policies over HTTP with two anonymous users (own-folder upload OK;
other folder, bucket root, anon key, text/plain, overwrite: refused;
non-admin read and public URL: refused; admin read OK; admin delete refused),
re-apply the migration (idempotent), `supabase stop --workdir <scratch>
--no-backup`.

## Ship

Drift check, commit, push, PR (`Closes #582`), comment on the issue, remove
`agent-in-progress`. The maintainer applies the migration to the hosted DB
after merge.
