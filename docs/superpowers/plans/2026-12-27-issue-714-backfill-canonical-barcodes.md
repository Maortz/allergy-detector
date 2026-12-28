# Backfill Canonical Product Barcodes and Fix seed.sql Barcodes (#714) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

> **Pipeline execution agent:** execute inline, task by task, in order; do not spawn sub-agents. `<repo>` stands for the repository root (your checkout). Substitute your real path when you run a command, but never write it into anything committed or published (migration, PR body, issue comment). `<scratch>` is a new empty directory you create for the SQL behaviour check (for example under your session scratchpad); it is never committed. Run ONE shell command per tool call: no `&&`, `;` or `|` chaining of separate commands (a SQL string passed to `psql -c` may contain `;`; one `>` / `<` redirection is fine). Flutter/Dart commands run as `env -C <repo>/app flutter ...` (never `cd app`). The branch `agent/issue-714-backfill-canonical-barcodes` already exists and holds this plan as its first commit (A3 done); execution starts at Task 1.

**Goal:** A local stack seeded with `supabase/seed.sql` finds its three base products by barcode, and every product barcode stored before #679 is rewritten to its canonical GTIN form (or, when it cannot be, reported for an admin), so lookups and the duplicate checks in `add_product_with_allergens` / `propose_product_correction` see one form per product.

**Architecture:** `seed.sql` gets three valid, non-in-store EAN-13 barcodes. One new idempotent, data-only migration runs a single `DO` block that (1) moves the three old seed rows to the new seed barcodes, (2) turns blank barcodes into null, (3) rewrites each barcode to `public.canonical_barcode(barcode)` when that differs and no other product shares the canonical form, and (4) raises one `WARNING` per product that is invalid, an in-store code, or shares its canonical form with another product, plus a `NOTICE` with counts. It creates no objects, deletes nothing, and reuses the #679 helpers (`canonical_barcode`, `is_in_store_barcode`), so whichever in-store rule is live (master's, or #731's RCN-8 rule once merged) is the one reported. `schema.sql` builds an empty database, so it gets only a comment on `products.barcode` pointing at the migration. A host-side Dart test pins the migration text and the seed barcodes; the behaviour is checked in a rolled-back transaction on the local stack.

**Tech Stack:** PostgreSQL / PL/pgSQL (Supabase), Dart `flutter_test` text tests, `docker exec ... psql` for the behaviour check.

**Spec:** GitHub issue #714 ("Backfill existing product barcodes to canonical form and fix seed.sql barcodes"); the rule being backfilled is `supabase/migrations/20261225150000_validate_product_barcodes.sql` (#679) and `app/lib/utils/gtin.dart`.

## Global Constraints

