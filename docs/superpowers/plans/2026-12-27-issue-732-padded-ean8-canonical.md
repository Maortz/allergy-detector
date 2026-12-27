# Zero-Padded EAN-8 Canonical Form Implementation Plan (#732)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A 12-, 13- or 14-digit code that is an EAN-8 padded with leading zeros (`0000020000004`, `00000020000004`, `000020000004`) canonicalises to its 8 digits, in the app (`Gtin.canonical`) and on the server (`public.canonical_barcode`), so a padded RCN-8 is refused as in-store (#700's rule) and a padded normal EAN-8 (`0000072900000`) is the same product as `72900000`.

**Architecture:** The fix is in the canonical form, not in the in-store check (the issue offers both; this one also closes the "same EAN-8 stored as two products" gap). After the existing 12 -> 13 and 14 -> 13 steps, a 13-digit form that starts with `00000` returns its last 8 digits. GS1 keeps every 13-digit code that starts with `00000` for GTIN-8 (prefixes `0000001`-`0000099`, "unused to avoid collision with GTIN-8") or for company restricted circulation numbers (`0000000`), so no real GTIN-12/13 is folded wrongly. Padding zeros do not change the GS1 weighted sum, so the 8-digit result keeps a valid check digit. `Gtin.isInStore` / `public.is_in_store_barcode` are unchanged: they already refuse an 8-digit code starting with 0 or 2. `public.canonical_barcode` is redefined by a new idempotent migration, and `supabase/schema.sql` carries the byte-identical statement.

**Tech Stack:** Flutter/Dart (`flutter_test`, `mobile_scanner` `Barcode`), PostgreSQL (Supabase migrations), Supabase CLI for the scratch stack.

**Spec:** GitHub issue #732 (`gh issue view 732 --repo Maortz/allergy-detector`), a review spin-off of PR #731 (#700, plan `docs/superpowers/plans/2026-12-27-issue-700-rcn8-in-store-barcodes.md`), building on #679 (migration `supabase/migrations/20261225150000_validate_product_barcodes.sql`). Screen spec text touched: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` §7 item 11.

**Branch:** `agent/issue-732-padded-ean8-canonical` is already created from `origin/master` (5035d1f) and holds this plan as its first commit (the planner commits it). Execution starts at Task 1.

## Decisions (copy into the PR body)

1. **Canonical form, not the in-store check.** `canonical` folds a padded EAN-8 to 8 digits, so `isInStore` sees the RCN-8 and lookups, duplicate checks and the `products.barcode` unique constraint see one form per EAN-8.
2. **Rule:** after the 12/14 -> 13 step, a 13-digit form starting with `00000` becomes its last 8 digits. A 13-digit form starting with `0000` followed by a non-zero digit (`0000100000009`) stays 13 digits.
3. **`0000000000000` becomes `00000000`** (an in-store code: 8 digits starting with 0). GS1 prefix `0000000` is a company restricted circulation number anyway. The existing unit test that pinned the 13-digit form is updated, and the Scan-tab widget test that used it as "an unknown product" now uses `7290000000091` (valid, unknown), keeping its meaning.
4. **UPC-E:** a scanned UPC-E whose UPC-A starts with `0000` (UPC-E `0000xxxC`-style codes) now canonicalises to 8 digits too. GS1 never assigns that range to GTIN-12 (same collision rule), so no real product changes. `04252614` -> `0042100005264` is unchanged and still accepted.
5. **Stored rows are not rewritten.** The migration only replaces `canonical_barcode`. A row stored before this change in padded form (13-digit `00000...`) keeps it and is no longer found by a lookup (which now asks for the 8 digits). The hosted DB is not seeded and OFF imports are not used, so none is expected; PR #735's backfill (#714) runs at `20261228000000`, before this migration, so it does not fold them either. Re-canonicalising stored rows is #714's territory and is left out (issue scope: helpers + migration + schema.sql + tests). The PR body gives the one query that finds such rows.
6. **Same message and code:** a padded RCN-8 gets the existing in-store explanation and `BC002`; no copy changes.
7. **No widget tests added:** the Scan tab, Add Product step 1, `ProductService.searchProduct` and `DuplicateBarcodeChecker` call `Gtin.canonical` unchanged; unit tests pin the function and the scanner adapter.

