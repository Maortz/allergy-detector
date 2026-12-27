# scripts/

Dart CLI tools for data and test infrastructure. Run them from the repo root.

## `seed-e2e.dart`: deterministic E2E fixtures (#428)

Writes a fixed set of brands, products, product allergens and pending reviews into the **local** Supabase stack. Every row has a fixed UUID, a fixed barcode and a fixed timestamp, so every E2E run starts from the same data. The suites assert on the same values through the shared manifest (`app/integration_test/support/fixtures/e2e_fixtures.dart`), so they never use magic strings.

```bash
just e2e-up                                   # start + reset the local stack (#427)
just e2e-seed                                 # or: dart scripts/seed-e2e.dart
dart scripts/seed-e2e.dart --dry-run          # print the plan; no config, no writes
dart scripts/seed-e2e.dart --make-admin <uid> # or: just e2e-admin <uid>
dart scripts/seed-e2e.dart --revoke-admin <uid>
```

`--make-admin` sets `profiles.is_admin = true` for an anonymous user's uid. The `profiles` row exists only after that uid has signed in once (start the app first). To promote inside an `integration_test` instead, in-process, see `docs/testing/e2e-framework-decision.md` ("Answers to the spike questions", item 5).

The logic lives in `app/tool/seed_e2e.dart` and `app/tool/e2e_seed/` (unit-tested in `app/test/tool/e2e_seed_*_test.dart`). This file is a thin wrapper.

### Safety

- **Local only.** The API URL must be `http(s)://127.0.0.1:<port>` or `http(s)://localhost:<port>`, with no user info and no path. Anything else (a `*.supabase.co` project, `127.0.0.1.evil.example`, `localhost@evil.example`, `10.0.2.2`) is refused before any request is sent.
- **Key source.** The service-role key comes from `SUPABASE_SERVICE_ROLE_KEY` or, when that is unset, from `supabase status -o env` (run with `--workdir $SUPABASE_WORKDIR` when set). `E2E_SUPABASE_URL` overrides the API URL the same way. The key is parsed in memory. It is never written to a file, printed or put in an error message.
- **Exit codes:** `0` ok / help / dry run, `1` a request failed, `2` usage error, guard refusal or `supabase status` failure.

### Idempotency

The *fixture scope* is:

- the reserved UUID range `e2e00000-0000-4000-8000-000000000000` … `e2e00000-0000-4000-80ff-ffffffffffff`;
- every product whose barcode starts with `9520428`;
- every row that references those products: feedback reports, reviews, favorites, pending reviews.

Each run reads the product ids in scope, deletes their feedback reports (no cascade on that FK), deletes the products (product allergens, pending reviews, favorites and reviews cascade) and any pending review left in the UUID range. Then it re-inserts the exact manifest with fixed timestamps. Brands are upserted in place, because a non-fixture product may reference a fixture brand. Data outside the scope is never touched. Running twice, or after `supabase db reset`, gives identical fixture rows.

### Personas (SharedPreferences presets)

| Persona | Onboarded | Allergens | Filter | Appearance |
|---|---|---|---|---|
| `fresh` | no | – | default | system |
| `peanutMilk` | yes | peanuts + dairy | `cautionAndAbove` (default, hides Avoid) | system |
| `peanutMilkShowAll` | yes | peanuts + dairy | `showAll` | system |
| `safeOnly` | yes | peanuts + dairy | `safeOnly` | system |
| `noAllergens` | yes | none | default | system |
| `darkMode` | yes | peanuts + dairy | default | dark |

```dart
// integration_test/<suite>_test.dart (web-safe):
import 'support/fixtures/e2e_fixtures.dart';
// test/<file>.dart (re-export shim):
import '../test_fixtures/e2e_fixtures.dart';

// widget / golden tests
SharedPreferences.setMockInitialValues(E2ePersona.peanutMilk.prefs);

// on a device, before pumpWidget
await E2ePersona.peanutMilk.applyTo(await SharedPreferences.getInstance());
```

