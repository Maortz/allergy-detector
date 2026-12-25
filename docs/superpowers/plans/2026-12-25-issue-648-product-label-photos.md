# Store the product and label photos (#648) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The add-product wizard uploads its front photo and its label photo when the user submits. The photos go to a new public, non-listable `product-photos` bucket, with metadata removed first, and are linked to the new product as `products.image_url` and `products.label_photo_path`. The database accepts only paths the caller uploaded.

**Architecture:** The DB side is one idempotent migration plus a mirrored `schema.sql` section. It adds the bucket, a per-account random folder (a path must not hold a user id, #645), a storage insert policy with a daily cap, and a `before insert` trigger guard on `products` and `product_revisions`. The guard is a trigger so that the functions #694 redefines are left alone. On the app side, three pieces keep the logic out of the wizard:
- `ProductPhotoService` reuses `report_image_bytes.dart` to sniff and strip each photo, then uploads it.
- `ProductPhotoUploads` holds the per-slot state and does the sequential upload on submit.
- `resolveProductImageUrl` turns a stored object path into the bucket's public URL.

The wizard only wires these to the UI. It shows a step-4 banner with retry or "send without the photo", and a step-2 note about "לא נבדק".

**Tech Stack:** Flutter/Dart, Hebrew RTL, `image_picker` 1.2.4 (+ `image_picker_platform_interface` 2.11.2 as a dev dep for fakes), `supabase_flutter` (Storage + PostgREST RPC), Postgres/Supabase Storage policies, `flutter_test` goldens (Linux, Flutter 3.47.7), `integration_test` Suite C.

**Spec:** the issue #648 acceptance criteria, `docs/superpowers/specs/2026-12-24-community-verification-design.md` (D6; 4.3 rule 9 = 100 photos per account per day; 4.4 the label photo shows the ingredient list and the allergen box), and `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-2-photos.md` (§7.3 upload deferred to the step-4 submit, sequential; §7.6 camera or gallery through a bottom sheet, gallery only on web; §5 upload error).

**Branch:** `agent/issue-648-product-label-photos` already exists, created from up-to-date master, and holds this plan. Execution starts at Task 1. Every `flutter`/`dart` command runs from `<repo>/app`, and every `git` command from `<repo>`. Run **one shell command per tool call**, with no `&&` chaining.

## Global Constraints

- The bucket id is `product-photos`. It is public (`public = true`: link-readable) but has **no** select, update or delete policy on `storage.objects`, so it is not listable, not replaceable and not deletable by clients. It has `file_size_limit = 5242880` and `allowed_mime_types = image/jpeg, image/png, image/webp, image/heic, image/heif`.
- Daily cap: `product_photos_daily_cap()` returns `100` per account per UTC day (design 4.3 rule 9).
- An object path is `<folder uuid>/<microseconds>.<ext>`. The folder is a random uuid from `public.product_photo_folders` and is never the user id (#645).
- Migration file: `supabase/migrations/20261225170000_add_product_photos.sql`. Its timestamp comes after #694 (`20261225150000`) and #696 (`20261225160000`). Do not redefine `add_product_with_allergens`, `propose_product_correction` or any other function #694 touches.
- Every SECURITY DEFINER function has `set search_path = ''` and schema-qualifies every object.
- Pick sizes: front photo at most **1600** px, label photo at most **2400** px, both `imageQuality: 85`. Upload format and extension come from the bytes (`sniffReportImageFormat`), and metadata is removed with `stripReportImageMetadata`.
- Photos stay optional. "דילוג והזנה ידנית" still clears both and moves to step 3.
- UI copy is hard-coded Hebrew. RTL only, so tests and goldens are RTL only. Use the theme tokens (`AppColors` via `context.colors`, `AppTypography`, `AppSpacing`) and no hard-coded colours or font sizes.
- Exact copy (as `static const String` fields on `AddProductWizardState`):
  - `frontPhotoLabel = 'חזית המוצר'`
  - `frontPhotoHint = 'ודאו שהלוגו והשם ברורים'`
  - `labelPhotoLabel = 'רשימת רכיבים ותיבת אלרגנים'`
  - `labelPhotoHint = 'צלמו מקרוב ובחדות את רשימת הרכיבים יחד עם תיבת האלרגנים'`
  - `uncheckedNote = 'מוצר בלי ברקוד או בלי תמונה של התווית יישאר במצב "לא נבדק".'`
  - `photoUploadFailedMessage = 'העלאת תמונה נכשלה, והמוצר עוד לא נשלח. אפשר לנסות שוב או לשלוח בלי התמונה שנכשלה.'`
  - `photoUnsupportedMessage = 'סוג התמונה אינו נתמך, והמוצר עוד לא נשלח. אפשר לבחור תמונה אחרת בשלב 2 או לשלוח בלי התמונה.'`
  - `retryPhotosLabel = 'נסה שוב'`
  - `sendWithoutPhotoLabel = 'שליחה בלי התמונה'`
- Never run `supabase db reset`, `supabase stop --all`, or anything else that touches the shared local stack (`allergy-detector`, ports 54xxx). DB checks run only on a scratch copy (Task 2).
- Never write an absolute local path or anything under a home directory into the repo, commits, PR body or comments. Write `<repo>` instead.

## Review Focus

1. **A photo re-picked (or the slot cleared) while its upload is in flight.** The late result must not mark the new photo uploaded or failed (the #351 class). The test is in Task 6 (`a result for a replaced photo is discarded`, `a result after clear is discarded`).
2. **The product save fails after both photos uploaded** (offline, or a duplicate barcode `23505`). Retry must not upload the photos again: it reuses the stored paths. The test is in Task 8 (`a failed save after the uploads does not upload again on retry`).
3. **A damaged or non-image file** (sniffs as JPEG but has no valid segments, or is a web `blob` with a wrong name). It must fail as unsupported before any network request, not with a raw `FormatException`. Tests are in Task 5 (`a damaged image fails as unsupported before any request`, `takes type and extension from the bytes, not the name (web blob)`).
4. **The upload is refused by the server** (daily cap reached, or the 5 MB limit for an un-downscaled PNG/HEIC). The upload throws, the wizard shows the generic photo banner, and "שליחה בלי התמונה" still saves the product. Tests are in Task 5 (`a refused upload throws`) and Task 8 (`send without the photo drops only the failed one`).
5. **No session at upload time** (the app launched offline, so the anonymous sign-in failed). The service must fail before asking for a folder or uploading, and nothing is saved. Tests are in Task 5 (`without a session it fails before any request`) and Task 8 (`a failed upload keeps the input, saves nothing and offers retry`).

---

## File Structure

| File | Responsibility |
|---|---|
| Create `supabase/migrations/20261225170000_add_product_photos.sql` | Bucket, folders table and functions, cap, storage insert policy, path guard triggers |
| Modify `supabase/schema.sql` | The same definitions, as a new section inserted after the #645 section and before the #646 header |
| Create `app/test/tool/product_photos_schema_test.dart` | Text-level parity and security checks for the above |
| Create `app/lib/services/product_photo_url.dart` | `resolveProductImageUrl` (stored path to public URL) |
| Modify `app/lib/models/product.dart`, `app/lib/models/pending_review.dart`, `app/lib/widgets/product_thumb.dart`, `app/lib/services/product_service.dart` | Resolve `image_url` where it is read; `addProduct(labelPhotoPath:)` |
| Create `app/lib/services/product_photo_service.dart` | `ProductPhotoUploader` interface + `ProductPhotoService` (sniff, strip, folder RPC, upload) |
| Create `app/lib/services/product_photo_uploads.dart` | `ProductPhotoSlot` enum + `ProductPhotoUploads` (per-slot photo, path, error; sequential upload) |
| Delete `app/lib/services/photo_upload_service.dart` | The stub, replaced by the two files above |
| Modify `app/lib/widgets/photo_upload_card.dart` | `hint` and `icon` parameters |
| Modify `app/lib/screens/add_product_screen.dart` | Camera/gallery picking, label slot copy, unchecked note, upload on submit, step-4 photo banner |
| Modify `app/lib/core/app_keys.dart` | Photo slot and banner keys |
| Modify `app/pubspec.yaml` | Dev dep `image_picker_platform_interface: ^2.11.2` |
| Tests | see each task |
| E2E | `app/integration_test/suite_c_test.dart` (ADD-06), `support/harness/e2e_image_picker.dart` (new), `support/pages/add_product_page.dart`, `support/suite_c/suite_c_data.dart`, `support/suite_c/suite_c_db.dart`, `support/suite_c/suite_c_shots.dart` |
| Docs | `docs/testing/e2e-suite-c.md`, `docs/testing/goldens.md`, `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-2-photos.md`, `.../index.md` |

---

### Task 1: Migration, schema.sql section and schema test

**Files:**
- Create: `supabase/migrations/20261225170000_add_product_photos.sql`
- Modify: `supabase/schema.sql` (insert after the line `grant select on table public.revision_votes to authenticated;` and its blank line, which end the #645 section, and before the `-- ----` header line that opens "Community verification functions (issue #646 ...)")
- Test: `app/test/tool/product_photos_schema_test.dart`

**Interfaces:**
- Produces (SQL):
  - `public.product_photo_folder() returns uuid`: authenticated only.
  - `public.current_product_photo_folder() returns text`
  - `public.product_photos_daily_cap() returns integer` (100)
  - `public.product_photo_uploads_today() returns bigint`
  - `public.assert_own_product_photo(text)`: internal.
  - `public.guard_products_photo_paths()` and `public.guard_product_revisions_photo_paths()`: trigger functions.
  - Triggers `products_guard_photo_paths` and `product_revisions_guard_photo_paths`.
  - Policy `product_photos_owner_insert` on `storage.objects`.
  - Bucket `product-photos`.
- Later tasks rely on: RPC `product_photo_folder` returning the folder uuid as a JSON string, and the RPC param `p_label_photo_path` of `add_product_with_allergens` (it already exists on master).

- [ ] **Step 1: Write the failing schema test** `app/test/tool/product_photos_schema_test.dart`. Copy the helpers `_read`, `_code` and `_function` verbatim from `app/test/tool/verification_functions_schema_test.dart`. Use `_schemaPath = '../supabase/schema.sql'` and `_migrationPath = '../supabase/migrations/20261225170000_add_product_photos.sql'`, and import `../../tool/schema_parity.dart` and `package:app/services/product_photo_service.dart` (Task 5 creates that file, so leave the last test of this list commented out until Task 5 and enable it there). Tests:

```dart
const _functions = {
  'product_photo_folder',
  'current_product_photo_folder',
  'product_photos_daily_cap',
  'product_photo_uploads_today',
  'assert_own_product_photo',
  'guard_products_photo_paths',
  'guard_product_revisions_photo_paths',
};
const _definer = {
  'product_photo_folder',
  'current_product_photo_folder',
  'product_photo_uploads_today',
  'guard_products_photo_paths',
  'guard_product_revisions_photo_paths',
};

test('the migration declares the folders table with RLS, seven functions and two triggers', () {
  // parseDeclarations keeps only public-schema policies, so the
  // storage.objects policy is pinned by its own test below.
  expect(parseDeclarations(migration), {
    'table|product_photo_folders',
    'rls|product_photo_folders',
    for (final f in _functions) 'function|$f',
    'trigger|products_guard_photo_paths',
    'trigger|product_revisions_guard_photo_paths',
  });
});

test('schema.sql declares everything the migration declares', () {
  expect(parseDeclarations(schema), containsAll(parseDeclarations(migration)));
});

test('schema.sql and the migration define each function identically', () {
  for (final f in _functions) {
    expect(_function(schema, f), _function(migration, f), reason: f);
  }
});

test('every function pins an empty search_path', ...); // contains("set search_path = ''") for each of _functions
test('exactly the definer set is SECURITY DEFINER', ...); // contains("security definer set search_path = ''") iff in _definer
test('every relation is schema-qualified', () {
  for (final f in _functions) {
    final fn = _code(_function(migration, f));
    final body = fn.substring(fn.indexOf(r'as $$'));
    for (final table in ['product_photo_folders', 'objects', 'products', 'product_revisions']) {
      expect(RegExp('(?:into|from|join|update) $table\\b').hasMatch(body), isFalse,
          reason: '$f: $table must be schema-qualified');
    }
    expect(body, isNot(matches(RegExp(r'(?<![.\w])uid\('))), reason: f);
  }
});

test('the folders table is closed to clients', () {
  for (final sql in [schema, migration]) {
    final code = _code(sql);
    expect(code, contains('alter table public.product_photo_folders enable row level security;'));
    expect(code, contains('revoke all on table public.product_photo_folders from anon, authenticated;'));
    expect(RegExp(r'grant [a-z, ]+ on (table )?public\.product_photo_folders').hasMatch(code), isFalse);
  }
});

test('clients cannot call the guard and its helper', () {
  for (final sql in [schema, migration]) {
    final code = _code(sql);
    for (final sig in [
      'assert_own_product_photo(text)',
      'guard_products_photo_paths()',
      'guard_product_revisions_photo_paths()',
    ]) {
      expect(code, contains('revoke execute on function public.$sig from public, anon, authenticated;'), reason: sig);
      expect(code, isNot(contains('grant execute on function public.$sig')), reason: sig);
    }
  }
});

test('the folder and the cap functions are for signed-in sessions only', () {
  for (final sql in [schema, migration]) {
    final code = _code(sql);
    for (final f in ['product_photo_folder', 'current_product_photo_folder', 'product_photos_daily_cap', 'product_photo_uploads_today']) {
      expect(code, contains('revoke execute on function public.$f() from public, anon;'), reason: f);
      expect(code, contains('grant execute on function public.$f() to authenticated;'), reason: f);
    }
  }
});

test('the daily cap is 100', () {
  expect(_code(_function(migration, 'product_photos_daily_cap')), contains('select 100;'));
});

test('the bucket is public, 5 MB, images only', () {
  for (final sql in [schema, migration]) {
    final code = _code(sql);
    expect(code, contains("'product-photos', 'product-photos', true, 5242880, array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif']"));
  }
});

test('the only product-photos policy is the owner insert, one folder deep, capped', () {
  for (final sql in [schema, migration]) {
    final code = _code(sql);
    expect(RegExp("bucket_id = 'product-photos'").allMatches(code).length, greaterThanOrEqualTo(1));
    expect(code, contains('create policy "product_photos_owner_insert" on storage.objects for insert to authenticated with check ( bucket_id = \'product-photos\''));
    expect(code, contains('(storage.foldername(name))[1] = (select public.current_product_photo_folder())'));
    expect(code, contains('array_length(storage.foldername(name), 1) = 1'));
    expect(code, contains('public.product_photo_uploads_today() < public.product_photos_daily_cap()'));
    expect(RegExp(r'create policy "product_photos_[a-z_]+"').allMatches(code).length, 1);
  }
});

test('both triggers run before insert', () {
  for (final sql in [schema, migration]) {
    final code = _code(sql);
    expect(code, contains('create trigger products_guard_photo_paths before insert on public.products for each row execute function public.guard_products_photo_paths();'));
    expect(code, contains('create trigger product_revisions_guard_photo_paths before insert on public.product_revisions for each row execute function public.guard_product_revisions_photo_paths();'));
  }
});

test('the guard checks image_url and label_photo_path of products and revisions', () {
  expect(_code(_function(migration, 'guard_products_photo_paths')), allOf(contains('assert_own_product_photo(new.image_url)'), contains('assert_own_product_photo(new.label_photo_path)')));
  expect(_code(_function(migration, 'guard_product_revisions_photo_paths')), allOf(contains("assert_own_product_photo(new.changes ->> 'image_url')"), contains("assert_own_product_photo(new.changes ->> 'label_photo_path')")));
});

test('the migration is idempotent', () {
  final code = _code(migration);
  expect(code, contains('create table if not exists public.product_photo_folders'));
  expect(code, contains('drop trigger if exists products_guard_photo_paths on public.products;'));
  expect(code, contains('drop trigger if exists product_revisions_guard_photo_paths on public.product_revisions;'));
  expect(code, contains('drop policy if exists "product_photos_owner_insert" on storage.objects;'));
  expect(code, contains('on conflict (id) do update'));
});

// Enable in Task 5:
// test('the app uploads to the bucket the migration creates', () {
//   expect(ProductPhotoService.bucket, 'product-photos');
// });
```

The `_code` helper lower-cases and collapses whitespace, so write every expected string in that form: one space, lower case, no line breaks.

- [ ] **Step 2: Run it and see it fail**

Run: `flutter test test/tool/product_photos_schema_test.dart`
Expected: FAIL, with `PathNotFoundException` for the migration file.

- [ ] **Step 3: Create the migration** `supabase/migrations/20261225170000_add_product_photos.sql` with exactly this content. It was validated on an isolated scratch stack during planning: it applies from scratch after all 18 migrations, re-applies cleanly, and passes every behaviour check in Task 2.

```sql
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
```

- [ ] **Step 4: Mirror it in `supabase/schema.sql`.** Insert a new section at the place named under **Files**. It holds everything from `create table if not exists public.product_photo_folders (` through the end of the `create policy "product_photos_owner_insert"` statement, copied character for character, with three changes:
  - leave out the two `drop trigger if exists ...` lines and the `drop policy if exists ...` line, because schema.sql's report-images section uses a plain `create policy` and a plain `create trigger`;
  - leave out the numbered `-- 1. Folders ---` style divider comments and the closing `notify pgrst`;
  - in the cap comment, write `and here.` in place of `and in supabase/schema.sql.`

  Open the section with this header (same style as the #645 and #646 headers):

```sql
-- ---------------------------------------------------------------------------
-- Product photos (issue #648, community-verification design D6).
--
-- The add-product wizard uploads the front photo and the label photo to the
-- public `product-photos` bucket: anyone with a photo's link can open it (the
-- product page shows it), nobody can list the bucket (no select policy), 5 MB
-- per object, image types only (the app downscales and strips metadata first).
-- Products are public, so a photo path must not hold a user id: each account
-- uploads into its own folder, named by a random uuid in
-- product_photo_folders (no client access), which product_photo_folder()
-- returns and creates on first use. A signed-in user may upload one level deep
-- into its own folder only, up to product_photos_daily_cap() photos per UTC
-- day (a soft limit, like report_images_daily_cap()). No update or delete
-- policy: only the service role can replace or remove a photo.
--
-- The photo path guard: for client requests, products.image_url and
-- products.label_photo_path on insert, and image_url / label_photo_path in a
-- new revision's changes, must be null or `<folder>/<file>` naming an object
-- the caller uploaded to its own folder (like the report-image guard). The
-- service role, the SQL editor and migrations are not checked; an accepted
-- correction was checked when it was filed. image_url keeps full URLs for rows
-- the service role wrote; the app turns a stored path into the public URL.
--
-- Migration: supabase/migrations/20261225170000_add_product_photos.sql (issue #648).
-- ---------------------------------------------------------------------------
```

  Place the section between #645 and #646, not at EOF, because #696 appends at EOF and #694 edits around the products table and the #646 functions. The functions it reads (`public.products`, `public.product_revisions`) are defined earlier in the file.

- [ ] **Step 5: Run the new test and the existing schema tests**

Run: `flutter test test/tool`
Expected: all pass. In particular `product_photos_schema_test.dart` passes, and `report_images_schema_test.dart` still passes: it replays every `storage.objects` policy and needs each to have a top-level `bucket_id = '<bucket>'` conjunction without `or`. It was checked during planning with these exact files.

- [ ] **Step 6: Commit**

```bash
git add supabase/migrations/20261225170000_add_product_photos.sql supabase/schema.sql app/test/tool/product_photos_schema_test.dart
git commit -m "feat(db): product-photos bucket, per-account folders and the photo path guard (#648)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: Scratch-stack verification (all migrations from scratch, parity, idempotence, behaviour)

Nothing in this task touches the shared stack. If Docker or the Supabase CLI is unavailable, skip the task and write "DB-level verification not run: <reason>; CI's E2E job applies every migration from scratch" in the PR body.

**Files:** none in the repo. Work in a scratch directory outside the repo, written `$S` below (for example a fresh `mktemp -d`). Run one command per tool call.

- [ ] **Step 1: Copy `supabase/`.** Run `cp -r <repo>/supabase $S/supabase`. Then give the copy its own project id and ports. In `$S/supabase/config.toml`, run `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-648"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 58\2/' $S/supabase/config.toml`. Check with `grep -n -E "^project_id|^(port|shadow_port) =" $S/supabase/config.toml` that no `54xxx` port is left.
- [ ] **Step 2: Start, reset and seed the scratch stack.** All migrations apply from scratch here. Run `env -C <repo> SUPABASE_WORKDIR=$S E2E_ENV_FILE=$S/e2e.env.json scripts/e2e/supabase-up.sh`. Expected: it ends without error and writes `$S/e2e.env.json`.
- [ ] **Step 3: Parity.** Run `env -C <repo> SUPABASE_WORKDIR=$S scripts/e2e/check-schema-parity.sh`. Expected: `Schema parity OK: all <N> objects declared in .../schema.sql exist in supabase_db_allergy-detector-648.` (N was 90 during planning.)
- [ ] **Step 4: Idempotence.** Run `docker exec -i supabase_db_allergy-detector-648 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -q -f - < <repo>/supabase/migrations/20261225170000_add_product_photos.sql`. Expected: exit 0. The only output is `NOTICE: relation "product_photo_folders" already exists, skipping`.
- [ ] **Step 5: Behaviour.** Save this script as `$S/check648.sh` and run `bash $S/check648.sh $S/e2e.env.json`. Every `expect` must hold. These writes go to the scratch stack only, which Step 7 deletes.

```bash
#!/usr/bin/env bash
set -u
API=http://127.0.0.1:58321
DB=supabase_db_allergy-detector-648
KEY=$(jq -r .SUPABASE_KEY "$1")
DIR=$(dirname "$1")
signup() { curl -s -X POST "$API/auth/v1/signup" -H "apikey: $KEY" -H "Content-Type: application/json" -d '{}' | jq -r .access_token; }
rpc() { curl -s -X POST "$API/rest/v1/rpc/$2" -H "apikey: $KEY" ${1:+-H "Authorization: Bearer $1"} -H "Content-Type: application/json" -d "$3" -w " HTTP%{http_code}"; echo; }
upload() { curl -s -X POST "$API/storage/v1/object/product-photos/$2" -H "apikey: $KEY" -H "Authorization: Bearer $1" -H "Content-Type: ${4:-image/jpeg}" -H "x-upsert: ${5:-false}" --data-binary "@$3" -w " HTTP%{http_code}"; echo; }
printf '\xff\xd8\xff\xe0JPEGDATA\xff\xd9' > "$DIR/p.jpg"
A=$(signup); B=$(signup)
echo "1 folder without session (expect 401, 42501)"; rpc "" product_photo_folder '{}'
FA=$(rpc "$A" product_photo_folder '{}' | sed 's/ HTTP.*//' | tr -d '"')
FA2=$(rpc "$A" product_photo_folder '{}' | sed 's/ HTTP.*//' | tr -d '"')
FB=$(rpc "$B" product_photo_folder '{}' | sed 's/ HTTP.*//' | tr -d '"')
echo "2 A=$FA A again=$FA2 (same) B=$FB (different)"
echo "3 own folder (expect 200)"; upload "$A" "$FA/1.jpeg" "$DIR/p.jpg"
echo "4 other's folder (expect 403)"; upload "$A" "$FB/2.jpeg" "$DIR/p.jpg"
echo "5 bucket root (expect 403)"; upload "$A" "3.jpeg" "$DIR/p.jpg"
echo "6 subfolder (expect 403)"; upload "$A" "$FA/sub/4.jpeg" "$DIR/p.jpg"
echo "7 text/plain (expect 415 invalid_mime_type)"; upload "$A" "$FA/5.txt" "$DIR/p.jpg" text/plain
echo "8 upsert replace (expect 403)"; upload "$A" "$FA/1.jpeg" "$DIR/p.jpg" image/jpeg true
echo "9 delete own (expect [] - nothing deleted)"
curl -s -X DELETE "$API/storage/v1/object/product-photos" -H "apikey: $KEY" -H "Authorization: Bearer $A" -H "Content-Type: application/json" -d "{\"prefixes\":[\"$FA/1.jpeg\"]}" -w " HTTP%{http_code}"; echo
echo "10 list own folder (expect [])"
curl -s -X POST "$API/storage/v1/object/list/product-photos" -H "apikey: $KEY" -H "Authorization: Bearer $A" -H "Content-Type: application/json" -d "{\"prefix\":\"$FA\"}" -w " HTTP%{http_code}"; echo
echo "11 public link, no auth (expect 200)"; curl -s -o /dev/null "$API/storage/v1/object/public/product-photos/$FA/1.jpeg" -w "HTTP%{http_code}"; echo
echo "12 B own upload (expect 200)"; upload "$B" "$FB/9.jpeg" "$DIR/p.jpg"
ALL=$(docker exec $DB psql -U postgres -d postgres -At -c "select id from public.allergens order by id limit 1")
mk() { rpc "$1" add_product_with_allergens "{\"p_name_he\":\"$2\",\"p_barcode\":null,\"p_image_url\":$3,\"contain_ids\":[\"$ALL\"],\"may_contain_ids\":[],\"p_label_photo_path\":$4}"; }
echo "13 own photos (expect 200)"; mk "$A" "p648-13" "\"$FA/1.jpeg\"" "\"$FA/1.jpeg\""
echo "14 other's photo (expect 42501)"; mk "$B" "p648-14" null "\"$FA/1.jpeg\""
echo "15 never uploaded (expect 42501)"; mk "$A" "p648-15" null "\"$FA/nope.jpeg\""
echo "16 external URL (expect 42501)"; mk "$A" "p648-16" '"https://example.com/x.jpg"' null
echo "17 traversal (expect 42501)"; mk "$A" "p648-17" null "\"$FA/../$FB/9.jpeg\""
echo "18 no photos (expect 200)"; mk "$A" "p648-18" null null
echo "19 own file under other's folder name (expect 42501)"; mk "$B" "p648-19" "\"$FA/9.jpeg\"" null
P18=$(docker exec $DB psql -U postgres -d postgres -At -c "select id from public.products where name_he = 'p648-18'")
echo "20 correction with other's photo (expect 42501)"; rpc "$B" propose_product_correction "{\"p_product_id\":\"$P18\",\"p_changes\":{\"label_photo_path\":\"$FA/1.jpeg\"}}"
echo "21 correction with own photo (expect 200)"; rpc "$B" propose_product_correction "{\"p_product_id\":\"$P18\",\"p_changes\":{\"label_photo_path\":\"$FB/9.jpeg\"}}"
echo "22 folder table hidden (expect 401/403, 42501)"; curl -s "$API/rest/v1/product_photo_folders?select=*" -H "apikey: $KEY" -H "Authorization: Bearer $A" -w " HTTP%{http_code}"; echo
echo "23 guard helper not callable (expect 401/403/404)"; rpc "$A" assert_own_product_photo '{"p_path":"x"}'
echo "24 owners (expect A's uid on $FA/1.jpeg, B's on $FB/9.jpeg)"; docker exec $DB psql -U postgres -d postgres -At -c "select name, owner_id from storage.objects where bucket_id = 'product-photos' order by name"
```

If #694 has merged into the branch's base by now and `propose_product_correction`'s parameters changed, adjust the JSON keys of checks 20 and 21 to its new signature (read it in schema.sql).

- [ ] **Step 6: Daily cap.** Temporarily lower the cap on the scratch stack: run `docker exec supabase_db_allergy-detector-648 psql -U postgres -d postgres -c "create or replace function public.product_photos_daily_cap() returns integer language sql immutable set search_path = '' as \$\$ select 1; \$\$;"`. Then sign up a fresh user C, get C's folder and upload twice. Expected: the first upload returns 200 and the second returns 403. During planning this gave 200, then 403.
- [ ] **Step 7: Tear down the scratch stack only.**
  - Run `supabase --workdir $S stop --no-backup`.
  - Run `docker ps --format "{{.Names}}"`. Expected: no `*allergy-detector-648` container is left, and the shared `*_allergy-detector` containers are untouched.
  - Run `rm -rf $S`.
- [ ] **Step 8: Record the results.** Write the results (checks 1-24, the cap, parity, idempotence) for the PR body. Nothing is committed in this task.

---

### Task 3: Resolve stored photo paths to public URLs

**Files:**
- Create: `app/lib/services/product_photo_url.dart`
- Modify: `app/lib/models/product.dart:52`, `app/lib/models/pending_review.dart:88`, `app/lib/widgets/product_thumb.dart` (the `Image.network` source), `app/lib/services/product_service.dart:146`
- Test: `app/test/unit/services/product_photo_url_test.dart`

Do **not** edit `app/lib/models/user_contribution.dart`: #696 rewrites it. `ProductThumb`, which its screens use, resolves the URL instead. Resolving twice is harmless because a URL passes through unchanged.

**Interfaces:**
- Produces: `String? resolveProductImageUrl(String? stored, {String baseUrl = _supabaseUrl})` with `const String _supabaseUrl = String.fromEnvironment('SUPABASE_URL');` (the same define `main.dart` reads), and `const String productPhotosPublicPath = '/storage/v1/object/public/product-photos/';`.

- [ ] **Step 1: Write the failing tests**

```dart
group('resolveProductImageUrl (#648)', () {
  const base = 'http://127.0.0.1:54321';
  const path = '1b4e28ba-2fa1-41d2-883f-0016d3cca427/1766671200000000.jpeg';
  test('null and empty stay null', () {
    expect(resolveProductImageUrl(null, baseUrl: base), isNull);
    expect(resolveProductImageUrl('', baseUrl: base), isNull);
  });
  test('a full URL is returned unchanged', () {
    expect(resolveProductImageUrl('https://images.example/x.jpg', baseUrl: base), 'https://images.example/x.jpg');
    expect(resolveProductImageUrl('http://images.example/x.jpg', baseUrl: base), 'http://images.example/x.jpg');
  });
  test('an object path becomes the bucket public URL', () {
    expect(resolveProductImageUrl(path, baseUrl: base), '$base/storage/v1/object/public/product-photos/$path');
  });
  test('a trailing slash on the base URL is not doubled', () {
    expect(resolveProductImageUrl(path, baseUrl: '$base/'), '$base/storage/v1/object/public/product-photos/$path');
  });
  test('without a base URL a path cannot be resolved', () {
    expect(resolveProductImageUrl(path, baseUrl: ''), isNull);
  });
});
```

- [ ] **Step 2: Run it and see it fail**

Run: `flutter test test/unit/services/product_photo_url_test.dart`. Expected: FAIL (the file does not exist).

- [ ] **Step 3: Implement the resolver.** Then apply it at the four read sites:
  - `Product.fromJson`: `imageUrl: resolveProductImageUrl(json['image_url'] as String?)`
  - `PendingReview.fromJson`: same, on `product?['image_url']`
  - `ProductService.addProduct`'s returned `Product`
  - `ProductThumb`: `final url = resolveProductImageUrl(imageUrl);`, used in place of `imageUrl` for both the null check and `Image.network`

  `SearchCache`, favorites and scan history store the already-resolved `Product.imageUrl`, so they need no change.

- [ ] **Step 4: Run the new test plus the model and service tests**

Run: `flutter test test/unit`. Expected: all pass. Existing fixtures use `https://` URLs or null, which pass through unchanged.

- [ ] **Step 5: Commit** with the message `feat(app): show uploaded product photos from the product-photos bucket (#648)` and the footer `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>` (as Task 1).

---

### Task 4: `ProductService.addProduct` sends the label photo path

**Files:**
- Modify: `app/lib/services/product_service.dart` (`addProduct`)
- Modify (override signatures): `app/test/goldens/support/golden_fakes.dart:54` (`GoldenProductService.addProduct`), `app/test/widgets/screens/add_product_submit_test.dart:38` (`_FakeProductService.addProduct`)
- Test: `app/test/unit/services/product_service_test.dart` (group `ProductService.addProduct session pre-flight (#623)` already has `_AuthAwareHttpClient`)

**Interfaces:**
- Produces: `Future<Product> addProduct({required String nameHe, String? brandName, String? barcode, String? ingredients, bool isKosher = false, List<String> containAllergenIds = const [], List<String> mayContainAllergenIds = const [], String? imageUrl, String? labelPhotoPath})`. It sends `'p_label_photo_path': labelPhotoPath` with the RPC params.

- [ ] **Step 1: Write the failing test.** Add it to the `#623` group:

```dart
test('sends the photo paths as p_image_url and p_label_photo_path (#648)', () async {
  final httpClient = _AuthAwareHttpClient();
  await ProductService(SupabaseClient('http://localhost', 'anon-key',
          httpClient: httpClient,
          authOptions: const AuthClientOptions(autoRefreshToken: false)))
      .addProduct(
    nameHe: 'מוצר חדש',
    imageUrl: 'f0000000-0000-4000-8000-000000000000/1.jpeg',
    labelPhotoPath: 'f0000000-0000-4000-8000-000000000000/2.jpeg',
  );
  final body = jsonDecode(httpClient.requests.last.body) as Map<String, dynamic>;
  expect(httpClient.paths.last, _rpcPath);
  expect(body['p_image_url'], 'f0000000-0000-4000-8000-000000000000/1.jpeg');
  expect(body['p_label_photo_path'], 'f0000000-0000-4000-8000-000000000000/2.jpeg');
});

test('without photos both photo params are null (#648)', () async {
  final httpClient = _AuthAwareHttpClient();
  await _addProductWith(httpClient);
  final body = jsonDecode(httpClient.requests.last.body) as Map<String, dynamic>;
  expect(body, containsPair('p_label_photo_path', null));
  expect(body, containsPair('p_image_url', null));
});
```

- [ ] **Step 2: Run it and see it fail.** Run `flutter test test/unit/services/product_service_test.dart`. Expected: FAIL, because there is no named parameter `labelPhotoPath`.
- [ ] **Step 3: Implement the change.** Add the parameter and the RPC param. Add `String? labelPhotoPath` to both test overrides so they still compile (they ignore it for now; Task 8 records it in a new fake).
- [ ] **Step 4: Run the tests.** Run `flutter test test/unit/services`. Expected: all pass.
- [ ] **Step 5: Commit** with the message `feat(app): addProduct links the label photo (#648)` and the same footer.

---

### Task 5: `ProductPhotoService` uploads one photo

**Files:**
- Create: `app/lib/services/product_photo_service.dart`
- Test: `app/test/unit/services/product_photo_service_test.dart`
- Modify: `app/test/tool/product_photos_schema_test.dart` (enable the commented bucket test)

**Interfaces:**
- Consumes: `sniffReportImageFormat`, `stripReportImageMetadata`, `ReportImageFormat.{contentType,extension}`, `UnsupportedReportImageException(String detail)` from `report_image_bytes.dart`; `AuthService(client).ensureSession()`.
- Produces:
  - `abstract interface class ProductPhotoUploader { Future<String> upload(XFile photo); }`
  - `class ProductPhotoService implements ProductPhotoUploader` with:
    - `ProductPhotoService(SupabaseClient client, {Future<void> Function()? ensureSession})`, where `ensureSession` defaults to `AuthService(client).ensureSession`;
    - `static const String bucket = 'product-photos';`
    - `upload(XFile photo)`, which returns the object path `<folder>/<microsecondsSinceEpoch>.<ext>`.

  The steps of `upload`, in order:
  1. `readAsBytes`.
  2. Sniff the format. `null` means throw `UnsupportedReportImageException('not a JPEG, PNG, WebP or HEIC/HEIF image: ${photo.name}')`.
  3. Strip the metadata. A `FormatException` from it is rethrown as `UnsupportedReportImageException('damaged image: ${photo.name}')`.
  4. `await _ensureSession()`.
  5. `final folder = await _client.rpc('product_photo_folder') as String`.
  6. `uploadBinary(path, cleaned, fileOptions: FileOptions(contentType: format.contentType))`. Upsert is off by default.

  Do not cache the folder: it costs one small RPC per photo, and there is no stale folder after a sign-in.

- [ ] **Step 1: Write the failing tests.** Copy `_jpegBytes({gps})`, `_pngBytes`, `_pixels`, `_contains` and the `_RecordingHttpClient` pattern from `app/test/unit/services/feedback_service_image_test.dart`. Extend the client so that:
  - `/rest/v1/rpc/product_photo_folder` answers `"1b4e28ba-2fa1-41d2-883f-0016d3cca427"` (a JSON string, status 200);
  - `/storage/v1/` answers as there, with `uploadStatus` configurable.

  Build the service as `ProductPhotoService(SupabaseClient('http://localhost', 'anon-key', httpClient: c, authOptions: const AuthClientOptions(autoRefreshToken: false)), ensureSession: () async {})`. Tests:

```dart
const folder = '1b4e28ba-2fa1-41d2-883f-0016d3cca427';

test('asks for the folder, then uploads to <folder>/<micros>.<ext> with the sniffed type', () async {
  final path = await service.upload(_image(name: 'front.jpg'));
  expect(path, matches(RegExp('^$folder/\\d+\\.jpeg\$')));
  expect([for (final r in c.requests) r.url.path], [
    '/rest/v1/rpc/product_photo_folder',
    '/storage/v1/object/product-photos/$path',
  ]);
  expect(c.requests.last.headers['content-type'], startsWith('image/jpeg'));
});

test('uploads the bytes without their EXIF location', () async {
  await service.upload(_image(bytes: _jpegBytes(gps: true)));
  final body = c.bodies.last;
  expect(_contains(body, 'GPS'.codeUnits), isFalse);
  expect(_contains(body, 'Exif'.codeUnits), isFalse);
  expect(_contains(body, _pixels), isTrue);
});

test('takes type and extension from the bytes, not the name (web blob)', () async {
  final path = await service.upload(_image(name: 'blob', mimeType: 'image/heic', bytes: _pngBytes));
  expect(path, endsWith('.png'));
  expect(c.requests.last.headers['content-type'], startsWith('image/png'));
});

test('an unsupported file fails before any request', () async {
  await expectLater(service.upload(_image(bytes: Uint8List.fromList(utf8.encode('not an image')))),
      throwsA(isA<UnsupportedReportImageException>()));
  expect(c.requests, isEmpty);
});

test('a damaged image fails as unsupported before any request', () async {
  await expectLater(service.upload(_image(bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x02]))),
      throwsA(isA<UnsupportedReportImageException>()));
  expect(c.requests, isEmpty);
});

test('without a session it fails before any request', () async {
  final noSession = ProductPhotoService(client, ensureSession: () async => throw const AuthSessionException('offline'));
  await expectLater(noSession.upload(_image()), throwsA(isA<AuthSessionException>()));
  expect(c.requests, isEmpty);
});

test('a refused upload throws (daily cap / size limit)', () async {
  // client with uploadStatus: 403
  await expectLater(service.upload(_image()), throwsA(isA<StorageException>()));
});

test('the bucket is product-photos', () => expect(ProductPhotoService.bucket, 'product-photos'));
```

`AuthSessionException` is in `app/lib/services/auth_service.dart`. If `sniffReportImageFormat` does not take the six-byte "damaged" sample as JPEG (that sample relies on it sniffing `FF D8 FF`), use the smallest prefix it does take as JPEG, so that `stripReportImageMetadata` is what throws.

- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/unit/services/product_photo_service_test.dart`. Expected: FAIL (the file does not exist).
- [ ] **Step 3: Implement** `product_photo_service.dart` as described under **Interfaces**.
- [ ] **Step 4: Run the tests and the schema test.** Enable the bucket test in `product_photos_schema_test.dart`. Run `flutter test test/unit/services/product_photo_service_test.dart`, then `flutter test test/tool/product_photos_schema_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** with the message `feat(app): ProductPhotoService strips and uploads a product photo (#648)` and the same footer.

---

### Task 6: `ProductPhotoUploads`, the per-slot state and the sequential upload

**Files:**
- Create: `app/lib/services/product_photo_uploads.dart`
- Test: `app/test/unit/services/product_photo_uploads_test.dart`

**Interfaces:**
- Consumes: `ProductPhotoUploader` (Task 5).
- Produces:

```dart
enum ProductPhotoSlot {
  front(maxDimension: 1600),
  label(maxDimension: 2400);

  const ProductPhotoSlot({required this.maxDimension});

  /// Longest side the picker downscales to. The label keeps more pixels so
  /// small ingredient print stays readable (checked in Task 11).
  final double maxDimension;

  static const int imageQuality = 85;
}

class ProductPhotoUploads {
  XFile? photo(ProductPhotoSlot slot);
  String? uploadedPath(ProductPhotoSlot slot);
  Object? error(ProductPhotoSlot slot);
  bool failed(ProductPhotoSlot slot);          // error(slot) != null
  Set<ProductPhotoSlot> get failedSlots;
  bool get hasPhotos;
  void select(ProductPhotoSlot slot, XFile? photo); // clears that slot's path and error
  void clear();                                      // both slots
  void dropFailed();                                 // removes the photo of every failed slot
  /// Uploads [slot]'s photo unless it is absent or already uploaded. True when
  /// the slot needs nothing more. A result for a photo that was replaced or
  /// cleared meanwhile is discarded (returns false, records nothing).
  Future<bool> uploadSlot(ProductPhotoSlot slot, ProductPhotoUploader uploader);
  /// front, then label, one at a time; returns [failedSlots].
  Future<Set<ProductPhotoSlot>> uploadPending(ProductPhotoUploader uploader);
}
```

The stale guard compares the `XFile` instance captured before the `await` with the slot's current photo (`identical`).

- [ ] **Step 1: Write the failing tests.** Use a fake uploader keyed by `photo.name`, with an optional `Completer` per name. Use `XFile.fromData(Uint8List(0), name: n, path: n)` photos.

```dart
test('uploads front then label, one at a time', ...);
// front's completer pending: after starting uploadPending, only 'front.jpg' was requested;
// complete it, pump the microtasks, then 'label.jpg' is requested.
test('no photos: nothing is uploaded and nothing fails', ...);
// uploadPending returns {}, no calls.
test('an uploaded photo is not uploaded again', ...);
// uploadPending twice -> calls == ['front.jpg','label.jpg'].
test('a failure is recorded and the other slot still uploads', ...);
// label throws -> returns {label}; uploadedPath(front) set; error(label) is that exception.
test('selecting a new photo clears its uploaded path and error', ...);
test('a result for a replaced photo is discarded', ...);
// start uploadSlot(front) with a pending completer, select(front, other), complete with error:
// failed(front) false, uploadedPath(front) null, photo(front) is other.
test('a result after clear is discarded', ...);
test('dropFailed removes failed photos only', ...);
test('the label is picked larger than the front', () {
  expect(ProductPhotoSlot.front.maxDimension, 1600);
  expect(ProductPhotoSlot.label.maxDimension, 2400);
  expect(ProductPhotoSlot.imageQuality, 85);
});
```

- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/unit/services/product_photo_uploads_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** `product_photo_uploads.dart`. It is pure Dart: no Flutter widgets and no Supabase.
- [ ] **Step 4: Run the tests.** Same command. Expected: PASS.
- [ ] **Step 5: Commit** with the message `feat(app): per-slot product photo uploads with a stale-result guard (#648)` and the same footer.

---

### Task 7: `PhotoUploadCard` gets a hint and an icon

**Files:**
- Modify: `app/lib/widgets/photo_upload_card.dart`
- Test: `app/test/widgets/widgets/photo_upload_card_test.dart`

**Interfaces:**
- Produces: two new constructor params, `final String? hint;` and `final IconData icon;` (default `Icons.camera_alt`). The prompt shows `hint ?? 'תמונה של המוצר או המרכיבים'` (the current fallback, so other users are unchanged) and `icon` in the 56 pt circle.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('shows the given hint and icon in the empty state', (tester) async {
  await tester.pumpWidget(const MaterialApp(home: Scaffold(body: PhotoUploadCard(
    label: 'רשימת רכיבים ותיבת אלרגנים',
    hint: 'צלמו מקרוב ובחדות את רשימת הרכיבים יחד עם תיבת האלרגנים',
    icon: Icons.receipt_long,
  ))));
  expect(find.text('צלמו מקרוב ובחדות את רשימת הרכיבים יחד עם תיבת האלרגנים'), findsOneWidget);
  expect(find.byIcon(Icons.receipt_long), findsOneWidget);
  expect(find.text('תמונה של המוצר או המרכיבים'), findsNothing);
});
testWidgets('without a hint it keeps the generic sub-text', ...); // finds 'תמונה של המוצר או המרכיבים' and Icons.camera_alt
```

- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/widgets/widgets/photo_upload_card_test.dart`. Expected: FAIL (no such named parameter).
- [ ] **Step 3: Implement** the change. The hint keeps `AppTypography.labelSm` in `onSurfaceVariant` and `textAlign: TextAlign.center`, so long text wraps inside the tile.
- [ ] **Step 4: Run the tests.** Same command. Expected: PASS.
- [ ] **Step 5: Commit** with the message `feat(app): photo tile hint and icon (#648)` and the same footer.

---

### Task 8: Wizard. Camera or gallery, label slot copy, unchecked note, upload on submit, retry or send without

**Files:**
- Modify: `app/lib/screens/add_product_screen.dart`
- Modify: `app/lib/core/app_keys.dart` (wizard block, after `wizardSubmit`)
- Modify: `app/pubspec.yaml` (dev_dependencies: `image_picker_platform_interface: ^2.11.2`, next to `url_launcher_platform_interface`)
- Delete: `app/lib/services/photo_upload_service.dart`
- Rewrite: `app/test/widgets/screens/add_product_photo_upload_test.dart` (keep its first group, `PhotoUploadCard upload-error state (spec §5)`, as is)
- Modify: `app/test/add_product_test.dart:409-421` (skip test), `:541` and `app/test/widgets/screens/add_product_screen_test.dart:414-417` (label text `'רשימת רכיבים'` becomes `AddProductWizardState.labelPhotoLabel`)

**Interfaces:**
- Consumes: Tasks 3-7.
- Produces:
  - `AddProductWizard({..., ProductPhotoUploader? photoUploader, ...})`, which replaces `photoUploadService`. Null means a lazily built `ProductPhotoService(Supabase.instance.client)`, created only when a photo is uploaded, so tests without photos never touch `Supabase.instance`.
  - AppKeys:
    - `wizardPhotoFront = 'wizard.photo.front'`
    - `wizardPhotoLabel = 'wizard.photo.label'`
    - `wizardRetryPhotos = 'wizard.photos.retry'`
    - `wizardSendWithoutPhoto = 'wizard.photos.sendWithout'`
  - Test seams, which replace `selectFrontPhotoForTest`, `selectIngredientsPhotoForTest`, `frontImagePathForTest`, `ingredientsImagePathForTest` and `frontUploadFailed`:
    - `@visibleForTesting void selectPhotoForTest(ProductPhotoSlot slot, XFile photo)`: select only, no upload;
    - `@visibleForTesting ProductPhotoUploads get photosForTest`.
  - The copy constants listed in **Global Constraints**.

Behaviour to build:
- **State.**
  - Replace `_frontImagePath`, `_ingredientsImagePath`, `_frontUploadFailed`, `_ingredientsUploadFailed`, `_imageService`, `_uploadService`, `_uploadFront` and `_uploadIngredients` with:
    - `final ProductPhotoUploads _photos = ProductPhotoUploads();`
    - `final ImagePicker _imagePicker = ImagePicker();`
    - `late final ProductPhotoUploader _photoUploader = widget.photoUploader ?? ProductPhotoService(Supabase.instance.client);`
  - `_hasUnsavedData` uses `_photos.hasPhotos`. `_skipPhotos` calls `_photos.clear()`.
  - Remove the now-unused `image_service.dart` and `photo_upload_service.dart` imports. The `ImageService` class stays: `test/native_features_test.dart` uses it.
- **Picking.** `Future<void> _pickPhoto(ProductPhotoSlot slot)`:
  1. `final source = await showPhotoSourcePicker(context);`. On web this returns gallery without a sheet.
  2. If `source == null` or the widget is unmounted, return.
  3. `final file = await _imagePicker.pickImage(source: source, maxWidth: slot.maxDimension, maxHeight: slot.maxDimension, imageQuality: ProductPhotoSlot.imageQuality);`
  4. If `file == null` or the widget is unmounted, return.
  5. `setState(() => _photos.select(slot, file));`
- **Step 2 layout**, top to bottom:
  1. The front tile, wrapped in `E2ETarget(id: AppKeys.wizardPhotoFront)`: `PhotoUploadCard(label: frontPhotoLabel, hint: frontPhotoHint, imagePath: _photos.photo(front)?.path, isError: _photos.failed(front), onTap: () => _pickPhoto(front), onRetry: () => _retryPhoto(front))`.
  2. `AppSpacing.md`.
  3. The label tile, wrapped in `E2ETarget(id: AppKeys.wizardPhotoLabel)`: the same with `labelPhotoLabel`, `labelPhotoHint` and `icon: Icons.receipt_long`.
  4. `AppSpacing.md`.
  5. **The unchecked note**: a `Container` with `context.colors.uncheckedBackground`, radius 8, padding `AppSpacing.md`, holding a `Row` of `Icon(Icons.info_outline, size: 16, color: context.colors.uncheckedText)` + `AppSpacing.sm` + `Expanded(Text(uncheckedNote, style: AppTypography.bodySm.copyWith(color: context.colors.uncheckedText)))`.
  6. `AppSpacing.md`.
  7. The existing tip card, footer and skip link, unchanged.

  `_retryPhoto(slot)` runs `await _photos.uploadSlot(slot, _photoUploader)` and then `setState` if the widget is mounted.
- **Submit**, in `_submit()`:
  1. After the name check, set `_isSubmitting = true` and clear `_submitError` and `_photoError`.
  2. Run `final failed = await _photos.uploadPending(_photoUploader);`.
  3. If `failed.isNotEmpty`, `setState`: set `_isSubmitting = false`. Set `_photoError` to `photoUnsupportedMessage` when any failed slot's error `is UnsupportedReportImageException`, and to `photoUploadFailedMessage` otherwise. Return: nothing is saved.
  4. Otherwise call `addProduct(..., imageUrl: _photos.uploadedPath(ProductPhotoSlot.front), labelPhotoPath: _photos.uploadedPath(ProductPhotoSlot.label))`.

  The rest of `_submit` is unchanged. A failed `addProduct` keeps the uploaded paths, so a retry does not upload again.
- **Step-4 photo banner.** When `_photoError != null`, render it in place of the `_submitError` slot (they are exclusive) as a `Container` like `_buildSubmitError` (errorContainer, radius 8, `Icons.error_outline` + the message). Under the message, inside the container, put a `Wrap` (alignment end, spacing `AppSpacing.sm`) of two buttons:
  - `E2ETarget(id: AppKeys.wizardRetryPhotos, child: TextButton(onPressed: _isSubmitting ? null : _submit, child: Text(retryPhotosLabel)))`;
  - `E2ETarget(id: AppKeys.wizardSendWithoutPhoto, child: TextButton(onPressed: _isSubmitting ? null : _sendWithoutFailedPhotos, child: Text(sendWithoutPhotoLabel)))`.

  Both use `foregroundColor: colorScheme.onErrorContainer`. `_sendWithoutFailedPhotos` calls `setState(_photos.dropFailed)` and then `_submit()`.
- `debugPrint` each upload failure, as the old code did. Never `print`.

- [ ] **Step 1: Add the dev dependency.** Run `flutter pub add --dev image_picker_platform_interface:^2.11.2`. Then run `flutter pub get`. Expected: it resolves with no version change to other packages beyond the lock's 2.11.2.
- [ ] **Step 2: Write the failing widget tests** in `add_product_photo_upload_test.dart`. The group is `AddProductWizard photos (#648)`. The fakes:
  - `_RecordingUploader implements ProductPhotoUploader`, which records `photo.name` per attempt. It throws the queued errors from `Map<String, List<Object>> failures`, one per attempt. Otherwise it returns `'f0000000-0000-4000-8000-000000000000/${photo.name}'`.
  - `_RecordingProductService extends ProductService`, built on an offline `SupabaseClient('http://localhost','anon-key', authOptions: const AuthClientOptions(autoRefreshToken: false))`. It records `calls`, `lastImageUrl` and `lastLabelPhotoPath`, and throws queued `failures` one per call.
  - `_FakePicker extends ImagePickerPlatform`. It records `(source, options.maxWidth, options.maxHeight, options.imageQuality)` and returns `XFile.fromData(Uint8List(0), name: 'picked-$n.jpg', path: 'picked-$n.jpg')`. Install it with `ImagePickerPlatform.instance = picker` in `setUp`, and restore the previous instance in `tearDown`.

  The host is a `MaterialApp` with Hebrew localizations, `AddProductWizard(allergens: TestFixtures.sampleAllergens, brands: const ['תנובה'], productService: service, photoUploader: uploader)`. Reach step 4 with a filled name via the step-1 field (`enterText` on `find.byKey(const ValueKey(AppKeys.wizardName))`), then `goToStepForTest(4)`, then tap `AppKeys.wizardSubmit`. Photos are `XFile.fromData(Uint8List(0), name: 'front.jpg', path: 'front.jpg')` and the same with `'label.jpg'`, put in place with `selectPhotoForTest`. Use `pump()` + `pump(const Duration(milliseconds: 500))` in place of `pumpAndSettle` wherever the step-1 scanner could still be mounted. Tests:

```dart
testWidgets('step 2 asks for the ingredient list and the allergen box, and says what stays unchecked', ...);
// goToStepForTest(2): finds labelPhotoLabel, labelPhotoHint, frontPhotoLabel, frontPhotoHint, uncheckedNote;
// the note text contains ProductVerdict.uncheckedLabel ('לא נבדק').
testWidgets('each slot offers camera or gallery and picks at its size', ...);
// step 2: tap AppKeys.wizardPhotoFront -> finds 'מצלמה' and 'גלריה'; tap 'גלריה'
// -> picker call (gallery, 1600, 1600, 85) and the tile shows the re-shoot badge (Icons.photo_camera);
// tap AppKeys.wizardPhotoLabel -> tap 'מצלמה' -> picker call (camera, 2400, 2400, 85).
testWidgets('cancelling the source sheet picks nothing', ...);
// tap the front tile, then tap the barrier (tapAt(Offset(10, 10))) -> no picker call, photosForTest.hasPhotos false.
testWidgets('nothing uploads before submit; on submit front then label upload and both paths reach addProduct', ...);
// select both, go to step 4: uploader.attempts isEmpty; submit -> attempts == ['front.jpg','label.jpg'],
// service.lastImageUrl == '<folder>/front.jpg', lastLabelPhotoPath == '<folder>/label.jpg', success screen ('המוצר נוסף בהצלחה!').
testWidgets('without photos nothing uploads and both links are null', ...);
testWidgets('a failed upload keeps the input, saves nothing and offers retry', ...);
// failures {'label.jpg': [SocketException('Connection refused')]}: after submit service.calls 0,
// finds photoUploadFailedMessage, still step 4 (finds 'האם יש חשש לעקבות?'), state.containsAllergenIds kept;
// tap AppKeys.wizardRetryPhotos -> attempts == ['front.jpg','label.jpg','label.jpg'] (front not again), service.calls 1, success.
testWidgets('send without the photo drops only the failed one', ...);
// same failure; tap AppKeys.wizardSendWithoutPhoto -> attempts == ['front.jpg','label.jpg'],
// lastImageUrl == '<folder>/front.jpg', lastLabelPhotoPath isNull, success.
testWidgets('an unsupported image says so', ...);
// failures {'front.jpg': [const UnsupportedReportImageException('x')]} -> finds photoUnsupportedMessage.
testWidgets('a failed save after the uploads does not upload again on retry', ...);
// service failures [SocketException('Connection refused')]: first submit -> 'אין חיבור לאינטרנט. בדוק את החיבור ונסה שוב.',
// tap submit again -> attempts still ['front.jpg','label.jpg'], service.calls 2, success.
testWidgets('step 2 marks a failed photo and its retry uploads that photo only', ...);
// after the failed submit, goToStepForTest(2): finds 'העלאת התמונה נכשלה'; tap 'נסה שוב'
// -> attempts gain one 'label.jpg', error tile gone, re-shoot badges for both.
```

  Also update `add_product_test.dart`'s skip test: it now uses `selectPhotoForTest` for both slots and asserts `state.photosForTest.photo(slot)` is the selected photo before the skip and `isNull` after. Update the two label-text assertions to `AddProductWizardState.labelPhotoLabel`.
- [ ] **Step 3: Run them and see them fail.** Run `flutter test test/widgets/screens/add_product_photo_upload_test.dart`. Expected: FAIL to compile (no `photoUploader`, no `selectPhotoForTest`).
- [ ] **Step 4: Implement** the wizard changes above. Delete `app/lib/services/photo_upload_service.dart`. Then update the golden harness so the suite compiles:
  - in `app/test/goldens/support/golden_fakes.dart`, replace `FailingPhotoUploadService` with `class FailingPhotoUploader implements ProductPhotoUploader { const FailingPhotoUploader(); @override Future<String> upload(XFile photo) => Future<String>.error(const SocketException('Connection refused')); }`;
  - in `app/test/goldens/add_product_golden_test.dart`, change the `upload:` parameter to `ProductPhotoUploader? uploader` passed as `photoUploader:`. Task 9 updates its cases.
- [ ] **Step 5: Run the wizard tests.** Run `flutter test test/widgets/screens/add_product_photo_upload_test.dart`, then `flutter test test/add_product_test.dart`, then `flutter test test/widgets/screens`. Expected: all pass.
- [ ] **Step 6: Analyze.** Run `flutter analyze lib test`. Expected: `No issues found!`
- [ ] **Step 7: Commit** with the message `feat(add-product): upload the front and label photos on submit, camera or gallery (#648)` and the same footer.

---

### Task 9: Goldens for step 2 and the step-4 photo error

**Files:**
- Modify: `app/test/goldens/add_product_golden_test.dart`
- Regenerate: `app/test/goldens/images/add_product__step2__{light,dark}__{phone,wide}.png` and `add_product__step2_upload_error__{light,dark}__phone.png`
- Create: `app/test/goldens/images/add_product__step4_photo_error__{light,dark}__phone.png`
- Modify: `docs/testing/goldens.md` (inventory line for the wizard and the totals)

Only on Linux with Flutter 3.47.7. Check with `flutter --version` first; during planning the dev box had 3.47.7.

- [ ] **Step 1: Change the cases.**
  - `step2_upload_error` now arranges as follows: fill the name, `selectPhotoForTest(ProductPhotoSlot.front, XFile.fromData(Uint8List(0), name: 'front.jpg', path: 'front.jpg'))`, `goTo(t, 4)`, tap submit, `settleGolden`, then `goTo(t, 2)`. Use `uploader: const FailingPhotoUploader()`.
  - Add `GoldenCase('step4_photo_error', () => wizard(uploader: const FailingPhotoUploader()), variants: GoldenVariant.phoneThemes, arrange: ...)`. Its arrange does the same up to the submit, then `settleGolden` and `ensureVisible(find.text(AddProductWizardState.photoUploadFailedMessage))` + `settleGolden`.
  - Update the file's doc comment: step 4 photo error has no Stitch art (it follows the step-4 submit error, `a525e35fa2ac4c18a79fe876e179453d`).
- [ ] **Step 2: Run the goldens and keep the failure images.** Run `flutter test test/goldens/add_product_golden_test.dart`. Expected: `step2*` fail (new copy, hint, note), `step4_photo_error` fails (no baseline), and the others pass. Copy `test/goldens/failures/add_product__step2*_masterImage.png` and `*_testImage.png` to a scratch dir outside the repo, for the PR's before/after.
- [ ] **Step 3: Look at the new images.** Run `flutter test --update-goldens test/goldens/add_product_golden_test.dart`. Then open each changed and new PNG with the Read tool. Check that they are RTL, the hint wraps inside the tile, the note is grey (not a warning colour), and the banner buttons stay inside the error container at phone width.
- [ ] **Step 4: Run the goldens again.** Run `flutter test test/goldens/add_product_golden_test.dart`. Expected: all pass. Then run `git status --short app/test/goldens/images`. Expected: only the eight files named under **Files** (six step2 + two step4_photo_error) are changed or new. Revert any other image with `git checkout -- <file>`.
- [ ] **Step 5: Update `docs/testing/goldens.md`.**
  - The wizard line becomes `**Add product wizard** (`add_product_golden_test.dart`, 28): `add_product__{step1,step1_validation,step2,step2_upload_error,step3,step3_catalog_error,step4,step4_submitting,step4_submit_error,step4_photo_error}``.
  - "Inventory (220)" becomes 222, "Rollout (#437, 174)" becomes 176, and "reports 224 tests (220 goldens" becomes 226 / 222. Recount against master at this point: #696 may have changed the totals first.
  - Delete `app/test/goldens/failures/`.
- [ ] **Step 6: Commit** with the message `test(goldens): add-product step 2 photo copy and the step-4 photo error (#648)` and the same footer.

---

### Task 10: E2E Suite C, ADD-06 (a submission with photos)

**Files:**
- Create: `app/integration_test/support/harness/e2e_image_picker.dart`
- Modify: `app/integration_test/support/pages/add_product_page.dart`, `app/integration_test/support/suite_c/suite_c_data.dart`, `app/integration_test/support/suite_c/suite_c_db.dart` (append at the end of the class: #696 inserts after `productCount`), `app/integration_test/support/suite_c/suite_c_shots.dart`, `app/integration_test/suite_c_test.dart` (new case at the end of the `Add product` group, after `ADD-05 (redirect)`), `docs/testing/e2e-suite-c.md`

**Interfaces:**
- Produces:
  - `final class E2eImagePicker extends ImagePickerPlatform`:
    - `static E2eImagePicker install()` sets `ImagePickerPlatform.instance` and registers `addTearDown` to restore the previous one;
    - `List<double?> maxWidths` records each request's `maxWidth`;
    - every pick returns `XFile.fromData(jpegWithLocation, name: 'e2e-photo-<n>.jpg', path: 'e2e-photo-<n>.jpg', mimeType: 'image/jpeg')`;
    - `static final Uint8List jpegWithLocation` is the 1x1 JPEG with an APP1 EXIF `GPS 32.08N 34.78E` segment, a copy of `_jpegBytes(gps: true)` from `test/unit/services/feedback_service_image_test.dart` (`integration_test/` cannot import `test/`);
    - `static const List<int> pixels = [0x12, 0x34, 0x56, 0x78]`.
  - `AddProductPage.pickPhoto(String slotKey)`: `tapKey(slotKey)`, `settle`. If `find.text('גלריה')` is found (Android sheet), tap it and `settle`.
  - `SuiteCData.add06Barcode = '2990428700006'`, appended to `barcodes`. **If #694 merged before this task**, master's Suite C barcodes are 13-digit GTINs with a valid check digit under its new prefix (`952042870001x`...). In that case use the next free one in that scheme, `'9520428700067'` (check digit 7), and confirm the prefix and check digit against the manifest test.
  - `SuiteCDb.productPhotos(String barcode) -> Future<({String? imageUrl, String? labelPhotoPath})?>` selects `image_url, label_photo_path` by barcode.
  - `SuiteCDb.removeProductPhotos(String barcode) -> Future<void>` reads that row and calls `_c.storage.from('product-photos').remove([...non-null paths])`. It is the service role, so it is allowed.
  - `SuiteCShots.add06Photos = E2eShot(id: 'ADD-06-photos', screen: 'add-product-step-2-photos', description: 'Step 2 with both photos picked: hints and the unchecked note')`, added to `all` after `add05Redirect`.

- [ ] **Step 1: Write the case.**

```dart
// #648: photos picked in step 2 upload on submit into the account's random
// folder, without their location, and are linked to the new product.
testWidgets('ADD-06 photos upload on submit: own folder, no location, linked to the product', (tester) async {
  final picker = E2eImagePicker.install();
  addTearDown(() => suiteDb.removeProductPhotos(SuiteCData.add06Barcode));
  await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
  final w = AddProductPage(tester);
  await w.openFromCommunity();
  await w.enterBarcode(SuiteCData.add06Barcode);
  await w.enterName(SuiteCData.productName('ADD-06'));
  await w.addBrandByName(_brand);
  await w.waitForDialogClosed();
  await w.continueTo(2);
  await w.pickPhoto(AppKeys.wizardPhotoFront);
  await w.pickPhoto(AppKeys.wizardPhotoLabel);
  expect(picker.maxWidths, [1600, 2400]);
  expect(find.text(AddProductWizardState.uncheckedNote), findsOneWidget);
  await takeShot(tester, SuiteCShots.add06Photos);
  await w.continueTo(3);
  await w.toggleContains(_peanut);
  await w.continueTo(4);
  await w.submit();
  await w.waitForSuccess();

  final photos = await suiteDb.productPhotos(SuiteCData.add06Barcode);
  final pathPattern = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/\d+\.jpeg$');
  expect(photos!.imageUrl, matches(pathPattern));
  expect(photos.labelPhotoPath, matches(pathPattern));
  final uid = await E2eDb.appUid();
  expect(photos.imageUrl, isNot(contains(uid)), reason: 'a public path must not hold the user id (#645)');
  for (final path in [photos.imageUrl!, photos.labelPhotoPath!]) {
    final response = await http.get(Uri.parse(resolveProductImageUrl(path)!));
    expect(response.statusCode, 200, reason: 'link-readable: $path');
    expect(_contains(response.bodyBytes, 'GPS'.codeUnits), isFalse, reason: path);
    expect(_contains(response.bodyBytes, 'Exif'.codeUnits), isFalse, reason: path);
    expect(_contains(response.bodyBytes, E2eImagePicker.pixels), isTrue, reason: path);
  }
});
```

Add the imports `package:http/http.dart as http` (already a main dependency), `package:app/services/product_photo_url.dart` and the harness file. Put a small private `_contains(List<int>, List<int>)` helper in `suite_c_test.dart`, copied from the feedback test. `resolveProductImageUrl` reads the app's own `SUPABASE_URL` define, which is the same one the runner passes via `--dart-define-from-file`.

- [ ] **Step 2: Run the host-side manifest test.** Run `flutter test test/e2e_fixtures`. Expected: PASS (barcode format, unique shot ids).
- [ ] **Step 3: Analyze the E2E code.** Run `flutter analyze integration_test`. Expected: `No issues found!`
- [ ] **Step 4: Optionally run Suite C web against a scratch backend.** Only if a Chrome/chromedriver run is possible. Never reset the shared stack: use a scratch `SUPABASE_WORKDIR` as in Task 2 (ports 58xxx), run `scripts/e2e/run.sh web <suite C name as run.sh lists it>` from `<repo>` with that env, then tear down as in Task 2 Step 7. Otherwise write in the PR body: "ADD-06 not run locally; add the `run-e2e` label to run it in CI (`.github/workflows/e2e.yml`)."
- [ ] **Step 5: Update the docs.** In `docs/testing/e2e-suite-c.md`, add the case row after `ADD-05 (redirect)`:
  `| ADD-06 | Both photos picked through the source sheet (gallery) at 1600 / 2400 px, the step-2 "לא נבדק" note shown; after submit `image_url` and `label_photo_path` are `<random folder uuid>/<micros>.jpeg` (no user id), each public link answers 200 and its bytes carry no `Exif`/`GPS` (#648) | runs (first run against a live stack pending) |`
  Also add a §4 seam row:
  `| `E2eImagePicker.install()` (`ImagePickerPlatform.instance`) | ADD-06 | The OS picker cannot be driven; the fake returns a JPEG carrying an EXIF location and records each pick's size. Its tear-down restores the real picker and removes the uploaded objects with the service role. |`
- [ ] **Step 6: Commit** with the message `test(e2e): Suite C ADD-06 submits a product with photos (#648)` and the same footer.

---

### Task 11: The label stays readable after downscaling (a real, dense label)

During planning, the photo below was downscaled with PIL (LANCZOS, JPEG q85) and checked. At **2400** px its ingredients, storage and preparation crop was clearly readable (634 KB). At 1600 px the smallest print (the address, and the vertical "התמונה להמחשה בלבד") was still legible but borderline. That is why the label slot uses 2400. Repeat it so the PR carries evidence.

- [ ] **Step 1: Download the photo.** Download the Wikimedia Commons photo "List of ingredients of food products in Israel 09.jpg" (a box back with small Hebrew print, 2248x4000, CC licence) into a new empty scratch dir outside the repo: `curl -sSL -o $T/label.jpg https://upload.wikimedia.org/wikipedia/commons/a/a6/List_of_ingredients_of_food_products_in_Israel_09.jpg`.
- [ ] **Step 2: Downscale it as the picker would** (longest side 2400, quality 85), using a script kept outside `$T`: `python3 -I <script> $T/label.jpg $T/label-2400.jpg 2400`. The script opens the image with PIL, calls `thumbnail((n, n), Image.LANCZOS)` and saves JPEG `quality=85`. Make a 1600 copy the same way.
- [ ] **Step 3: Compare the text.** Crop the ingredient block of each (PIL `crop`) and open the crops with the Read tool. Expected: at 2400 every ingredient line and the allergen statement read without guessing. Record the file sizes (they must be well under 5 MB) and the result in the PR body. Do not commit the images.

---

### Task 12: Spec notes and the screen tracker (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-2-photos.md` (new subsection after §7.9, before `---` / "Resolved cross-screen note")
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`, rows **7** (`add-product-step-2-photos`) and **9** (`add-product-step-4-may-contain`) only

- [ ] **Step 1: Add §7.10 "Photo storage (#648)" to the step-2 spec.**
  - §7.3 and §7.7 were written before the community-verification design. The bucket is `product-photos`, not `product-images`, and the label photo goes to `products.label_photo_path` (from #645), not `ingredients_image_url`.
  - Both photos upload one after the other on the step-4 submit. A failure keeps all input, shows a step-4 banner with "נסה שוב" / "שליחה בלי התמונה", and marks the failed tile on step 2 with its own retry.
  - Each slot opens the camera or the gallery through the source sheet (gallery only on web).
  - The front photo is picked at up to 1600 px and the label at up to 2400 px, q85. Metadata is stripped with `report_image_bytes.dart`.
  - The label slot reads "רשימת רכיבים ותיבת אלרגנים", with its hint, and the step shows the "לא נבדק" note.
  - None of these have Stitch art. They use existing components and tokens.
- [ ] **Step 2: Update row 7.**
  - Code stays ✓.
  - V-Spec stays ✓; append "; 2026-12-25 #648: camera or gallery per slot (S2-10 sheet), label slot 'רשימת רכיבים ותיבת אלרגנים' + hint, front hint, the grey 'לא נבדק' note, photos upload on the step-4 submit (§7.3) to the `product-photos` bucket (§7.10)".
  - V-Art stays ⚠; append "; #648 label-slot copy, hints and the unchecked note have no Stitch art (existing tokens); `add_product__step2*` goldens regenerated".
- [ ] **Step 3: Update row 9.**
  - Code stays ✓.
  - V-Spec: append "; #648: the submit first uploads the step-2 photos; a failed upload shows a banner with 'נסה שוב' / 'שליחה בלי התמונה' and saves nothing (step-2 §7.10)".
  - V-Art: append "; #648 photo banner has no Stitch art (follows the submit-error banner), golden `add_product__step4_photo_error` added".
- [ ] **Step 4: Commit** with the message `docs: add-product photo storage notes and tracker rows (#648)` and the same footer.

---

### Task 13: Full verification

Run these from `<repo>/app`, one at a time:

- [ ] `flutter pub get`. Expected: `Got dependencies!`
- [ ] `flutter analyze lib test`. Expected: `No issues found!`
- [ ] `flutter analyze integration_test`. Expected: `No issues found!`
- [ ] `flutter test`. Expected: `All tests passed!` (goldens included; on Linux with 3.47.7).
- [ ] From `<repo>`: `git grep -n --untracked -e "/hom[e]/" -- docs app supabase`. Expected: no output.

If anything fails, fix it inside the task that owns the code and commit the fix there, with the same footer.

---

### Task 14: Drift check, PR and hand-off (A7-A9)

- [ ] **A7, Step 1:** `git fetch origin`
- [ ] **A7, Step 2:** `git log origin/master..HEAD --oneline`. Expected: only this branch's commits (the plan commit plus Tasks 1-12). If any commit there is not from this work, stop and report `STOPPED foreign commits on the branch`. If master moved, rebasing onto `origin/master` before the first push is fine: `git rebase origin/master`. Resolve conflicts in the hotspots below, then repeat Task 13.
- [ ] **A8, Step 1:** `git push -u origin agent/issue-648-product-label-photos`
- [ ] **A8, Step 2:** Create the PR with `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-648-product-label-photos --title "feat(add-product): store the product and label photos (#648)" --body-file <scratch file>`. The body has:
  - `Closes #648`
  - a change summary: DB, app, wizard, E2E, docs
  - the Task 2 scratch-stack results (or the "not run" line)
  - the Task 11 readability result
  - the `flutter analyze` and `flutter test` results
  - the goldens changed, each with before/after: `add_product__step2__{light,dark}__{phone,wide}`, `add_product__step2_upload_error__{light,dark}__phone`; new `add_product__step4_photo_error__{light,dark}__phone`
  - the note "ADD-06 needs the `run-e2e` label to run in CI"
  - the note "after merge the maintainer pushes the migration to the hosted project"

  It ends with the line `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Write no absolute local paths.
- [ ] **A9, Step 1:** `gh issue comment 648 --repo Maortz/allergy-detector --body "PR: <PR URL>"`
- [ ] **A9, Step 2:** `gh issue edit 648 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **A9, Step 3:** `git checkout master`

---

## Risks and overlaps

- **#694** (barcode validation, open):
  - It edits `add_product_screen.dart` (the `_submit` `addProduct` call, step-1 barcode, imports), `product_service.dart` (`searchProduct`), `add_product_test.dart`, `schema.sql` (around the products table, `add_product_with_allergens`, `propose_product_correction`), `verification_functions_schema_test.dart`, `suite_c_data.dart` (new GTIN barcodes) and `e2e-suite-c.md`. It also adds migration `20261225150000`.
  - This plan redefines none of its functions (the guard is a trigger) and puts the schema section between #645 and #646. Expect textual conflicts in `_submit`'s `addProduct(...)` argument list, the imports, and `suite_c_data.dart`. Keep both sides.
  - If its new barcode rules reach the scratch stack first, Task 2 uses `p_barcode: null`, so it is unaffected. ADD-06's barcode follows Task 10's note.
- **#696** (my contributions, open): it edits `suite_c_test.dart` imports, `suite_c_db.dart` (after `productCount`), `suite_c_shots.dart`, the end of `schema.sql`, `user_contribution.dart`, the contribution/my-reviews goldens, `index.md`, `e2e-suite-c.md` and `goldens.md` totals. It adds migration `20261225160000`. This plan appends to the end of `SuiteCDb`, does not touch `user_contribution.dart` (`ProductThumb` resolves instead), and recounts golden totals at Task 9.
- **#695 / #691** edit `index.md` (other rows) and `main_container.dart` / `main.dart`. This plan touches neither Dart file. Only line-level `index.md` conflicts are possible.
- **Hosted database:** the migration is not pushed by this work. After merge, the maintainer pushes it (the hosted project is linked through the CLI).
- **Orphaned uploads:** if the user abandons the wizard after a failed save, the photos stay in the bucket without a product. The daily cap bounds this, and the service role can clean up. Accepted for this issue; not in scope.
- **Web thumbnails:** on web, `PhotoUploadCard` still shows the plain `primaryContainer` fill for a picked photo (as before). The upload itself works from the `XFile` bytes.