## Global Constraints

- Canonical rule (Dart and SQL, identical): trimmed, digits only, length 8/12/13/14, valid GS1 check digit; 12 digits -> `'0' + code`; 14 digits starting with `0` -> drop it; then a 13-digit form starting with `00000` -> its last 8 digits (`substring(5)` / `substr(v_code, 6)`); otherwise unchanged.
- Codes the tests must use (check digits verified): padded RCN-8 `0000020000004` (13), `00000020000004` (14), `000020000004` (12) -> `20000004`; padded EAN-8 `0000072900000` (13), `00000072900000` (14) -> `72900000`; `0000096385074` -> `96385074`; `0000000000000` -> `00000000`; four zeros only `0000100000009` -> unchanged; padded wrong check `0000072900001` -> null; unknown valid EAN-13 `7290000000091`.
- New migration: `supabase/migrations/20261228100000_canonical_padded_ean8_barcodes.sql`. Later than master's newest (`20261227230000`) and every open PR's (#726 `20261227100000`, #728 `20261227210000`, #735 `20261228000000`). Idempotent: only `create or replace function` and `revoke`.
- `schema.sql` and the new migration define `canonical_barcode` byte-identically (the tests compare the raw statement, comments inside `$$` included).
- The helper stays `language plpgsql immutable set search_path = ''`, not `security definer`, EXECUTE revoked from `public, anon, authenticated` and never granted.
- Staff-level standards: business logic stays in `app/lib/utils/gtin.dart` (no widget changes); idiomatic Dart (doc comments on public members, `const` where possible); no UI change, so no theme tokens or Hebrew copy change; the app stays Hebrew RTL-first.
- One shell command per tool call, no `&&` chaining. Flutter commands run in `<repo>/app` via `env -C <repo>/app ...`. `<repo>` is the repository root; never write an absolute local path into a committed or published text.
- Commit footer (every commit): `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`.

## Review Focus

- A 13-digit GTIN that starts with `0000` but not `00000` must keep its 13 digits (`0000100000009`) -> pinned in Task 1 (`gtin_test.dart`) and Task 2 Step 8 (scratch checks).
- A padded code with a wrong check digit (`0000072900001`) must still be invalid, not folded into a valid-looking 8-digit code -> pinned in Task 1 and Task 2 Step 8.
- A padded RCN-8 read by the camera as EAN-13 / UPC-A must reach the in-store branch as 8 digits -> pinned in Task 1 (`scanner_service_retail_test.dart`).
- The existing UPC-E path (`04252614` as `BarcodeFormat.upcE` -> `0042100005264`, accepted) must not regress -> existing tests in `gtin_test.dart` and `scanner_service_retail_test.dart`, re-run in Task 1.
- The same EAN-8 typed in two forms must hit the unique constraint on the server (one product) -> pinned in Task 2 Step 8 (`23505` on the second add).

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `app/lib/utils/gtin.dart` | Modify (`canonical` lines 44-63, `isInStore` doc lines 68-73) | Fold a padded EAN-8 to 8 digits; doc comments |
| `app/test/unit/utils/gtin_test.dart` | Modify | Unit tests for the issue codes; line 18 expectation |
| `app/test/services/scanner_service_retail_test.dart` | Modify | A padded RCN-8 scanned as EAN-13 is 8 digits and in-store |
| `app/test/widgets/screens/search_scan_screen_test.dart` | Modify (line 721) | "Unknown product" scan uses `7290000000091` instead of `0000000000000` |
| `supabase/migrations/20261228100000_canonical_padded_ean8_barcodes.sql` | Create | Redefines `public.canonical_barcode` |
| `supabase/schema.sql` | Modify (comment after line 147, body lines 175-181) | Same definition |
| `app/test/tool/padded_ean8_barcodes_schema_test.dart` | Create | Pins the migration, parity with `schema.sql`, the rule text |
| `app/test/tool/barcode_validation_schema_test.dart` | Modify (header comment lines 3-5 only) | Mention #732 redefines `canonical_barcode` |
| `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` | Modify (line 324) | Rule text |

`docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: **no row changes** (A6). `search-scan.md` line 258 is **not** edited: its rule text ("8 digits starting with 0 or 2") stays true, and open PR #726 inserts a line directly after it (a textual conflict for no gain).

---

### Task 1: `Gtin.canonical` folds a zero-padded EAN-8 to 8 digits

**Files:**
- Modify: `app/lib/utils/gtin.dart:44-63` (`canonical` and its doc), `app/lib/utils/gtin.dart:68-73` (`isInStore` doc)
- Test: `app/test/unit/utils/gtin_test.dart`, `app/test/services/scanner_service_retail_test.dart`, `app/test/widgets/screens/search_scan_screen_test.dart`

**Interfaces:**
- Consumes: `Gtin.checkDigit`, `Gtin.isInStore`, `Gtin.problemForAdding`, `Gtin.expandUpcE`, `ScannerService.retailBarcodeOf` (all on master, signatures unchanged).
- Produces: `static String? Gtin.canonical(String raw)` (same signature) returning 8 digits for a padded EAN-8. Task 2's SQL mirrors it.

- [ ] **Step 1: Write the failing unit tests** in `app/test/unit/utils/gtin_test.dart`.

  Line 18: change `expect(Gtin.canonical('0000000000000'), '0000000000000');` to `expect(Gtin.canonical('0000000000000'), '00000000');`.

  Inside `group('canonical', ...)`, after `'anything that is not digits is null'`, add:

```dart
    test('a zero-padded EAN-8 is its 8 digits (#732)', () {
      const expected = {
        '0000020000004': '20000004', // 13 digits
        '00000020000004': '20000004', // 14 digits
        '000020000004': '20000004', // 12 digits (UPC-A form)
        '0000072900000': '72900000',
        '00000072900000': '72900000',
        '0000096385074': '96385074',
      };
      for (final MapEntry(key: code, value: canonical) in expected.entries) {
        expect(Gtin.canonical(code), canonical, reason: code);
      }
    });

    test('only five leading zeros mark a padded EAN-8 (#732)', () {
      expect(Gtin.canonical('0000100000009'), '0000100000009');
      expect(Gtin.canonical('0042100005264'), '0042100005264');
    });

    test('a padded EAN-8 with a wrong check digit is null (#732)', () {
      expect(Gtin.canonical('0000072900001'), isNull);
    });
```

  In `test('problemForAdding', ...)`, before the `// Typed 8 digits ...` comment, add:

```dart
    // A zero-padded RCN-8 is still a store code; a padded EAN-8 is not (#732).
    expect(Gtin.problemForAdding('0000020000004'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('00000020000004'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('000020000004'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('0000072900000'), isNull);
```

- [ ] **Step 2: Write the failing scanner test** in `app/test/services/scanner_service_retail_test.dart`, inside `group('retailBarcodeOf', ...)` after the #700 test:

```dart
    test('a zero-padded RCN-8 read as EAN-13 is its 8 digits and in-store '
        '(#732)', () {
      final store = read(const [
        Barcode(rawValue: '0000020000004', format: BarcodeFormat.ean13),
      ]);
      expect(store, '20000004');
      expect(Gtin.isInStore(store!), isTrue);
    });
```

- [ ] **Step 3: Run the tests to verify they fail**
  Run: `env -C <repo>/app flutter test test/unit/utils/gtin_test.dart`
  Expected: FAIL (`a zero-padded EAN-8 is its 8 digits`, line 18, `problemForAdding`; the four-zeros and wrong-check tests already pass).
  Run: `env -C <repo>/app flutter test test/services/scanner_service_retail_test.dart`
  Expected: FAIL (`Expected: '20000004' Actual: '0000020000004'`).

- [ ] **Step 4: Implement in `app/lib/utils/gtin.dart`.**
  - In `canonical`, replace the two `return` lines after the check-digit test (lines 60-62) so the 12/14 -> 13 result goes into a local (`final form = ...` via `if`/`else` or a switch on `code.length`), then: `if (form.length == 13 && form.startsWith(_gtin8Padding)) return form.substring(_gtin8Padding.length);` and `return form;`.
  - Add `static const String _gtin8Padding = '00000';` next to `_zero`, with a one-line doc: GS1 keeps 13-digit codes that start with these zeros for GTIN-8 (and company RCNs), so they are an EAN-8 padded with zeros.
  - Doc of `canonical`: replace the last sentence `EAN-8 and EAN-13 stay as they are.` with `An EAN-8 padded with zeros (a 13-digit form that starts with 00000, a range GS1 keeps for GTIN-8) is its 8 digits (#732), so a padded store code is still an in-store code. EAN-8 and other EAN-13 codes stay as they are.`
  - Doc of `isInStore`: replace `A scanned UPC-E never arrives here as 8 digits: \`ScannerService.retailBarcodeOf\` expands it to its 13-digit UPC-A form first.` with `A scanned UPC-E is expanded to its UPC-A first (\`ScannerService.retailBarcodeOf\`), so it arrives as 13 digits unless its UPC-A starts with 0000, a range GS1 never assigns to GTIN-12.`

- [ ] **Step 5: Fix the Scan-tab test that used `0000000000000` as an unknown product.**
  `app/test/widgets/screens/search_scan_screen_test.dart` line 721: `barcodes: [Barcode(rawValue: '0000000000000')],` -> `barcodes: [Barcode(rawValue: '7290000000091')],`. (With Task 1 it is an in-store code and would skip the lookup the test is about.) Change nothing else in the file.

- [ ] **Step 6: Run the tests to verify they pass** (one command per call)
  Run: `env -C <repo>/app flutter test test/unit/utils/gtin_test.dart` -> PASS (all)
  Run: `env -C <repo>/app flutter test test/services/scanner_service_retail_test.dart` -> PASS (all)
  Run: `env -C <repo>/app flutter test test/widgets/screens/search_scan_screen_test.dart` -> PASS (all)
  Run: `env -C <repo>/app flutter test test/e2e_fixtures` -> PASS (fixture barcodes stay canonical)

- [ ] **Step 7: Commit**
  Run: `git -C <repo> add app/lib/utils/gtin.dart app/test/unit/utils/gtin_test.dart app/test/services/scanner_service_retail_test.dart app/test/widgets/screens/search_scan_screen_test.dart`
  Run: `git -C <repo> commit -m "fix(barcode): a zero-padded EAN-8 is canonicalised to its 8 digits (#732)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 2: `public.canonical_barcode` folds the same codes

**Files:**
- Create: `supabase/migrations/20261228100000_canonical_padded_ean8_barcodes.sql`
- Modify: `supabase/schema.sql:147` (add one comment line after it), `supabase/schema.sql:175-181` (function tail)
- Create: `app/test/tool/padded_ean8_barcodes_schema_test.dart`
- Modify: `app/test/tool/barcode_validation_schema_test.dart:3-5` (header comment)

**Interfaces:**
- Consumes: `parseDeclarations(String sql)` from `app/tool/schema_parity.dart` (import `'../../tool/schema_parity.dart'`); `Gtin.canonical`, `Gtin.problemForAdding` (Task 1).
- Produces: SQL `public.canonical_barcode(p_barcode text) returns text`, same signature, attributes and grants; used unchanged by `add_product_with_allergens`, `propose_product_correction` and PR #735's backfill.

- [ ] **Step 1: Write the failing schema test** `app/test/tool/padded_ean8_barcodes_schema_test.dart`.

  Model it on `app/test/tool/in_store_8_digit_barcodes_schema_test.dart` (same imports, copy `_read`, `_code`, `_function` verbatim from its lines 19-36). Header comment: `// Issue #732: a zero-padded EAN-8 is canonicalised to its 8 digits.` plus the same two lines about the parity script and the scratch stack. Constants:

```dart
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261228100000_canonical_padded_ean8_barcodes.sql';
const _name = 'canonical_barcode';
```

  Tests (`setUpAll` reads both files into `late final String schema, migration`):
  - `'the migration declares only canonical_barcode'`: `expect(parseDeclarations(migration), {'function|$_name'});`
  - `'schema.sql defines canonical_barcode as the migration does'`: `expect(_function(schema, _name), _function(migration, _name));`
  - `'the migration is idempotent'`: identical to the #700 test's three expectations.
  - `'the helper stays internal, immutable and pins an empty search_path'`: as the #700 test, but `expect(fn, contains("language plpgsql immutable set search_path = ''"));`.
  - `'canonical_barcode folds a 13-digit form that starts with 00000 to 8 digits'`:

```dart
    final fn = _code(_function(migration, _name));
    expect(fn, contains('if v_len not in (8, 12, 13, 14) then return null;'));
    expect(fn, contains('case when i % 2 = 1 then 3 else 1 end'));
    expect(fn, contains("if v_len = 12 then v_code := '0' || v_code;"));
    expect(
      fn,
      contains("elsif v_len = 14 and left(v_code, 1) = '0' then "
          'v_code := substr(v_code, 2); end if;'),
    );
    expect(
      fn,
      contains("if length(v_code) = 13 and left(v_code, 5) = '00000' then "
          'return substr(v_code, 6); end if; return v_code;'),
    );
```

  - `'the app rule agrees on the issue codes'` (comment: the same codes are asserted against the SQL function on the scratch stack, PR body):

```dart
    const expected = {
      '0000020000004': '20000004',
      '00000020000004': '20000004',
      '0000072900000': '72900000',
      '0000100000009': '0000100000009',
      '042100005264': '0042100005264',
      '09520428000037': '9520428000037',
    };
    for (final MapEntry(key: code, value: canonical) in expected.entries) {
      expect(Gtin.canonical(code), canonical, reason: code);
    }
    expect(Gtin.problemForAdding('0000020000004'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('00000020000004'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('0000072900000'), isNull);
```

- [ ] **Step 2: Run it to verify it fails**
  Run: `env -C <repo>/app flutter test test/tool/padded_ean8_barcodes_schema_test.dart`
  Expected: FAIL (`PathNotFoundException` for the migration file).

- [ ] **Step 3: Create the migration** `supabase/migrations/20261228100000_canonical_padded_ean8_barcodes.sql`.
  Header comment (ASCII only): `-- Issue #732: a zero-padded EAN-8 is canonicalised to its 8 digits.` then a short paragraph: a 12/13/14-digit code that is an EAN-8 padded with zeros (13-digit form starting with 00000, a range GS1 keeps for GTIN-8) has the same check digit as the EAN-8, so canonical_barcode now returns the 8 digits; is_in_store_barcode (#700) then refuses a padded RCN-8 (0000020000004) with BC002, and a padded EAN-8 is the same product as the 8-digit code. Existing rows are not rewritten. Idempotent: a create or replace and a revoke. Kept in sync with supabase/schema.sql and the app's Gtin.canonical (app/lib/utils/gtin.dart).
  Body: the statement below, then a blank line, then `revoke execute on function public.canonical_barcode(text) from public, anon, authenticated;`

```sql
create or replace function public.canonical_barcode(p_barcode text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_code text := btrim(p_barcode);
  v_len integer;
  v_sum integer := 0;
  i integer;
begin
  if v_code is null or v_code !~ '^[0-9]+$' then
    return null;
  end if;
  v_len := length(v_code);
  if v_len not in (8, 12, 13, 14) then
    return null;
  end if;
  -- GS1 check digit: from the digit left of the check digit, weights 3, 1, 3, ...
  for i in 1 .. v_len - 1 loop
    v_sum := v_sum
      + substr(v_code, v_len - i, 1)::integer * case when i % 2 = 1 then 3 else 1 end;
  end loop;
  if (10 - v_sum % 10) % 10 <> substr(v_code, v_len, 1)::integer then
    return null;
  end if;
  if v_len = 12 then
    v_code := '0' || v_code;
  elsif v_len = 14 and left(v_code, 1) = '0' then
    v_code := substr(v_code, 2);
  end if;
  -- A 13-digit form that starts with 00000 is an EAN-8 padded with zeros (GS1 keeps that range for GTIN-8): keep its 8 digits (issue #732).
  if length(v_code) = 13 and left(v_code, 5) = '00000' then
    return substr(v_code, 6);
  end if;
  return v_code;
end;
$$;
```

- [ ] **Step 4: Update `supabase/schema.sql`.**
  - After line 147 add: `-- canonical_barcode also turns an EAN-8 padded with zeros (13-digit form starting with 00000) into its 8 digits: supabase/migrations/20261228100000_canonical_padded_ean8_barcodes.sql (issue #732).`
  - Replace the `create or replace function public.canonical_barcode ... $$;` statement (lines 148-183) with the Step 3 statement, byte for byte. The `revoke` lines 199-200 stay as they are.

- [ ] **Step 5: Update the #679 test's header comment** `app/test/tool/barcode_validation_schema_test.dart` lines 4-5: `(canonical_barcode, is_in_store_barcode; #700 redefines\n// is_in_store_barcode) and the add and correction` -> `(canonical_barcode, is_in_store_barcode; #700 redefines\n// is_in_store_barcode, #732 canonical_barcode) and the add and correction`. No code change: its `_latestDefinition` already picks the newest migration.

- [ ] **Step 6: Run the schema tests to verify they pass** (one per call)
  Run: `env -C <repo>/app flutter test test/tool/padded_ean8_barcodes_schema_test.dart` -> PASS (all)
  Run: `env -C <repo>/app flutter test test/tool/barcode_validation_schema_test.dart` -> PASS (all)
  Run: `env -C <repo>/app flutter test test/tool/in_store_8_digit_barcodes_schema_test.dart` -> PASS (all)

- [ ] **Step 7: Run the neighbouring schema tests** (one per call):
  `env -C <repo>/app flutter test test/tool/schema_parity_test.dart`, `env -C <repo>/app flutter test test/tool/security_definer_grants_test.dart`, `env -C <repo>/app flutter test test/tool/verification_functions_schema_test.dart`, `env -C <repo>/app flutter test test/tool/add_product_pending_review_rpc_test.dart`.
  Expected: all PASS.

- [ ] **Step 8: Scratch stack: migrate, parity, idempotency, behaviour.** Never touch a shared stack; stop only what you start.
  1. Run: `mktemp -d` -> call the printed directory `<scratch>`.
  2. Run: `cp -r <repo>/supabase <scratch>/supabase`
  3. Run: `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-issue732"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 57\2/' <scratch>/supabase/config.toml`
  4. Run: `env -C <repo> SUPABASE_WORKDIR=<scratch> E2E_ENV_FILE=<scratch>/e2e.env.json scripts/e2e/supabase-up.sh`
     Expected: exit 0 (every migration applied by `db reset`, seed loaded). If the stack cannot start (no Docker, port clash, timeout), skip to sub-step 9 and write in the PR body that behaviour was checked host-side only (Steps 6-7), with the error line.
  5. Run: `env -C <repo> SUPABASE_WORKDIR=<scratch> scripts/e2e/check-schema-parity.sh` -> exit 0.
  6. Idempotency, run twice: `docker exec -i supabase_db_allergy-detector-issue732 psql -U postgres -v ON_ERROR_STOP=1 -q -f - < <repo>/supabase/migrations/20261228100000_canonical_padded_ean8_barcodes.sql` -> exit 0 both times.
  7. Write `<scratch>/checks.sql` with exactly:

```sql
begin;
do $$
begin
  assert public.canonical_barcode('0000020000004') = '20000004', 'padded rcn8 13';
  assert public.canonical_barcode('00000020000004') = '20000004', 'padded rcn8 14';
  assert public.canonical_barcode('000020000004') = '20000004', 'padded rcn8 12';
  assert public.canonical_barcode('0000072900000') = '72900000', 'padded ean8 13';
  assert public.canonical_barcode('00000072900000') = '72900000', 'padded ean8 14';
  assert public.canonical_barcode('0000100000009') = '0000100000009', 'four zeros stay 13';
  assert public.canonical_barcode('0000072900001') is null, 'padded wrong check';
  assert public.canonical_barcode('042100005264') = '0042100005264', 'upc-a';
  assert public.canonical_barcode('09520428000037') = '9520428000037', 'gtin-14';
  assert public.canonical_barcode(' 72900000 ') = '72900000', 'ean8';
  assert public.canonical_barcode(null) is null, 'null';
  assert public.is_in_store_barcode(public.canonical_barcode('0000020000004')), 'in-store 13';
  assert public.is_in_store_barcode(public.canonical_barcode('00000020000004')), 'in-store 14';
  assert not public.is_in_store_barcode(public.canonical_barcode('0000072900000')), 'padded ean8 not in-store';
end;
$$;
select set_config('request.jwt.claims', '{"sub":"e2e00000-0000-4000-8004-000000000732","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'e2e00000-0000-4000-8004-000000000732', true);
insert into auth.users (id, instance_id, aud, role, email)
values ('e2e00000-0000-4000-8004-000000000732', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'padded-ean8-check@example.test');
do $$
declare
  v_id uuid;
  v_code text;
begin
  begin
    perform public.add_product_with_allergens('x', '0000020000004');
    raise exception 'expected BC002 for 0000020000004';
  exception when sqlstate 'BC002' then null;
  end;
  begin
    perform public.add_product_with_allergens('x', '00000020000004');
    raise exception 'expected BC002 for 00000020000004';
  exception when sqlstate 'BC002' then null;
  end;
  select id, barcode into v_id, v_code from public.add_product_with_allergens('בדיקת EAN-8 מרופד', '0000072900000');
  assert v_code = '72900000', 'padded ean8 stored as 8 digits';
  begin
    perform public.add_product_with_allergens('x', '72900000');
    raise exception 'expected unique_violation for the 8-digit form';
  exception when unique_violation then null;
  end;
  begin
    perform public.propose_product_correction(v_id, '{"barcode":"0000020000004"}'::jsonb);
    raise exception 'expected BC002 correction';
  exception when sqlstate 'BC002' then null;
  end;
end;
$$;
select 'ALL CHECKS PASSED';
rollback;
```

  8. Run: `docker exec -i supabase_db_allergy-detector-issue732 psql -U postgres -v ON_ERROR_STOP=1 -q -f - < <scratch>/checks.sql`
     Expected: prints `ALL CHECKS PASSED`, exit 0. If a `canonical_barcode` / `is_in_store_barcode` assertion fails, fix the code (not the check) and repeat from sub-step 6. If only the seed-dependent part fails for a reason unrelated to barcodes (e.g. the seed already holds `72900000`), record the error line in the PR body.
  9. Run: `supabase --workdir <scratch> stop --no-backup` (only if sub-step 4 started it). Then `rm -rf <scratch>`.

- [ ] **Step 9: Commit**
  Run: `git -C <repo> add supabase/migrations/20261228100000_canonical_padded_ean8_barcodes.sql supabase/schema.sql app/test/tool/padded_ean8_barcodes_schema_test.dart app/test/tool/barcode_validation_schema_test.dart`
  Run: `git -C <repo> commit -m "fix(db): canonical_barcode turns a zero-padded EAN-8 into its 8 digits (#732)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 3: Spec text and full verification

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md:324`

- [ ] **Step 1: Update the rule text.** Line 324 ends with `A scanned UPC-E is expanded to its UPC-A first, so it is never an 8-digit in-store code; a typed 8-digit number is read as EAN-8.` Append, on the same line: ` An EAN-8 padded with zeros to 12, 13 or 14 digits (13-digit form starting with 00000) is read as its 8 digits, so \`0000020000004\` is an in-store code and \`0000072900000\` is the same product as \`72900000\` (#732).` Change nothing else in the file.

- [ ] **Step 2: Dependencies.** Run: `env -C <repo>/app flutter pub get` -> exit 0.
- [ ] **Step 3: Analyze.** Run: `env -C <repo>/app flutter analyze lib test` -> `No issues found!`
- [ ] **Step 4: All tests.** Run: `env -C <repo>/app flutter test` -> `All tests passed!` (goldens untouched; if a golden-tagged test fails only because of the host, rerun with `env -C <repo>/app flutter test --exclude-tags golden` as CI does and say so in the PR body).
- [ ] **Step 5: No local paths in docs.** Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` -> prints nothing.
- [ ] **Step 6: Commit**
  Run: `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md`
  Run: `git -C <repo> commit -m "docs(specs): a zero-padded EAN-8 is read as its 8 digits (#732)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### A6: Screen index

`docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: **no rows change** (no Code / V-Spec / V-Art change). No screen's UI, copy, Stitch art or golden changes; the Scan tab and Add Product step 1 show the existing in-store explanation for a few more codes. Say so in the PR body.

### A7: Drift check

- [ ] Run: `git -C <repo> fetch origin`
- [ ] Run: `git -C <repo> log origin/master..HEAD --oneline`
  Expected: only this branch's commits (the plan commit plus Tasks 1-3). Any foreign commit -> STOP and report `STOPPED foreign commits on branch`; do not push.

### A8: Push and open the PR

- [ ] Run: `git -C <repo> push -u origin agent/issue-732-padded-ean8-canonical`
- [ ] Write the PR body to a file from `mktemp` (outside the repo) with: `Closes #732`; **Summary** (app `Gtin.canonical` and server `canonical_barcode` turn a zero-padded EAN-8 into its 8 digits, so `0000020000004` / `00000020000004` are refused as in-store with the existing explanation / `BC002` and `0000072900000` is the same product as `72900000`; new migration `20261228100000_canonical_padded_ean8_barcodes.sql`); **Decisions** (the seven above); **Results** (`flutter analyze lib test` output, `flutter test` pass/skip/fail counts, the schema tests, scratch-stack parity / idempotency / `ALL CHECKS PASSED`, or why the stack could not run); **Risks** (below); **Stored rows** (to find padded rows on a database: `select id, barcode from public.products where length(barcode) in (12, 13, 14) and public.canonical_barcode(barcode) ~ '^[0-9]{8}$';`); **Screen index**: no rows change; last line exactly `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- [ ] Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-732-padded-ean8-canonical --title "fix(barcode): a zero-padded 8-digit store code is refused as in-store (#732)" --body-file <body file>`

### A9: Hand back the issue

- [ ] Run: `gh issue comment 732 --repo Maortz/allergy-detector --body "Implemented in <PR URL>."`
- [ ] Run: `gh issue edit 732 --repo Maortz/allergy-detector --remove-label agent-in-progress`

## Risks (copy into the PR body)

- **#735** (#714 backfill, migration `20261228000000`) calls `public.canonical_barcode` when it runs. It sorts before this PR's `20261228100000`, so on a fresh `db reset` or `db push` it uses the #679 rule and leaves padded EAN-8 rows in their 13-digit form (Decision 5). No file overlap: #735 adds a comment after `schema.sql` line 44; this PR edits lines 147-183. If #735 is changed to re-run after this migration, padded rows would be folded too, and two rows for one EAN-8 would be reported, not merged (its `same = 1` guard).
- **#726** (search by brand/barcode) inserts `search_products` after `schema.sql` line 200 (the revokes, unchanged here) and uses `Gtin.canonical` through `SearchQuery.parse`, so a typed padded RCN-8 becomes an in-store search with no request, as intended. Its `search_scan_screen_test.dart` hunks are far from line 721. `search-scan.md` is not edited here for the same reason.
- **#737** (#713 removed barcode) edits `search_scan_screen_test.dart` around lines 53 and 743-850 and `add-product-step-1-barcode.md` line 260; this PR edits lines 721 and 324. No overlap.
- **#728** (`20261227210000`) edits `schema.sql` elsewhere; it sorts before this migration.
- A product already stored with a padded EAN-8 barcode is no longer found by scan or search (the lookup asks for 8 digits). None is expected (hosted DB not seeded, no OFF imports); the query above finds them.
