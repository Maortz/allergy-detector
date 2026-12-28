# 8-Digit In-Store Barcodes (RCN-8) Implementation Plan (#700)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An 8-digit barcode that starts with 0 or 2 (a GS1 restricted circulation number, RCN-8) is refused as a product barcode, in the app (`Gtin.isInStore`) and on the server (`public.is_in_store_barcode`), exactly like the 13-digit in-store codes #679 already refuses, while a scanned UPC-E stays accepted.

**Architecture:** The rule lives in one Dart function and one SQL function that mirror each other. `Gtin.isInStore(canonical)` gains an 8-digit branch; `public.is_in_store_barcode` is redefined by a new idempotent migration and the same definition replaces the one in `supabase/schema.sql`. Nothing else changes: every caller (Scan tab, Add Product step 1, `add_product_with_allergens`, `propose_product_correction`) already goes through these two functions, and the Hebrew in-store message and SQLSTATE `BC002` are reused.

**Tech Stack:** Flutter/Dart (`flutter_test`, `mobile_scanner` `Barcode`/`BarcodeFormat`), PostgreSQL (Supabase migrations), Supabase CLI for the scratch stack.

**Spec:** GitHub issue #700 (`gh issue view 700 --repo Maortz/allergy-detector`), building on #679 (`docs/superpowers/plans/2026-12-25-issue-679-barcode-validation.md`, migration `supabase/migrations/20261225150000_validate_product_barcodes.sql`). Screen specs touched: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` §7 item 11 and `search-scan.md` §7.9.

## How master tells a UPC-E from an EAN-8 (read before coding)

- The **scanner format** decides, never the digits. `ScannerService.retailBarcodeOf` (`app/lib/services/scanner_service.dart:105-116`) expands a value only when `barcode.format == BarcodeFormat.upcE` (`Gtin.expandUpcE`), then canonicalises it. A UPC-E therefore always reaches `Gtin.isInStore` as a 13-digit code that starts with `00` or `01` (UPC-E has number system 0 or 1 only), which no in-store prefix (`2`, `02`, `04`) matches. A code read as `BarcodeFormat.ean8` stays 8 digits.
- **Typed** 8-digit input (Add Product field, web manual entry) is read as EAN-8 on master: `Gtin.canonical('04252614')` is null (wrong EAN-8 check digit), so a typed UPC-E is already refused as invalid unless its digits happen to pass the EAN-8 check.
- `isInStore` only ever receives canonical codes, so an 8-digit canonical code is always an EAN-8. The acceptance criteria are consistent on master; no maintainer decision is needed.

## Decisions (copy into the PR body)

1. **The scanner format tells UPC-E from EAN-8.** An 8-digit code reaching `isInStore` is an EAN-8 (UPC-E codes are expanded to 13 digits before). A scanned UPC-E is never refused.
2. **Typed 8-digit numbers are EAN-8, as on master.** A typed number that starts with 0 and passes the EAN-8 check digit is now refused as in-store (`BC002`), where master stored it as an 8-digit EAN-8. A UPC-E's printed digits typed by hand were never accepted reliably (a scan of the same pack yields its 13-digit UPC-A form), so this is not a regression worth a separate path.
3. **Same message and code.** The in-store explanation ("זה ברקוד שהחנות מדפיסה על מוצרים במשקל, …") and `BC002` are reused unchanged, as the issue's Expected Behavior asks ("like `2000000000008`"). Only the doc comment of `BarcodeProblem.inStore` is widened.
4. **GS1 source.** RCN-8 = GS1-8 Prefix 0 or 2, restricted circulation within a company (GS1 General Specifications, GS1 Prefix table and section 2.1.6.1, as cited by Wikipedia "EAN-8"). The web was not reachable while planning; Task 2 Step 0 tries once to confirm it and the PR body records the outcome.
5. **Existing rows are not rewritten** (issue: Out of Scope). The migration only replaces the helper.
6. **No widget tests added.** The Scan tab (`search_scan_screen.dart:293`) and Add Product (`Gtin.problemForAdding`) call the changed function unchanged; unit tests pin the function and the scanner adapter. `search_scan_screen_test.dart` and `add_product_barcode_validation_test.dart` are changed by open PRs #726 and #697.

## Global Constraints

