# Issue #644: allergen catalog covers all 14 groups Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> **Pipeline execution agent:** execute inline, task by task, in order; do not spawn sub-agents. `<repo>` stands for the repository root (your checkout). Substitute your real path when you run a command, but never write it into anything committed or published (plan, migration, PR body, issue comment). Run ONE shell command per tool call: no `&&`, `;` or `|` chaining of separate commands (a SQL string passed to `psql -c` may contain `;`). Flutter/Dart commands run with `env -C <repo>/app ...` (never `cd app` when already in `app/`).

**Goal:** the allergen catalog holds the 14 groups that food labels in Israel must declare (EU 1169/2011 Annex 2), in every database (empty or already seeded with the 8), and every screen that shows an allergen gives each of the 14 its own icon and lays them out at 320 dp and at large text.

**Architecture:** One idempotent data migration inserts all 14 rows (`on conflict do nothing`, so existing ids and names never change and nothing is duplicated); `supabase/seed.sql` lists the same 14 rows with the same clause so `supabase db reset` (migrations, then seed) still works. The three divergent allergen→icon maps (`AllergenCard._getIcon`, `ProductDetailsScreen._getAllergenIcon`, `allergenIconFor`) collapse into one table in `app/lib/utils/allergen_icons.dart` that matches English name, Hebrew name or id, so UUID-keyed catalog rows get their icon everywhere (product details today keys on the id only and falls back for every real row). Lupin joins the wizard's "גלוטן וקטניות" group; the other new groups land in the existing "אחר" group.

**Tech Stack:** Flutter 3.47.7 / Dart 3.13 (`flutter_test`, goldens), Postgres/Supabase migrations, Supabase CLI scratch stack for DB checks.

**Spec:** GitHub issue #644 (body is the spec, no comments); `docs/superpowers/specs/2026-12-24-community-verification-design.md` §4.4 and decision D11 (maintainer, 2026-12-25: 14 allergens); `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md#allergen-chip` ("Allergen icon mapping").

**Branch:** `agent/issue-644-full-allergen-catalog` is already created from up-to-date `master` (A3 done). Execution starts at Task 1. This plan file is **not committed yet**: commit it in Task 1 together with the change.

## Global Constraints

- The six new rows, exactly (id, `name_he`, `name_en`):
  - `a0000000-0000-0000-0000-000000000009`, `סרטנאים`, `Crustaceans`
  - `a0000000-0000-0000-0000-000000000010`, `רכיכות`, `Molluscs`
  - `a0000000-0000-0000-0000-000000000011`, `חרדל`, `Mustard`
  - `a0000000-0000-0000-0000-000000000012`, `סלרי`, `Celery`
  - `a0000000-0000-0000-0000-000000000013`, `תורמוס`, `Lupin`
  - `a0000000-0000-0000-0000-000000000014`, `סולפיטים`, `Sulphites`
  The ids use decimal digits only: `app/test/e2e_fixtures/e2e_fixture_data_test.dart` parses seed ids with `\d{12}`.
