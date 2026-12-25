# Admin Moderation Guide

## Overview
All admin moderation for the MVP is done through the Supabase Dashboard at:
https://app.supabase.com/project/fxtdpzdzdiseabxteokd

## Feedback Triage

### Viewing Feedback Reports
1. Navigate to **Table Editor** > `feedback_reports`
2. Filter by `resolved = false` to see open reports
3. Sort by `submitted_at` to see newest first

Access: `feedback_reports` has row level security (issue #607). The app can file reports but cannot read, change or delete them; through the API only admins (`profiles.is_admin`) can. The dashboard's Table Editor and SQL editor bypass RLS, so triage here works as before. A client can set only the product, type, message and image of a new report: `id`, `submitted_at` and `resolved` always start at their defaults (issue #613), so a new report is always open and dated when it arrived.

### Resolving a Report
1. Open the report row
2. Review the `type`, `message`, and associated `product_id`
   - If `image_path` is set, the reporter attached a photo (see [Report Images](#report-images))
3. If the report is valid:
   - Update the product data as needed (allergens, name, brand, etc.) in `products` or `product_allergens`
   - Set `resolved = true` on the report
4. If the report is invalid/spam:
   - Set `resolved = true` without making data changes

### Report Types
| Type | Hebrew | Action |
|------|--------|--------|
| `allergens_wrong` | אלרגנים שגויים | Add, remove or replace allergens in `product_allergens` |
| `ingredients_wrong` | רכיבים לא נכונים | Fix the product's `ingredients` (or name, barcode, brand if the report is about them) |
| `image_mismatch` | תמונה לא תואמת | Replace the product's `image_url` |
| `other` | אחר | Review manually |

Reports filed before issue #509 were converted by `supabase/migrations/20261221000000_replace_feedback_type_values.sql`: `allergen_missing` and `allergen_wrong` became `allergens_wrong`, and `product_info_wrong` became `ingredients_wrong`.

### Report Images
A photo attached to a report (issue #582) is stored in the private Storage bucket `report-images`. The report's `image_path` column holds its path inside that bucket, `<reporter user id>/<file>`.

- **To view it:** go to **Storage** > `report-images` and open the reporter's folder (the first part of `image_path`), or create a signed URL for the object there. The bucket is private, so the image has no public URL.
- **Finding the path:** the dashboard's table editor and SQL editor show `image_path`. Through the API the column is hidden from every client role, because it holds the reporter's user id. A signed-in admin calls the RPC `feedback_report_image_paths()` (`POST /rest/v1/rpc/feedback_report_image_paths`), which lists `report_id, image_path` for admins and refuses everyone else.
- **The path can be trusted:** a database trigger (`feedback_reports_guard_image_path`) accepts an `image_path` from the app only if it is exactly `<the reporter's own user id>/<file>` and names an object that reporter uploaded. URLs, `..`, subfolders and other users' folders are refused, and no client can change `image_path` after the report is stored. Only the service role and the dashboard/SQL editor can set or clear it.
- **Access:** the app can only upload, and only into the reporter's own folder. Only admins (`profiles.is_admin`) can read the images through the API.
- **Admins cannot delete images through the API** (maintainer decision, PR #606). There is no update or delete policy on `report-images`; deleting or replacing an image needs the dashboard (**Storage**) or the service role.
- **Limits:** 5 MB per image; JPEG, PNG, WebP or HEIC/HEIF only, checked from the file's bytes, not its name. The app downscales photos to at most 1600 px before uploading, and rewrites JPEG, PNG and WebP files from an allow-list: it keeps only what is needed to draw the pixels and drops everything else, wherever it sits in the file (also between the scans of a progressive JPEG, inside the frames of an animated WebP, and any bytes after the end of the image). Kept: for JPEG the image segments, a JFIF header without its thumbnail, the ICC colour profile, the Adobe colour-transform segment and a minimal EXIF holding only the orientation; for PNG the image chunks plus the colour and layout chunks (`tRNS`, `gAMA`, `cHRM`, `sRGB`, `iCCP`, `sBIT`, `cICP`, `pHYs`, `bKGD`); for WebP the image, alpha, animation and ICC chunks and a minimal EXIF holding only the orientation. Each kept part must be exactly the size its own fields define (an ICC profile is cut to its declared size, a PNG profile name is replaced), so no other data rides along in it; a PNG whose `IHDR`, `PLTE` or `IEND` carries extra bytes, or whose chunk checksums do not match, is refused. So EXIF (including GPS location), XMP, IPTC, comments, text chunks, embedded thumbnails, MPF indexes, C2PA content credentials and unknown or private segments and chunks are all removed. HEIC/HEIF files (rare, since the pickers re-encode to JPEG/PNG when downscaling) keep their size and layout. Their EXIF is overwritten in place, so only the orientation is left and GPS location, timestamps and camera details are gone. Their XMP is zeroed. The image data and the HEIF rotation and mirror properties are not touched. A file the app cannot parse completely is refused, not uploaded as is.
- **Daily upload cap (a soft limit):** the cap is **20** report images per user per UTC day, counted when each upload is stored. Once a user's uploads of the day are counted, further uploads that day are refused with a row-level-security error and the app shows its error toast. The number is `public.report_images_daily_cap()` in `supabase/migrations/20261223000000_add_report_images.sql` (and `schema.sql`); to change it, `create or replace` that function with a new number in a new migration.
  - **A burst of parallel uploads can overshoot it by a large factor.** Uploads still in flight are not counted yet: in a local test with the cap at 20, one user's 60 parallel uploads had 36 accepted (29 on a second run). A lock in the counting function did not prevent it, and hosted Storage is slower, so the overshoot there may be larger. The cap bounds sustained abuse, not a single burst. The app itself uploads one image per report.
  - **The other limits:** 5 MB per object; the bucket's image-type allow-list (it checks the declared `Content-Type`, not the bytes, so a script can store other content under an image type); Supabase Auth's per-IP rate limit on anonymous sign-ins, which bounds how many new users one client can create; and cleanup with the service role (no job yet, tracked in #610). If a folder fills up with junk, delete it in **Storage**.
- **Retention (maintainer decision, PR #606):** images are kept indefinitely until a cleanup job exists (#610).
  - They **outlive the 30-day anonymous purge**: `purge_abandoned_anonymous_users()` deletes `auth.users` rows only, so a purged user's images stay, with `owner_id` pointing at the deleted user.
  - **Orphaned objects accumulate:** when the upload succeeds but the report insert fails, or the user leaves after the upload, the object is not linked to any report, and each retry uploads a new object under a new timestamp. Orphans are the objects whose path is in no report's `image_path`.
  - **Cleanup needs the Storage API:** `delete from storage.objects` in the SQL editor is refused by `storage.protect_delete()` ("Direct deletion from storage tables is not allowed"). Delete objects in **Storage**, or through the Storage API with the service role.
- **Removing an image** (for example, one that shows a person): delete the object in **Storage** and clear `image_path` on the report (in the table editor or the SQL editor).
- Reports filed before #582, and reports sent without a photo, have `image_path = null`.

## Product Management

### Archiving a Product
Set `is_archived = true` on the product row. Archived products are hidden from user search but never deleted.

### Adding a New Product
1. Insert into `brands` first if the brand does not exist. Brand names are unique: `lower(btrim(name_he))` has a unique index (`brands_name_he_unique_idx`, #505), so `אסם`, `אסם ` and `Asem`/`asem` are the same name and the second insert fails with `23505`. Reuse the existing row (a contributor's unverified copy of a name is the same row, not a second one). Applying the migration `20261224000000_add_brands_name_he_unique_index.sql` to a database that already holds duplicates stops with an error that lists them; merge each group by hand first (repoint `products.brand_id` to the row you keep, then delete the others).
2. Insert into `products` with required fields (`name_he`)
3. Insert into `product_allergens` for each allergen with `severity` = `contains` or `may_contain`

### Updating Trust Score
`brand.trust_score` is a 0.0-1.0 value. For MVP, set manually:
- 0.9+ = highly trusted (verified brand with consistent data)
- 0.5-0.9 = moderate trust
- Below 0.5 = low trust (many unresolved reports, new brand)

## Allergen Catalog

The `allergens` table holds the 14 groups that food labels in Israel must declare: EU regulation 1169/2011, Annex 2, adopted by the Ministry of Health (issue #644). Migration `supabase/migrations/20261225120000_add_annex2_allergens.sql` inserts them, and `supabase/seed.sql` lists the same rows.

- **Adding an allergen later means checking every checked product again.** A product was checked only against the allergens that existed at that moment, so nobody has confirmed that it is free of a new one. Plan that re-check before adding an allergen.
- Never change the id or Hebrew name of an existing row, and never delete one: profiles store the ids (`profiles.selected_allergen_ids` and each device's local profile), and `product_allergens` references them.
- To add one anyway: a new migration with `insert ... on conflict do nothing`, the same row in `supabase/seed.sql`, its icon in `app/lib/utils/allergen_icons.dart`, its wizard group in `app/lib/widgets/allergen_categories.dart`, and `E2eAllergens` in `app/integration_test/support/fixtures/e2e_fixture_data.dart`.

## Data Sync

### Import from Open Food Facts
Run the import script:
```bash
dart run scripts/import-openfoodfacts.dart
```
This will:
1. Fetch products from OFF API
2. Match by barcode or create new products
3. Update `last_synced_at` on synced products
4. Flag conflicts where community data differs from OFF data

### Conflict Resolution
When a sync overwrites community-edited data:
1. Check `feedback_reports` for any open reports on the affected product
2. If community data was more accurate, revert the sync changes
3. Consider increasing the brand's `trust_score` if community edits are consistently better