- In-store (refused, `BarcodeProblem.inStore` / SQLSTATE `BC002`): canonical 13 digits starting with `2`, `02` or `04` (unchanged), **or canonical 8 digits starting with `0` or `2`** (new).
- Codes the tests must use (check digits verified): RCN-8 `20000004`, `29000005`; 8 digits starting with 0 `01234565`; normal EAN-8 `72900000`, `96385074`, `10000007`; UPC-E `04252614` → UPC-A `042100005264` → canonical `0042100005264`.
- New migration: `supabase/migrations/20261227230000_refuse_8_digit_in_store_barcodes.sql` (later than open PRs' `20261227100000`, `20261227200000`, `20261227210000`). Idempotent: only `create or replace function` and `revoke`.
- `schema.sql` and the new migration define `is_in_store_barcode` byte-identically (the tests compare the raw statement).
- The helper stays `language sql immutable set search_path = ''`, not `security definer`, with EXECUTE revoked from `public, anon, authenticated` and never granted.
- One shell command per tool call; Flutter commands run in `<repo>/app` (use `env -C <repo>/app ...`). `<repo>` is the repository root; never write an absolute local path into a committed or published text.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

- A scanned UPC-E whose expansion starts with 0 (`04252614` as `BarcodeFormat.upcE`) must still be accepted, not refused as an 8-digit code starting with 0 → pinned in Task 1 (`scanner_service_retail_test.dart`).
- An 8-digit EAN-8 with any other first digit (`72900000`, `96385074`, `10000007`) must still be accepted → pinned in Task 1 (`gtin_test.dart`) and Task 2 Step 7 (scratch checks).
- The same physical code read as EAN-8 by the scanner (`20000004`, `BarcodeFormat.ean8`) must reach the in-store branch as 8 digits → pinned in Task 1 (`scanner_service_retail_test.dart`).
- Whitespace around a typed code (`' 20000004 '`) and a null into the SQL helper must not slip through or crash → pinned in Task 1 (`problemForAdding`) and Task 2 Step 7 (`is_in_store_barcode(null)` is false).
- The 13-digit rule must not regress while the SQL expression is restructured (`2000000000008`, `0200000000011`, `0420000000013` in-store; `7290000066318` not) → pinned in Task 1 (existing tests) and Task 2 Step 7.

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `app/lib/utils/gtin.dart` | Modify | `Gtin.isInStore` gains the 8-digit branch; doc comments of `isInStore` and `BarcodeProblem.inStore` |
| `app/test/unit/utils/gtin_test.dart` | Modify | Unit tests for the four code kinds |
| `app/test/services/scanner_service_retail_test.dart` | Modify | EAN-8 RCN-8 stays 8 digits and is in-store; UPC-E is not |
| `supabase/migrations/20261227230000_refuse_8_digit_in_store_barcodes.sql` | Create | Redefines `public.is_in_store_barcode` |
| `supabase/schema.sql` | Modify (lines 145-146 comment, 190-194 body) | Same definition |
| `app/test/tool/in_store_8_digit_barcodes_schema_test.dart` | Create | Pins the new migration and its parity with `schema.sql` |
| `app/test/tool/barcode_validation_schema_test.dart` | Modify | Compare `schema.sql` with the newest migration defining each #679 function |
| `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` | Modify (line 324) | Rule text |
| `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md` | Modify (line 258) | Rule text |

`docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: **no row changes** (A6). No screen gains or loses UI, copy, art or goldens; the rule text lives in the two per-screen specs above.

---

### Task 1: `Gtin.isInStore` refuses 8-digit codes that start with 0 or 2

**Files:**
- Modify: `app/lib/utils/gtin.dart:7-8` (doc of `BarcodeProblem.inStore`), `app/lib/utils/gtin.dart:68-75` (`isInStore`)
- Test: `app/test/unit/utils/gtin_test.dart`, `app/test/services/scanner_service_retail_test.dart`

**Interfaces:**
- Consumes: `Gtin.canonical`, `Gtin.expandUpcE`, `Gtin.problemForAdding`, `ScannerService.retailBarcodeOf` (all unchanged, on master).
- Produces: `static bool Gtin.isInStore(String canonical)` (same signature), true for canonical 13 digits starting with `2`/`02`/`04` and for canonical 8 digits starting with `0`/`2`.

- [ ] **Step 1: Write the failing unit tests** in `app/test/unit/utils/gtin_test.dart`.

  Inside `group('isInStore', ...)`, after the existing two tests, add:

```dart
    test('an 8-digit code that starts with 0 or 2 is an in-store code '
        '(RCN-8, #700)', () {
      for (final code in ['20000004', '29000005', '01234565']) {
        expect(Gtin.isInStore(code), isTrue, reason: code);
      }
    });

    test('an 8-digit code with another first digit is not (#700)', () {
      for (final code in ['72900000', '96385074', '10000007']) {
        expect(Gtin.isInStore(code), isFalse, reason: code);
      }
    });

    test('a UPC-E is expanded first, so it is not an in-store code (#700)', () {
      final upcA = Gtin.canonical(Gtin.expandUpcE('04252614')!)!;
      expect(upcA, '0042100005264');
      expect(Gtin.isInStore(upcA), isFalse);
    });
```

  In `test('problemForAdding', ...)`, append:

```dart
    expect(Gtin.problemForAdding('20000004'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding(' 20000004 '), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('01234565'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('72900000'), isNull);
    expect(Gtin.problemForAdding('96385074'), isNull);
    expect(Gtin.problemForAdding('0042100005264'), isNull);
    // Typed 8 digits are read as EAN-8: a UPC-E typed by hand fails its check.
    expect(Gtin.problemForAdding('04252614'), BarcodeProblem.invalid);
```

- [ ] **Step 2: Write the failing scanner test** in `app/test/services/scanner_service_retail_test.dart`.

  Add `import 'package:app/utils/gtin.dart';` (keep imports sorted: after `package:app/services/scanner_service.dart`). Inside `group('retailBarcodeOf', ...)`, after `'an in-store code is still a valid barcode'`, add:

```dart
    test('an 8-digit store code read as EAN-8 stays 8 digits and is '
        'in-store; a UPC-E is not (#700)', () {
      final store = read(const [
        Barcode(rawValue: '20000004', format: BarcodeFormat.ean8),
      ]);
      expect(store, '20000004');
      expect(Gtin.isInStore(store!), isTrue);

      final upcE = read(const [
        Barcode(rawValue: '04252614', format: BarcodeFormat.upcE),
      ]);
      expect(upcE, '0042100005264');
      expect(Gtin.isInStore(upcE!), isFalse);
      expect(Gtin.problemForAdding(upcE), isNull);
    });
```

- [ ] **Step 3: Run the unit tests to verify they fail**
  Run: `env -C <repo>/app flutter test test/unit/utils/gtin_test.dart`
  Expected: FAIL in `an 8-digit code that starts with 0 or 2 is an in-store code (RCN-8, #700)` and `problemForAdding` (`20000004` is not in-store on master). The other new tests pass already.

- [ ] **Step 4: Run the scanner test to verify it fails**
  Run: `env -C <repo>/app flutter test test/services/scanner_service_retail_test.dart`
  Expected: FAIL in `an 8-digit store code read as EAN-8 ...` at `Gtin.isInStore(store!)`.

- [ ] **Step 5: Implement `static bool isInStore(String canonical)` in `app/lib/utils/gtin.dart`**
  Body as a `switch (canonical.length)` expression: `13 =>` the existing three `startsWith` checks, `8 =>` `startsWith('0') || startsWith('2')`, `_ => false`. Replace its doc comment with:

```dart
  /// Whether the canonical code [canonical] is an in-store code, a GS1
  /// restricted circulation number another shop or company can reuse for a
  /// different product: 13 digits with prefix 2 (EAN-13) or 02 / 04 (the
  /// UPC-A forms), or 8 digits with prefix 0 or 2 (RCN-8, #700). A scanned
  /// UPC-E never arrives here as 8 digits: `ScannerService.retailBarcodeOf`
  /// expands it to its 13-digit UPC-A form first.
```

  Replace the doc of `BarcodeProblem.inStore` (lines 7-8) with:

```dart
  /// A code a shop or company assigns itself (weighed goods, its own
  /// products): another shop can use the same number for a different product.
```

  Do not change `message`, `serverCode` or anything else in the file.

- [ ] **Step 6: Run the unit tests to verify they pass**
  Run: `env -C <repo>/app flutter test test/unit/utils/gtin_test.dart`
  Expected: PASS (all).

- [ ] **Step 7: Run the scanner test to verify it passes**
  Run: `env -C <repo>/app flutter test test/services/scanner_service_retail_test.dart`
  Expected: PASS (all).

- [ ] **Step 8: Commit**
  Run: `git -C <repo> add app/lib/utils/gtin.dart app/test/unit/utils/gtin_test.dart app/test/services/scanner_service_retail_test.dart`
  Run: `git -C <repo> commit -m "fix(barcode): the app refuses 8-digit store codes that start with 0 or 2 (#700)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: `public.is_in_store_barcode` refuses the same codes

**Files:**
- Create: `supabase/migrations/20261227230000_refuse_8_digit_in_store_barcodes.sql`
- Modify: `supabase/schema.sql:145-146` (comment), `supabase/schema.sql:190-194` (function body)
- Create: `app/test/tool/in_store_8_digit_barcodes_schema_test.dart`
- Modify: `app/test/tool/barcode_validation_schema_test.dart`

**Interfaces:**
- Consumes: `parseDeclarations(String sql)` from `app/tool/schema_parity.dart` (imported as `'../../tool/schema_parity.dart'`); `Gtin.isInStore` (Task 1).
- Produces: SQL `public.is_in_store_barcode(p_canonical text) returns boolean`, same signature, grants and attributes; used unchanged by `add_product_with_allergens` and `propose_product_correction`.

- [ ] **Step 0: Try once to confirm the GS1 rule (non-blocking).**
  WebFetch `https://en.wikipedia.org/wiki/EAN-8` with the prompt "Which first digits of an EAN-8 are restricted circulation numbers (RCN-8), and which GS1 General Specifications section is cited?". Expected: prefixes 0 and 2, section 2.1.6.1. If the fetch fails or says otherwise, do not change the rule; record the result in the PR body under Decisions (if it contradicts 0/2, STOP and report instead of opening the PR).

- [ ] **Step 1: Write the failing schema test** `app/test/tool/in_store_8_digit_barcodes_schema_test.dart`.

  Header comment: `// Issue #700: 8-digit store codes (RCN-8) are refused like the 13-digit ones.` plus two lines saying the parity script compares only object names, so the body, grants and rule text are pinned here and behaviour is checked on a scratch stack (PR body). Copy `_read`, `_code` and `_function` verbatim from `barcode_validation_schema_test.dart` (lines 21-38). Constants:

```dart
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261227230000_refuse_8_digit_in_store_barcodes.sql';
const _name = 'is_in_store_barcode';
```

  Tests (`setUpAll` reads both files into `late final String schema, migration`):

```dart
  test('the migration declares only is_in_store_barcode', () {
    expect(parseDeclarations(migration), {'function|$_name'});
  });

  test('schema.sql defines is_in_store_barcode as the migration does', () {
    expect(_function(schema, _name), _function(migration, _name));
  });

  test('the migration is idempotent', () {
    final code = _code(migration);
    expect(code, isNot(contains('create table')));
    expect(RegExp(r'create function ').hasMatch(code), isFalse);
    expect(code, isNot(contains('drop ')));
  });

  test('the helper stays internal, immutable and pins an empty search_path',
      () {
    for (final sql in [schema, migration]) {
      final fn = _code(_function(sql, _name));
      expect(fn, contains("language sql immutable set search_path = ''"));
      expect(fn, isNot(contains('security definer')));
      final code = _code(sql);
      expect(
        code,
        contains('revoke execute on function public.$_name(text) '
            'from public, anon, authenticated;'),
      );
      expect(code, isNot(contains('grant execute on function public.$_name(')));
    }
  });

  test('is_in_store_barcode covers the 13-digit and the 8-digit prefixes', () {
    final fn = _code(_function(migration, _name));
    expect(
      fn,
      contains("(length(p_canonical) = 13 and (left(p_canonical, 1) = '2' "
          "or left(p_canonical, 2) in ('02', '04')))"),
    );
    expect(
      fn,
      contains("or (length(p_canonical) = 8 "
          "and left(p_canonical, 1) in ('0', '2'))"),
    );
  });

  test('the app rule agrees on the issue codes', () {
    // The same codes are asserted against the SQL function on the scratch
    // stack (PR body).
    const expected = {
      '20000004': true,
      '01234565': true,
      '72900000': false,
      '0042100005264': false, // UPC-E 04252614, expanded
      '2000000000008': true,
    };
    for (final MapEntry(key: code, value: inStore) in expected.entries) {
      expect(Gtin.isInStore(code), inStore, reason: code);
    }
  });
```

  Imports: `dart:io`, `package:app/utils/gtin.dart`, `package:flutter_test/flutter_test.dart`, `'../../tool/schema_parity.dart'`.

- [ ] **Step 2: Run it to verify it fails**
  Run: `env -C <repo>/app flutter test test/tool/in_store_8_digit_barcodes_schema_test.dart`
  Expected: FAIL (`PathNotFoundException` for the migration file).

- [ ] **Step 3: Create the migration** `supabase/migrations/20261227230000_refuse_8_digit_in_store_barcodes.sql`.
  Header comment (plain `--` lines): `Issue #700: 8-digit store codes are refused like the 13-digit ones.`; an 8-digit code that starts with 0 or 2 (RCN-8, GS1 General Specifications 2.1.6.1) is a number a company assigns for use inside it, so another shop can use it for a different product; `is_in_store_barcode` (migration `20261225150000_validate_product_barcodes.sql`, #679) now covers it, so `add_product_with_allergens` and `propose_product_correction` refuse it with `BC002`; a scanned UPC-E reaches the server already expanded to its 13-digit UPC-A form (`00…`/`01…`), so it stays accepted; existing rows are not rewritten; idempotent: a create or replace and a revoke; kept in sync with `supabase/schema.sql` and the app's `Gtin.isInStore` (`app/lib/utils/gtin.dart`). Then exactly:

```sql
create or replace function public.is_in_store_barcode(p_canonical text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce(
    (length(p_canonical) = 13
      and (left(p_canonical, 1) = '2' or left(p_canonical, 2) in ('02', '04')))
    or (length(p_canonical) = 8 and left(p_canonical, 1) in ('0', '2')),
    false
  );
$$;

revoke execute on function public.is_in_store_barcode(text) from public, anon, authenticated;
```

- [ ] **Step 4: Update `supabase/schema.sql`.**
  - Replace lines 191-192 (the `length(p_canonical) = 13` / `and (left(...` pair) with the three expression lines of the migration above, so the `create or replace function public.is_in_store_barcode( ... $$;` statement is byte-identical to the migration's. Touch nothing from line 196 on (open PR #726 inserts after line 198).
  - After line 146 (`-- Migration: supabase/migrations/20261225150000_validate_product_barcodes.sql (issue #679).`) insert one line: `-- is_in_store_barcode also refuses 8-digit codes that start with 0 or 2 (RCN-8): supabase/migrations/20261227230000_refuse_8_digit_in_store_barcodes.sql (issue #700).`

- [ ] **Step 5: Run the new schema test to verify it passes**
  Run: `env -C <repo>/app flutter test test/tool/in_store_8_digit_barcodes_schema_test.dart`
  Expected: PASS (all six).

- [ ] **Step 6: Point the #679 parity test at the newest definition.**
  Run first: `env -C <repo>/app flutter test test/tool/barcode_validation_schema_test.dart`
  Expected: FAIL in `schema.sql and the migration define each function identically` (reason `is_in_store_barcode`).
  In `app/test/tool/barcode_validation_schema_test.dart`: add `const _migrationsDir = '../supabase/migrations';` and a `String _latestDefinition(String name)` helper copied verbatim from `verification_functions_schema_test.dart:25-39` (its doc comment says a later migration, e.g. #700's in-store rule, may redefine a #679 function). Rename the test to `'schema.sql defines each function as the newest migration that defines it'` and compare `_function(schema, name)` with `_latestDefinition(name)`. Leave every other test unchanged (they pin the #679 migration's own text, which does not change). Update the file's header comment line "schema.sql and the #679 migration define the same two internal helpers" to add "(#700 redefines is_in_store_barcode)".
  Run: `env -C <repo>/app flutter test test/tool/barcode_validation_schema_test.dart`
  Expected: PASS.

- [ ] **Step 7: Run the neighbouring schema tests** (one per call, from `<repo>/app` via `env -C`):
  `flutter test test/tool/verification_functions_schema_test.dart`, `flutter test test/tool/schema_parity_test.dart`, `flutter test test/tool/security_definer_grants_test.dart`, `flutter test test/tool/add_product_pending_review_rpc_test.dart`.
  Expected: all PASS.

- [ ] **Step 8: Scratch stack: migrate, parity, idempotency, behaviour.** Never touch a shared stack; stop only what you start.
  1. Run: `mktemp -d` → call the printed directory `<scratch>`.
  2. Run: `cp -r <repo>/supabase <scratch>/supabase`
  3. Run: `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-issue700"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 56\2/' <scratch>/supabase/config.toml`
  4. Run (from `<repo>`): `env -C <repo> SUPABASE_WORKDIR=<scratch> E2E_ENV_FILE=<scratch>/e2e.env.json scripts/e2e/supabase-up.sh`
     Expected: exit 0 (every migration, the new one included, applied by `db reset`, seed loaded). If the stack cannot start (no Docker, port clash, timeout), skip to sub-step 9 and write in the PR body that parity and behaviour were checked host-side only (Steps 5-7), with the error line.
  5. Run: `env -C <repo> SUPABASE_WORKDIR=<scratch> scripts/e2e/check-schema-parity.sh`
     Expected: exit 0.
  6. Idempotency, run twice: `docker exec -i supabase_db_allergy-detector-issue700 psql -U postgres -v ON_ERROR_STOP=1 -q -f - < <repo>/supabase/migrations/20261227230000_refuse_8_digit_in_store_barcodes.sql`
     Expected: exit 0 both times.
  7. Write `<scratch>/checks.sql` with exactly:

```sql
begin;
do $$
begin
  assert public.is_in_store_barcode('20000004'), 'rcn8 20000004';
  assert public.is_in_store_barcode('29000005'), 'rcn8 29000005';
  assert public.is_in_store_barcode('01234565'), 'rcn8 starts with 0';
  assert not public.is_in_store_barcode('72900000'), 'ean8 729';
  assert not public.is_in_store_barcode('96385074'), 'ean8 963';
  assert not public.is_in_store_barcode('10000007'), 'ean8 1';
  assert not public.is_in_store_barcode(public.canonical_barcode('042100005264')), 'upc-e expanded';
  assert public.is_in_store_barcode('2000000000008'), 'rcn13 2';
  assert public.is_in_store_barcode('0200000000011'), 'rcn13 02';
  assert public.is_in_store_barcode('0420000000013'), 'rcn13 04';
  assert not public.is_in_store_barcode('7290000066318'), 'ean13';
  assert not public.is_in_store_barcode(null), 'null';
  assert public.canonical_barcode(' 20000004 ') = '20000004', 'canonical rcn8';
end;
$$;
select set_config('request.jwt.claims', '{"sub":"e2e00000-0000-4000-8004-000000000700","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'e2e00000-0000-4000-8004-000000000700', true);
insert into auth.users (id, instance_id, aud, role, email)
values ('e2e00000-0000-4000-8004-000000000700', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'rcn8-check@example.test');
do $$
declare
  v_id uuid;
  v_code text;
begin
  begin
    perform public.add_product_with_allergens('x', '20000004');
    raise exception 'expected BC002 for 20000004';
  exception when sqlstate 'BC002' then null;
  end;
  begin
    perform public.add_product_with_allergens('x', '01234565');
    raise exception 'expected BC002 for 01234565';
  exception when sqlstate 'BC002' then null;
  end;
  select id, barcode into v_id, v_code from public.add_product_with_allergens('בדיקת EAN-8', '72900000');
  assert v_code = '72900000', 'ean8 stored';
  select barcode into v_code from public.add_product_with_allergens('בדיקת UPC-E', '042100005264');
  assert v_code = '0042100005264', 'upc-e form stored';
  begin
    perform public.propose_product_correction(v_id, '{"barcode":"20000004"}'::jsonb);
    raise exception 'expected BC002 correction';
  exception when sqlstate 'BC002' then null;
  end;
end;
$$;
select 'ALL CHECKS PASSED';
rollback;
```

  8. Run: `docker exec -i supabase_db_allergy-detector-issue700 psql -U postgres -v ON_ERROR_STOP=1 -q -f - < <scratch>/checks.sql`
     Expected: prints `ALL CHECKS PASSED`, exit 0. If an assertion fails, fix the code (not the check) and repeat from sub-step 6.
  9. Run: `supabase --workdir <scratch> stop --no-backup` (only if sub-step 4 started it). Then `rm -rf <scratch>`.

- [ ] **Step 9: Commit**
  Run: `git -C <repo> add supabase/migrations/20261227230000_refuse_8_digit_in_store_barcodes.sql supabase/schema.sql app/test/tool/in_store_8_digit_barcodes_schema_test.dart app/test/tool/barcode_validation_schema_test.dart`
  Run: `git -C <repo> commit -m "fix(db): is_in_store_barcode refuses 8-digit store codes that start with 0 or 2 (#700)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Spec text and full verification

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md:324`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md:258`

- [ ] **Step 1: Update the rule text.**
  - `add-product-step-1-barcode.md` line 324: replace `and not a shop's in-store code (13 digits starting with 2, 02 or 04).` with `and not a shop's in-store code (13 digits starting with 2, 02 or 04, or 8 digits starting with 0 or 2, #700).` and append at the end of the item: ` A scanned UPC-E is expanded to its UPC-A first, so it is never an 8-digit in-store code; a typed 8-digit number is read as EAN-8.`
  - `search-scan.md` line 258: replace `A shop's in-store code (13 digits starting with 2, 02 or 04) is not looked up` with `A shop's in-store code (13 digits starting with 2, 02 or 04, or 8 digits starting with 0 or 2, #700) is not looked up`. Change nothing else on that line or around it.

- [ ] **Step 2: Dependencies.** Run: `env -C <repo>/app flutter pub get` → exit 0.
- [ ] **Step 3: Analyze.** Run: `env -C <repo>/app flutter analyze lib test` → `No issues found!`
- [ ] **Step 4: All tests.** Run: `env -C <repo>/app flutter test` → `All tests passed!` (goldens untouched; if a golden-tagged test fails only because of the host, rerun with `--exclude-tags golden` as CI does and say so in the PR body).
- [ ] **Step 5: No local paths in docs.** Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` → prints nothing.
- [ ] **Step 6: Commit**
  Run: `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md`
  Run: `git -C <repo> commit -m "docs(specs): in-store codes include 8-digit codes that start with 0 or 2 (#700)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### A6: Screen index

`docs/superpowers/specs/2026-05-19-stitch-screens/index.md` — **no rows change**. No screen's UI, copy, Stitch art or golden changes; the Scan tab and Add Product step 1 show the existing in-store explanation for more codes. Say so in the PR body.

### A7: Drift check

- [ ] Run: `git -C <repo> fetch origin`
- [ ] Run: `git -C <repo> log origin/master..HEAD --oneline`
  Expected: only this branch's commits (the plan commit plus Tasks 1-3). Any foreign commit → STOP and report (`STOPPED foreign commits on branch`), do not push.

### A8: Push and open the PR

- [ ] Run: `git -C <repo> push -u origin agent/issue-700-rcn8-in-store-barcodes`
- [ ] Write the PR body to a file from `mktemp` (outside the repo) with: `Closes #700`; **Summary** (app `Gtin.isInStore` and server `is_in_store_barcode` refuse 8-digit codes that start with 0 or 2 with the existing in-store explanation / `BC002`; scanned UPC-E unaffected; new migration `20261227230000_refuse_8_digit_in_store_barcodes.sql`); **Decisions** (the six from this plan, plus the Task 2 Step 0 outcome); **Results** (analyze, test counts, the schema tests, scratch-stack parity / idempotency / `ALL CHECKS PASSED`, or why the stack could not run); **Risks** (below); **Screen index**: no rows change; last line exactly `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- [ ] Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-700-rcn8-in-store-barcodes --title "fix(barcode): 8-digit store codes (RCN-8) are refused as product barcodes (#700)" --body-file <body file>`

### A9: Hand back the issue

- [ ] Run: `gh issue comment 700 --repo Maortz/allergy-detector --body "Implemented in <PR URL>."`
- [ ] Run: `gh issue edit 700 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] Run: `git -C <repo> checkout master`

## Risks (copy into the PR body)

- **#726** (search by brand/barcode) inserts a function after `supabase/schema.sql` line 198 and a bullet after `search-scan.md` line 258. This PR adds a comment line after schema line 146 and rewrites the function body (old lines 191-192), with no overlap and line 258 of `search-scan.md` (adjacent: a textual conflict is possible; resolve by keeping both lines). #726 also adds the phrase "13 digits starting with 2, 02 or 04" to `active-search-results.md`; whichever PR merges second should extend it with "or 8 digits starting with 0 or 2".
- **#697, #727, #728** edit `schema.sql` far from lines 145-198 and use older migration timestamps (`20261225170000`, `20261227200000`, `20261227210000`); `20261227230000` sorts after all of them.
- Products already stored with an 8-digit code starting with 0 or 2 keep it (Out of Scope); a later correction that resends that barcode would be refused with `BC002`. The app does not call `propose_product_correction` yet.
