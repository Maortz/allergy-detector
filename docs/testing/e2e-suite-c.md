# E2E Suite C: add product, community review, my reviews and admin (issue #434)

## 1. What Suite C covers

Suite C (#434, part of epic #425) is `app/integration_test/suite_c_test.dart`. It drives the add-product wizard (ADD-01..06), the community hub and review flow (CMR-01..06), contribution history (MYR-01) and the admin surfaces (ADM-01..04). Unlike Suite A, it **writes** to the database (products, brands, review decisions, `profiles.is_admin`) and asserts the rows it expects, including the `brands` RLS policies. It follows the layout and conventions of [e2e-suites.md](e2e-suites.md).

## 2. The harness service-role key

DB assertions, restores and admin promotion need a client that bypasses RLS. That client exists only in harness code:

- `scripts/e2e/write-harness-defines.sh` reads `supabase status -o env` and writes `{"E2E_SERVICE_ROLE_KEY": …}` (mode 600). It refuses a non-local `API_URL` and never prints the key.
- `scripts/e2e/run.sh` writes that file to a private `mktemp -d` directory (outside the artifacts, which CI uploads), passes it to every `flutter drive` as a **second** `--dart-define-from-file`, and deletes it on exit. The app's own env file (`e2e.env.json`, from `write-dart-defines.sh`) still carries only `SUPABASE_URL` and `SUPABASE_KEY`.
- Only `app/integration_test/support/harness/e2e_db.dart` reads the define. `E2eDb.checkTarget` refuses an empty key and any URL other than `http://127.0.0.1:<port>` / `http://localhost:<port>` (exact host match). `lib/` never references a service-role key. `app/test/e2e_fixtures/service_role_isolation_test.dart` enforces all three rules.
- On web the key is compiled into the locally served test bundle. That is acceptable only because the URL guard limits it to a local stack, whose keys are the Supabase CLI's local defaults.
- #493's `--external-backend` mode never calls the `supabase` CLI (#528). There, export `E2E_SERVICE_ROLE_KEY` before the run (see [e2e-runner.md](e2e-runner.md#the-service-role-key-harness-only)). Without it, the runner prints a note and Suite C fails fast with `E2E: E2E_SERVICE_ROLE_KEY missing; … with --external-backend, export E2E_SERVICE_ROLE_KEY first …`.

## 3. Per-case restore

`setUp` calls `SuiteCDb.restore(<app uid>)`, and `tearDownAll` calls it once more so later suites start clean. That makes every case order-independent and runnable alone, without a `db reset` (which would also wipe other suites' state and take about a minute per case). The steps, in foreign-key order:

1. Delete products whose barcode starts with `95204287` (`product_allergens` and their `pending_reviews` cascade).
2. Delete brands whose `name_he` starts with `E2E-C ` (after step 1: `products.brand_id` has no cascade).
3. Re-upsert the five fixture `pending_reviews` rows exactly as `seed-e2e` writes them.
4. Reset the two base-seed reviews (`supabase/seed.sql`) to `pending` with no reason, reviewer or review time.
5. Reset `verified = false` on the unverified fixture products and the three base-seed products.
6. Reset `verified = true` on the verified fixture products.
7. Demote the app's anonymous user (`profiles.is_admin = false`).

Reserved for Suite C: barcodes `95204287xxxxx` and brand names `E2E-C …`. `app/test/e2e_fixtures/suite_c_manifest_test.dart` pins that no fixture uses either, and that the restore's review rows match the seed plan.

`setUp` also calls `E2eBackend.network.comeBack()`, and every case that takes the backend down registers `addTearDown(E2eBackend.network.comeBack)`, so a failed case never leaves the switch down.

## 4. Seams

| Seam | Used by | Why |
|---|---|---|
| `E2eBackend.network` (`goDown()` / `comeBack()`) | ADD-04, CMR-05 | Same connection error as a stopped stack, without touching Docker. The harness `E2eDb` client does not go through it, so DB asserts still work while the app's backend is "down". |
| `IntegrationTestWidgetsFlutterBinding.setSurfaceSize` | CMR-06 | Drives the 390 / 1024 px layouts on one device. The case resets it in `addTearDown` and asserts the restored width. On web the 1024 layout is scaled into the 412-wide window, so its screenshots are scaled. |
| `E2eDb.setAdmin(uid, isAdmin:)` | ADM-02, ADM-03, ADM-03 (avatar), ADM-04 | Promotes / demotes the app's own anonymous uid. The `guard_profiles_is_admin` trigger lets only `service_role` change the flag. Followed by `app.relaunch()` because `AppShell` reads `is_admin` at startup. |
| `PrefsKeys.displayName` written between `E2eApp.launch` and `app.relaunch()` | ADM-03 (avatar) | Gives the admin a display name for this case only (#564): `launch` clears the store for every case and no persona stores a name, so other cases and their screenshots keep the person-icon avatar and `שלום, מנהל`. The relaunch re-reads the store, as an app restart would. |
| The app's own `Supabase.instance.client` | ADM-04 (RLS) | RLS writes must come from the anon session, never the service role. |
| `E2eImagePicker.install()` (`ImagePickerPlatform.instance`) | ADD-06 | The OS picker cannot be driven; the fake returns a JPEG carrying an EXIF location and records each pick's size. Its tear-down restores the real picker and removes the uploaded objects with the service role. |

## 5. Cases

| ID | Asserted | Status |
|---|---|---|
| ADD-01 | Full wizard → success screen (`ממתין לאישור`); the `products` row has the trusted brand id and `product_allergens` = {peanut contains, milk may_contain} with catalog UUIDs; the summary lists peanut under מכיל, milk under עלול להכיל and sesame under לא מופיע בתווית, and the submit stays disabled until the label confirmation (#687) | runs |
| ADD-01 (review queue) | The submission creates one `pending_reviews` row: `pending`, `allergen_reports` = exactly {peanut contains, milk may_contain} with catalog UUIDs (#42); written by `add_product_with_allergens` (#506) | runs (unskipped by #506; first run against a live stack pending) |
| ADD-01 (brand list) | Step 1's brand menu lists the catalog brands (spec §6); `MainContainer` loads them and passes them to the wizard (#505) | runs |
| ADD-01 (new brand) | A contributor can add a brand that is not in the catalog; the row is stored with `is_verified = false` (#505) | runs |
| ADD-02 | Continue disabled until name + brand are valid; §7.6 error copy; barcode takes digits only | runs |
| ADD-03 | Back ×3 and forward keeps barcode, name, brand, contains and may-contain picks | runs |
| ADD-04 | Backend down at submit: offline error, still on the summary, no row; retry inserts exactly one row | runs |
| ADD-05 | Backend down while the known barcode is typed in step 1 (the #507 lookup fails silently, wizard stays), backend back: the submit shows the duplicate error, still exactly one product, total count unchanged; the error shows on the summary (#687) | runs |
| ADD-05 (redirect) | Known barcode in step 1 opens its details with the §7.5 toast; the wizard is gone | runs (unskipped by #507; first run against a live stack pending) |
| ADD-06 | Both photos picked through the source sheet (gallery) at 1600 / 2400 px, the step-2 "לא נבדק" note shown; after submit `image_url` and `label_photo_path` are `<random folder uuid>/<micros>.jpeg` (no user id), each public link answers 200 and its bytes carry no `Exif`/`GPS` (#648) | runs (first run against a live stack pending) |
| CMR-01 | Stat cards match the database (checked / active products, #650) and the pending count | runs |
| CMR-02 | Approve all 5 items: `N נותרו` decrements, next-item screens, All Clear, `חזרה לבית` lands on the Home tab (#326); every review approved, fixture products verified | runs |
| CMR-03 | Reject without a reason shows `יש להזין סיבת פסילה` and writes nothing; with a reason it stores `rejected` + the reason | runs |
| CMR-04 | A fast double tap on `התחל בבדיקה` opens exactly one review session (#356) | runs |
| CMR-05 | Backend down at start: error toast, no false All Clear, CTA re-enabled; retry opens the review (#354) | runs |
| CMR-06 | Hub and review: one column at 390 px (the review's product name sits above the approve button in the same column), two columns at 1024 px with the RTL order (#392 / #410); the restored surface width equals the device's | runs |
| MYR-01 | Contribution history (Settings) lists the submitted product as waiting and says a label photo is missing (#650) | runs (changed by #650; first run against a live stack pending) |
| ADM-01 | Non-admin: user drawer only, no admin rows, no `נהל מותגים` in settings | runs |
| ADM-01 (pushed screen) | The production admin brands screen shows the TB11 denied view to a non-admin | runs |
| ADM-02 | Promoted uid after relaunch: admin drawer, `שלום, מנהל`, both section labels, all six rows | runs |
| ADM-03 | Admin brands: search filters, add brand, toggle verified on the added `E2E-C adm03` brand; the toggle is polled in `brands.is_verified` (#503) | runs |
| ADM-03 (avatar) | Admin brands opened from the drawer through `MainContainer._navigateToAdminBrands`: the `BrandAppBar` avatar of `AdminBrandsScreen` shows the stored name's initial (`ר`), no person icon, so dropping the route's `profile:` hand-off fails it (#564) | runs |
| ADM-04 | `brands` RLS through the app's session: as non-admin, a verified insert is denied (`42501`), so is one that sets a server-owned column (`trust_score: 1.0`, `logo_url`, `notes`, `external_source_id`, a back-dated `created_at`), an unverified insert is allowed and cannot be verified by its author, and a second insert of the same name in another case with padding spaces fails with `23505` (`brands_name_he_unique_idx`, #505); insert (any column, including a verified row) + update allowed as admin; after a mid-session demotion the update affects no row and a new verified insert is denied | runs |
| ADM-04 (UI) | A demoted admin editing a brand sees an error, never a false success | runs |

ADM-02 asserts **six** admin rows, as `nav-drawer-admin.md` lists them; the issue's "7 admin rows" is a miscount.

## 6. Running it

Never run Suite C against a shared stack: the runner's `db reset` wipes it, and the suite writes to it.

Web, on a scratch stack (copy `<repo>/supabase` to `<scratch>/stack/supabase`, give its `config.toml` its own `project_id` and a free port range, as in [e2e-suites.md](e2e-suites.md) §7). From `<repo>`:

```bash
SUPABASE_WORKDIR=<scratch>/stack \
E2E_ENV_FILE=<scratch>/stack/e2e.env.json \
E2E_ARTIFACTS_ROOT=<scratch>/artifacts \
E2E_CHROMEDRIVER_PORT=<free port> \
scripts/e2e/run.sh web --keep suite_c_test.dart
```

Android, on your own AVD: follow [e2e-suites.md](e2e-suites.md) §7, then also write the harness file and pass it as a second define file:

```bash
supabase --workdir <scratch>/stack status -o env | scripts/e2e/write-harness-defines.sh <scratch>/harness.env.json
# from <repo>/app:
E2E_SCREENSHOT_DIR=<scratch>/android flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/suite_c_test.dart -d emulator-<port> \
  --dart-define-from-file=<scratch>/stack/e2e.env.json \
  --dart-define-from-file=<scratch>/harness.env.json --dart-define=E2E=true
```

Afterwards delete `<scratch>/harness.env.json`, then `supabase --workdir <scratch>/stack stop --no-backup`.
