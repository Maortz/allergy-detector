# Admin brands: `brands` columns match `BrandService` (issue #503) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the admin brands screen load and write again. Add the `admin-trusted-brands.md` §6.1 columns (`is_verified`, `last_updated`, `notes`) to `brands`, map `Brand.name` to the real `name_he` column, and un-skip E2E cases ADM-03 and ADM-04 (UI).

**Architecture:** This is a data-layer fix only. No widget changes. (1) A new idempotent migration adds three columns to `brands` plus a `brands_set_last_updated` before-update trigger, and `supabase/schema.sql` declares the same columns and trigger. This follows the `cd31536` / #350 precedent: an `add column if not exists` migration plus a `Migration:` comment in `schema.sql`. (2) `Brand.fromJson` / `toJson` use the `name_he` key. The Dart field stays `name`, so the screen, the form sheet and the test fakes do not change. (3) `BrandService` orders by `name_he` and never sends `last_updated`: the DB owns it (column default on insert, `brands_set_last_updated` trigger on update), so every writer is stamped with the DB clock, not the device clock. The `BrandService` constructor does not change. (4) A static test parses `schema.sql` and `migrations/` so that a `Brand` key with no column fails `flutter test` and never reaches PostgREST at runtime.

**Revision note:** the first pushed version stamped `last_updated` from the device through an injectable `now` clock on `BrandService`. Review of #543 moved that to the DB trigger (commit `fe37ea7`). This plan describes the shipped, DB-owned design.