- The existing 8 rows keep their ids, Hebrew and English names byte for byte (`בוטנים/Peanuts` …01, `אגוזים/Tree Nuts` …02, `ביצים/Eggs` …03, `חלב/Dairy` …04, `גלוטן/Gluten` …05, `סויה/Soy` …06, `שומשום/Sesame` …07, `דגים/Fish` …08). Rows stay 3 columns `(id, name_he, name_en)`; `emoji` stays null (the app shows Material icons, not emoji).
- New migration file name, exactly: `supabase/migrations/20261225120000_add_annex2_allergens.sql`. It sorts after master's newest (`20261223220000_...`), after open PR #665 (`20261225000000_...`) and after open PR #622 (`20261223210000_...`, `20261224000000_...`).
- `supabase/schema.sql` is NOT changed (no schema object changes; it is a hotspot of PRs #665, #666, #622).
- Hosted Supabase DB: never touched. The maintainer runs `supabase db push` after merge (say so in the PR body).
- DB checks run only on an isolated scratch stack (`project_id = "allergy-detector-644"`, ports 57xxx, copy under `/tmp/e2e-stack-644`). Never reset the shared stack, never `supabase stop --all`, never run `scripts/e2e/run.sh` locally (it resets the shared stack); E2E runs in CI through the `run-e2e` PR label.
- No release-mode Flutter builds. Debug/test only.
- Out of scope (issue): splitting gluten or tree nuts, favism (פול). Do not touch `scripts/import-openfoodfacts.dart` (slated for removal, #661; open PR #622 edits it).
- Code standards: business logic stays out of widgets (the icon table and category mapping are plain functions in `lib/utils` / `lib/widgets/allergen_categories.dart`), `const` everywhere it compiles, theme tokens only, Hebrew RTL-first UI, RTL-only tests (never add an LTR variant).
- Commit footer on every commit: `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`.

## Review Focus

1. **A database that already has the 8 under different UUIDs** (the hosted DB was seeded before; its ids are unknown here): the migration must insert only the 6 missing names and leave the 8 untouched. Pinned by Task 7 Step 6 (scratch stack, random-id simulation).
2. **Re-running the migration** (SQL Editor, `db push` after a partial apply): `INSERT 0 0`, no error, still 14. Pinned by Task 7 Step 4.
3. **`supabase db reset` = migrations then `seed.sql`**: seed must not fail on the rows the migration already inserted. Pinned by Task 1's `on conflict do nothing` assertion on the seed block and Task 7 Step 2.
4. **Product details and the review card show real catalog rows (UUID ids, Hebrew name only on `ProductAllergen`)**: the icon must come from the Hebrew name. Pinned by Task 2's Hebrew-only unit test and the product-details widget test.
5. **The last allergen at 320 dp / 2.0x text** (the grids are lazily built or need scrolling): every one of the 14 must be reachable and selectable, with no overflow. Pinned by Task 4.

## Shared-file risks (open PRs)

- `app/integration_test/support/fixtures/e2e_fixture_data.dart`: #668 adds `verified: true,` after the closing `],` of each product's `allergens` list (including `everyAllergen`); #666 edits the `E2eBrands` doc comments (lines ~253–266). This plan inserts the 6 new links at the **start** of `everyAllergen.allergens` (right after `allergens: [`) and edits `E2eAllergens` (lines ~211–247) so no hunk is adjacent to theirs. If a conflict still appears, keep both sides.
- `app/test/goldens/support/golden_fixtures.dart`: #666/#668 edit the products (lines 67+). This plan edits only the allergen constants and `catalog` (lines 16–42).
- `app/lib/screens/product_details.dart`: #668 edits lines 4–7 (imports), 52–65, 112–123, 246–312, 414–420 and 678+; #666 edits 198–220. This plan edits the import list between `app_typography.dart` and `app_toast.dart` (line 12/13), the two `_getAllergenIcon(...)` call lines (367, 408) and deletes the private method (603–644). Line 408 is 9 lines above #668's line-417 change: expect at most a trivial conflict.
- Goldens: #666 regenerates `product_details__safe/caution__{light,dark}__phone.png` and `active_search__populated__*`; #668 adds `product_details__unchecked__*`. This plan must NOT change any `product_details__*` or `active_search__*` image (the canonical soy icon stays `local_dining`, as product details already uses). If one fails in Task 5, stop and investigate instead of regenerating it.
- `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: #668/#666 edit rows 3, 4 and `product-details-caution`; #669 rows 2 and 10; #622 step-1 row. This plan edits only rows 8, 9, 12, 16 and `allergen-management` (and row 12 only if community-review goldens changed). Product-details rows are left alone on purpose; the PR body mentions the product-details icon fix instead.
- `_components-glossary.md`: #668 edits ~lines 25–50, #666 ~327. This plan edits only the "Allergen icon mapping" table (~112–127).
- `docs/admin/moderation-guide.md`: #665 edits line ~14, #622 line ~61. This plan adds a new `## Allergen Catalog` section between "Updating Trust Score" and `## Data Sync` (~line 70).
- `scripts/README.md`: #668 edits lines ~65 and ~80, #666 the brand rows. This plan edits only the `everyAllergen` row (~74) and the `E2eAllergens` bullet (~113).
- `supabase/seed.sql`: no open PR edits it.

---

### Task 1: Migration, seed and E2E fixture catalog (14 rows, pinned by tests)

**Files:**
- Create: `supabase/migrations/20261225120000_add_annex2_allergens.sql`
- Modify: `supabase/seed.sql:11-20` (allergen block)
- Modify: `app/integration_test/support/fixtures/e2e_fixture_data.dart:21-22, 211-247, 385-405`
- Modify: `scripts/README.md:74, 113`
- Create: `app/test/tool/allergen_catalog_sql_test.dart`
- Add: `docs/superpowers/plans/2026-12-25-issue-644-full-allergen-catalog.md` (this plan)

**Interfaces:**
- Produces: `E2eAllergens.crustaceansId`, `molluscsId`, `mustardId`, `celeryId`, `lupinId`, `sulphitesId` (String consts) and `FixtureAllergen` consts `crustaceans`, `molluscs`, `mustard`, `celery`, `lupin`, `sulphites`; `E2eAllergens.all` = the 8 existing in their current order followed by these 6 in that order (14; `all.last` is `sulphites`). `E2eAppCatalog.allergens` (Flutter side, `e2e_fixtures.dart`) mirrors it automatically.

- [ ] **Step 1: Write the failing test** `app/test/tool/allergen_catalog_sql_test.dart`

Reads `../supabase/migrations/20261225120000_add_annex2_allergens.sql` and `../supabase/seed.sql` (tests run from `app/`). Tuple regex (same as the existing seed pin): `RegExp(r"\('(a0000000-0000-0000-0000-\d{12})', '([^']+)', '([^']+)'\)")` → `(id, he, en)` records. A top-level `const _expected = <(String, String, String)>[...]` holds the 14 rows of Global Constraints in id order. SQL is normalised for clause checks by stripping `--` comments, collapsing whitespace, lower-casing.

Tests (group `allergen catalog SQL (#644)`):
- `'the migration inserts exactly the 14 Annex 2 groups'`: `expect(_rows(migration), _expected)`.
- `'seed.sql lists the same 14 rows'`: `expect(_rows(seed), _expected)`.
- `'ids and Hebrew names are unique'`: `_expected.map((r) => r.$1).toSet()` and `.map((r) => r.$2).toSet()` both `hasLength(14)`.
- `'the migration is idempotent and never rewrites a row'`: normalised migration `contains('insert into public.allergens (id, name_he, name_en) values')`, `contains('on conflict do nothing')`, and `isNot(matches(RegExp(r'\b(update|delete|drop|truncate|alter)\b')))`.
- `'the seed allergen insert skips rows the migration already added'`: the normalised seed substring from `insert into allergens` to the next `;` ends with `on conflict do nothing;`.
- `'the six missing groups are present by Hebrew name'`: the Hebrew names in `_rows(migration)` `containsAll(['סרטנאים', 'רכיכות', 'חרדל', 'סלרי', 'תורמוס', 'סולפיטים'])`.

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/tool/allergen_catalog_sql_test.dart`
Expected: FAIL (`PathNotFoundException` for the migration).

- [ ] **Step 3: Write the migration** (exact content)

```sql
-- Allergen catalog: the 14 groups that food labels in Israel must declare
-- (EU regulation 1169/2011, Annex 2, adopted by the Ministry of Health).
-- Issue #644; design notes 2026-12-24 §4.4, decision D11.
--
-- Until now the catalog came only from supabase/seed.sql (8 rows), so a
-- database built from migrations alone had no allergens. This migration
-- inserts all 14: the 8 existing groups with the ids seed.sql has always
-- used, and the 6 that were missing (crustaceans, molluscs, mustard, celery,
-- lupin, sulphites).
--
-- Idempotent and safe on a database that already holds some of them:
-- `on conflict do nothing` skips a row whose id or Hebrew name (unique)
-- already exists, so existing ids and names never change and nothing is
-- duplicated. supabase/seed.sql lists the same rows with the same clause, so
-- `supabase db reset` (migrations, then seed.sql) still works.
--
-- Adding an allergen after products were checked means checking every one
-- of them again: see docs/admin/moderation-guide.md, "Allergen Catalog".

insert into public.allergens (id, name_he, name_en) values
  ('a0000000-0000-0000-0000-000000000001', 'בוטנים', 'Peanuts'),
  ('a0000000-0000-0000-0000-000000000002', 'אגוזים', 'Tree Nuts'),
  ('a0000000-0000-0000-0000-000000000003', 'ביצים', 'Eggs'),
  ('a0000000-0000-0000-0000-000000000004', 'חלב', 'Dairy'),
  ('a0000000-0000-0000-0000-000000000005', 'גלוטן', 'Gluten'),
  ('a0000000-0000-0000-0000-000000000006', 'סויה', 'Soy'),
  ('a0000000-0000-0000-0000-000000000007', 'שומשום', 'Sesame'),
  ('a0000000-0000-0000-0000-000000000008', 'דגים', 'Fish'),
  ('a0000000-0000-0000-0000-000000000009', 'סרטנאים', 'Crustaceans'),
  ('a0000000-0000-0000-0000-000000000010', 'רכיכות', 'Molluscs'),
  ('a0000000-0000-0000-0000-000000000011', 'חרדל', 'Mustard'),
  ('a0000000-0000-0000-0000-000000000012', 'סלרי', 'Celery'),
  ('a0000000-0000-0000-0000-000000000013', 'תורמוס', 'Lupin'),
  ('a0000000-0000-0000-0000-000000000014', 'סולפיטים', 'Sulphites')
on conflict do nothing;
```

- [ ] **Step 4: Update `supabase/seed.sql`'s allergen block**

Replace the comment `-- Allergens (no foreign keys)` with `-- Allergens (no foreign keys): the 14 Annex 2 groups, the same rows as migration 20261225120000_add_annex2_allergens.sql (#644). on conflict: after db reset the migration has already inserted them.` (wrap to ~80 columns as `--` lines), append the 6 new rows after the `Fish` row (same format, same order as the migration), and end the statement with a new line `on conflict do nothing;` (the `Fish` row's `;` becomes `,`, the last row has no trailing comma).

- [ ] **Step 5: Run the new test**

Run: `env -C <repo>/app flutter test test/tool/allergen_catalog_sql_test.dart`
Expected: PASS.

- [ ] **Step 6: Run the existing seed pin to see it fail**

Run: `env -C <repo>/app flutter test test/e2e_fixtures/e2e_fixture_data_test.dart`
Expected: FAIL in `allergen ids and Hebrew names match the base seed exactly` (seed now has 14, fixtures 8).

- [ ] **Step 7: Extend the E2E fixture catalog** in `e2e_fixture_data.dart`

- Header comment line 21–22: "the 8 ids from supabase/seed.sql" → "the 14 ids from supabase/seed.sql".
- `E2eAllergens`: add the 6 id consts after `fishId` and the 6 `FixtureAllergen` consts after `fish` (values from Global Constraints), and `all` becomes `[peanuts, treeNuts, eggs, dairy, gluten, soy, sesame, fish, crustaceans, molluscs, mustard, celery, lupin, sulphites]` (format as a multi-line list).
- `E2eProducts.everyAllergen`: insert six `FixtureAllergenLink.contains(E2eAllergens.<x>Id),` lines **directly after `allergens: [`** (crustaceans, molluscs, mustard, celery, lupin, sulphites), keeping the existing 8 below them unchanged; ingredients becomes `'קמח חיטה, חמאה, ביצים, בוטנים, אגוזים, סויה, שומשום, דגים, סרטנאים, רכיכות, חרדל, סלרי, תורמוס, סולפיטים'`. Do not touch any other product.

- [ ] **Step 8: Update `scripts/README.md`**

Row `everyAllergen`: `c all 8` → `c all 14`. Bullet `E2eAllergens`: "references the 8 catalog allergens" → "references the 14 catalog allergens (EU 1169/2011 Annex 2, #644)".

- [ ] **Step 9: Run the fixture and tool suites**

Run: `env -C <repo>/app flutter test test/e2e_fixtures test/tool`
Expected: all pass (`contains every catalog allergen` now checks 14 links; the seed pin matches 14).

- [ ] **Step 10: Commit**

```bash
git -C <repo> add supabase/migrations/20261225120000_add_annex2_allergens.sql supabase/seed.sql app/integration_test/support/fixtures/e2e_fixture_data.dart scripts/README.md app/test/tool/allergen_catalog_sql_test.dart docs/superpowers/plans/2026-12-25-issue-644-full-allergen-catalog.md
git -C <repo> commit -m "feat(data): allergen catalog covers the 14 Annex 2 groups (#644)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: One allergen icon table, used by every screen

**Files:**
- Modify: `app/lib/utils/allergen_icons.dart` (whole file)
- Modify: `app/lib/widgets/allergen_card.dart:26-51, 79` (delete `_getIcon`, call `allergenIconFor(allergen)`)
- Modify: `app/lib/screens/product_details.dart:12-13` (import), `:367`, `:408`, `:603-644` (delete `_getAllergenIcon`)
- `app/lib/screens/community_review_screen.dart` already calls `allergenIconFor(report.allergen)`: no change.
- Create: `app/test/unit/utils/allergen_icons_test.dart`
- Create: `app/test/widgets/screens/product_details_allergen_icon_test.dart`
- Modify: `app/test/widgets/allergen_card_test.dart:79-80, 131` (longest name)

**Interfaces:**
- Produces (in `app/lib/utils/allergen_icons.dart`):
  - `IconData allergenIcon({String? nameEn, String? nameHe, String? id})`
  - `IconData allergenIconFor(Allergen allergen)` → `allergenIcon(nameEn: allergen.nameEn, nameHe: allergen.nameHe, id: allergen.id)`
  - Fallback for no match: `Icons.label_outline`.

- [ ] **Step 1: Write the failing unit test** `app/test/unit/utils/allergen_icons_test.dart`

Imports `package:app/models/allergen.dart`, `package:app/utils/allergen_icons.dart`, `../../../integration_test/support/fixtures/e2e_fixture_data.dart`. Build `catalog = [for (a in E2eAllergens.all) Allergen(id: a.id, nameHe: a.nameHe, nameEn: a.nameEn)]` and `const expected = <String, IconData>{` keyed by Hebrew name:
`'בוטנים': Icons.park, 'אגוזים': Icons.spa, 'ביצים': Icons.egg, 'חלב': Icons.water_drop, 'גלוטן': Icons.grass, 'סויה': Icons.local_dining, 'שומשום': Icons.grain, 'דגים': Icons.set_meal, 'סרטנאים': Icons.pool, 'רכיכות': Icons.waves, 'חרדל': Icons.filter_vintage, 'סלרי': Icons.yard, 'תורמוס': Icons.scatter_plot, 'סולפיטים': Icons.science }`.

Tests:
- `'every catalog allergen gets its glossary icon'`: for each `a` in `catalog`, `expect(allergenIconFor(a), expected[a.nameHe], reason: a.nameHe)`.
- `'the 14 catalog allergens have 14 different icons'`: `catalog.map(allergenIconFor).toSet()` `hasLength(14)`.
- `'a UUID id with only the Hebrew name resolves the same icon'` (product details and the review card): for each `a`, `expect(allergenIcon(id: a.id, nameHe: a.nameHe), allergenIconFor(a))`.
- `'English name alone resolves the icon'`: for each `a`, `expect(allergenIcon(nameEn: a.nameEn), allergenIconFor(a))`.
- `'specific rules win over generic ones'`: `allergenIcon(nameEn: 'Shellfish')` is `Icons.pool` (not `set_meal`); `allergenIcon(id: 'peanut')` is `Icons.park` (not `spa`); `allergenIcon(id: 'a-tree-nuts', nameEn: 'Tree nuts', nameHe: 'אגוזי עץ')` is `Icons.spa`.
- `'legacy slug ids keep working'`: `allergenIcon(id: 'milk')` `water_drop`, `(id: 'wheat', nameHe: 'חיטה')` `grass`, `(id: 'soy')` `local_dining`, `(id: 'walnut')` `energy_savings_leaf`.
- `'an unknown allergen falls back to label_outline'`: `allergenIcon(id: 'a0000000-0000-0000-0000-000000000099', nameHe: 'פול')` is `Icons.label_outline`.

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/unit/utils/allergen_icons_test.dart`
Expected: FAIL (compile error: `allergenIcon` not defined).

- [ ] **Step 3: Implement the table in `allergen_icons.dart`**

Doc comment: canonical allergen → Material icon table of `_components-glossary.md#allergen-chip` "Allergen icon mapping"; matches the lower-cased string `'${nameEn ?? ''} ${nameHe ?? ''} ${id ?? ''}'`; first matching rule wins, so specific rules come first (shellfish before fish, peanut and the single nuts before the generic nut rule); catalog ids are UUIDs (hex only), which cannot contain any keyword. Use a private `final class _AllergenIconRule { const _AllergenIconRule(this.icon, this.keywords); final IconData icon; final List<String> keywords; }` and a `const List<_AllergenIconRule> _rules` in exactly this order (keywords lower case):

| icon | keywords |
|---|---|
| `Icons.pool` | `crustacean`, `shellfish`, `סרטנ` |
| `Icons.waves` | `mollusc`, `mollusk`, `רכיכ` |
| `Icons.park` | `peanut`, `בוטנ` |
| `Icons.energy_savings_leaf` | `walnut`, `אגוז מלך` |
| `Icons.nature` | `almond`, `שקד` |
| `Icons.emoji_nature` | `cashew`, `קשיו` |
| `Icons.grain` | `pistachio`, `פיסטוק` |
| `Icons.local_florist` | `pecan`, `פקאן` |
| `Icons.spa` | `hazelnut`, `לוז` |
| `Icons.eco` | `pine`, `צנובר` |
| `Icons.spa` | `nut`, `אגוז` |
| `Icons.water_drop` | `milk`, `dairy`, `חלב` |
| `Icons.egg` | `egg`, `ביצ` |
| `Icons.grass` | `gluten`, `wheat`, `גלוטן`, `חיטה` |
| `Icons.local_dining` | `soy`, `סויה` (glossary `nutrition`, not in Material Icons) |
| `Icons.set_meal` | `fish`, `דגים` |
| `Icons.grain` | `sesame`, `שומשום` |
| `Icons.filter_vintage` | `mustard`, `חרדל` |
| `Icons.yard` | `celery`, `סלרי` |
| `Icons.scatter_plot` | `lupin`, `תורמוס`, `לופין` |
| `Icons.science` | `sulphite`, `sulfite`, `sulphur`, `sulfur`, `סולפיט`, `גופרית` |

`allergenIcon` loops `_rules` and returns the first `rule.icon` where `rule.keywords.any(key.contains)`, else `Icons.label_outline`.

- [ ] **Step 4: Run the unit test**

Run: `env -C <repo>/app flutter test test/unit/utils/allergen_icons_test.dart`
Expected: PASS.

- [ ] **Step 5: Write the failing product-details test** `app/test/widgets/screens/product_details_allergen_icon_test.dart`

`setUp`: `SharedPreferences.setMockInitialValues({})`. Pump `MaterialApp(theme: buildAppTheme(), home: ProductDetailsScreen(product: Product(id: 'p-mustard', nameHe: 'רוטב חרדל', allergens: [ProductAllergen(allergenId: 'a0000000-0000-0000-0000-000000000011', allergenNameHe: 'חרדל', severity: 'contains')]), userProfile: const UserProfile(selectedAllergenIds: {'a0000000-0000-0000-0000-000000000011'}, hasCompletedOnboarding: true)))` with `tester.pumpWidget` + `tester.pump()`.
Test `'a catalog allergen with a UUID id shows its icon, not the fallback (#644)'`: `expect(find.byIcon(Icons.filter_vintage), findsOneWidget)` and `expect(find.byIcon(Icons.warning_amber), findsNothing)`. (Do not pass `brandTrustScore` or `verified`: open PRs #666/#668 change those.)

- [ ] **Step 6: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/widgets/screens/product_details_allergen_icon_test.dart`
Expected: FAIL (`filter_vintage` not found; the id-only map returns `warning_amber`).

- [ ] **Step 7: Switch the widgets to the shared table**

- `allergen_card.dart`: delete `_getIcon()`; `Icon(allergenIconFor(allergen), ...)`; import `'../utils/allergen_icons.dart'`.
- `product_details.dart`: add `import '../utils/allergen_icons.dart';` between `app_typography.dart` and `app_toast.dart`; line 367 `icon: allergenIcon(id: pa.allergenId, nameHe: pa.allergenNameHe),`; line 408 `icon: allergenIconFor(allergen),`; delete `_getAllergenIcon` and its doc comment (603–644).

- [ ] **Step 8: Update the narrow-tile test to the new longest name**

`app/test/widgets/allergen_card_test.dart`: the `#455` group's allergen becomes `const Allergen(id: 'id-sulphites', nameHe: 'סולפיטים', nameEn: 'Sulphites')` with comment `// Longest catalog name (supabase/seed.sql, #644).`; the centring test's `find.text('אגוזים')` becomes `find.text('סולפיטים')`.

- [ ] **Step 9: Run the affected tests**

Run: `env -C <repo>/app flutter test test/unit/utils/allergen_icons_test.dart test/widgets/screens/product_details_allergen_icon_test.dart test/widgets/allergen_card_test.dart test/allergen_card_test.dart test/widgets/widgets/allergen_card_test.dart test/widgets/screens/product_details_screen_test.dart test/widgets/screens/community_review_screen_test.dart test/widgets/screens/add_product_screen_test.dart`
Expected: all pass (existing soy `local_dining`, milk `water_drop`, wheat `grass`, nut `spa` assertions still hold; step 3 still shows no `warning_amber`).

- [ ] **Step 10: Commit**

```bash
git -C <repo> add app/lib/utils/allergen_icons.dart app/lib/widgets/allergen_card.dart app/lib/screens/product_details.dart app/test/unit/utils/allergen_icons_test.dart app/test/widgets/screens/product_details_allergen_icon_test.dart app/test/widgets/allergen_card_test.dart
git -C <repo> commit -m "feat(allergens): one icon table for all 14 groups, matched by name (#644)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 3: Wizard groups place lupin with the legumes

**Files:**
- Modify: `app/lib/widgets/allergen_categories.dart:52-61`
- Create: `app/test/widgets/allergen_categories_test.dart`

**Interfaces:**
- Consumes: `E2eAllergens` (Task 1). Uses existing `categoryFor(Allergen)` / `groupAllergensByCategory`.

- [ ] **Step 1: Write the failing test**

Build `Allergen`s from `E2eAllergens.all` (import `../../integration_test/support/fixtures/e2e_fixture_data.dart`). Test `'every catalog allergen lands in its wizard group (#644)'`: `expect({for (a in catalog) a.nameHe: categoryFor(a)}, { 'ביצים': dairyEggs, 'חלב': dairyEggs, 'בוטנים': glutenLegumes, 'גלוטן': glutenLegumes, 'סויה': glutenLegumes, 'תורמוס': glutenLegumes, 'אגוזים': nutsSeeds, 'שומשום': nutsSeeds, 'דגים': other, 'סרטנאים': other, 'רכיכות': other, 'חרדל': other, 'סלרי': other, 'סולפיטים': other })` (values are `AllergenCategory.*`). Test `'grouping keeps all 14'`: sum of `groupAllergensByCategory(catalog).values` lengths is 14.

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/widgets/allergen_categories_test.dart`
Expected: FAIL (`תורמוס` → `other`).

- [ ] **Step 3: Add `lupin` and `תורמוס` to the `glutenLegumes` condition** in `categoryFor` (lupin is a legume; the title is "גלוטן וקטניות").

- [ ] **Step 4: Run the test**

Run: `env -C <repo>/app flutter test test/widgets/allergen_categories_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/widgets/allergen_categories.dart app/test/widgets/allergen_categories_test.dart
git -C <repo> commit -m "feat(add-product): lupin joins the legumes group in steps 3 and 4 (#644)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 4: The four allergen grids with 14 entries at 320 dp and large text

**Files:**
- Create: `app/test/a11y/full_allergen_catalog_layout_test.dart`
- Possibly modify (only if a check fails): `app/lib/utils/grid_layout.dart`, `app/lib/widgets/allergen_card.dart`

**Interfaces:**
- Consumes: `E2eAppCatalog.allergens` (`../../integration_test/support/fixtures/e2e_fixtures.dart`), `UxScreen`, `UxCheck`, `UxTheme`, `uxViolations`, `pumpUxScreen` (`../helpers/ux_guidelines.dart`), `UxFixtures.newUser`, `UxFixtures.brandNames`, `UxFakeProductService` (`ux_fixtures.dart`), `AddProductWizardState.goToStepForTest(int)`.

- [ ] **Step 1: Write the test**

Screens (all built with `allergens: E2eAppCatalog.allergens`): `OnboardingScreen(userProfile: UxFixtures.newUser, onProfileUpdated: (_) {})`, `AllergenManagementScreen(userProfile: UxFixtures.newUser, onProfileUpdated: (_) {})`, and `AddProductWizard(brands: UxFixtures.brandNames, productService: UxFakeProductService())` arranged to step 3 and to step 4 via `tester.state<AddProductWizardState>(find.byType(AddProductWizard)).goToStepForTest(n)`. Names: `onboarding-allergen-selection`, `allergen-management`, `add-product-step-3-contains`, `add-product-step-4-may-contain`.

- `test('the fixture catalog is the full 14-group list')`: `E2eAppCatalog.allergens` `hasLength(14)`.
- Per screen, per `UxCheck` in `[narrow320, textScale130, textScale200]`, `testWidgets('<name> [light] <check.description>')`: `expect(await uxViolations(tester, screen, check, UxTheme.light), isEmpty)`. RTL only, light only (dark is covered by the existing per-screen UX suite).
- Per screen, per `(Size, scale)` in `[(Size(320, 640), 1.0), (Size(360, 800), 2.0)]`, `testWidgets('<name>: every allergen is reachable and the last is selectable at <w> dp, <scale>x text')`: `pumpUxScreen(tester, screen, theme: UxTheme.light, size: size, textScale: scale)`; for each allergen: jump the first `Scrollable` (`find.byType(Scrollable).first`, the outer scroller on every screen) to 0, `pump`, `tester.scrollUntilVisible(find.text(a.nameHe), 100, scrollable: find.byType(Scrollable).first)`, `expect(find.text(a.nameHe), findsOneWidget)`. Then tap `find.text('סולפיטים')`, `pumpAndSettle`, and assert `tester.widget<AllergenCard>(find.ancestor(of: find.text('סולפיטים'), matching: find.byType(AllergenCard))).isSelected` is `true`. (Jumping to 0 each time is needed: the wizard groups by category, so the catalog order is not the visual order.)

- [ ] **Step 2: Run it**

Run: `env -C <repo>/app flutter test test/a11y/full_allergen_catalog_layout_test.dart`
Expected: PASS. If a layout check reports an overflow or an allergen is unreachable, use superpowers:systematic-debugging; fix it in `grid_layout.dart` (`allergenTileAspectRatio`) or `AllergenCard`, never by weakening the test, then re-run this file and `test/widgets/allergen_card_test.dart`.

- [ ] **Step 3: Commit**

```bash
git -C <repo> add app/test/a11y/full_allergen_catalog_layout_test.dart
git -C <repo> commit -m "test(allergens): the four allergen grids hold 14 entries at 320 dp and large text (#644)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```
(Add any `lib/` file you had to fix to the same commit.)

---

### Task 5: Golden fixtures with the 14-group catalog; regenerate only affected goldens

**Files:**
- Modify: `app/test/goldens/support/golden_fixtures.dart:16-42`
- Regenerate: only the images listed as failing in Step 2 that match the expected set below.

- [ ] **Step 1: Extend the golden catalog**

After `fish`, add `static const Allergen` constants `crustaceans` (`'a-crustaceans'`, `'סרטנאים'`, `'Crustaceans'`), `molluscs` (`'a-molluscs'`, `'רכיכות'`, `'Molluscs'`), `mustard` (`'a-mustard'`, `'חרדל'`, `'Mustard'`), `celery` (`'a-celery'`, `'סלרי'`, `'Celery'`), `lupin` (`'a-lupin'`, `'תורמוס'`, `'Lupin'`), `sulphites` (`'a-sulphites'`, `'סולפיטים'`, `'Sulphites'`), and append them in that order to `catalog`. Touch nothing below line 42.

- [ ] **Step 2: Run the goldens to see which fail**

Run: `env -C <repo>/app flutter test --tags golden`
Expected set of failures (only these may be regenerated): `onboarding__*` (8), `allergen_management__populated__*` (4), `add_product__step3__*` (4), `add_product__step4*` (step4, step4_submit_error, step4_submitting, as reported), `community_review__queue__*` (4; gluten, tree nuts and soy icons now follow the glossary). If anything else fails (especially `product_details__*`, `active_search__*`, `home__*`, `settings__*`), stop and investigate with superpowers:systematic-debugging before regenerating anything.

- [ ] **Step 3: Regenerate per affected file** (Linux, Flutter 3.47.7: check `flutter --version` first), one command each, only for files with expected failures:

Run: `env -C <repo>/app flutter test --update-goldens test/goldens/onboarding_golden_test.dart`
Run: `env -C <repo>/app flutter test --update-goldens test/goldens/allergen_management_golden_test.dart`
Run: `env -C <repo>/app flutter test --update-goldens test/goldens/add_product_golden_test.dart`
Run: `env -C <repo>/app flutter test --update-goldens test/goldens/community_review_golden_test.dart`

- [ ] **Step 4: Check that only expected images changed**

Run: `git -C <repo> status --short app/test/goldens/images`
Expected: only images from the Step 2 set. Restore any other one with `git -C <repo> checkout -- <path>`. Open 2–3 regenerated PNGs (Read tool) and confirm 14 tiles, each with its own icon, RTL, no overflow stripes. Record the exact list of changed images for the PR body.

- [ ] **Step 5: Re-run the goldens**

Run: `env -C <repo>/app flutter test --tags golden`
Expected: all pass.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/test/goldens/support/golden_fixtures.dart app/test/goldens/images
git -C <repo> commit -m "test(goldens): allergen grids and review card show the 14-group catalog (#644)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 6: Docs (moderation guide warning, glossary icon table, wizard spec, A6 index rows)

**Files:**
- Modify: `docs/admin/moderation-guide.md` (new section before `## Data Sync`)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md:112-127`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-4-may-contain.md` §7.3 (one bullet)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` rows 8, 9, 12 (only if community-review goldens changed), 16, `allergen-management`

- [ ] **Step 1: Moderation guide** — insert before `## Data Sync`:

```markdown
## Allergen Catalog

The `allergens` table holds the 14 groups that food labels in Israel must declare: EU regulation 1169/2011, Annex 2, adopted by the Ministry of Health (issue #644). Migration `supabase/migrations/20261225120000_add_annex2_allergens.sql` inserts them, and `supabase/seed.sql` lists the same rows.

- **Adding an allergen later means checking every checked product again.** A product was checked only against the allergens that existed at that moment, so nobody has confirmed that it is free of a new one. Plan that re-check before adding an allergen.
- Never change the id or Hebrew name of an existing row, and never delete one: profiles store the ids (`profiles.selected_allergen_ids` and each device's local profile), and `product_allergens` references them.
- To add one anyway: a new migration with `insert ... on conflict do nothing`, the same row in `supabase/seed.sql`, its icon in `app/lib/utils/allergen_icons.dart`, its wizard group in `app/lib/widgets/allergen_categories.dart`, and `E2eAllergens` in `app/integration_test/support/fixtures/e2e_fixture_data.dart`.
```

- [ ] **Step 2: Glossary icon table** — under `### Allergen icon mapping (...)`, add one paragraph: the single code table is `app/lib/utils/allergen_icons.dart` (`allergenIconFor` / `allergenIcon`), used by every screen that shows an allergen icon; it matches the English name, Hebrew name or id, so UUID catalog rows get their icon (#644); no match shows `label_outline`; column "Catalog" marks the 14 groups of EU 1169/2011 Annex 2. Replace the table with a 4-column table (`Allergen (HE) | Allergen (EN) | Material Icon | Catalog`) holding, in this order: חלב Milk (Dairy) `water_drop` ✓; ביצים Eggs `egg` ✓; גלוטן Gluten `grass` ✓; סויה Soy `nutrition` (Flutter: `local_dining`, Material Icons has no `nutrition`) ✓; בוטנים Peanuts `park` ✓; אגוזים Tree nuts `spa` ✓; the 7 single nuts unchanged with `–`; שומשום Sesame `grain` ✓ (replaces the TBD); דגים Fish `set_meal` ✓; סרטנאים Crustaceans `pool` ✓; רכיכות Molluscs `waves` ✓; חרדל Mustard `filter_vintage` ✓; סלרי Celery `yard` ✓; תורמוס Lupin `scatter_plot` ✓; סולפיטים Sulphites `science` ✓.

- [ ] **Step 3: Step-4 spec §7.3** — append bullet: `- **14-group catalog (#644).** The catalog has the 14 groups of EU 1169/2011 Annex 2. Lupin (תורמוס) is a legume and sits under "גלוטן וקטניות"; fish, crustaceans, molluscs, mustard, celery and sulphites sit under the fourth group "אחר" (\`AllergenCategory.other\` in \`allergen_categories.dart\`). Icons: the glossary icon-mapping table.`

- [ ] **Step 4 (A6): index.md** — Code and V-Spec symbols stay as they are (✓); append text inside the existing V-Art cell, immediately before ` | \`<screen id>\` |`, using these unique anchors:
  - Row 8 anchor `goldens regenerated) | \`0161b2a94e354831baac041620b68d6d\``; row 9 anchor `goldens regenerated) | \`723494ade01f454e96e9ae22524ca7cb\``: append `; #644: 14-group catalog (EU 1169/2011 Annex 2), lupin under "גלוטן וקטניות", the other new groups under "אחר", one icon per allergen from \`allergen_icons.dart\`, 14 entries checked at 320 dp and 1.3x/2.0x text; \`add_product__step3/4*\` goldens regenerated`.
  - Row 16 anchor `regenerated for the gradient hero (#468) | \`565153749ead4760b7cb331cf3ae28a9\``: append `; #644: 14-group catalog, every allergen reachable and selectable at 320 dp and 2.0x text; \`onboarding__*\` regenerated`.
  - `allergen-management` anchor `goldens regenerated) | \`ae91775d0e3d44698b83c6444ca59490\``: append `; #644: 14-group catalog at 320 dp and 2.0x text; \`allergen_management__populated__*\` regenerated`.
  - Row 12 (only if `community_review__queue__*` changed in Task 5) anchor `(goldens regenerated) | \`521b195cd91443849b0f983487ef5f9c\``: append `; #644: allergen tiles use the shared glossary icon table (\`allergen_icons.dart\`), \`community_review__queue__*\` regenerated`.
  Do not edit any other row.

- [ ] **Step 5: Path check**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add docs/admin/moderation-guide.md docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-4-may-contain.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(allergens): 14-group catalog, icon table, re-check warning for new allergens (#644)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 7: DB-level verification on an isolated scratch stack (no commit)

Mirrors PR #611 / #665: own `project_id` and ports, migrations from scratch, re-apply, parity. If the Supabase CLI or Docker is unavailable (e.g. inside the `docker/` container), skip this task and write "DB-level verification not run: <reason>" in the PR body; never fake results.

- [ ] **Step 1: Scratch copy**

Run: `mkdir -p /tmp/e2e-stack-644/sql`
Run: `cp -r <repo>/supabase /tmp/e2e-stack-644/supabase`
Run: `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-644"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 57\2/' /tmp/e2e-stack-644/supabase/config.toml`
Run: `grep -n -E "^(project_id|port|shadow_port) =" /tmp/e2e-stack-644/supabase/config.toml`
Expected: `project_id = "allergy-detector-644"`, every port `57xxx`.

- [ ] **Step 2: Start, reset, seed (empty DB → migrations → seed.sql)**

Run: `env -C <repo> SUPABASE_WORKDIR=/tmp/e2e-stack-644 E2E_ENV_FILE=/tmp/e2e-stack-644/e2e.env.json scripts/e2e/supabase-up.sh`
Expected: `20261225120000_add_annex2_allergens.sql` applied, seeding succeeds, ends with `Local Supabase is up.`
Run: `docker exec supabase_db_allergy-detector-644 psql -U postgres -d postgres -At -c "select count(*), count(distinct name_he) from public.allergens"`
Expected: `14|14`.

- [ ] **Step 3: Schema parity**

Run: `env -C <repo> SUPABASE_WORKDIR=/tmp/e2e-stack-644 scripts/e2e/check-schema-parity.sh`
Expected: `Schema parity OK: all <n> objects` (exit 0).

- [ ] **Step 4: Re-apply (idempotency)**

Run: `docker exec -i supabase_db_allergy-detector-644 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < <repo>/supabase/migrations/20261225120000_add_annex2_allergens.sql`
Expected: `INSERT 0 0`, exit 0.

- [ ] **Step 5: Write the simulation SQL files** (Write tool, under `/tmp/e2e-stack-644/sql/`)

`post.sql`:
```sql
do $$
declare n int; d int;
begin
  select count(*), count(distinct name_he) into n, d from public.allergens;
  if n <> 14 or d <> 14 then
    raise exception 'expected 14 distinct allergens, got % rows / % names', n, d;
  end if;
  if exists (
    select 1 from before_rows b
    left join public.allergens a
      on a.id = b.id and a.name_he = b.name_he and a.name_en is not distinct from b.name_en
    where a.id is null
  ) then
    raise exception 'an existing allergen row changed';
  end if;
end $$;
select id, name_he, name_en from public.allergens order by name_en;
rollback;
```
`pre-empty.sql`: `begin; delete from public.allergens; create temp table before_rows as select id, name_he, name_en from public.allergens;`
`pre-seed8.sql`: `begin; delete from public.allergens where id > 'a0000000-0000-0000-0000-000000000008'; create temp table before_rows as select id, name_he, name_en from public.allergens;`
`pre-hosted.sql`: `begin; delete from public.allergens;` then `insert into public.allergens (name_he, name_en) values ('בוטנים','Peanuts'), ('אגוזים','Tree Nuts'), ('ביצים','Eggs'), ('חלב','Dairy'), ('גלוטן','Gluten'), ('סויה','Soy'), ('שומשום','Sesame'), ('דגים','Fish');` (random ids from the column default), then `create temp table before_rows as select id, name_he, name_en from public.allergens;`

- [ ] **Step 6: Run the three cases** (empty DB, DB with the 8 from seed.sql, DB with the 8 under other UUIDs)

Run: `docker cp <repo>/supabase/migrations/20261225120000_add_annex2_allergens.sql supabase_db_allergy-detector-644:/tmp/m644.sql`
Run: `docker cp /tmp/e2e-stack-644/sql/. supabase_db_allergy-detector-644:/tmp/sql644`
Run: `docker exec supabase_db_allergy-detector-644 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /tmp/sql644/pre-empty.sql -f /tmp/m644.sql -f /tmp/sql644/post.sql`
Run: `docker exec supabase_db_allergy-detector-644 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /tmp/sql644/pre-seed8.sql -f /tmp/m644.sql -f /tmp/sql644/post.sql`
Run: `docker exec supabase_db_allergy-detector-644 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /tmp/sql644/pre-hosted.sql -f /tmp/m644.sql -f /tmp/sql644/post.sql`
Expected each: `INSERT 0 14`, `INSERT 0 6`, `INSERT 0 6` respectively, the `DO` block passes, 14 rows listed, `ROLLBACK`, exit 0. In the third run the 8 old names keep their random ids.

- [ ] **Step 7: The app's role can read all 14**

Run: `docker exec supabase_db_allergy-detector-644 psql -U postgres -d postgres -At -c "begin; set local role anon; select count(*) from public.allergens; rollback;"`
Expected: `14`.

- [ ] **Step 8: Stop the scratch stack**

Run: `supabase --workdir /tmp/e2e-stack-644 stop --no-backup`
Expected: only `allergy-detector-644` containers stopped.

If any expectation fails: stop, use superpowers:systematic-debugging, fix in Task 1's files (new commit), re-run this task from Step 2.

---

### Task 8: Full Flutter verification

One command per call.

- [ ] Run: `env -C <repo>/app flutter pub get` — Expected: `Got dependencies!`
- [ ] Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] Run: `env -C <repo>/app flutter analyze` — Expected: `No issues found!` (covers `integration_test/`, which Task 1 edited)
- [ ] Run: `env -C <repo>/app flutter test` — Expected: `All tests passed!` (includes goldens locally)
- [ ] Run: `env -C <repo>/app flutter test --tags golden` — Expected: all pass.

Any failure: superpowers:systematic-debugging, fix, commit (`fix(...): ... (#644)` with the footer), re-run the failing command and then the full `flutter test`.

---

### Task 9: A7 drift check, A8 PR, A9 hand-off

- [ ] **Step 1 (A7): drift check**

Run: `git -C <repo> fetch origin`
Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: only this plan's commits (Tasks 1–6 plus any fix commits). Any foreign commit → stop, release the claim (`gh issue edit 644 --repo Maortz/allergy-detector --remove-label agent-in-progress`) and return `STOPPED foreign commits on branch`.

- [ ] **Step 2: Push**

Run: `git -C <repo> push -u origin agent/issue-644-full-allergen-catalog`

- [ ] **Step 3 (A8): open the PR**

Write the body to a scratch file outside the repo, then:
Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-644-full-allergen-catalog --title "feat(data): allergen catalog covers all 14 groups labels in Israel must declare (#644)" --label run-e2e --body-file <scratch body file>`

Body must contain:
- `Closes #644`
- **Change:** migration `20261225120000_add_annex2_allergens.sql` (14 rows, `on conflict do nothing`); `seed.sql` lists the same 14 with the same clause; one icon table `app/lib/utils/allergen_icons.dart` (English name, Hebrew name or id), used by the allergen grids, product details and the review card. Product details previously keyed icons on the id only, so real UUID rows all showed the fallback; they now show their glossary icon. Lupin under "גלוטן וקטניות", other new groups under "אחר". E2E catalog (`E2eAllergens`, `everyAllergen`) has 14. Moderation guide warns that a later allergen means re-checking every checked product.
- **Icon choices for the 6 new groups (please review):** crustaceans `pool` (existing mapping), molluscs `waves`, mustard `filter_vintage`, celery `yard`, lupin `scatter_plot`, sulphites `science`. The review card's gluten / tree nuts / soy icons now follow the glossary (`grass` / `spa` / `local_dining`).
- **Verification:** `flutter pub get` OK; `flutter analyze lib test` and `flutter analyze`: No issues found!; `flutter test`: All tests passed (+N); `flutter test --tags golden`: pass; scratch stack (`allergy-detector-644`, ports 57xxx): migrations from scratch + seed OK (14/14), parity OK, re-apply `INSERT 0 0`, empty DB → `INSERT 0 14`, seed-8 DB → `INSERT 0 6` with ids unchanged, 8 under other UUIDs → `INSERT 0 6` with ids unchanged, anon reads 14. (Or "DB-level verification not run: <reason>".) No release build was made.
- **Regenerated goldens:** the exact list from Task 5 Step 4.
- **E2E:** `run-e2e` label added (Suite A onboarding catalog, Suite B SRC-12 every-allergen product now 14 chips).
- **After merge (maintainer):** apply to the hosted DB with `supabase db push` (if PR #622 merges later, its older migrations need `supabase db push --include-all`). Before pushing, check `select name_he from allergens` on hosted for differently spelled rows from an old Open Food Facts import (e.g. `סרטנים`, `לופין`, `דג`): `on conflict` only skips exact names, so such a row would sit next to the new one.
- **Not changed:** `supabase/schema.sql`, product-details index rows (open PRs #666/#668 edit them).
- Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`

- [ ] **Step 4 (A9): comment and release the claim**

Run: `gh issue comment 644 --repo Maortz/allergy-detector --body "PR <PR url> adds the 6 missing allergen groups (14 in all, EU 1169/2011 Annex 2) through an idempotent migration plus seed.sql, gives each its icon on every screen, and adds the re-check warning to the moderation guide. The maintainer applies the migration to the hosted DB with supabase db push after merge."`
Run: `gh issue edit 644 --repo Maortz/allergy-detector --remove-label agent-in-progress`

Return `PR_OPENED <PR url>`.