`persona.expectedStatus(product)` and `persona.lists(product)` give the declared verdict and the list visibility at that persona's filter level. The status matrix is checked against the real `UserProfile.statusFor` in `app/test/e2e_fixtures/e2e_fixtures_test.dart`.

### Products (`E2eProducts`)

IDs `e2e00000-0000-4000-8002-0000000000NN`, barcodes `9520428` + 5-digit serial + GS1 check digit (`952` is the GS1 prefix for examples; #679). Allergens: `c` = contains, `m` = may_contain. Verdict = what the `peanutMilk` persona sees. Every product except `unverified` is seeded `verified: true`: only a checked product can be Safe (#640).

| Key | Name | Barcode | Allergens | Verdict | Purpose |
|---|---|---|---|---|---|
| `noAllergens` | פריכיות אורז טבעיות | 9520428000013 | – | Safe | no allergens; **verified** product |
| `mayContainMilk` | עוגיות שיבולת שועל | 9520428000020 | m dairy | Caution | may_contain milk only |
| `containsPeanut` | חטיף תירס בוטנים | 9520428000037 | c peanuts | Avoid | contains peanut; `E2eBarcodes.known` scan target |
| `containsPeanutMayContainMilk` | טבלת שוקולד עם בוטנים | 9520428000044 | c peanuts, m dairy | Avoid | contains wins over may_contain |
| `unselectedOnly` | חלווה שומשום | 9520428000051 | c sesame | Safe | only allergens the persona did not select |
| `everyAllergen` | מאפה מסיבה מכל הבא ליד | 9520428000068 | c all 14 | Avoid | chip overflow |
| `noBrand` | לחם כפרי פרוס | 9520428000075 | – | Safe | no brand |
| `noImage` | קרקר מלוח | 9520428000082 | – | Safe | designated image placeholder |
| `longHebrewName` | חטיף דגנים מלאים בציפוי קקאו … | 9520428000099 | – | Safe | long Hebrew name |
| `mixedBidi` | חטיף Crunchy Bites בטעם BBQ | 9520428000105 | – | Safe | mixed Hebrew/Latin (bidi) name |
| `ingredientsHighlight` | ממרח בוטנים טבעי | 9520428000112 | c peanuts | Avoid | ingredients name a selected allergen |
| `unverified` | יוגורט סויה בטעם וניל | 9520428000129 | c soy | Unchecked | unverified product: grey "לא נבדק" |
| `series01` … `series12` | סדרת בדיקה 01 … 12 | 9520428000136 … 242 | – | Safe | list scroll (search by `E2eSearch.seriesPrefix`) |

No fixture has an image: network images are nondeterministic (same rule as `docs/testing/goldens.md`).

### Brands (`E2eBrands`)

| Key | Name | Trust score | Purpose |
|---|---|---|---|
| `trusted` | מזון אמין | 0.95 | high `trust_score` (not shown in the app since #642) |
| `unverified` | מותג חדש | 0.2 | low `trust_score` |
| `hebrewOnly` | מאפיית הכפר | 0.6 | no English name |
| `englishName` | Northwind Snacks | 0.75 | Latin-script name |
| `longName` | החברה המאוחדת לייצור ושיווק מוצרי מזון טבעיים ואורגניים בע״מ | 0.5 | truncation / wrapping |

### Pending reviews (`E2ePendingReviews`)

| Key | Product | Status | Created | Notes |
|---|---|---|---|---|
| `pendingFirst` | `unverified` | pending | 2026-01-02 08:00Z | soy contains, dairy absent; with note |
| `pendingSecond` | `unselectedOnly` | pending | 2026-01-02 09:00Z | sesame contains; no note |
| `pendingThird` | `longHebrewName` | pending | 2026-01-02 10:00Z | gluten may_contain, tree nuts absent; with note |
| `approved` | `noAllergens` | approved | 2026-01-01 12:00Z | reviewed 18:00Z |
| `rejected` | `noBrand` | rejected | 2026-01-01 13:00Z | reviewed 19:00Z, with rejection reason |

`E2ePendingReviews.pendingInQueueOrder` is the admin queue order (by `created_at`, ascending).

### Other constants

- `E2eBarcodes.known` = `9520428000037`: scan → product details (`containsPeanut`).
- `E2eBarcodes.unknown` = `9520428999997`: scan miss → add-product CTA. Reserved and never seeded. Re-seeding deletes any product a run created with it.
- `E2eSearch.seriesPrefix` = `סדרת בדיקה`: matches exactly the 12 `series` products.
- `E2eSearch.zeroResultQuery` = `אין-כזה-מוצר-e2e-zzz`: matches nothing.
- `E2eAllergens`: references the 14 catalog allergens (EU 1169/2011 Annex 2, #644) from `supabase/seed.sql` (pinned by a test, never duplicated).

### How to add a fixture

1. Add a `static const` to the right namespace in `app/integration_test/support/fixtures/e2e_fixture_data.dart`, with the next id / barcode in its table code, and add it to `all`.
2. Declare `expectedWithPeanutMilk` (products).
3. Run `flutter test test/e2e_fixtures test/tool` from `app/`. The invariants catch id, barcode and name clashes.
4. Update the tables in this README.

Never edit `supabase/seed.sql` for E2E data.

### Known limits

- The base-seed pending reviews (from `supabase/seed.sql`) are not reset by this script. `E2eBaseSeed.pendingQueueLengthAfterReset` holds only right after a `supabase db reset`, which `scripts/e2e/supabase-up.sh` does.
- Fixture pending reviews use a synthetic contributor uid (`E2eIds.contributor`). My-reviews suites must re-point `contributor_id` to the test's own anonymous uid.
- Fixtures carry no images.
- A stale fixture *brand* that a non-fixture product references makes the stale-brand delete fail. Run `supabase db reset` in that case.

## `e2e-report.dart`: UX review report + baseline approval (#439)

Builds `build/e2e/<ts>/report.html` from the checkpoint screenshots of an E2E run and diffs them against an approved baseline kept outside git. `scripts/e2e/run.sh` runs `report` after every web/android run.

```bash
just e2e-report                                 # or: dart scripts/e2e-report.dart report
dart scripts/e2e-report.dart report --run build/e2e/<ts> --with-stitch
just e2e-approve                                # merge the newest run into the baseline
just e2e-approve --replace                      # make the baseline exactly the newest run
```

The logic lives in `app/tool/e2e_report.dart` and `app/tool/e2e_report/` (unit-tested in `app/test/tool/e2e_report_*_test.dart`). Details: `docs/testing/e2e-screenshots.md`.

## `moderate.dart`: admin moderation (#656)

Founders, merges, removals, restores, discontinued marks, reverts of accepted corrections and the open-work list, through the `admin_*` database functions (`supabase/migrations/20261225180000_add_moderation_functions.sql`, service role only). Every command except `open-work` is a dry run until `--apply`; re-running an applied command changes nothing. Run it from the repo root:

```bash
dart scripts/moderate.dart --help                                  # every command
dart scripts/moderate.dart open-work
dart scripts/moderate.dart remove <product-id>                     # dry run
dart scripts/moderate.dart remove <product-id> --apply --note "..."
```

- **Environment:** `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY`, read only from the environment and never printed. The URL is a hosted `https://<project>.supabase.co`, or `http://127.0.0.1:<port>` / `http://localhost:<port>` for a local stack; plain `http` to any other host is refused.
- **Exit codes:** 0 ok, help or dry run; 1 the server refused or a request failed; 2 usage or configuration error.
- **Code:** the logic is in `app/tool/moderation.dart` and `app/tool/moderation/`, tested in `app/test/tool/moderation_*_test.dart`; it reuses the HTTP sender of the E2E seed tool.

Procedures (merge, remove/restore, the recall for an undeclared allergen, revert): `docs/admin/moderation-guide.md`.