**Decision (option (a) from the issue):** keep `is_verified` as its own column, as spec §6.1 prescribes. Do NOT map it onto `trust_score`. `trust_score` already means something else and users see it: it is the 0–1 score behind the product-details verified badge (`BrandCard`, threshold `>= 0.7`), it is set by `import-openfoodfacts.dart` and `ProductService.addProduct`, and ADM-04 RLS asserts on it. `SuiteCDb.brandVerified` (PR #508) already reads `is_verified`. The two flags are not synced. Existing brands start as `is_verified = false` ("ממתין לבדיקת רכיבים") and are not backfilled.

**Tech Stack:** Flutter 3.47.7 / Dart, `supabase_flutter` (postgrest 2.9.1), `flutter_test`, `http` (fake `BaseClient`), Postgres/Supabase SQL.

**Spec:** `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/admin-trusted-brands.md` §5.1, §5.4, §5.5, §5.7, §6.1, §6.2. Issue: https://github.com/Maortz/allergy-detector/issues/503

**Branch:** `agent/issue-503-brands-columns` **already exists** in the worktree `<repo>/.claude/worktrees/issue-503`, created from up-to-date `origin/master`. Below, `<repo>` means that worktree. Execution starts at Task 1. This plan file is uncommitted: commit it with Task 1. Do not create another branch, and never switch branches in the main checkout.

## Global Constraints

- New columns, exact DDL: `is_verified boolean not null default false`, `last_updated timestamptz not null default now()`, `notes text`. Additive only: no column is dropped or renamed, and `name_he`, `name_en`, `trust_score` stay untouched.
- Migration file name: `supabase/migrations/20261218000000_add_brands_admin_columns.sql` (later than the newest, `20261208000000_…`). Every statement must be idempotent (`add column if not exists`).
- `Brand.name` (Dart) ⇄ `brands.name_he` (DB). `toJson` must not emit `name`, `trust_score` or `name_en`. Upserting an existing brand must not clobber `trust_score` / `name_en`.
- The app never writes `last_updated`. The DB stamps it: the column default `now()` on insert, and the `brands_set_last_updated` before-update trigger (`public.set_brands_last_updated()`, `new.last_updated = now()`) on every update.
- `is_verified` and `notes` are readable by anon clients through `brands_public_read`. The migration and `schema.sql` carry the identical comment line `-- is_verified and notes are publicly readable (anon) via brands_public_read; do not store private data in notes.`
- Public `BrandService` API stays the same: `BrandService(SupabaseClient)`, `fetchBrands()`, `saveBrand(Brand)`, `updateVerification(String, bool)`, `deleteBrand(String)`. Three test fakes subclass it (`_FakeBrandService`, `UxFakeBrandService`, `GoldenBrandService`) through `super(client)`, so the constructor does not change.
- No UI change, so no golden is regenerated. Hebrew/RTL-only app: never add LTR test variants.
- Shell rule: ONE command per Bash call. No `&&`, `;` or `|`. Use `git -C <repo>` and `env -C <repo>/app …` instead of `cd`.
- Flutter binary: `$HOME/development/flutter/bin/flutter`. Run every `flutter` command as `env -C <repo>/app $HOME/development/flutter/bin/flutter …`.
- Do NOT run `scripts/e2e/run.sh`, `just e2e-*`, `supabase db reset`, `supabase migration up` or `scripts/e2e/check-schema-parity.sh` against the shared local stack. Validate the SQL only through the static test in Task 1. The PR must say the migration was not applied to a live DB in this pass.
- Never write a bare `@name` in GitHub text. Never merge, approve, force-push or push to `master`. Leave the untracked `.claude/jobs/` alone: never run `git add -A` / `git add .`.
- Every commit carries exactly this trailer: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- Write `<repo>` for the repo root in every committed file. No absolute local or home paths.

## Review Focus

1. **PostgREST timestamp format.** `timestamptz` arrives as `2026-12-18T09:30:00.123456+00:00` (microseconds plus offset), not as the `…Z` the old test used. `Brand.fromJson` must parse it to the same UTC instant. Pinned by `fromJson parses a PostgREST timestamptz with microseconds and offset` (Task 2).
2. **Editing an existing brand clobbers columns the form does not own.** The upsert body must be exactly `{id, name_he, logo_url, is_verified, notes}` (no `last_updated`: the DB stamps it). A stray `trust_score` or `name_en` would overwrite the product-badge score. Pinned by `saveBrand on an existing brand upserts on id with exactly the form columns` (Task 2).
3. **A `Brand` key with no column.** This is the bug class of #503: `notes` would have failed with PGRST204 even after adding `is_verified`. Pinned by `Brand.toJson writes only columns brands has` (Task 2) against the parsed `schema.sql`.
4. **A DB built from `migrations/` alone lacks a column that `schema.sql` has.** This happened before (#350, #421, #449). Pinned by `migrations/ add every brands column schema.sql declares` (Task 1). That test also requires `if not exists`, so re-applying the migration on a DB built from `schema.sql` is a no-op.
5. **Load failure must still surface.** The screen shows `שגיאה בטעינת המותגים` only when `fetchBrands` throws. A PostgREST error (e.g. `42703`) must propagate as `PostgrestException` and must not be swallowed into an empty list. Pinned by `fetchBrands surfaces a PostgREST error` (Task 2).

---

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `supabase/migrations/20261218000000_add_brands_admin_columns.sql` | Create | Idempotent `add column if not exists` × 3 + `brands_set_last_updated` trigger |
| `supabase/schema.sql` | Modify (brands table, lines 5-13; triggers section) | Declare the 3 columns + `Migration:` comment + public-read note; declare the trigger |
| `app/test/tool/brands_schema_columns_test.dart` | Create | Static guard: schema ⊇ §6.1 columns, migrations ⊇ schema, `Brand.toJson` ⊆ schema and never `last_updated`, both SQL files declare the trigger and the note |
| `app/lib/models/brand.dart` | Modify (`fromJson`/`toJson`, + class doc) | `name` ⇄ `name_he` |
| `app/test/unit/models/brand_test.dart` | Modify | `name_he` key; timestamptz parse |
| `app/lib/services/brand_service.dart` | Modify | order by `name_he`; never send `last_updated` |
| `app/test/unit/services/brand_service_test.dart` | Create | HTTP-level tests of the real PostgREST chain |
| `app/integration_test/suite_c_test.dart` | Modify (lines 463-464, 526-527) | Un-skip ADM-03, ADM-04 (UI) |
| `app/integration_test/support/suite_c/suite_c_db.dart` | Modify (doc comment, lines 127-131) | Drop the "does not have it yet" note |
| `docs/testing/e2e-suite-c.md` | Modify (lines 65, 67) | ADM-03 / ADM-04 (UI) → `runs` |
| `docs/superpowers/specs/2026-05-19-stitch-screens/admin-trusted-brands.md` | Modify (§6.1, lines 213-222) | `name` → `name_he`; note on `trust_score` vs `is_verified` |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Modify (row 22, line 46, V-Spec cell) | Record #503 |

Not changed, with the reason:
- `supabase/seed.sql` and `app/tool/e2e_seed/seed_plan.dart`: they insert or upsert brands without the new columns, so the defaults apply. The upsert does not touch `is_verified`, so the fixtures stay unverified.
- `scripts/import-openfoodfacts.dart` / `admin-sync.dart`: the first only inserts `name_he`/`trust_score`, the second never touches brands.
- `admin_brands_screen.dart`, `admin_brand_form_sheet.dart`, and the goldens/a11y fakes: they use the Dart `Brand.name` field, which does not change.

**Conflict risk (shared hotspots, checked 2026-12-18):** open PRs #534, #537, #538, #539, #541, #542 and #396 touch neither `supabase/schema.sql`, `supabase/migrations/`, the brand model/service, nor `suite_c_test.dart`. `index.md` is edited by #534, #537, #538, #539 and #542, all in rows for other screens. We edit only row 22 (line 46), so we expect a trivial rebase at most. `docs/testing/e2e-suite-c.md` is not touched by any open PR. No goldens and no `ux_guidelines_test.dart` / `ux_known_issues.dart` change.

---

### Task 1: Schema: `brands` gains `is_verified`, `last_updated`, `notes`

**Files:**
- Create: `supabase/migrations/20261218000000_add_brands_admin_columns.sql`
- Modify: `supabase/schema.sql:5-13`
- Test: `app/test/tool/brands_schema_columns_test.dart`

**Interfaces:**
- Produces (test-file-private, reused by Task 2 in the same file): `Set<String> _createTableColumns(String sql, String table)`, `Set<String> _addedColumns(String sql, String table)`, and top-level `late final Set<String> schemaBrandColumns` (computed in `setUpAll`).

- [ ] **Step 1: Write the failing test** `app/test/tool/brands_schema_columns_test.dart`. `flutter test` runs from `app/`, so the paths are `../supabase/...`. The parsers are an algorithm the test cannot leave open, so here is the code:

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Column names of `create table <table> ( ... );` in [sql]: the first word
/// of each non-blank, non-comment line of the body.
Set<String> _createTableColumns(String sql, String table) {
  final body = RegExp('create table $table \\((.*?)\\n\\);', dotAll: true)
      .firstMatch(sql)
      ?.group(1);
  if (body == null) throw StateError('no `create table $table` found');
  return {
    for (final line in body.split('\n').map((l) => l.trim()))
      if (line.isNotEmpty && !line.startsWith('--'))
        RegExp(r'^\w+').firstMatch(line)!.group(0)!,
  };
}

/// Columns added to [table] by idempotent `add column if not exists`.
Set<String> _addedColumns(String sql, String table) => {
      for (final m in RegExp(
        'alter table (?:public\\.)?$table\\s+add column if not exists\\s+(\\w+)',
        caseSensitive: false,
      ).allMatches(sql))
        m.group(1)!,
    };

late final Set<String> schemaBrandColumns;

void main() {
  setUpAll(() {
    schemaBrandColumns = _createTableColumns(
      File('../supabase/schema.sql').readAsStringSync(),
      'brands',
    );
  });

  test('schema.sql brands declares the admin-trusted-brands §6.1 columns', () {
    expect(
      schemaBrandColumns,
      containsAll(<String>[
        'id', 'name_he', 'logo_url', 'is_verified', 'last_updated', 'notes',
      ]),
    );
  });

  test('migrations/ add every brands column schema.sql declares', () {
    final files = Directory('../supabase/migrations')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.sql'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final migrated = <String>{};
    for (final f in files) {
      final sql = f.readAsStringSync();
      if (sql.contains('create table brands (')) {
        migrated.addAll(_createTableColumns(sql, 'brands'));
      }
      migrated.addAll(_addedColumns(sql, 'brands'));
    }
    expect(migrated, containsAll(schemaBrandColumns));
  });

  test('schema.sql and the #503 migration both let the DB own last_updated',
      () {
    final trigger = RegExp(
      r'create trigger brands_set_last_updated\s+before update on brands\s+'
      r'for each row execute function public\.set_brands_last_updated\(\)',
    );
    for (final path in [
      '../supabase/schema.sql',
      '../supabase/migrations/20261218000000_add_brands_admin_columns.sql',
    ]) {
      final sql = File(path).readAsStringSync();
      expect(sql, contains(trigger), reason: path);
      expect(sql, contains('new.last_updated = now();'), reason: path);
    }
  });

  test('schema.sql and the #503 migration carry the same public-read note on '
      'notes', () {
    const note = '-- is_verified and notes are publicly readable (anon) via '
        'brands_public_read; do not store private data in notes.';
    expect(File('../supabase/schema.sql').readAsStringSync(), contains(note));
    expect(
      File('../supabase/migrations/20261218000000_add_brands_admin_columns.sql')
          .readAsStringSync(),
      contains(note),
    );
  });
}
```

- [ ] **Step 2: Run it and confirm it fails.** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/brands_schema_columns_test.dart`. Expected: the first test FAILS (`is_verified`, `last_updated` and `notes` are missing), and so do the trigger and note tests (the migration file does not exist yet). The second test passes for now.

- [ ] **Step 3: Create the migration.** Here is the exact file content:

```sql
-- Issue #503 — add the admin-trusted-brands columns to `brands`.
--
-- `admin-trusted-brands.md` §6.1 reads and writes `is_verified`, `last_updated`
-- and `notes`, and `BrandService` uses them, but `brands` never had them: the
-- admin brands screen failed to load (PostgREST 42703) and could not save.
-- `is_verified` is the admin trust flag. It is independent of `trust_score`
-- (the 0-1 score behind the product-details verified badge); they are not
-- synced.
--
-- Additive and idempotent (`add column if not exists`): existing rows get
-- is_verified = false and last_updated = the time this migration runs.
-- Re-applying it, or applying it on a DB built from schema.sql, is a no-op.
-- is_verified and notes are publicly readable (anon) via brands_public_read; do not store private data in notes.
alter table brands add column if not exists is_verified boolean not null default false;
alter table brands add column if not exists last_updated timestamptz not null default now();
alter table brands add column if not exists notes text;

-- The DB owns last_updated: inserts take the column default and every update
-- (admin screen, imports, SQL Editor) is stamped with the DB clock, not the
-- writing device's clock.
create or replace function public.set_brands_last_updated()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
begin
  new.last_updated = now();
  return new;
end;
$$;

drop trigger if exists brands_set_last_updated on brands;
create trigger brands_set_last_updated
  before update on brands
  for each row execute function public.set_brands_last_updated();
```

- [ ] **Step 4: Update `supabase/schema.sql`.** In `create table brands`, replace `  created_at timestamptz not null default now()` (line 12, the last column) with:

```sql
  created_at timestamptz not null default now(),
  -- Admin-trusted-brands columns (admin-trusted-brands.md §6.1). is_verified is
  -- the admin trust flag, separate from trust_score (product verified badge).
  -- Migration: supabase/migrations/20261218000000_add_brands_admin_columns.sql (issue #503).
  -- is_verified and notes are publicly readable (anon) via brands_public_read; do not store private data in notes.
  is_verified boolean not null default false,
  last_updated timestamptz not null default now(),
  notes text
```

Edit only the `brands` block. `allergens` and the following tables also contain `created_at timestamptz not null default now()`, so anchor the Edit on the whole brands block.

Then, in the triggers section right after `create trigger profiles_set_updated_at … execute function public.set_updated_at();`, declare the same `set_brands_last_updated()` function and `brands_set_last_updated` trigger as the migration (without the `drop trigger if exists`, since `schema.sql` builds a fresh DB), under the comment `-- The DB owns brands.last_updated: … (issue #503).`

- [ ] **Step 5: Run the test again.** Same command as Step 2. Expected: both tests PASS.

- [ ] **Step 6: Run the existing parity tool test.** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/schema_parity_test.dart`. Expected: `All tests passed!`.

- [ ] **Step 7: Commit (includes this plan).**

```bash
git -C <repo> add docs/superpowers/plans/2026-12-18-issue-503-brands-columns.md supabase/migrations/20261218000000_add_brands_admin_columns.sql supabase/schema.sql app/test/tool/brands_schema_columns_test.dart
```
```bash
git -C <repo> commit -m "fix(db): add is_verified, last_updated, notes to brands (#503)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 2: `Brand` maps `name_he`; `BrandService` orders by `name_he` and never sends `last_updated`

**Files:**
- Modify: `app/lib/models/brand.dart`
- Modify: `app/lib/services/brand_service.dart`
- Modify: `app/test/unit/models/brand_test.dart`
- Modify: `app/test/tool/brands_schema_columns_test.dart`
- Create: `app/test/unit/services/brand_service_test.dart`

**Interfaces:**
- Consumes: `schemaBrandColumns` (Task 1, same test file).
- Produces: no signature changes; `BrandService(SupabaseClient client)` stays as it is. `Brand.fromJson` reads `name_he`; `Brand.toJson()` returns exactly the keys `name_he`, `logo_url`, `is_verified`, `notes`, plus `id` when it is non-null (never `last_updated`).

- [ ] **Step 1: Write the failing tests.**

(a) `app/test/unit/models/brand_test.dart`. In `fullJson`, change `'name': 'TestBrand'` to `'name_he': 'TestBrand'`. Change the minimal case to `Brand.fromJson({'name_he': 'Minimal'})`. In `toJson omits id when null`, replace `expect(json['name'], 'NewBrand');` with:

```dart
      expect(json['name_he'], 'NewBrand');
      expect(json.containsKey('name'), isFalse);
```

Add:

```dart
    test('fromJson parses a PostgREST timestamptz with microseconds and offset',
        () {
      final brand = Brand.fromJson(
          {'name_he': 'תנובה', 'last_updated': '2026-12-18T09:30:00.123456+00:00'});
      expect(brand.lastUpdated, DateTime.utc(2026, 12, 18, 9, 30, 0, 123, 456));
    });

    test('toJson emits exactly the brands columns the form owns', () {
      const brand = Brand(
          id: 'b1', name: 'תנובה', logoUrl: 'u', isVerified: true, notes: 'n');
      expect(brand.toJson().keys.toSet(),
          {'id', 'name_he', 'logo_url', 'is_verified', 'notes'});
    });
```

(b) `app/test/tool/brands_schema_columns_test.dart`. Add `import 'package:app/models/brand.dart';` and this test:

```dart
  test('Brand.toJson writes only columns brands has', () {
    const brand = Brand(
        id: 'b1', name: 'n', logoUrl: 'u', isVerified: true, notes: 'x');
    expect(brand.toJson().keys, everyElement(isIn(schemaBrandColumns)));
    // The DB stamps this one (default + brands_set_last_updated trigger).
    expect(brand.toJson().keys, isNot(contains('last_updated')));
  });
```

(c) Create `app/test/unit/services/brand_service_test.dart`. Use the HTTP-level pattern of `app/test/unit/services/product_service_barcode_test.dart`: a file-private `_RecordingHttpClient extends http.BaseClient` that records every `http.Request` and answers by method. `GET` returns `getStatus` (default 200) with `getBody` (default `'[]'`). `POST` returns 201 with `postBody` (a JSON **object**: `.single()` asks for `application/vnd.pgrst.object+json`). `PATCH` and `DELETE` return 204 with an empty body (postgrest maps an empty body to `null`). Every response has `content-type: application/json`. Build the service with `BrandService(SupabaseClient('http://localhost', 'anon-key', httpClient: fake, authOptions: const AuthClientOptions(autoRefreshToken: false)))`. Decode the request body with `jsonDecode(request.body) as Map<String, dynamic>`. The tests, in `group('BrandService (#503)')`:

| Test name | Arrange | Assertions |
|---|---|---|
| `fetchBrands orders by name_he and maps name_he, is_verified, last_updated` | `getBody` = one row `{'id':'b1','name_he':'תנובה','name_en':'Tnuva','trust_score':0.9,'logo_url':null,'external_source_id':null,'created_at':'2026-01-01T00:00:00+00:00','is_verified':true,'last_updated':'2026-12-16T08:00:00+00:00','notes':null}` | request path ends with `/rest/v1/brands`; `queryParameters['order']` `startsWith('name_he.asc')`; result single: `id` `'b1'`, `name` `'תנובה'`, `isVerified` true, `lastUpdated` `DateTime.utc(2026, 12, 16, 8)`, `notes` null |
| `fetchBrands surfaces a PostgREST error` | `getStatus` 400, `getBody` `{"code":"42703","message":"column brands.name does not exist","details":null,"hint":null}` | `expect(service.fetchBrands(), throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '42703')))` |
| `saveBrand inserts a new brand with name_he, no id and no last_updated (the DB stamps it)` | `postBody` = `{'id':'new','name_he':'מותג חדש','is_verified':false,'last_updated':'2026-12-18T10:00:00+00:00'}`; call `saveBrand(const Brand(name: 'מותג חדש'))` | method `POST`; `queryParameters['on_conflict']` `'id'`; body `name_he` `'מותג חדש'`, `is_verified` false, no `last_updated` key, no `id` key, no `name` key; returned `Brand.id` `'new'`, `name` `'מותג חדש'`, `lastUpdated` `DateTime.utc(2026, 12, 18, 10)` (the DB's stamp from the returned row) |
| `saveBrand on an existing brand upserts on id with exactly the form columns` | `postBody` with `id` `'b1'`; call `saveBrand(const Brand(id: 'b1', name: 'תנובה', isVerified: true, notes: 'n'))` | body keys `== {'id','name_he','logo_url','is_verified','notes'}`; body `id` `'b1'` |
| `updateVerification patches only is_verified of one brand (the DB stamps last_updated)` | call `updateVerification('b1', true)` | method `PATCH`; `queryParameters['id']` `'eq.b1'`; body `== {'is_verified': true}` |
| `deleteBrand deletes by id` | call `deleteBrand('b1')` | method `DELETE`; `queryParameters['id']` `'eq.b1'` |

- [ ] **Step 2: Run the tests and confirm they fail.** Run each command separately:
  - `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/models/brand_test.dart`. Expected: FAIL (`fromJson` casts the missing `name` → `type 'Null' is not a subtype of type 'String'`).
  - `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/services/brand_service_test.dart`. Expected: FAIL (the old service orders by `name` and sends `last_updated`).
  - `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/brands_schema_columns_test.dart`. Expected: `Brand.toJson writes only columns brands has` FAILS on `name`.

- [ ] **Step 3: Implement `Brand`.** In `app/lib/models/brand.dart`, `fromJson` reads `json['name_he'] as String` and `toJson` writes `'name_he': name`. No other key changes. Add a class doc comment: `/// A `brands` row (admin-trusted-brands.md §6.1). [name] is the `name_he` column.`

- [ ] **Step 4: Implement `BrandService`.** In `app/lib/services/brand_service.dart`:
  - Constructor: unchanged, `BrandService(this._client)`. Class doc: `last_updated` is never sent; the DB owns it (column default on insert, `brands_set_last_updated` trigger on update).
  - `fetchBrands`: `.order('name_he', ascending: true)`.
  - `saveBrand`: upsert `brand.toJson()` as is (no `last_updated` key). `updateVerification`: `.update({'is_verified': isVerified})` only.
  - The three `extends BrandService` fakes call `super(<client>)` positionally and need no change.

- [ ] **Step 5: Run the tests again.** Run the three commands from Step 2, each on its own. Expected: `All tests passed!` for each.

- [ ] **Step 6: Run the brand widget tests that use the fakes.** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/admin_brands_screen_test.dart`, then `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/admin_brands_narrow_width_test.dart`. Expected: all pass.

- [ ] **Step 7: Commit.**

```bash
git -C <repo> add app/lib/models/brand.dart app/lib/services/brand_service.dart app/test/unit/models/brand_test.dart app/test/unit/services/brand_service_test.dart app/test/tool/brands_schema_columns_test.dart
```
```bash
git -C <repo> commit -m "fix(admin-brands): BrandService reads and writes real brands columns (#503)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Un-skip ADM-03 / ADM-04 (UI), and update the spec and the docs

**Why un-skip without running them:** the issue's single stated cause of both failures was the missing columns, and Tasks 1-2 remove it. The local stack applies `migrations/` on reset, so the nightly E2E job (#529) picks up the new migration and runs both cases. If either case still fails, that job files an issue. Keeping them skipped would hide the regression signal this issue exists to restore. The PR states plainly that they were un-skipped but **not executed** in this pass.

**Files:**
- Modify: `app/integration_test/suite_c_test.dart:463-464, 526-527`
- Modify: `app/integration_test/support/suite_c/suite_c_db.dart:127-131`
- Modify: `docs/testing/e2e-suite-c.md:65, 67`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/admin-trusted-brands.md:213-222`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md:46`

- [ ] **Step 1: Un-skip the two cases.** In `suite_c_test.dart`, delete both `    // Skipped: spec divergence, see #503.` lines. Remove `skip: true, ` from the `'ADM-03 admin brands: search filters, add brand, toggle verified'` and `'ADM-04 (UI) a demoted admin editing a brand sees an error, never false success'` declarations. Do not change the test bodies.

- [ ] **Step 2: Update the `SuiteCDb.brandVerified` doc.** Replace its doc lines with:

```dart
  /// The brand's verified flag, or null when there is no such brand.
  ///
  /// Reads `is_verified`, the admin trust flag of `admin-trusted-brands.md`
  /// §6.1 (added by migration `20261218000000_add_brands_admin_columns.sql`,
  /// #503). It is separate from `trust_score`.
```

- [ ] **Step 3: Update `docs/testing/e2e-suite-c.md`.**
  - Line 65: replace `the toggle is polled in \`brands\` (column per #503) | skipped → #503 |` with `the toggle is polled in \`brands.is_verified\` (#503) | runs |`.
  - Line 67: replace `never a false success | skipped → #503 |` with `never a false success | runs |`.

- [ ] **Step 4: Update spec §6.1.** In `admin-trusted-brands.md`, replace the row `| \`name\` | \`text\` | Brand name (Hebrew/English) |` with `| \`name_he\` | \`text\` | Brand name (Hebrew; \`Brand.name\` in the app) |`. After the table's last row (`| \`notes\` | … |`) and its blank line, before `The stats card "מותגים רשומים" count…`, insert:

```markdown
`is_verified`, `last_updated` and `notes` were added by migration
`supabase/migrations/20261218000000_add_brands_admin_columns.sql` (#503).
`is_verified` is the admin trust flag. It is independent of `trust_score`,
the 0–1 score behind the product-details verified badge (`BrandCard`, ≥ 0.7),
and the two are not synced. Other `brands` columns (`name_en`, `trust_score`,
`external_source_id`, `created_at`) are not read or written by this screen.

```

- [ ] **Step 5: Update the tracker row (A6).** In `index.md` row 22 (line 46), replace the unique text `` local `isAdmin` tampering) `` with:

```
local `isAdmin` tampering; #503 `brands` gained `is_verified` / `last_updated` / `notes` (migration `20261218000000_add_brands_admin_columns.sql`) and `BrandService` maps `Brand.name` to `name_he`, so the list loads instead of `שגיאה בטעינת המותגים` and toggle/add/edit write real columns)
```

- [ ] **Step 6: Analyze the integration tests.** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze integration_test`. Expected: `No issues found!`.

- [ ] **Step 7: Commit.**

```bash
git -C <repo> add app/integration_test/suite_c_test.dart app/integration_test/support/suite_c/suite_c_db.dart docs/testing/e2e-suite-c.md docs/superpowers/specs/2026-05-19-stitch-screens/admin-trusted-brands.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
```
```bash
git -C <repo> commit -m "test(e2e): un-skip ADM-03 and ADM-04 (UI) now that brands columns exist (#503)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Full verification

Run each command on its own and confirm its output before running the next.

- [ ] **Step 1:** `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`. Expected: no error.
- [ ] **Step 2:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`. Expected: `No issues found!`.
- [ ] **Step 3:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze integration_test`. Expected: `No issues found!`.
- [ ] **Step 4:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: `All tests passed!`. Record the pass count for the PR body.
- [ ] **Step 5:** `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs supabase app/test app/integration_test`. Expected: no output.
- [ ] **Step 6:** `git -C <repo> status --short`. Expected: clean (only `?? .claude/jobs/` if it shows up).

Goldens are not run: no widget or rendered output changed. If any step fails, fix it within #503's scope (superpowers:systematic-debugging), commit the fix with the same trailer, and re-run from Step 2.

---

### A6: Tracker

Done in Task 3 Step 5 (row 22 only). No other `index.md` row is touched.

### A7: Drift check

- [ ] `git -C <repo> fetch origin`
- [ ] `git -C <repo> log origin/master..HEAD --oneline`. Expected: only Tasks 1-3 commits, plus any Task 4 fix. Each subject mentions `#503`. If a foreign commit appears, do not push. Run `gh issue comment 503 --repo Maortz/allergy-detector --body "<what was found>"`, then `gh issue edit 503 --repo Maortz/allergy-detector --remove-label agent-in-progress`, and report `STOPPED foreign commits on branch`.

### A8: Push and PR

- [ ] `git -C <repo> push -u origin agent/issue-503-brands-columns`
- [ ] Write the PR body to a scratch file outside the repo, then run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-503-brands-columns --title "fix(admin-brands): brands columns match BrandService (#503)" --body-file <scratch>/pr-503.md`. The body:

```markdown
Closes #503

## Summary
The admin brands screen never loaded (`שגיאה בטעינת המותגים`) because `BrandService` / `Brand` used columns `brands` does not have (`name`, `is_verified`, `last_updated`, `notes`). Following `admin-trusted-brands.md` §6.1 (option (a) in the issue):
- New migration `supabase/migrations/20261218000000_add_brands_admin_columns.sql` adds `is_verified boolean not null default false`, `last_updated timestamptz not null default now()`, `notes text`. It is additive and idempotent (`add column if not exists`). `supabase/schema.sql` declares the same columns.
- The DB owns `last_updated`: the column default stamps inserts and a `brands_set_last_updated` before-update trigger (in the migration and `schema.sql`) stamps every update with the DB clock.
- `Brand` maps its `name` field to `name_he` (the Dart API is unchanged, so no UI change); `BrandService` orders by `name_he` and never sends `last_updated`.
- `is_verified` is deliberately **not** mapped onto `trust_score`: that score drives the product-details verified badge (`BrandCard`, ≥ 0.7) and is set by imports. The two flags are independent. Existing brands start unverified (no backfill).
- New static guard `app/test/tool/brands_schema_columns_test.dart`: `schema.sql` has the §6.1 columns, `migrations/` adds every `brands` column `schema.sql` declares, and `Brand.toJson` writes only real columns.
- E2E Suite C: ADM-03 and ADM-04 (UI) un-skipped; `docs/testing/e2e-suite-c.md`, spec §6.1 and tracker row 22 updated.

## Applying the schema change
- Local stack: picked up by the next `supabase db reset` / `just e2e-up` (migrations are applied in order), or `supabase migration up` against a running stack.
- Hosted Supabase: run the migration file in the SQL Editor (or `supabase db push`). Safe to re-run.
- Note: `brands_public_read` exposes every column, including `notes`, to anon readers. Admin notes are not private data here, but worth knowing.

## Verification
- `flutter analyze lib test`: No issues found
- `flutter analyze integration_test`: No issues found
- `flutter test --exclude-tags golden`: all <N> passed
- The migration was **not applied to a live database** in this pass (the shared local stack must not be reset). The SQL is checked statically by `brands_schema_columns_test.dart`.
- ADM-03 and ADM-04 (UI) were **un-skipped but not executed** locally. The nightly E2E run is their first execution.
- Goldens not run: no rendered output changed.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Replace `<N>` with the count from Task 4 Step 4. Check that the body has no bare `@` handle.

### A9: Hand back

- [ ] `gh issue comment 503 --repo Maortz/allergy-detector --body "Fix in <PR URL>: migration adds brands.is_verified / last_updated / notes (spec §6.1), BrandService maps name_he; ADM-03 and ADM-04 (UI) un-skipped (not executed locally)."`
- [ ] `gh issue edit 503 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] Do not check out another branch in the worktree or the main checkout.
