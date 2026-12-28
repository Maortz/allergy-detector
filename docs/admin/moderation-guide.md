# Admin Moderation Guide

## Overview
All admin moderation for the MVP is done through the Supabase Dashboard at:
https://app.supabase.com/project/fxtdpzdzdiseabxteokd

Product and founder changes go through the moderation command below (issue #656), not through the Table Editor.

## Moderation commands (`scripts/moderate.dart`)

Run from the repo root:

```bash
export SUPABASE_URL=https://<project>.supabase.co
export SUPABASE_SERVICE_ROLE_KEY=...   # Project Settings > API, service_role
dart scripts/moderate.dart open-work
dart scripts/moderate.dart remove <product-id>                                 # dry run
dart scripts/moderate.dart remove <product-id> --note "<why>" --apply          # the change
```

- **Keys:** set `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` in the shell, from the dashboard (Project Settings > API). Never put them in a file in the repo. The tool never prints the key. `SUPABASE_URL` must be `https://...`; plain `http` is accepted only for a local stack (`http://127.0.0.1:<port>` or `http://localhost:<port>`).
- **Dry run first:** every command except `open-work` is a dry run until `--apply`. The database checks the command and answers with the change it would make; nothing is written. Read it, then run the same command again with `--apply`.
- **Safe to re-run:** running an applied command again changes nothing and says "Nothing to change".
- **`--note <text>`** is stored with the product revision (for example a recall link).
- **Exit codes:** 0 ok, help or dry run; 1 the server refused or a request failed (the message says why, e.g. `restore refused (HTTP 400, 22023): unknown allergen(s): Mustrad`); 2 usage or configuration error.
- The commands call `admin_*` database functions (`supabase/migrations/20261225180000_add_moderation_functions.sql`; `merge` is redefined by `supabase/migrations/20261227200000_merge_keeps_allergen_warnings.sql` (#720)) that only the service role can run.

| Command | What it does |
|---|---|
| `founder grant <email>` | Makes the account a founder: founder mark and +500 reputation |
| `founder revoke <email>` | Undoes a grant: founder mark off, -500 reputation (never below 0) |
| `merge <duplicate-id> <keep-id>` | Merges a duplicate into the product you keep |
| `remove <product-id>` | Hides a product from search and scan; it is never shown as checked |
| `restore <product-id> [--contains <allergen>[,...]]` | Brings a removed product back, unchecked; `--contains` adds allergens as "contains" |
| `discontinue <product-id>` / `undiscontinue <product-id>` | Marks a product as no longer made, or clears the mark |
| `revert <revision-id>` | Puts back the values an accepted correction replaced |
| `open-work [--limit <n>]` | Lists the open work (1-500 items, default 100) |

### Founders
- `founder grant <email>`: sets the founder mark and adds 500 reputation (a new account goes from 0 to 500, design 4.3). The account must have signed in with that email at least once.
- `founder revoke <email>`: the exact undo, removes the mark and 500 reputation (never below 0).

### Open work
`open-work` lists, oldest first within each group:
1. **credible allergen correction:** a pending allergen correction proposed by a trusted account or supported by two registered accounts. Next step: founders vote on it in the app.
2. **reported as not existing:** a `feedback_reports` row of type `product_not_exists` (filed by the correction flow, #652). Next step: check it, then `remove` the product.
3. **allergen report:** an unresolved `allergens_wrong` report. Next step: a founder files a correction in the app; then set `resolved = true` on the report in the Table Editor.

A removed product is marked `REMOVED` in the list.

### Merge duplicates
1. Compare the two products' label photos first: they must be the same product.
2. `merge <duplicate-id> <keep-id>`, check the dry run, then `--apply`.
- The duplicate is archived with `merged_into` pointing at the kept one.
- The barcode moves to the kept product only if it has none.
- Favorites move to the kept product; favorites and scan history in the app lead to it.
- **Allergens:** the dry run and the result list every allergen where the two products differ, by name. `Sesame: contains, absent -> contains` means: the duplicate's value, the kept product's value, and the kept product's value after the merge. If they agree, the line is `allergens: the same on both products`. The kept product takes the higher of the two (contains, then may contain, then absent), so a merge never removes a warning, even when the duplicate was not checked.
- **The kept product gains an allergen:** if it was checked or under review, it becomes unchecked (grey, never green) and a re-check is opened. Two trusted accounts confirm it in the app, with the added allergen, to make it checked again. If the duplicate's allergen was wrong, they reject the re-check, and a founder then files a correction on the kept product.
- **The duplicate has a pending allergen correction:** it moves to the kept product with its votes (`allergen corrections moved to the kept product: <n>`), adjusted to the kept product's allergens. A credible one puts a checked kept product under review and stays in `open-work`, now under the kept product. Founders decide it in the app. Only the allergen part moves; file other fields it proposed again on the kept product if they still apply. A correction whose allergen the kept product already has is closed.
- The duplicate's other pending revisions are closed (`pending revisions closed`).
- Same allergens and no pending allergen correction: the kept product does not change state; a checked product stays checked.
- Refused when the kept product is itself removed or merged (restore it, or merge into its target).

### Remove and restore
- `remove <product-id>`: the product is hidden from search and barcode scan (also through the barcode of a duplicate merged into it), is never shown as checked (green) anywhere, and its page says "המוצר הוסר מהמאגר" when it is opened from a favorite or the scan history. Red and orange warnings still show.
- `restore <product-id>`: the product comes back **unchecked**. If it was checked before it was removed, a re-check is opened: two trusted confirmations in the app make it checked again.
- `restore <product-id> --contains <allergen>[,...]`: also adds those allergens as "contains" (catalog id, English or Hebrew name). It can only add warnings, never remove one. An unknown name changes nothing.

### Discontinued
`discontinue <product-id>` marks a product the manufacturer stopped making. It is still found in search and scan, and its page says "המוצר הופסק". `undiscontinue` clears the mark.

### Revert an accepted correction
1. Find the revision id: Table Editor > `product_revisions`, filter `product_id = <the product>` and `state = accepted`.
2. `revert <revision-id>`, check the dry run, then `--apply`.
- The product goes back to the values the correction replaced, recorded as a new accepted revision.
- The product becomes unchecked and gets a re-check: the old values may never have been checked.
- Refused when a later accepted revision changed the same fields: revert that one first.

### Recall for an undeclared allergen
1. Find the product by its barcode.
2. If two trusted people can act now: one files the allergen correction in the app and the other confirms it. The product turns red for that allergen.
3. Otherwise, at once: `remove <product-id> --note "<recall link>" --apply`. Until a correction is confirmed the product would show grey, not red, so it is hidden instead.
4. When the correction can be confirmed: `restore <product-id> --contains <allergen> --note "<recall link>" --apply`. The product returns red for that allergen and grey (not checked) otherwise.
5. Founders then confirm the re-check (and any pending correction) in the app to make it checked again.

### Product history
Every action leaves a row in `product_revisions`:
- `kind = 'moderation'`, `state = 'accepted'`, `reasons` = the action (`remove`, `restore`, `discontinue`, `undiscontinue`, `merge` on the duplicate, `merge_target` on the kept product when its barcode, allergens or status changed), `note` = the `--note` text.
- A revert is `kind = 'edit'` with `reasons = {revert, revert:<revision id>}`.
- A re-check is a pending `edit` with empty `changes` and `reasons = {recheck}`.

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
   - Fix the product through a correction in the app (a founder proposes it, two trusted accounts confirm it), or with the [moderation commands](#moderation-commands-scriptsmoderatedart) (`remove`, `merge`, `discontinue`, `revert`). Do not edit `products` or `product_allergens` by hand: it skips the checks and leaves no revision.
   - Set `resolved = true` on the report
4. If the report is invalid/spam:
   - Set `resolved = true` without making data changes

### Report Types
| Type | Hebrew | Action |
|------|--------|--------|
| `allergens_wrong` | אלרגנים שגויים | A founder files an allergen correction in the app |
| `ingredients_wrong` | רכיבים לא נכונים | A founder files a correction of the ingredients (or name, barcode, brand if the report is about them) |
| `image_mismatch` | תמונה לא תואמת | A founder files a correction of the image |
| `other` | אחר | Review manually |
| `product_not_exists` | המוצר לא קיים | Check it, then `remove` the product (filed by the correction flow, #652; not offered by the report screen) |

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

## Deleted accounts

A signed-in user deletes their account in the app: Settings > "מחיקת חשבון" (issue #654). The app calls `delete_my_account()` (`supabase/migrations/20261227210000_add_account_deletion.sql`), which deletes only the caller's account, in one transaction (a failure deletes nothing).

- **Deleted:** the auth user with its email, identities and sessions; the server profile (`profiles`, incl. its `email`); `favorites`; `reviews`; the account's entries in the auth audit log, its sign-in flows and refresh tokens. The user id is cleared from `pending_reviews`.
- **Kept, without a link to the person:** products, `product_revisions` (`proposer_id` becomes null) and `revision_votes` (`voter_id` becomes null), `feedback_reports` (they never held a user id). A label photo path on a product (`products.label_photo_path`) is catalog data and stays with the product.
- **Photos in Storage stay.** SQL cannot delete Storage objects (`storage.protect_delete()`, see [Report Images](#report-images)), and automatic cleanup is #610. A report image stays in `report-images/<deleted user id>/...`, with `owner_id` set to the deleted id. That id no longer leads to an email or a profile. To remove the photos of a deleted account on request, delete that folder in **Storage**. The privacy policy (#634) should state this.
- **Open allergen corrections are not affected.** A credible allergen correction keeps its product under review and stays in `open-work` until founders decide it, also when the person who filed or supported it deletes the account or loses trusted status (`founder revoke`). The database stores when the correction became credible (`product_revisions.credible_at`).
- The same email can register again later; it gets a new, empty account (reputation 0, no founder mark).
- Deleting a user in the dashboard (Authentication > Users) also keeps the corrections credible and clears `pending_reviews`, but leaves its audit log entries.

## Product Management

### Archiving a Product
Use `dart scripts/moderate.dart remove <product-id>` (see [Remove and restore](#remove-and-restore)). Do not set `is_archived` by hand: the command also ends the checked state and records a revision. Archived products are hidden from search and scan but never deleted.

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