- Canonical form = `public.canonical_barcode(text)` (8/12/13/14 digits, correct GS1 check digit; 12-digit gains a leading `0`; 14-digit starting with `0` loses it; input is trimmed). Do not redefine it or `is_in_store_barcode` in this change.
- New seed barcodes (valid EAN-13, prefix 729, not in-store under master's rule and under open PR #731's RCN-8 rule): product `c0000000-0000-0000-0000-000000000001` → `7290000000015`, `…0002` → `7290000000022`, `…0003` → `7290000000039`.
- Migration file: `supabase/migrations/20261228000000_backfill_canonical_barcodes.sql` (later than master's newest `20261227000000` and every open PR's, newest `20261227230000` in #731).
- The migration reports, never deletes. No `create`, `drop`, `delete`, `truncate`, `grant`, `revoke`, `execute` in it. Its code (outside comments) is ASCII only and never contains the word `storage` (the migration-replay lexer in `report_images_schema_test.dart` rejects non-ASCII code and `execute` in such files).
- Do NOT apply the migration to the hosted Supabase project. Never `supabase db reset` the shared local stack; the behaviour check runs in one transaction that is rolled back.
- Commit footer: `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`. PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- No UI change: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is not edited (A6 is a no-op, see Task 4).

## Review Focus

1. Two stored barcodes that are the same product in different forms (`012345678905` and `0012345678905`, or a UPC-A and a 14-digit `00…` code): neither may be rewritten (the unique index would abort the migration); both are reported. Covered by fixtures D1/D2 and E1/E2 in Task 3.
2. Several invalid barcodes at once: they all have a null canonical form and must not be reported as "the same product barcode" as each other. Covered by the `case when canonical is null then 1` partition guard (Task 2 test) and fixtures F + seed row 3 in Task 3.
3. Re-running the migration (or the DO block from the SQL Editor to list problems again): it changes nothing and reports the same products. Covered by running it twice in Task 3 and the second NOTICE's zero counts.
4. The new seed barcode is already taken by another product on an old database: the seed row keeps its old barcode and is reported, instead of aborting on the unique index. Covered by fixture L in Task 3 and the `not exists` assertion in Task 2.
5. A blank barcode (`''` or spaces): becomes null like the add function does, instead of being reported as invalid. Covered by fixtures I1/I2 in Task 3 and the blank test in Task 2.

## Risks and conflicts

- **Open PR #731 (#700, RCN-8)** edits `supabase/schema.sql` lines ~144–195 (`is_in_store_barcode`) and `app/test/tool/barcode_validation_schema_test.dart`. This plan touches neither of those regions/files: the schema.sql comment goes on the `products.barcode` column (~line 45) and the test is a new file. No textual conflict expected. Ordering: #731's migration `20261227230000` sorts before ours, so on a database that gets both, the backfill reports 8-digit codes starting with 0 or 2 as in-store. If ours is pushed to the hosted DB before #731's, `supabase db push` will later need `--include-all` for #731; note it in the PR body.
- **Open PRs #726, #727, #728** also edit `supabase/schema.sql`, in other regions (lines ~197+, ~1110+, ~1857+). No overlap with line ~45. #727 edits `app/test/tool/moderation_runner_test.dart`, which mocks responses with `72900001`/`72900003`; those are fake server payloads, not seed data, so leave that file alone.
- The shared local stack (`supabase_db_allergy-detector`) is behind on migrations (it had only the first three when this plan was written) and holds other products. The behaviour check therefore installs only the two #679 helpers inside its transaction and expects possible extra WARNING lines for pre-existing rows; record them, do not "fix" them.
- Not done (say so in the PR body): pending `product_revisions.changes ->> 'barcode'` values written before #679 are not rewritten; `scripts/import-openfoodfacts.dart` writes raw barcodes with the service role (OFF imports are not used for the release).

---

### Task 1: seed.sql gets valid product barcodes

**Files:**
- Create: `app/test/tool/barcode_backfill_schema_test.dart`
- Modify: `supabase/seed.sql:33-35`

**Interfaces:**
- Consumes: `Gtin.canonical(String) -> String?`, `Gtin.problemForAdding(String) -> BarcodeProblem?` from `package:app/utils/gtin.dart`.
- Produces: the test file Task 2 extends (helpers `_read`, `_code`, `_seedBarcodes()`; constants `_seedPath`, `_schemaPath`, `_migrationPath`; `const _newSeedBarcodes`).

- [ ] **Step 1: Write the failing test** — create `app/test/tool/barcode_backfill_schema_test.dart`:

```dart
// Issue #714: product barcodes stored before #679 take the canonical form,
// and seed.sql's base products have valid product barcodes.
//
// The migration is one DO block (no objects), so the parity script sees
// nothing; its rules are pinned here as text. Behaviour is checked on a
// rolled-back transaction (PR body).
import 'dart:io';

import 'package:app/utils/gtin.dart';
import 'package:flutter_test/flutter_test.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _seedPath = '../supabase/seed.sql';
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261228000000_backfill_canonical_barcodes.sql';

/// The seed products' new barcodes (#714): valid EAN-13, prefix 729.
const _newSeedBarcodes = {
  'c0000000-0000-0000-0000-000000000001': '7290000000015',
  'c0000000-0000-0000-0000-000000000002': '7290000000022',
  'c0000000-0000-0000-0000-000000000003': '7290000000039',
};

String _read(String path) => File(path).readAsStringSync();

/// [sql] without comments, whitespace collapsed to one space, lower case.
String _code(String sql) => sql
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

/// Product id -> barcode for every `products` row in seed.sql.
Map<String, String> _seedBarcodes() => {
  for (final m in RegExp(
    r"\('(c0000000-0000-0000-0000-\d{12})', '[^']+', '(\d+)'",
  ).allMatches(_read(_seedPath)))
    m.group(1)!: m.group(2)!,
};

void main() {
  group('seed.sql (#714)', () {
    test('the base products have the new barcodes', () {
      expect(_seedBarcodes(), _newSeedBarcodes);
    });

    test('every seed barcode is a canonical product barcode the add flow '
        'accepts', () {
      for (final barcode in _seedBarcodes().values) {
        expect(Gtin.canonical(barcode), barcode, reason: barcode);
        expect(Gtin.problemForAdding(barcode), isNull, reason: barcode);
      }
    });
  });
}
```

(`_schemaPath` and `_migrationPath` are used from Task 2 on; an "unused" analyzer hint until then is expected.)

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/tool/barcode_backfill_schema_test.dart`
Expected: FAIL — `the base products have the new barcodes` shows `72900001` etc.; the second test fails on `Gtin.canonical('72900001')` being null.

- [ ] **Step 3: Change the three barcodes in `supabase/seed.sql`** — lines 33–35 only: `'72900001'` → `'7290000000015'`, `'72900002'` → `'7290000000022'`, `'72900003'` → `'7290000000039'`. Add one comment line directly above `insert into products`, under the existing `-- Products (references brands)` line: `-- Barcodes are valid EAN-13 product barcodes (#679 rule; were 72900001..3, issue #714).`

- [ ] **Step 4: Run it to verify it passes**

Run: `env -C <repo>/app flutter test test/tool/barcode_backfill_schema_test.dart`
Expected: PASS (2 tests).
Run: `env -C <repo>/app flutter test test/e2e_fixtures/e2e_fixture_data_test.dart`
Expected: PASS (its seed.sql product-name pin matches `'\d+'` barcodes).

- [ ] **Step 5: Commit**

`git -C <repo> add supabase/seed.sql app/test/tool/barcode_backfill_schema_test.dart`
`git -C <repo> commit -m "fix(seed): base products get valid product barcodes (#714)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 2: the backfill migration

**Files:**
- Create: `supabase/migrations/20261228000000_backfill_canonical_barcodes.sql`
- Modify: `supabase/schema.sql:45` (comment above `barcode text unique,` in `create table products`)
- Test: `app/test/tool/barcode_backfill_schema_test.dart` (add a `group`)

**Interfaces:**
- Consumes: `public.canonical_barcode(text) returns text`, `public.is_in_store_barcode(text) returns boolean` (migration `20261225150000`); Task 1's helpers and `_newSeedBarcodes`.
- Produces: the migration file Task 3 runs.

- [ ] **Step 1: Write the failing tests** — add `import '../../tool/schema_parity.dart';` after the `flutter_test` import (for `parseDeclarations`), then add inside `main()` of `barcode_backfill_schema_test.dart`, after the seed group:

```dart
  group('backfill migration (#714)', () {
    late final String migration;
    late final String code;

    setUpAll(() {
      migration = _read(_migrationPath);
      code = _code(migration);
    });

    test('declares no objects and only updates rows', () {
      expect(parseDeclarations(migration), isEmpty);
      for (final word in [
        'create ', 'drop ', 'delete ', 'truncate ', 'grant ', 'revoke ',
        'execute', 'storage',
      ]) {
        expect(code, isNot(contains(word)), reason: word);
      }
      expect(code.trim(), startsWith(r'do $$'));
      expect(migration.codeUnits.every((u) => u < 0x80), isTrue,
          reason: 'ASCII only, for the migration-replay lexer');
    });

    test('locks products so no row changes between check and update', () {
      expect(code,
          contains('lock table public.products in share row exclusive mode;'));
    });

    test('moves only the old seed rows, and only to a free barcode', () {
      const old = {
        'c0000000-0000-0000-0000-000000000001': '72900001',
        'c0000000-0000-0000-0000-000000000002': '72900002',
        'c0000000-0000-0000-0000-000000000003': '72900003',
      };
      for (final MapEntry(key: id, value: barcode) in _newSeedBarcodes.entries) {
        expect(code, contains("('$id'::uuid, '${old[id]}', '$barcode')"));
      }
      expect(code, contains('p.barcode = s.old_barcode'));
      expect(
        code,
        contains('not exists (select 1 from public.products o '
            'where o.barcode = s.new_barcode)'),
      );
    });

    test('a blank barcode becomes null', () {
      expect(
        code,
        contains("update public.products set barcode = null "
            "where barcode is not null and btrim(barcode) = '';"),
      );
    });

    test('rewrites to canonical_barcode only when no other product shares '
        'the canonical form', () {
      expect(code, contains('public.canonical_barcode(barcode) as canonical'));
      expect(
        code,
        contains('case when canonical is null then 1 '
            'else count(*) over (partition by canonical) end as same'),
      );
      expect(code, contains('set barcode = k.canonical'));
      expect(
        code,
        contains('and k.canonical is not null and k.canonical <> k.barcode '
            'and k.same = 1;'),
      );
    });

    test('reports invalid, in-store and shared barcodes, deleting nothing', () {
      expect(code, contains("'not a valid product barcode'"));
      expect(code, contains('public.is_in_store_barcode(k.canonical)'));
      expect(code, contains("'an in-store code'"));
      expect(code, contains("'the same product barcode as product(s) '"));
      expect(code, contains('raise warning'));
      expect(code, contains('raise notice'));
    });

    test('schema.sql points products.barcode at the migration', () {
      expect(
        _read(_schemaPath),
        contains('20261228000000_backfill_canonical_barcodes.sql (issue #714)'),
      );
    });
  });
```

- [ ] **Step 2: Run them to verify they fail**

Run: `env -C <repo>/app flutter test test/tool/barcode_backfill_schema_test.dart`
Expected: FAIL — `PathNotFoundException` for the migration in `setUpAll` (the seed group still passes).

- [ ] **Step 3: Create the migration** — `supabase/migrations/20261228000000_backfill_canonical_barcodes.sql`, exactly (ASCII only):

```sql
-- Issue #714: product barcodes stored before #679 take the canonical form.
--
-- Since #679 (migration 20261225150000_validate_product_barcodes.sql) every
-- lookup, add and correction uses the canonical form of a barcode
-- (public.canonical_barcode): a 12-digit UPC-A gains a leading zero, a
-- 14-digit code that starts with 0 loses it, and an invalid code is refused.
-- Rows stored before #679 were not rewritten, so a UPC-A row is not found by
-- the 13-digit lookup, and the duplicate checks (the unique products.barcode
-- in add_product_with_allergens, o.barcode = <canonical> in
-- propose_product_correction) let the same product in a second time.
--
-- One DO block, in this order:
--   1. The three seed.sql demo products (c0000000-...-01..03) get the valid
--      EAN-13 barcodes seed.sql now has, when they still hold the old
--      8-digit ones (72900001..3, wrong check digit) and no other product
--      has the new one.
--   2. A blank barcode (empty or only spaces) becomes null, as
--      add_product_with_allergens stores it.
--   3. Every barcode becomes canonical_barcode(barcode) when that is not
--      null, differs, and no other product has the same canonical form.
--   4. One WARNING per product that keeps a barcode an admin must look at:
--      not a valid product barcode, an in-store code (is_in_store_barcode),
--      or the same product barcode as other products (decide which one
--      stays, e.g. scripts/moderate.dart merge). Nothing is deleted. A
--      NOTICE gives the counts.
--
-- Idempotent: a second run changes nothing and reports the same products,
-- so running this DO block again (SQL Editor) lists them again. No objects
-- are created. supabase/schema.sql builds an empty database, where there is
-- nothing to rewrite; it only notes the rule on products.barcode.

do $$
declare
  v_seed integer;
  v_blank integer;
  v_rewritten integer;
  v_reported integer := 0;
  r record;
begin
  lock table public.products in share row exclusive mode;

  -- 1. The old seed.sql barcodes.
  update public.products p
     set barcode = s.new_barcode
    from (values
      ('c0000000-0000-0000-0000-000000000001'::uuid, '72900001', '7290000000015'),
      ('c0000000-0000-0000-0000-000000000002'::uuid, '72900002', '7290000000022'),
      ('c0000000-0000-0000-0000-000000000003'::uuid, '72900003', '7290000000039')
    ) as s(id, old_barcode, new_barcode)
   where p.id = s.id
     and p.barcode = s.old_barcode
     and not exists (select 1 from public.products o where o.barcode = s.new_barcode);
  get diagnostics v_seed = row_count;

  -- 2. Blank is no barcode.
  update public.products set barcode = null where barcode is not null and btrim(barcode) = '';
  get diagnostics v_blank = row_count;

  -- 3. The canonical form, unless another product shares it (same > 1): the
  -- unique index would refuse it, and an admin decides which one stays.
  update public.products p
     set barcode = k.canonical
    from (
      select id, barcode, canonical,
             case when canonical is null then 1 else count(*) over (partition by canonical) end as same
        from (
          select id, barcode, public.canonical_barcode(barcode) as canonical
            from public.products
           where barcode is not null
        ) b
    ) k
   where p.id = k.id
     and k.canonical is not null and k.canonical <> k.barcode and k.same = 1;
  get diagnostics v_rewritten = row_count;

  -- 4. What is left for an admin. Reported, never deleted.
  for r in
    select k.id, k.name_he, k.barcode,
           array_to_string(array_remove(array[
             case when k.canonical is null then 'not a valid product barcode' end,
             case when public.is_in_store_barcode(k.canonical) then 'an in-store code' end,
             case when k.same > 1 then 'the same product barcode as product(s) ' || (
               select string_agg(o.id::text, ', ' order by o.id)
                 from public.products o
                where o.barcode is not null and o.id <> k.id
                  and public.canonical_barcode(o.barcode) = k.canonical
             ) end
           ], null), '; ') as problem
      from (
        select id, name_he, barcode, canonical,
               case when canonical is null then 1 else count(*) over (partition by canonical) end as same
          from (
            select id, name_he, barcode, public.canonical_barcode(barcode) as canonical
              from public.products
             where barcode is not null
          ) b
      ) k
     where k.canonical is null
        or public.is_in_store_barcode(k.canonical)
        or k.same > 1
     order by k.canonical nulls first, k.barcode
  loop
    v_reported := v_reported + 1;
    raise warning 'barcode backfill (#714): product % (%) keeps barcode "%": %',
      r.id, r.name_he, r.barcode, r.problem;
  end loop;

  raise notice 'barcode backfill (#714): % seed barcode(s) fixed, % blank set to null, % rewritten to the canonical form, % product(s) to review',
    v_seed, v_blank, v_rewritten, v_reported;
end;
$$;
```

Note: `r.name_he` is printed by `raise` at run time; the file itself stays ASCII. `is_in_store_barcode(null)` is `false` (its `coalesce`), so the in-store case needs no null guard.

- [ ] **Step 4: Add the comment in `supabase/schema.sql`** — inside `create table products`, directly above `  barcode text unique,` (two-space indent like the other column comments):

```sql
  -- Stored in the canonical form (canonical_barcode, issue #679). Rows stored
  -- before #679 are rewritten, and the ones that cannot be are reported, by
  -- supabase/migrations/20261228000000_backfill_canonical_barcodes.sql (issue #714).
```

- [ ] **Step 5: Run the tests to verify they pass** (one per call)

Run: `env -C <repo>/app flutter test test/tool/barcode_backfill_schema_test.dart` → PASS (9 tests).
Run: `env -C <repo>/app flutter test test/tool/security_definer_grants_test.dart` → PASS (replays every migration; the DO block holds no grants).
Run: `env -C <repo>/app flutter test test/tool/report_images_schema_test.dart` → PASS (replays every migration through the strict lexer).
Run: `env -C <repo>/app flutter test test/tool/verification_functions_schema_test.dart` → PASS.
Run: `env -C <repo>/app flutter test test/tool/community_verification_schema_test.dart` → PASS (products columns still parse with the new comment lines).
Run: `env -C <repo>/app flutter test test/tool/schema_parity_test.dart` → PASS.

- [ ] **Step 6: Commit**

`git -C <repo> add supabase/migrations/20261228000000_backfill_canonical_barcodes.sql supabase/schema.sql app/test/tool/barcode_backfill_schema_test.dart`
`git -C <repo> commit -m "feat(db): rewrite stored barcodes to the canonical form and report the rest (#714)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 3: behaviour check on a rolled-back transaction

No repo files change. Keep the output for the PR body.

- [ ] **Step 1: Check the stack is up**

Run: `docker ps --filter name=supabase_db_allergy-detector --format "{{.Names}}"`
Expected: `supabase_db_allergy-detector`. If empty: skip to Step 8 and write in the PR body that the behaviour was checked by the text tests only (no local stack). Never start, reset or migrate the stack for this.

- [ ] **Step 2: Create `<scratch>`** — `mktemp -d` (or a new directory in your session scratchpad).

- [ ] **Step 3: Extract the #679 helpers** (the stack may lack them; they are created inside the transaction and rolled back)

Run: `sed -n 30,81p <repo>/supabase/migrations/20261225150000_validate_product_barcodes.sql > <scratch>/helpers.sql`
Then read `<scratch>/helpers.sql`: it must start with `create or replace function public.canonical_barcode` and end with the two `revoke execute ...` lines. If the line numbers moved, adjust the range so that is true.

- [ ] **Step 4: Write `<scratch>/begin.sql`** containing `begin;` and `<scratch>/rollback.sql` containing `rollback;` (Write tool).

- [ ] **Step 5: Write `<scratch>/fixtures.sql`** (Write tool). Codes use the GS1 example prefix 952 (block `9520714`), unused by the E2E fixtures (`9520428`):

```sql
insert into public.products (id, name_he, barcode) values
  ('c0000000-0000-0000-0000-000000000001', 'seed 1', '72900001'),
  ('c0000000-0000-0000-0000-000000000002', 'seed 2', '72900002'),
  ('c0000000-0000-0000-0000-000000000003', 'seed 3', '72900003'),
  ('07140000-0000-4000-8000-000000000001', 'A upc-a', '952071400015'),
  ('07140000-0000-4000-8000-000000000002', 'B gtin-14', '09520714000024'),
  ('07140000-0000-4000-8000-000000000003', 'C padded', '  9520714000031 '),
  ('07140000-0000-4000-8000-000000000004', 'D1 canonical', '9520714000048'),
  ('07140000-0000-4000-8000-000000000005', 'D2 same as D1', '09520714000048'),
  ('07140000-0000-4000-8000-000000000006', 'E1 upc-a', '952071400053'),
  ('07140000-0000-4000-8000-000000000007', 'E2 same as E1', '00952071400053'),
  ('07140000-0000-4000-8000-000000000008', 'F wrong check digit', '9520714000063'),
  ('07140000-0000-4000-8000-000000000009', 'G in-store', '2900714000076'),
  ('07140000-0000-4000-8000-00000000000a', 'H in-store upc-a', '212071400089'),
  ('07140000-0000-4000-8000-00000000000b', 'I1 spaces', '   '),
  ('07140000-0000-4000-8000-00000000000c', 'I2 empty', ''),
  ('07140000-0000-4000-8000-00000000000d', 'J canonical', '9520714000109'),
  ('07140000-0000-4000-8000-00000000000e', 'K ean-8', '96385074'),
  ('07140000-0000-4000-8000-00000000000f', 'L holds seed 3 barcode', '7290000000039');
```

If the insert fails on the stack because a `c0000000-…` id or a barcode already exists, report the conflicting row in the PR body and drop that line from the fixtures and the matching assertion below (never delete stack rows).

- [ ] **Step 6: Write `<scratch>/checks.sql`** (Write tool):

```sql
do $$
declare
  v_id text;
begin
  assert (select barcode from public.products where id = 'c0000000-0000-0000-0000-000000000001') = '7290000000015', 'seed 1 moved';
  assert (select barcode from public.products where id = 'c0000000-0000-0000-0000-000000000002') = '7290000000022', 'seed 2 moved';
  assert (select barcode from public.products where id = 'c0000000-0000-0000-0000-000000000003') = '72900003', 'seed 3 kept: its new barcode is taken (L)';
  assert (select barcode from public.products where id = '07140000-0000-4000-8000-000000000001') = '0952071400015', 'A upc-a gains 0';
  assert (select barcode from public.products where id = '07140000-0000-4000-8000-000000000002') = '9520714000024', 'B gtin-14 loses 0';
  assert (select barcode from public.products where id = '07140000-0000-4000-8000-000000000003') = '9520714000031', 'C trimmed';
  assert (select barcode from public.products where id = '07140000-0000-4000-8000-000000000004') = '9520714000048', 'D1 kept';
  assert (select barcode from public.products where id = '07140000-0000-4000-8000-000000000005') = '09520714000048', 'D2 kept';
  assert (select barcode from public.products where id = '07140000-0000-4000-8000-000000000006') = '952071400053', 'E1 kept';
  assert (select barcode from public.products where id = '07140000-0000-4000-8000-000000000007') = '00952071400053', 'E2 kept';
  assert (select barcode from public.products where id = '07140000-0000-4000-8000-000000000008') = '9520714000063', 'F kept';
  assert (select barcode from public.products where id = '07140000-0000-4000-8000-000000000009') = '2900714000076', 'G kept';
  assert (select barcode from public.products where id = '07140000-0000-4000-8000-00000000000a') = '0212071400089', 'H canonical';
  assert exists (select 1 from public.products where id = '07140000-0000-4000-8000-00000000000b' and barcode is null), 'I1 null';
  assert exists (select 1 from public.products where id = '07140000-0000-4000-8000-00000000000c' and barcode is null), 'I2 null';
  assert (select barcode from public.products where id = '07140000-0000-4000-8000-00000000000d') = '9520714000109', 'J untouched';
  assert (select barcode from public.products where id = '07140000-0000-4000-8000-00000000000e') = '96385074', 'K untouched';
  assert (select barcode from public.products where id = '07140000-0000-4000-8000-00000000000f') = '7290000000039', 'L untouched';
  -- A lookup by the canonical form now finds the old UPC-A row.
  select id::text into v_id from public.products where barcode = public.canonical_barcode('952071400015');
  assert v_id = '07140000-0000-4000-8000-000000000001', 'UPC-A found by canonical lookup';
end;
$$;
select 'ALL CHECKS PASSED';
```

- [ ] **Step 7: Build and run** (the migration twice proves it is idempotent)

Run: `cat <scratch>/begin.sql <scratch>/helpers.sql <scratch>/fixtures.sql <repo>/supabase/migrations/20261228000000_backfill_canonical_barcodes.sql <repo>/supabase/migrations/20261228000000_backfill_canonical_barcodes.sql <scratch>/checks.sql <scratch>/rollback.sql > <scratch>/run.sql`
Run: `docker exec -i supabase_db_allergy-detector psql -U postgres -v ON_ERROR_STOP=1 -q < <scratch>/run.sql`
Expected, exit 0, output ending with `ALL CHECKS PASSED`, and for EACH of the two runs:
  - WARNING lines for exactly these fixture ids (plus possibly pre-existing stack rows; list those separately in the PR body): `c0000000-…-000000000003` (not a valid product barcode), `…0008` F (not a valid product barcode), `…0009` G (an in-store code), `…000a` H (an in-store code), `…0004` D1 and `…0005` D2 (the same product barcode as each other), `…0006` E1 and `…0007` E2 (the same product barcode as each other).
  - First NOTICE: `2 seed barcode(s) fixed, 2 blank set to null, 4 rewritten to the canonical form, 8 product(s) to review` (the last two numbers are higher only by stack rows that were not canonical / need review).
  - Second NOTICE: `0 seed barcode(s) fixed, 0 blank set to null, 0 rewritten to the canonical form, <same number> product(s) to review`.
If an assertion fails, fix the migration (and its Task 2 test text if the fix changes it), re-run Task 2 Step 5 and this step, and amend nothing: add a new commit `fix(db): ... (#714)`.

- [ ] **Step 8: Confirm nothing persisted**

Run: `docker exec supabase_db_allergy-detector psql -U postgres -tAc "select count(*) from public.products where id::text like '07140000%'"`
Expected: `0`.

---

### Task 4: full verification, A6, A7, A8, A9

- [ ] **Step 1:** `env -C <repo>/app flutter pub get` → exit 0.
- [ ] **Step 2:** `env -C <repo>/app flutter analyze lib test` → `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app flutter test` → `All tests passed!` (note the total count for the PR body). Golden tests are not touched by this change.
- [ ] **Step 4: A6** — no screen changes, so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` stays as is. Check: `git -C <repo> diff --name-only origin/master...HEAD` lists only `docs/superpowers/plans/2026-12-27-issue-714-backfill-canonical-barcodes.md`, `supabase/seed.sql`, `supabase/schema.sql`, `supabase/migrations/20261228000000_backfill_canonical_barcodes.sql`, `app/test/tool/barcode_backfill_schema_test.dart`.
- [ ] **Step 5: Path check** — `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs supabase app/test/tool` prints nothing.
- [ ] **Step 6: A7 drift check**
  Run: `git -C <repo> fetch origin`
  Run: `git -C <repo> log origin/master..HEAD --oneline`
  Expected: only the plan commit and this plan's commits (`fix(seed)`, `feat(db)`, any `fix(db)`). Any other commit → release the claim (`gh issue edit 714 --repo Maortz/allergy-detector --remove-label agent-in-progress`) and return `STOPPED foreign commits on branch`.
- [ ] **Step 7: A8 push and PR**
  Run: `git -C <repo> push -u origin agent/issue-714-backfill-canonical-barcodes`
  Write the body to `<scratch>/pr-body.md`, then run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-714-backfill-canonical-barcodes --title "fix(db): backfill canonical product barcodes and fix seed.sql barcodes (#714)" --body-file <scratch>/pr-body.md`
  Body sections:
  - `Closes #714`
  - **Changes:** seed.sql base products `72900001..3` → `7290000000015` / `7290000000022` / `7290000000039` (valid EAN-13, not in-store under master's or #731's rule); migration `20261228000000_backfill_canonical_barcodes.sql` (one DO block: old seed rows moved when the new barcode is free; blank → null; canonical rewrite unless another product shares the canonical form; one WARNING per invalid / in-store / shared barcode, NOTICE with counts; deletes nothing, creates nothing, idempotent); `schema.sql` comment on `products.barcode` (an empty database has nothing to backfill); `app/test/tool/barcode_backfill_schema_test.dart`.
  - **Verification:** `flutter analyze lib test` result, `flutter test` total, the Task 3 output (WARNING lines for the fixtures, both NOTICE lines, `ALL CHECKS PASSED`, `0` persisted rows) or why it was skipped; any pre-existing stack rows that were reported.
  - **Deploy note:** not applied to the hosted project. `supabase db push` applies it; on the hosted DB it moves the three demo products to the new barcodes and prints the WARNING list. If #731 (`20261227230000`) is not on the hosted DB yet when this is pushed, #731's push later needs `--include-all`.
  - **Not done:** pending `product_revisions` whose `changes.barcode` was written before #679 are not rewritten; `scripts/import-openfoodfacts.dart` still writes raw barcodes (service role; OFF imports are not used for the release). `moderation_runner_test.dart` keeps `72900001`/`72900003` in its mocked server payloads (not seed data).
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **Step 8: A9**
  Run: `gh issue comment 714 --repo Maortz/allergy-detector --body "Implemented in <PR url>: seed.sql barcodes fixed and migration 20261228000000_backfill_canonical_barcodes.sql rewrites stored barcodes to the canonical form and reports the rest."`
  Run: `gh issue edit 714 --repo Maortz/allergy-detector --remove-label agent-in-progress`
  Return `PR_OPENED <url>`.
