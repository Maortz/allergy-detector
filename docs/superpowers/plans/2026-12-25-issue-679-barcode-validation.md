# Issue #679: Only Real Product Barcodes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. In this pipeline the execution agent runs every task inline itself (no sub-agents).

**Goal:** Only valid product barcodes (GTIN-8/12/13/14 with a correct check digit, stored in one canonical form) can be scanned, looked up or saved; QR codes, mistyped numbers and shop in-store codes are ignored or explained in Hebrew, in the app and on the server.

**Architecture:** One pure-Dart rule (`Gtin` + `BarcodeProblem` in `app/lib/utils/gtin.dart`) decides validity, canonical form and in-store codes; the scanner adapter (`ScannerService`) reads only retail formats and turns a `BarcodeCapture` into the first valid canonical code; the wizard, the Scan tab, `ProductService.searchProduct` and `DuplicateBarcodeChecker` all go through it. The server mirrors the same rule in two SQL helpers (`canonical_barcode`, `is_in_store_barcode`) used by `add_product_with_allergens` and `propose_product_correction`, which refuse with their own SQLSTATEs `BC001` (invalid) and `BC002` (in-store) that the app maps to Hebrew.

**Tech Stack:** Flutter/Dart (mobile_scanner 7.4.2, supabase_flutter), Postgres/PL/pgSQL (Supabase), flutter_test.

**Spec:** GitHub issue #679 (`gh issue view 679 --repo Maortz/allergy-detector`); screen specs `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` (§7) and `search-scan.md` (§7.9).

**Branch:** `agent/issue-679-barcode-validation` already exists and holds this plan. Execution starts at Task 1. Check it out with `git -C <repo> checkout agent/issue-679-barcode-validation`.

`<repo>` is the repository root. Run Flutter/Dart commands from `<repo>/app` (e.g. `env -C <repo>/app flutter test ...`), one command per tool call, no `&&` chaining.

## Global Constraints

- Valid product barcode = after trimming, only ASCII digits, length 8, 12, 13 or 14, and a correct GS1 check digit (weights 3, 1, 3, ... from the digit left of the check digit).
- Canonical form: 12 digits (UPC-A) → `'0' + code`; 14 digits starting with `0` → drop that `0`; 8, 13 and other 14-digit codes unchanged. A 12-digit UPC-A and its 13-digit leading-zero form are the same product.
- In-store code = canonical code of 13 digits starting with `2`, `02` or `04` (GS1 restricted circulation). Refused when adding (wizard, add RPC, correction RPC); on the Scan tab it is not looked up and the not-found sheet explains it with no "הוספת המוצר".
- Camera and gallery read only `BarcodeFormat.ean13`, `ean8`, `upcA`, `upcE`. When a frame holds several codes, the first valid one is used. An 8-digit UPC-E is expanded to its UPC-A before validation (its check digit belongs to the UPC-A).
- An empty barcode stays allowed in the wizard.
- Server SQLSTATEs: `BC001` invalid barcode, `BC002` in-store barcode. Errors are raised before anything is written.
- Hebrew copy (exact):
  - invalid: `מספר הברקוד לא תקין. בדקו את הספרות ונסו שוב.`
  - in-store: `זה ברקוד שהחנות מדפיסה על מוצרים במשקל, והוא לא מזהה מוצר: חנות אחרת יכולה להשתמש באותו מספר למוצר אחר.`
- E2E reserved barcode prefix becomes `9520428` (GS1 prefix `952` is reserved for demonstrations and examples, so no real product uses it). Fixture barcodes = `9520428` + 5-digit serial + check digit.
- Migration file: `supabase/migrations/20261225150000_validate_product_barcodes.sql` (no open PR adds a migration; newest on master is `20261225140000`). Idempotent; `supabase/schema.sql` defines the same functions byte-for-byte.
- Staff-level standards: business logic out of widgets (validation lives in `Gtin`/`ScannerService`, widgets only call it), idiomatic Dart, `const` constructors where possible, every new `FocusNode`/listener disposed, theme tokens only (`AppTypography`, `AppSpacing`, `context.colors`), Hebrew RTL-first, hard-coded Hebrew strings.
- Out of scope (issue): looking the number up in an outside registry. Also not done here: rewriting existing DB rows (hosted DB is unseeded; `supabase/seed.sql` base products keep their old 8-digit codes).

## Review Focus

1. **Typing a barcode in the wizard and the error flashing mid-typing.** A user typing 13 digits must not see a red error after the first digit: the error appears only after a scan, for a pre-filled value, or once the field loses focus. Pinned by `add_product_barcode_validation_test.dart` "no error while the field still has focus".
2. **A UPC-A scanned or typed vs. the same product stored as 13 digits.** `042100005264` must look up and store `0042100005264`. Pinned in Task 1 (unit), Task 3 (`searchProduct` request), Task 5 (Scan tab lookup), Task 6 (SQL check).
3. **A frame/image with a QR code next to the barcode.** The valid barcode wins even when the QR code comes first. Pinned in Task 2 ("first valid barcode of the capture").
4. **A correction that writes the same barcode in its other form.** `propose_product_correction` with the UPC-A form of the current barcode must say "changes nothing" (22023), not file a revision. Pinned by the Task 6 SQL check.
5. **An old app build calling the new RPC with a non-canonical barcode.** The server canonicalizes and stores the 13-digit form itself. Pinned by the Task 6 SQL check (`add_product_with_allergens('…', '042100005264')` stores `0042100005264`).

## Risks / shared files (open PRs at planning time)

- PR #690 (#678, scan server-first) edits `app/lib/screens/search_scan_screen.dart` (`_handleBarcodeScan` body, a new `savedDataNotice` constant), `barcode_lookup.dart`, `search_cache.dart`, `search_scan_screen_test.dart`, `index.md` row 2 and adds `search-scan.md` §7.10. PR #691 (#681, camera only on the Scan tab) edits `search_scan_screen.dart` (the `_handleBarcodeScan` guard line becomes `if (barcode == null || _scanBusy || !_isOnScreen) return;`), `scanner_service.dart` (near the default controller factory and `initialize`), `main_container.dart`, `index.md` row 2 and `search-scan.md` §4.1/§5. Whichever merges first, expect textual conflicts on: the first two lines of `_handleBarcodeScan` (keep this plan's `retailBarcodeOf` line and the other PR's guard condition), `ScannerService`'s controller factory (keep `formats:` plus the other PR's listener rename), `index.md` row 2 (keep every PR's note), and the end of `search-scan.md` §7.9 (keep both). This plan does not move or reformat anything else in those files.
- PR #672 (#647, email sign-in) is unmerged; nothing here depends on it.
- No open PR touches `supabase/schema.sql`, `supabase/migrations/`, goldens, `ux_guidelines_test.dart`, `ux_known_issues.dart` or DD numbers. No golden changes in this plan (goldens never enter a barcode; the not-found sheet has no golden).
- The local Supabase stack on the dev host may be shared and behind on migrations. Never `db reset` it; the SQL behaviour check (Task 6) runs inside one transaction that is rolled back.

## File structure

| File | Responsibility |
|---|---|
| Create `app/lib/utils/gtin.dart` | `BarcodeProblem` enum (Hebrew message + server code) and `Gtin` (canonical form, validity, in-store, UPC-E expansion, check digit). Pure Dart. |
| Modify `app/lib/services/scanner_service.dart` | `retailFormats`, `retailBarcodeOf(BarcodeCapture)`, retail-only controller and gallery analysis. |
| Modify `app/lib/services/product_service.dart` | `searchProduct` looks up the canonical code; invalid input → null, no request. |
| Modify `app/lib/services/duplicate_barcode_checker.dart` | Looks up only valid barcodes, in canonical form. |
| Modify `app/lib/screens/add_product_screen.dart` | Step-1 barcode validation, error text, Continue gating, canonical submit, BC001/BC002 mapping. |
| Modify `app/lib/screens/search_scan_screen.dart` | Valid-only scan handling, in-store sheet, `ManualBarcodeEntry` error. |
| Modify `app/lib/widgets/barcode_not_found_sheet.dart` | Optional `message` replacing the body. |
| Create `supabase/migrations/20261225150000_validate_product_barcodes.sql`; modify `supabase/schema.sql` | Server rule + refusals. |
| Modify `app/integration_test/support/fixtures/e2e_fixture_data.dart`, `app/integration_test/support/suite_c/suite_c_data.dart`, `scripts/README.md`, `docs/testing/e2e-suite-c.md` | Valid E2E barcodes under prefix `9520428`. |
| Modify specs `add-product-step-1-barcode.md`, `search-scan.md`, `index.md` | Document the behaviour (A6). |

---

### Task 1: The shared barcode rule (`Gtin`, `BarcodeProblem`)

**Files:**
- Create: `app/lib/utils/gtin.dart`
- Test: `app/test/unit/utils/gtin_test.dart` (create)

**Interfaces:**
- Produces:
  - `enum BarcodeProblem { invalid, inStore }` with `final String message`, `final String serverCode` (`'BC001'`, `'BC002'`) and `static BarcodeProblem? fromServerCode(String? code)`.
  - `abstract final class Gtin` with `static String? canonical(String raw)`, `static bool isValid(String raw)`, `static bool isInStore(String canonical)`, `static BarcodeProblem? problemForAdding(String raw)` (null for an empty/blank value), `static int checkDigit(String body)`, `static String? expandUpcE(String upcE)`.

- [ ] **Step 1: Write the failing test** `app/test/unit/utils/gtin_test.dart` (`import 'package:app/utils/gtin.dart';`, plain `test`s). Groups and assertions:
  - `canonical`: `'7290000066318'` → `'7290000066318'`; `'96385074'` → `'96385074'`; `'042100005264'` → `'0042100005264'`; `'0042100005264'` → `'0042100005264'`; `'09520428000037'` → `'9520428000037'`; `'19520428000034'` → `'19520428000034'`; `'  7290000066318  '` → `'7290000066318'`; `'0000000000000'` → itself.
  - wrong check digit → null: `'7290000066319'` (the issue's mistyped number), `'2990428000003'`, `'72900001'`.
  - wrong length → null: `'123'`, `'1234567'`, `'123456789'`, `'12345678901'`, `'123456789012345'`, `''`.
  - not digits → null: `'https://example.com/promo?id=1'`, `'abc45678'`, `'7290000 066318'`.
  - `isValid('042100005264')` is true, `isValid('123')` false.
  - `isInStore`: true for `'2900000123458'`, `'2000000000015'`, `'0200000000011'`, `'0420000000013'`; false for `'7290000066318'`, `'96385074'`, `'9520428000037'`, `'19520428000034'`.
  - `problemForAdding`: `''` and `'   '` → null; `'123'` → `BarcodeProblem.invalid`; `'7290000066319'` → invalid; `'2900000123458'` → `BarcodeProblem.inStore`; `'200000000011'` (UPC-A of `0200000000011`) → inStore; `'042100005264'` → null.
  - `checkDigit('952042800003')` == 7; `checkDigit('729000006631')` == 8.
  - `expandUpcE`: `'04252614'` → `'042100005264'`; `'01234531'` → `'012300000451'`; `'01234543'` → `'012340000053'`; `'01234572'` → `'012345000072'`; `'24252614'` → null (number system 2); `'1234'` → null; `'0425261a'` → null. Also `Gtin.canonical(Gtin.expandUpcE('04252614')!)` == `'0042100005264'`.
  - `BarcodeProblem`: `fromServerCode('BC001')` → invalid, `'BC002'` → inStore, `'23505'` and `null` → null; `invalid.message` == `'מספר הברקוד לא תקין. בדקו את הספרות ונסו שוב.'`; `inStore.message` == the in-store copy from Global Constraints.

- [ ] **Step 2: Run it to verify it fails**
  Run: `env -C <repo>/app flutter test test/unit/utils/gtin_test.dart`
  Expected: FAIL, `gtin.dart` not found.

- [ ] **Step 3: Implement `app/lib/utils/gtin.dart`.** Exact copy and the two algorithms (canonical form, UPC-E expansion) are fixed here; the rest follows the Interfaces block. This exact file was compiled and checked against every vector above while planning.

```dart
/// Why a barcode cannot be saved with a product (#679).
enum BarcodeProblem {
  /// Not 8, 12, 13 or 14 digits with a correct GS1 check digit: a typing
  /// mistake, a QR code's text, or a partial number.
  invalid('מספר הברקוד לא תקין. בדקו את הספרות ונסו שוב.', 'BC001'),

  /// A code a shop prints itself, on weighed goods: another shop can use the
  /// same number for a different product.
  inStore(
    'זה ברקוד שהחנות מדפיסה על מוצרים במשקל, והוא לא מזהה מוצר: חנות אחרת '
        'יכולה להשתמש באותו מספר למוצר אחר.',
    'BC002',
  );

  const BarcodeProblem(this.message, this.serverCode);

  /// Hebrew explanation shown to the user.
  final String message;

  /// The SQLSTATE `add_product_with_allergens` and
  /// `propose_product_correction` raise for this problem (migration
  /// `20261225150000_validate_product_barcodes.sql`).
  final String serverCode;

  /// The problem a server error [code] stands for, or null for any other
  /// code.
  static BarcodeProblem? fromServerCode(String? code) {
    for (final problem in values) {
      if (problem.serverCode == code) return problem;
    }
    return null;
  }
}

/// GS1 product barcodes (GTIN-8, GTIN-12 / UPC-A, GTIN-13 / EAN-13, GTIN-14),
/// the one rule the app and the server share (#679). The server's
/// `public.canonical_barcode` and `public.is_in_store_barcode` are the same
/// rule in SQL.
abstract final class Gtin {
  static final RegExp _digits = RegExp(r'^\d+$');
  static const Set<int> _lengths = {8, 12, 13, 14};
  static const int _zero = 0x30;

  /// The canonical form of [raw] when, once trimmed, it has 8, 12, 13 or 14
  /// digits with a correct check digit; null otherwise.
  ///
  /// One product, one form: a 12-digit UPC-A gains a leading zero and a
  /// 14-digit code that starts with 0 loses it, so a UPC-A and the same
  /// number with a leading zero are the same 13-digit code. EAN-8 and EAN-13
  /// stay as they are.
  static String? canonical(String raw) {
    final code = raw.trim();
    if (!_digits.hasMatch(code) || !_lengths.contains(code.length)) {
      return null;
    }
    final body = code.substring(0, code.length - 1);
    if (checkDigit(body) != code.codeUnitAt(code.length - 1) - _zero) {
      return null;
    }
    if (code.length == 12) return '0$code';
    if (code.length == 14 && code.startsWith('0')) return code.substring(1);
    return code;
  }

  /// Whether [raw] is a valid product barcode.
  static bool isValid(String raw) => canonical(raw) != null;

  /// Whether the canonical code [canonical] is an in-store code: 13 digits
  /// with a GS1 restricted-circulation prefix, 2 (EAN-13) or 02 / 04 (the
  /// UPC-A forms).
  static bool isInStore(String canonical) =>
      canonical.length == 13 &&
      (canonical.startsWith('2') ||
          canonical.startsWith('02') ||
          canonical.startsWith('04'));

  /// Why [raw] cannot be saved with a product, or null when it can. An empty
  /// barcode can (the barcode is optional).
  static BarcodeProblem? problemForAdding(String raw) {
    if (raw.trim().isEmpty) return null;
    final code = canonical(raw);
    if (code == null) return BarcodeProblem.invalid;
    if (isInStore(code)) return BarcodeProblem.inStore;
    return null;
  }

  /// The GS1 check digit for [body] (every digit but the check digit):
  /// weights 3, 1, 3, ... from the rightmost digit.
  static int checkDigit(String body) {
    var sum = 0;
    for (var i = 0; i < body.length; i++) {
      final digit = body.codeUnitAt(body.length - 1 - i) - _zero;
      sum += digit * (i.isEven ? 3 : 1);
    }
    return (10 - sum % 10) % 10;
  }

  /// The 12-digit UPC-A that an 8-digit UPC-E [upcE] (number system 0 or 1,
  /// six digits, check digit) stands for, or null when [upcE] is not one.
  /// A UPC-E's check digit is the UPC-A's, so it is validated after this
  /// expansion.
  static String? expandUpcE(String upcE) {
    if (upcE.length != 8 || !_digits.hasMatch(upcE)) return null;
    final system = upcE[0];
    if (system != '0' && system != '1') return null;
    final d = upcE.substring(1, 7);
    final last = d[5];
    final String body;
    switch (last) {
      case '0' || '1' || '2':
        body = '${d.substring(0, 2)}${last}0000${d.substring(2, 5)}';
      case '3':
        body = '${d.substring(0, 3)}00000${d.substring(3, 5)}';
      case '4':
        body = '${d.substring(0, 4)}00000${d[4]}';
      default:
        body = '${d.substring(0, 5)}0000$last';
    }
    return '$system$body${upcE[7]}';
  }
}
```

- [ ] **Step 4: Run the test to verify it passes**
  Run: `env -C <repo>/app flutter test test/unit/utils/gtin_test.dart`
  Expected: PASS.

- [ ] **Step 5: Commit**
  `git -C <repo> add app/lib/utils/gtin.dart app/test/unit/utils/gtin_test.dart`
  `git -C <repo> commit -m "feat(barcode): shared GTIN rule with canonical form and in-store codes (#679)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 2: Scanner reads only retail product barcodes

**Files:**
- Modify: `app/lib/services/scanner_service.dart` (controller factory at the `_defaultControllerFactory` definition, `scanFromGallery`)
- Modify: `app/test/helpers/fake_scanner_controller.dart` (record formats)
- Modify: `app/test/services/scanner_service_gallery_torch_test.dart` (the "reads the barcode from the picked image" case)
- Test: `app/test/services/scanner_service_retail_test.dart` (create)

**Interfaces:**
- Consumes: `Gtin.canonical`, `Gtin.expandUpcE` (Task 1).
- Produces:
  - `static const List<BarcodeFormat> ScannerService.retailFormats = [BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upcA, BarcodeFormat.upcE];`
  - `static String? ScannerService.retailBarcodeOf(BarcodeCapture capture)` — canonical form of the first barcode in `capture.barcodes` that is valid (for `format == BarcodeFormat.upcE` an 8-digit raw value is first expanded with `Gtin.expandUpcE`; a value it cannot expand is validated as is); null when none is.
  - `@visibleForTesting static MobileScannerController ScannerService.defaultControllerFactory()` (rename of the private `_defaultControllerFactory`; the constructor default now points at it) creating the controller with `formats: retailFormats` and the existing `detectionSpeed`, `facing`, `torchEnabled`.
  - `scanFromGallery()` calls `controller.analyzeImage(path, formats: retailFormats)` and returns `GalleryScanFound(retailBarcodeOf(capture))` for the first valid code, else `GalleryScanNoBarcode()`. `GalleryScanFound.barcode` is therefore always canonical.
  - `FakeScannerController.analyzedFormats` (`List<BarcodeFormat>?`), set by its `analyzeImage` override.

- [ ] **Step 1: Write the failing tests.**
  In `fake_scanner_controller.dart` add the field `List<BarcodeFormat>? analyzedFormats;` and set `analyzedFormats = formats;` in `analyzeImage` (test helper, needed by the test).
  Create `scanner_service_retail_test.dart` (`TestWidgetsFlutterBinding.ensureInitialized();` first in `main`), with `Barcode(rawValue: ..., format: ...)` captures:
  - `'retailBarcodeOf returns the canonical form of a valid EAN-13'`: `[Barcode(rawValue: '7290000066318')]` → `'7290000066318'`.
  - `'a QR code is ignored'`: `[Barcode(rawValue: 'https://example.com/promo?id=1', format: BarcodeFormat.qrCode)]` → null.
  - `'a wrong check digit or length is ignored'`: `'7290000066319'` → null, `'123'` → null, `Barcode()` (null rawValue) → null.
  - `'the first valid barcode of the capture wins'`: `[QR url, Barcode(rawValue: '7290000066319'), Barcode(rawValue: '96385074'), Barcode(rawValue: '7290000066318')]` → `'96385074'`.
  - `'a UPC-A is returned in its 13-digit form'`: `'042100005264'` (format `upcA`) → `'0042100005264'`.
  - `'an 8-digit UPC-E is expanded to its UPC-A'`: `Barcode(rawValue: '04252614', format: BarcodeFormat.upcE)` → `'0042100005264'`; the same raw value with `format: BarcodeFormat.ean8` → null (invalid as EAN-8).
  - `'an in-store code is still a valid barcode'`: `'2900000123458'` → `'2900000123458'` (the callers decide what to do with it).
  - `'the camera reads only retail product formats'`: `ScannerService.defaultControllerFactory().formats` equals `ScannerService.retailFormats`, and `retailFormats` equals `[BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upcA, BarcodeFormat.upcE]` (do not dispose the controller; it never started).
  - `'a gallery image is analysed for retail formats only and yields the first valid code'`: same `serviceWith` setup as the gallery test (`ScannerService(coordinator: CameraSessionCoordinator(), controllerFactory: () => controller, pickGalleryImage: () async => 'gallery/barcode.jpg')`, `await service.initialize()`), `controller.analyzeResult = BarcodeCapture(barcodes: [QR url, Barcode(rawValue: '042100005264')])` → result is `GalleryScanFound` with `barcode == '0042100005264'`, `controller.analyzedFormats == ScannerService.retailFormats`.
  - `'a gallery image with only a QR code is GalleryScanNoBarcode'`.
  In `scanner_service_gallery_torch_test.dart`, change both `'7290000000001'` in "reads the barcode from the picked image" to `'7290000000015'` (valid).

- [ ] **Step 2: Run to verify failure**
  Run: `env -C <repo>/app flutter test test/services/scanner_service_retail_test.dart`
  Expected: FAIL (`retailBarcodeOf` / `defaultControllerFactory` not defined).

- [ ] **Step 3: Implement** the Interfaces block in `scanner_service.dart` (import `../utils/gtin.dart`). Doc comments: `retailFormats` "Retail product formats (#679): QR codes and other symbologies are never read."; `retailBarcodeOf` states the first-valid rule and the UPC-E expansion. Keep every other line of the file as is (see Risks: PR #691 edits nearby).

- [ ] **Step 4: Run tests**
  Run: `env -C <repo>/app flutter test test/services/scanner_service_retail_test.dart`
  Run: `env -C <repo>/app flutter test test/services/scanner_service_gallery_torch_test.dart`
  Expected: both PASS.

- [ ] **Step 5: Commit**
  `git -C <repo> add app/lib/services/scanner_service.dart app/test/helpers/fake_scanner_controller.dart app/test/services/scanner_service_retail_test.dart app/test/services/scanner_service_gallery_torch_test.dart`
  `git -C <repo> commit -m "feat(scan): read only retail barcodes and take the first valid one (#679)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 3: Lookups use the canonical form (`searchProduct`, `DuplicateBarcodeChecker`)

**Files:**
- Modify: `app/lib/services/product_service.dart` (`searchProduct`)
- Modify: `app/lib/services/duplicate_barcode_checker.dart` (replace the `_gtin` RegExp guard)
- Modify tests: `app/test/unit/services/product_service_barcode_test.dart`, `app/test/services/duplicate_barcode_checker_test.dart`

**Interfaces:**
- Consumes: `Gtin.canonical` (Task 1).
- Produces:
  - `ProductService.searchProduct(String barcode)`: `final code = Gtin.canonical(barcode); if (code == null) return null;` before any request, then `.eq('barcode', code)`. Signature unchanged. Comment: product barcodes are stored canonical (#679), so a UPC-A and its leading-zero form find one row; anything else names no product and sends no request.
  - `DuplicateBarcodeChecker.check(raw, {immediate})`: still bumps the generation and cancels the timer first; then `final barcode = Gtin.canonical(raw); if (barcode == null) return;` and looks up that canonical value. Update the class doc bullet: "Only valid product barcodes (`Gtin.canonical`, #679) are looked up, in their canonical form, so partial input, QR text, mistyped numbers and ... never query the backend".

- [ ] **Step 1: Update the tests first.**
  `product_service_barcode_test.dart`:
  - In "a brand-less, non-kosher row ...", change both `'7290000000002'` to `'7290000000022'`.
  - Replace the test "an unknown barcode returns null without querying allergens" by two tests:
    - `'an unknown valid barcode returns null without querying allergens'`: `productsBody: '[]'`, `searchProduct('7290000066318')` → null, `requests` has length 1.
    - `'an invalid barcode names no product and sends no request (#679)'`: `searchProduct('0000')`, `searchProduct('7290000066319')` and `searchProduct('https://example.com/promo?id=1')` → null, `requests` is empty.
  - Add `'a UPC-A is looked up in its 13-digit form (#679)'`: `productsBody: jsonEncode([_kosherRow()])`, `searchProduct('042100005264')`, first request `queryParameters['barcode'] == 'eq.0042100005264'`.
  `duplicate_barcode_checker_test.dart`:
  - `_known` → `'9520428000037'`.
  - "only the last of rapid edits": `'299042800000'` → `'952042800003'`.
  - "ignores non-GTIN input": rename to `'ignores anything that is not a valid product barcode'`; in its list replace `'2990428 000003'` by `'9520428 000037'` and add `'9520428000038'` (wrong check digit) and `'https://example.com/promo?id=1'`.
  - "accepts GTIN lengths 8, 12, 13 and 14": `codes = ['96385074', '042100005264', _known, '19520428000034']` and `expect(calls, ['96385074', '0042100005264', _known, '19520428000034'])`.
  - Add `'a UPC-A and its leading-zero form are looked up as one code'`: `check('042100005264', immediate: true)` then `check('0042100005264', immediate: true)` (pump after each) → `calls == ['0042100005264', '0042100005264']`.
  - "stale response for an edited barcode": `'2990428999999'` → `'9520428999997'` (both places).

- [ ] **Step 2: Run to verify failure**
  Run: `env -C <repo>/app flutter test test/unit/services/product_service_barcode_test.dart`
  Run: `env -C <repo>/app flutter test test/services/duplicate_barcode_checker_test.dart`
  Expected: the new/changed cases FAIL (requests sent for invalid input; UPC-A not canonical).

- [ ] **Step 3: Implement** the Interfaces block (import `../utils/gtin.dart` in both files; remove the now-unused `_gtin` RegExp).

- [ ] **Step 4: Run both test files again** (same two commands). Expected: PASS.

- [ ] **Step 5: Commit**
  `git -C <repo> add app/lib/services/product_service.dart app/lib/services/duplicate_barcode_checker.dart app/test/unit/services/product_service_barcode_test.dart app/test/services/duplicate_barcode_checker_test.dart`
  `git -C <repo> commit -m "fix(barcode): look products up by their canonical barcode only (#679)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 4: Add-product wizard validates the barcode

**Files:**
- Modify: `app/lib/screens/add_product_screen.dart` (`AddProductWizardState`: fields, `initState`, `dispose`, `_handleBarcodeScan`, `_step1Valid`, `_submit`, `_friendlySubmitError`, the barcode `TextFormField` in `_buildStep1`)
- Test: `app/test/widgets/screens/add_product_barcode_validation_test.dart` (create)
- Modify tests: `app/test/add_product_test.dart`, `app/test/widgets/screens/add_product_e2e_mode_test.dart`, `app/test/widgets/screens/add_product_initial_barcode_test.dart`, `app/test/widgets/screens/add_product_duplicate_barcode_test.dart`, `app/test/widgets/screens/main_container_scan_add_product_test.dart`

**Interfaces:**
- Consumes: `Gtin`, `BarcodeProblem` (Task 1); `ScannerService.retailBarcodeOf` (Task 2).
- Produces (wizard behaviour other tasks/tests rely on):
  - `handleBarcodeScan(capture)` puts only `ScannerService.retailBarcodeOf(capture)` into the field (canonical); null → the field is untouched and no lookup runs.
  - Barcode error text = `Gtin.problemForAdding(text)?.message`, shown when (a) the value came from a scan or `initialBarcode`, or (b) the barcode field does not have focus. Typing clears (a).
  - Continue (step 1) is enabled only when name and brand are valid **and** `Gtin.problemForAdding(barcode) == null`.
  - `_submit` re-checks the barcode problem (sets `_submitError` to its message and returns without calling the service) and sends `barcode: Gtin.canonical(_barcodeController.text)` (null when empty).
  - `_friendlySubmitError`: a `PostgrestException` whose `code` maps through `BarcodeProblem.fromServerCode` returns that problem's message (checked first).

Implementation notes (decisions the tests pin):
- New state: `final FocusNode _barcodeFocus = FocusNode();` with a listener `_onBarcodeFocusChanged` that calls `setState(() {})` when mounted; added in `initState`, and in `dispose` `removeListener` then `dispose()`. `bool _barcodeFromScan` set `true` in `initState` when `initialBarcode` is non-empty and in `_handleBarcodeScan`, set `false` in the field's `onChanged`.
- Getters: `BarcodeProblem? get _barcodeProblem => Gtin.problemForAdding(_barcodeController.text);` `bool get _barcodeValid => _barcodeProblem == null;` `_step1Valid => _nameValid && _brandValid && _barcodeValid;` `String? get _barcodeErrorText` per the rule above.
- Field: add `focusNode: _barcodeFocus`, make `decoration` non-const with `errorText: _barcodeErrorText`, `errorMaxLines: 3`, `errorStyle: AppTypography.labelSmRegular.copyWith(color: appColors.avoid)` (same style as the name field, spec §7.6). Keep label `'מספר ברקוד (ידני)'`, `digitsOnly`, `keyboardType`.
- Update the doc comment of `_step1Valid`'s neighbours: barcode stays optional but a non-empty one must be a valid, non-in-store product barcode (#679).

- [ ] **Step 1: Write the failing widget test** `add_product_barcode_validation_test.dart`. Host: `MaterialApp` with `GlobalMaterialLocalizations/GlobalWidgetsLocalizations` delegates, `home: AddProductWizard(allergens: [Allergen(id: 'a0000000-0000-0000-0000-000000000001', nameHe: 'חלב')], brands: const ['תנובה'], productService: fake, mobileScannerBuilder: (_, _) => const SizedBox.shrink())`; `setUp(() => SharedPreferences.setMockInitialValues({}))`. Fake `ProductService` (same shape as `add_product_submit_test.dart`'s, constructed with a bare `SupabaseClient('http://localhost', 'anon-key', authOptions: const AuthClientOptions(autoRefreshToken: false))`): overrides `searchProduct` → `null` (records calls) and `addProduct` (records `barcode`, throws an optional `failure`). Helpers: `barcodeField = find.widgetWithText(TextFormField, 'מספר ברקוד (ידני)')`; `fillNameAndBrand(tester)` copying `goToStep4`'s name + dropdown steps from `add_product_submit_test.dart` (without the Continue taps); `continueButton()` reads `tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'המשך')).onPressed`; `blur(tester)` = `FocusManager.instance.primaryFocus?.unfocus(); await tester.pump();`. Cases (`invalid`/`inStore` are `BarcodeProblem.*.message`):
  - `'a scanned QR code, mistyped number or short number never reaches the field (#679 repro)'`: for each of `'https://example.com/promo?id=1'`, `'7290000066319'`, `'123'`: `state.handleBarcodeScan(BarcodeCapture(barcodes: [Barcode(rawValue: v)]))`, pump; the field's text (`tester.widget<TextFormField>(barcodeField).controller!.text`) stays `''`, the fake saw no lookup.
  - `'a scanned UPC-A is shown in its 13-digit form'`: scan `'042100005264'` → `find.text('0042100005264')` findsOneWidget.
  - `'a typed invalid number shows the error once the field loses focus and blocks Continue'`: `fillNameAndBrand`; `enterText(barcodeField, '7290000066319')`; pump; `find.text(invalid)` findsNothing (still focused) and `continueButton()` is null; `blur`; `find.text(invalid)` findsOneWidget, Continue still null.
  - `'no error while the field still has focus'`: `enterText(barcodeField, '729')`; pump; `find.text(invalid)` findsNothing.
  - `'correcting the number clears the error and enables Continue'`: after the previous blur state, `enterText(barcodeField, '7290000066318')`, `blur` → error gone, `continueButton()` non-null.
  - `'an empty barcode stays allowed'`: `fillNameAndBrand`, barcode untouched → Continue non-null; `find.text(invalid)` findsNothing.
  - `'a scanned in-store code is refused with its explanation'`: `fillNameAndBrand`; scan `'2900000123458'` → `find.text(inStore)` findsOneWidget immediately, Continue null.
  - `'a pre-filled invalid barcode shows the error at once'`: host with `initialBarcode: '7290000066319'` → `find.text(invalid)` findsOneWidget.
  - `'submit sends the canonical barcode'`: `fillNameAndBrand`; `enterText(barcodeField, '042100005264')`; tap Continue three times (as `goToStep4`), tap `'סיום ושליחה'`, `pumpAndSettle` → fake `lastBarcode == '0042100005264'`.
  - `'submit without a barcode sends null'`: same without a barcode → `lastBarcode` is null and `calls == 1`.
  - Typing a valid barcode starts `DuplicateBarcodeChecker`'s 500 ms debounce: end every test that types one with `await tester.pump(const Duration(milliseconds: 600));` (or a `pumpAndSettle`) so no timer is left pending.
  - `'the server refusing an invalid barcode shows the Hebrew error (BC001)'` and `'... an in-store code (BC002)'`: fake `failure: PostgrestException(message: 'x', code: 'BC001')` (resp. `'BC002'`), valid barcode typed, go to step 4, submit, `pump` twice → `find.text(invalid)` (resp. `inStore`) findsOneWidget and `find.text('שלב 4 מתוך 4')` findsOneWidget.

- [ ] **Step 2: Run to verify failure**
  Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_barcode_validation_test.dart`
  Expected: FAIL (invalid scans fill the field; no error text; canonical not sent).

- [ ] **Step 3: Implement** the Interfaces block and notes in `add_product_screen.dart` (import `../utils/gtin.dart`; `ScannerService` is already imported). In `_handleBarcodeScan` replace the `firstOrNull?.rawValue` read and empty check with `final barcode = ScannerService.retailBarcodeOf(capture); if (barcode == null) return;` and set `_barcodeFromScan = true` inside the existing `setState`. Comment: only a valid product barcode reaches the field (#679); a QR code, a wrong check digit or a wrong length is ignored, and a UPC-A is shown in its 13-digit form.

- [ ] **Step 4: Fix the existing tests that fed invalid barcodes through the changed paths** (exact literal swaps; each new value is valid):
  - `app/test/add_product_test.dart`, test "Step 1 scan pre-fills the barcode field": both `'7290000000001'` → `'7290000000015'`. (Leave "system-back with only a barcode entered ..." as is: it types, and dirtiness does not depend on validity.)
  - `add_product_e2e_mode_test.dart`: `'7290000000002'` → `'7290000000022'`, `'7290000000003'` → `'7290000000039'`, `'7290000000004'` → `'7290000000046'` (every occurrence).
  - `add_product_initial_barcode_test.dart`: `'7290000000099'` → `'7290000000091'`, `'7290000000100'` → `'7290000000107'`.
  - `main_container_scan_add_product_test.dart`: `'7290000000099'` → `'7290000000091'`.
  - `add_product_duplicate_barcode_test.dart`: `_known` `'2990428000003'` → `'9520428000037'`, `_unknown` `'2990428999999'` → `'9520428999997'`, `_other` `'72900001'` → `'96385074'`; in "partial barcodes and fast typing issue a single lookup" `'2990428'` → `'9520428'` and `'299042800000'` → `'952042800003'`.

- [ ] **Step 5: Run the wizard tests**
  Run each, one per call, from `<repo>/app`: `flutter test test/widgets/screens/add_product_barcode_validation_test.dart`, `flutter test test/add_product_test.dart`, `flutter test test/widgets/screens/add_product_e2e_mode_test.dart`, `flutter test test/widgets/screens/add_product_initial_barcode_test.dart`, `flutter test test/widgets/screens/add_product_duplicate_barcode_test.dart`, `flutter test test/widgets/screens/main_container_scan_add_product_test.dart`, `flutter test test/widgets/screens/add_product_submit_test.dart`, `flutter test test/widgets/screens/add_product_screen_test.dart`.
  Expected: all PASS.

- [ ] **Step 6: Commit**
  `git -C <repo> add app/lib/screens/add_product_screen.dart app/test/widgets/screens/add_product_barcode_validation_test.dart app/test/add_product_test.dart app/test/widgets/screens/add_product_e2e_mode_test.dart app/test/widgets/screens/add_product_initial_barcode_test.dart app/test/widgets/screens/add_product_duplicate_barcode_test.dart app/test/widgets/screens/main_container_scan_add_product_test.dart`
  `git -C <repo> commit -m "fix(add-product): refuse invalid and in-store barcodes on step 1 (#679)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 5: Scan tab looks up only valid barcodes; manual entry explains

**Files:**
- Modify: `app/lib/screens/search_scan_screen.dart` (`_handleBarcodeScan` first lines, `_buildManualBarcodeEntry`, `ManualBarcodeEntry`)
- Modify: `app/lib/widgets/barcode_not_found_sheet.dart`
- Modify tests: `app/test/widgets/screens/search_scan_screen_test.dart`, `app/test/widgets/screens/search_scan_screen_e2e_mode_test.dart`, `app/test/widgets/screens/manual_barcode_entry_test.dart`, `app/test/widgets/widgets/barcode_not_found_sheet_test.dart`

**Interfaces:**
- Consumes: `Gtin`, `BarcodeProblem` (Task 1); `ScannerService.retailBarcodeOf` (Task 2).
- Produces:
  - `showBarcodeNotFoundSheet(context, {required String barcode, bool canAddProduct = true, String message = BarcodeNotFoundSheet.body})` and `BarcodeNotFoundSheet({super.key, required this.barcode, this.canAddProduct = true, this.message = body})`; the sheet renders `message` where it rendered `body`.
  - `SearchScanScreenState._handleBarcodeScan`: `final barcode = ScannerService.retailBarcodeOf(capture);` replaces the raw read (guard line otherwise unchanged). Inside the `try`, before the lookup: when `Gtin.isInStore(barcode)` → `await showBarcodeNotFoundSheet(context, barcode: barcode, canAddProduct: false, message: BarcodeProblem.inStore.message); return;` (no lookup; the `finally` clears `_scanBusy`). Comment: a shop's in-store code names no product (#679).
  - `ManualBarcodeEntry` becomes a `StatefulWidget` (same public constructor, `maxFieldWidth`, `cardKey`); `onSubmitted` is now called only with the canonical code of a valid barcode. On submit: blank → nothing; `Gtin.canonical(value) == null` → show `BarcodeProblem.invalid.message` as the field's `errorText` (`errorMaxLines: 3`, `errorStyle: AppTypography.labelSmRegular.copyWith(color: context.colors.avoid)`) and do not call `onSubmitted`; valid → clear the error and call `onSubmitted(canonical)`. Editing the field (`onChanged`) clears a shown error. In-store codes are not blocked here; they reach `_handleBarcodeScan` and get the sheet.
  - `_buildManualBarcodeEntry`: `onSubmitted: (barcode) => unawaited(_handleBarcodeScan(BarcodeCapture(barcodes: [Barcode(rawValue: barcode)])))` (the `isNotEmpty` check moves into the widget).

- [ ] **Step 1: Update/add tests.**
  `search_scan_screen_test.dart`:
  - "a gallery barcode runs the scan lookup (SS4)": `'7290000000001'` → `'7290000000015'` (all three).
  - "a successful barcode scan records a history entry": add `const scanned = '7290123456782';`, scan `Barcode(rawValue: scanned)` and assert `productService.lastBarcode == scanned` (the fixture product's own barcode is not a valid GTIN; the fake returns the product anyway).
  - Group "barcode not found (#643)": `unknown` `'7290000000099'` → `'7290000000091'`; `'7290000000100'` → `'7290000000107'` (both).
  - In that group, right after "not found shows the sheet with the barcode, not a SnackBar", add (import `package:app/utils/gtin.dart`):
    - `'a QR code or a mistyped number is ignored: no lookup, no sheet (#679)'`: `await stateOf(tester).handleBarcodeScan(capture('https://example.com/promo?id=1'))` and `capture('7290000066319')`; `service.calls == 0`; `find.byType(BarcodeNotFoundSheet)` findsNothing; no `SnackBar`.
    - `'a UPC-A is looked up in its 13-digit form (#679)'`: `unawaited(stateOf(tester).handleBarcodeScan(capture('042100005264')))`, `pumpSheet` → `service.lastBarcode == '0042100005264'`, sheet shows `'0042100005264'`.
    - `'an in-store code is not looked up and the sheet explains it without the add action (#679)'`: `onAddProduct: (_) async {}`; `unawaited(stateOf(tester).handleBarcodeScan(capture('2900000123458')))` (the call completes only when the sheet closes, like the other sheet tests), `pumpSheet` → `service.calls == 0`, `find.text(BarcodeProblem.inStore.message)` findsOneWidget, `find.text(BarcodeNotFoundSheet.addProductLabel)` findsNothing, `find.text(BarcodeNotFoundSheet.scanAgainLabel)` findsOneWidget; then tap scan-again, `pumpSheet`, and a following scan of `'7290000000091'` runs a lookup (`service.calls == 1`).
  - `search_scan_screen_e2e_mode_test.dart`: `'7290000000001'` → `'7290000000015'` (all occurrences).
  `manual_barcode_entry_test.dart` (import `package:app/utils/gtin.dart`):
  - "submits the trimmed entered barcode": enter `'7290000000015'`, expect `submitted == '7290000000015'`.
  - `'a UPC-A is submitted in its 13-digit form (#679)'`: enter `'042100005264'` → `submitted == '0042100005264'`.
  - `'an invalid number shows the error under the field and is not submitted (#679)'`: enter `'7290000066319'`, receive `TextInputAction.search`, pump → `submitted` null, `find.text(BarcodeProblem.invalid.message)` findsOneWidget.
  - `'editing clears the error'`: after the previous, `enterText(find.byType(TextField), '72900')`, pump → the message findsNothing.
  - `'an empty submit does nothing'`: submit `''` → `submitted` null, no error.
  `barcode_not_found_sheet_test.dart`: add a `String message = BarcodeNotFoundSheet.body` parameter to `_host`, passed through, and the test `'a custom message replaces the body'`: `_host(onResult: (_) {}, canAddProduct: false, message: 'הסבר')` → `find.text('הסבר')` findsOneWidget, `find.text(BarcodeNotFoundSheet.body)` findsNothing, add action findsNothing.

- [ ] **Step 2: Run to verify failure**
  Run: `env -C <repo>/app flutter test test/widgets/screens/manual_barcode_entry_test.dart`
  Run: `env -C <repo>/app flutter test test/widgets/screens/search_scan_screen_test.dart`
  Expected: the new cases FAIL. (Never use `pumpAndSettle` in `search_scan_screen_test.dart`: the laser animation repeats forever; use the file's `pumpSheet` / `pump`.)

- [ ] **Step 3: Implement** the Interfaces block (imports: `../utils/gtin.dart` in `search_scan_screen.dart`; `ScannerService` is already imported). `_ManualBarcodeEntryState` keeps no controller (the `TextField` owns its text; `onSubmitted` gets the value), so there is nothing to dispose.

- [ ] **Step 4: Run tests** (one per call, from `<repo>/app`): `flutter test test/widgets/screens/search_scan_screen_test.dart`, `flutter test test/widgets/screens/search_scan_screen_e2e_mode_test.dart`, `flutter test test/widgets/screens/manual_barcode_entry_test.dart`, `flutter test test/widgets/widgets/barcode_not_found_sheet_test.dart`.
  Expected: all PASS.

- [ ] **Step 5: Commit**
  `git -C <repo> add app/lib/screens/search_scan_screen.dart app/lib/widgets/barcode_not_found_sheet.dart app/test/widgets/screens/search_scan_screen_test.dart app/test/widgets/screens/search_scan_screen_e2e_mode_test.dart app/test/widgets/screens/manual_barcode_entry_test.dart app/test/widgets/widgets/barcode_not_found_sheet_test.dart`
  `git -C <repo> commit -m "fix(scan): look up only valid barcodes; explain mistyped and in-store codes (#679)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 6: Server refuses invalid and in-store barcodes (migration + schema.sql)

**Files:**
- Create: `supabase/migrations/20261225150000_validate_product_barcodes.sql`
- Modify: `supabase/schema.sql` (insert helpers before the comment line `-- Atomically insert a product and its allergen rows (issue #45).`; edit `add_product_with_allergens` and `propose_product_correction`)
- Test: `app/test/tool/barcode_validation_schema_test.dart` (create)
- Modify test: `app/test/tool/verification_functions_schema_test.dart` (the "schema.sql and the migration define each function identically" case)

**Interfaces:**
- Consumes: `BarcodeProblem.serverCode` (Task 1) in the schema test.
- Produces: SQL functions `public.canonical_barcode(text) returns text`, `public.is_in_store_barcode(text) returns boolean` (internal, EXECUTE revoked from `public, anon, authenticated`); `add_product_with_allergens` and `propose_product_correction` (same signatures and grants) raising `BC001` / `BC002`.

- [ ] **Step 1: Write the failing schema test** `barcode_validation_schema_test.dart`, modelled on `verification_functions_schema_test.dart` (copy its `_read`, `_code` and `_function` helpers; import `../../tool/schema_parity.dart` and `package:app/utils/gtin.dart`; `_migrationPath = '../supabase/migrations/20261225150000_validate_product_barcodes.sql'`). Cases:
  - `'the migration declares exactly the four functions'`: `parseDeclarations(migration)` == `{'function|canonical_barcode', 'function|is_in_store_barcode', 'function|add_product_with_allergens', 'function|propose_product_correction'}`.
  - `'schema.sql and the migration define each function identically'` (all four, `_function(schema, n) == _function(migration, n)`).
  - `'the migration is idempotent'`: `_code(migration)` has no `create table`, no `create function ` without `or replace`, no `drop `.
  - `'the helpers are internal, immutable and pin an empty search_path'`: for both helpers, in schema and migration: `_code(fn)` contains `immutable set search_path = ''` and not `security definer`; `_code(sql)` contains `revoke execute on function public.canonical_barcode(text) from public, anon, authenticated;` (and the same for `is_in_store_barcode(text)`), and no `grant execute on function public.canonical_barcode(` / `public.is_in_store_barcode(`.
  - `'canonical_barcode is the app rule'`: contains `if v_len not in (8, 12, 13, 14) then return null;`, `return '0' || v_code;`, `if v_len = 14 and left(v_code, 1) = '0' then return substr(v_code, 2);`, `case when i % 2 = 1 then 3 else 1 end`.
  - `'is_in_store_barcode covers the 2, 02 and 04 prefixes'`: contains `length(p_canonical) = 13 and (left(p_canonical, 1) = '2' or left(p_canonical, 2) in ('02', '04'))`.
  - `'add_product_with_allergens refuses before writing and stores the canonical barcode'`: in `_code(_function(migration, 'add_product_with_allergens'))`: index of `errcode = 'bc001'` and of `errcode = 'bc002'` are ≥ 0 and less than index of `insert into public.products`; contains `p_name_he, v_barcode, p_brand_id` and `'barcode', v_barcode,`; does not contain `p_name_he, p_barcode` nor `'barcode', p_barcode`; still contains the #623 guard `if caller_id is null then`.
  - `'propose_product_correction refuses before comparing and stores the canonical barcode'`: in `_code(_function(migration, 'propose_product_correction'))`, the indexes of `errcode = 'bc001'` and `errcode = 'bc002'` are ≥ 0 and less than the index of `select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) into v_changes`; it contains `p_changes := jsonb_set(p_changes, '{barcode}', to_jsonb(v_barcode));`; the #646 removal refusal text (`'a correction cannot remove the barcode or the label photo'`) is still present.
  - `'the server codes are the ones the app maps'`: for each `BarcodeProblem p`, `_code(migration)` contains `"errcode = '${p.serverCode.toLowerCase()}'"`.
  In `verification_functions_schema_test.dart`, change "schema.sql and the migration define each function identically" to compare each schema function with **the newest migration that defines it**: add `const _migrationsDir = '../supabase/migrations';` and a helper `String _latestDefinition(String name)` that lists `*.sql` files in `_migrationsDir`, sorts by path, and returns `_function(sql, name)` of the last file whose text matches `create or replace function public\.$name\(` (same approach as `_latestRpcMigration` in `add_product_pending_review_rpc_test.dart`). Rename the test `'schema.sql defines each function as the newest migration that defines it'`. Leave every other case reading the #646 migration unchanged.

- [ ] **Step 2: Run to verify failure**
  Run: `env -C <repo>/app flutter test test/tool/barcode_validation_schema_test.dart`
  Expected: FAIL (migration file missing).

- [ ] **Step 3: Write the migration** `supabase/migrations/20261225150000_validate_product_barcodes.sql`, assembled in this order (this assembly was built and run on Postgres while planning: applied twice in one transaction plus every check in Step 6, all passing):
  1. Header and helpers, verbatim:

```sql
-- Issue #679: only real product barcodes are stored.
--
-- The barcode connects the package in the user's hand to a verdict, so a
-- wrong one shows another product's verdict. Two internal helpers decide
-- what a product barcode is, and the add and correction functions (#646)
-- refuse anything else:
--   canonical_barcode(text)    the barcode's canonical form when it has 8,
--     12, 13 or 14 digits with a correct GS1 check digit, else null. A
--     12-digit UPC-A gains a leading zero and a 14-digit code that starts
--     with 0 loses it, so a UPC-A and the same number with a leading zero
--     are stored (and looked up) as one 13-digit code. The app's
--     Gtin.canonical (app/lib/utils/gtin.dart) is the same rule.
--   is_in_store_barcode(text)  a canonical 13-digit code with a GS1
--     restricted-circulation prefix: 2 (a shop's own codes, printed on
--     weighed goods) or 02 / 04 (the UPC-A forms). Another shop can use the
--     same number for a different product.
--
-- add_product_with_allergens stores the canonical barcode (a blank one is
-- null) and refuses an invalid barcode with SQLSTATE BC001 and an in-store
-- code with BC002, before anything is written. propose_product_correction
-- refuses the same with the same codes, and compares and stores a new
-- barcode in its canonical form. The app shows both codes in Hebrew
-- (BarcodeProblem in app/lib/utils/gtin.dart).
--
-- Existing rows are not rewritten. Idempotent: every statement is a create
-- or replace, a revoke or a grant. Kept in sync with supabase/schema.sql.

-- 1. Internal helpers (no EXECUTE for clients) -----------------------------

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
    return '0' || v_code;
  end if;
  if v_len = 14 and left(v_code, 1) = '0' then
    return substr(v_code, 2);
  end if;
  return v_code;
end;
$$;

create or replace function public.is_in_store_barcode(p_canonical text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce(
    length(p_canonical) = 13
      and (left(p_canonical, 1) = '2' or left(p_canonical, 2) in ('02', '04')),
    false
  );
$$;

revoke execute on function public.canonical_barcode(text) from public, anon, authenticated;
revoke execute on function public.is_in_store_barcode(text) from public, anon, authenticated;

-- 2. add_product_with_allergens ---------------------------------------------

```

  2. The `add_product_with_allergens` statement copied **unchanged** from `supabase/migrations/20261225140000_add_verification_functions.sql` (from `create or replace function public.add_product_with_allergens(` through the first `$$;` after it), then these four exact edits (each old text occurs once in that statement):
     - `  caller_id uuid := auth.uid();\nbegin\n` → `  caller_id uuid := auth.uid();\n  v_barcode text := nullif(btrim(p_barcode), '');\nbegin\n`
     - after the session guard's `            hint = 'Sign in (anonymously) before adding a product.';\n  end if;\n` and its blank line, insert:

```sql
  -- Only a real product barcode is stored, in its canonical form (#679): a
  -- UPC-A and the same number with a leading zero are one product. A blank
  -- barcode is no barcode. A shop's in-store code names no product: another
  -- shop can use the same number for a different one.
  if v_barcode is not null then
    v_barcode := public.canonical_barcode(v_barcode);
    if v_barcode is null then
      raise exception 'the barcode is not a valid product barcode'
        using errcode = 'BC001',
              hint = '8, 12, 13 or 14 digits with a correct GS1 check digit.';
    end if;
    if public.is_in_store_barcode(v_barcode) then
      raise exception 'the barcode is an in-store code'
        using errcode = 'BC002',
              hint = 'Shops print these on weighed goods; another shop can use the same number.';
    end if;
  end if;

```
     - `    p_name_he, p_barcode, p_brand_id, p_category,` → `    p_name_he, v_barcode, p_brand_id, p_category,`
     - `      'barcode', p_barcode,` → `      'barcode', v_barcode,`
  3. Then, verbatim:

```sql


grant execute on function public.add_product_with_allergens(
  text, text, uuid, text, text, boolean, text, uuid[], uuid[], text, text, text, text
) to anon, authenticated;

-- 3. propose_product_correction ---------------------------------------------

```
  4. The `propose_product_correction` statement copied unchanged from the same #646 migration (through its first `$$;`), with two edits:
     - `  v_revision_id uuid;\nbegin\n` → `  v_revision_id uuid;\n  v_barcode text;\nbegin\n`
     - immediately before the line `  -- Keep only the fields that change.` insert:

```sql
  -- A new barcode must be a real product barcode and is compared and stored
  -- in its canonical form (#679), so a UPC-A equal to the current barcode is
  -- no change. A blank or null barcode is left to the removal check below.
  if nullif(btrim(p_changes ->> 'barcode'), '') is not null then
    v_barcode := public.canonical_barcode(p_changes ->> 'barcode');
    if v_barcode is null then
      raise exception 'the barcode is not a valid product barcode'
        using errcode = 'BC001';
    end if;
    if public.is_in_store_barcode(v_barcode) then
      raise exception 'the barcode is an in-store code'
        using errcode = 'BC002';
    end if;
    p_changes := jsonb_set(p_changes, '{barcode}', to_jsonb(v_barcode));
  end if;

```
  5. Then, verbatim:

```sql


revoke execute on function public.propose_product_correction(uuid, jsonb, text[], text) from public, anon;
grant execute on function public.propose_product_correction(uuid, jsonb, text[], text) to authenticated;
```

- [ ] **Step 4: Mirror it in `supabase/schema.sql`.**
  - Insert, immediately before the line `-- Atomically insert a product and its allergen rows (issue #45).`, a comment block `-- Product barcodes (issue #679): canonical_barcode and is_in_store_barcode decide what a product barcode is; add_product_with_allergens and propose_product_correction refuse anything else (BC001 invalid, BC002 in-store).` + `-- Migration: supabase/migrations/20261225150000_validate_product_barcodes.sql (issue #679).`, then the two helper functions and their two `revoke` lines exactly as in the migration, and a blank line.
  - In the comment block above `add_product_with_allergens` add, after its `-- Migration: ...20261225140000...` line: `-- Barcode validation (issue #679): the barcode is stored canonical; an invalid one is refused with BC001 and an in-store code with BC002.` + `-- Migration: supabase/migrations/20261225150000_validate_product_barcodes.sql (issue #679).`
  - Apply the same four edits to `add_product_with_allergens` and the same two edits to `propose_product_correction` in `schema.sql` (each old text occurs exactly once in `schema.sql`; verified while planning).

- [ ] **Step 5: Run the schema tests**
  Run (one per call, from `<repo>/app`): `flutter test test/tool/barcode_validation_schema_test.dart`, `flutter test test/tool/verification_functions_schema_test.dart`, `flutter test test/tool/add_product_pending_review_rpc_test.dart`, `flutter test test/tool/schema_parity_test.dart`.
  Expected: all PASS.

- [ ] **Step 6: Behaviour check on a scratch transaction (only if a local Supabase DB container runs).**
  Run: `docker ps --format '{{.Names}}'`. If `supabase_db_allergy-detector` is not listed, skip this step and say so in the PR body. Otherwise (the stack may be shared and behind on migrations, so never reset it):
  1. Run: `mktemp -d` and use that directory (call it `<scratch>`).
  2. Write `<scratch>/checks.sql` with exactly this content:

```sql
do $$
begin
  assert public.canonical_barcode('7290000066318') = '7290000066318', 'ean13';
  assert public.canonical_barcode('7290000066319') is null, 'wrong digit';
  assert public.canonical_barcode('96385074') = '96385074', 'ean8';
  assert public.canonical_barcode('042100005264') = '0042100005264', 'upca';
  assert public.canonical_barcode('09520428000037') = '9520428000037', 'gtin14 zero';
  assert public.canonical_barcode('19520428000034') = '19520428000034', 'gtin14';
  assert public.canonical_barcode(' 7290000066318 ') = '7290000066318', 'trim';
  assert public.canonical_barcode('https://example.com/promo?id=1') is null, 'url';
  assert public.canonical_barcode('') is null, 'empty';
  assert public.canonical_barcode('2990428000003') is null, 'old fixture';
  assert public.is_in_store_barcode('2900000123458'), 'instore 2';
  assert public.is_in_store_barcode('0200000000011'), 'instore 02';
  assert public.is_in_store_barcode('0420000000013'), 'instore 04';
  assert not public.is_in_store_barcode('9520428000037'), 'fixture prefix';
  assert not public.is_in_store_barcode(null), 'null';
end;
$$;
select set_config('request.jwt.claims', '{"sub":"e2e00000-0000-4000-8004-0000000000ff","role":"authenticated"}', true);
select set_config('request.jwt.claim.sub', 'e2e00000-0000-4000-8004-0000000000ff', true);
insert into auth.users (id, instance_id, aud, role, email)
values ('e2e00000-0000-4000-8004-0000000000ff', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'barcode-check@example.test');
do $$
declare
  v_id uuid;
  v_code text;
begin
  begin
    perform public.add_product_with_allergens('x', '7290000066319');
    raise exception 'expected BC001';
  exception when sqlstate 'BC001' then null;
  end;
  begin
    perform public.add_product_with_allergens('x', '2900000123458');
    raise exception 'expected BC002';
  exception when sqlstate 'BC002' then null;
  end;
  select id, barcode into v_id, v_code from public.add_product_with_allergens('בדיקת ברקוד', '042100005264');
  assert v_code = '0042100005264', 'stored canonical';
  assert (select changes ->> 'barcode' from public.product_revisions where product_id = v_id) = '0042100005264', 'revision canonical';
  select barcode into v_code from public.add_product_with_allergens('בלי ברקוד', '   ');
  assert v_code is null, 'blank is null';
  begin
    perform public.propose_product_correction(v_id, '{"barcode":"2900000123458"}'::jsonb);
    raise exception 'expected BC002 correction';
  exception when sqlstate 'BC002' then null;
  end;
  begin
    perform public.propose_product_correction(v_id, '{"barcode":"7290000066319"}'::jsonb);
    raise exception 'expected BC001 correction';
  exception when sqlstate 'BC001' then null;
  end;
  begin
    perform public.propose_product_correction(v_id, '{"barcode":"042100005264"}'::jsonb);
    raise exception 'expected 22023 no change';
  exception when sqlstate '22023' then null;
  end;
  perform public.propose_product_correction(v_id, '{"barcode":"09520428000037"}'::jsonb);
  assert exists (select 1 from public.product_revisions where product_id = v_id and kind = 'edit' and changes ->> 'barcode' = '9520428000037'), 'correction canonical';
end;
$$;
select 'ALL CHECKS PASSED';
```
  3. Run: `docker exec supabase_db_allergy-detector psql -U postgres -tAc "select version from supabase_migrations.schema_migrations order by version"` and note which repo migrations are missing.
  4. Build `<scratch>/run.sql` in one command: `{ printf 'begin;\n'; for f in <each missing migration file, in order, from <repo>/supabase/migrations>; do cat "$f"; printf '\n'; done; cat <repo>/supabase/migrations/20261225150000_validate_product_barcodes.sql <repo>/supabase/migrations/20261225150000_validate_product_barcodes.sql <scratch>/checks.sql; printf '\nrollback;\n'; } > <scratch>/run.sql` (the new migration twice proves it is idempotent).
  5. Run: `docker exec -i supabase_db_allergy-detector psql -U postgres -v ON_ERROR_STOP=1 -q < <scratch>/run.sql`
     Expected: ends with `ALL CHECKS PASSED`, exit 0.
  6. Run: `docker exec supabase_db_allergy-detector psql -U postgres -tAc "select count(*) from pg_proc where proname = 'canonical_barcode'"` → `0` if the stack lacked the migration before (nothing persisted).
  7. If the stack already had every migration up to `20261225140000` and you may migrate it (it is your own stack, not shared), `scripts/e2e/check-schema-parity.sh` after `supabase migration up --local` (from `<repo>/supabase`) must exit 0; otherwise record in the PR body that parity was checked host-side only (`schema_parity_test.dart` + the identical-definition tests).

- [ ] **Step 7: Commit**
  `git -C <repo> add supabase/migrations/20261225150000_validate_product_barcodes.sql supabase/schema.sql app/test/tool/barcode_validation_schema_test.dart app/test/tool/verification_functions_schema_test.dart`
  `git -C <repo> commit -m "feat(db): add and correction functions refuse invalid and in-store barcodes (#679)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 7: E2E fixtures get valid barcodes under a new reserved prefix

**Files:**
- Modify: `app/integration_test/support/fixtures/e2e_fixture_data.dart` (header convention comment, `E2eBarcodes`, every `barcode:`, `searchSeries`)
- Modify: `app/integration_test/support/suite_c/suite_c_data.dart`
- Modify tests: `app/test/e2e_fixtures/e2e_fixture_data_test.dart`, `app/test/e2e_fixtures/suite_c_manifest_test.dart`, `app/test/tool/e2e_seed_plan_test.dart`
- Modify docs: `scripts/README.md`, `docs/testing/e2e-suite-c.md`

**Interfaces:**
- Consumes: `Gtin` (Task 1) in host tests only. `e2e_fixture_data.dart` must stay import-free (the seed CLI runs it on the plain Dart VM), so it gets its own private `String _withCheckDigit(String body)` (same algorithm as `Gtin.checkDigit`; uses only `String.codeUnitAt`).
- Produces: `E2eBarcodes.reservedPrefix = '9520428'`, `known = '9520428000037'`, `unknown = '9520428999997'`; `SuiteCData.barcodePrefix` stays `'${E2eBarcodes.reservedPrefix}7'` (`'95204287'`).

- [ ] **Step 1: Write the failing tests.**
  `e2e_fixture_data_test.dart` group `barcodes` (import `package:app/utils/gtin.dart`): add `'every fixture barcode is a valid product barcode the add flow accepts (#679)'`: for every `E2eProducts.all` barcode plus `E2eBarcodes.known` and `E2eBarcodes.unknown`: `Gtin.canonical(c) == c` and `Gtin.problemForAdding(c)` is null. Add `'the reserved prefix is the GS1 example prefix 952'`: `E2eBarcodes.reservedPrefix == '9520428'`.
  `suite_c_manifest_test.dart` "barcodes are 13 digits inside the reserved prefix ...": add inside the loop `expect(Gtin.problemForAdding(b), isNull, reason: b); expect(Gtin.canonical(b), b);`.
  `e2e_seed_plan_test.dart`: `'barcode': '2990428000002'` → `'9520428000020'`; `'(barcode.like.2990428*,'` → `'(barcode.like.9520428*,'`.

- [ ] **Step 2: Run to verify failure**
  Run: `env -C <repo>/app flutter test test/e2e_fixtures/e2e_fixture_data_test.dart`
  Expected: FAIL (old codes have wrong check digits and start with 2).

- [ ] **Step 3: Update the fixtures.**
  - Header comment: "Fixture barcodes are 13 digits: [E2eBarcodes.reservedPrefix], a 5-digit serial and the GS1 check digit, so the app's barcode rule (#679) accepts them. `952` is the GS1 prefix for examples, so no real product uses it."
  - `E2eBarcodes`: `reservedPrefix = '9520428'`, `known = '9520428000037'`, `unknown = '9520428999997'` (keep the doc comments).
  - Product barcodes: noAllergens `9520428000013`, mayContainMilk `9520428000020`, containsPeanut `9520428000037`, containsPeanutMayContainMilk `9520428000044`, unselectedOnly `9520428000051`, everyAllergen `9520428000068`, noBrand `9520428000075`, noImage `9520428000082`, longHebrewName `9520428000099`, mixedBidi `9520428000105`, ingredientsHighlight `9520428000112`, unverified `9520428000129`.
  - `searchSeries`: `barcode: _withCheckDigit('${E2eBarcodes.reservedPrefix}${n.toString().padLeft(5, '0')}')` (yields `9520428000136` … `9520428000242`); add the top-level private helper with a doc comment saying it mirrors `Gtin.checkDigit` and a test pins every fixture against `Gtin`.
  - `suite_c_data.dart`: prefix comment "`95204287`: inside the fixture prefix, but no fixture barcode uses it."; `add01Barcode = '9520428700012'`, `add02Barcode = '9520428700029'`, `add03Barcode = '9520428700036'`, `add04Barcode = '9520428700043'`, `myr01Barcode = '9520428700050'`.
  - `scripts/README.md`: line "every product whose barcode starts with `2990428`;" → `9520428`; the conventions line "barcodes `2990428000NNN`" → "barcodes `9520428` + 5-digit serial + GS1 check digit (`952` is the GS1 prefix for examples; #679)"; the product table's barcode column with the values above (series row: `9520428000136 … 242`); the `E2eBarcodes.known` / `unknown` bullets with `9520428000037` / `9520428999997`.
  - `docs/testing/e2e-suite-c.md`: `29904287` → `95204287` (both lines).

- [ ] **Step 4: Run the tests** (one per call, from `<repo>/app`): `flutter test test/e2e_fixtures/e2e_fixture_data_test.dart`, `flutter test test/e2e_fixtures/suite_c_manifest_test.dart`, `flutter test test/tool/e2e_seed_plan_test.dart`.
  Expected: all PASS. Then `git -C <repo> grep -n "2990428"` must print only old plan files under `docs/superpowers/plans/` (history; leave them).

- [ ] **Step 5: Commit**
  `git -C <repo> add app/integration_test/support/fixtures/e2e_fixture_data.dart app/integration_test/support/suite_c/suite_c_data.dart app/test/e2e_fixtures/e2e_fixture_data_test.dart app/test/e2e_fixtures/suite_c_manifest_test.dart app/test/tool/e2e_seed_plan_test.dart scripts/README.md docs/testing/e2e-suite-c.md`
  `git -C <repo> commit -m "test(e2e): valid fixture barcodes under the GS1 example prefix 9520428 (#679)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 8: Specs and tracker (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` (§7, new item 11 after item 10, before `### 7.10`)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md` (§7.9, new last bullet after "- No Stitch art and no golden exist for this state.")
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 2 `search-scan`, row 6 `add-product-step-1-barcode`, Tier 2 row "add-product step-1 — inline validation" only)

- [ ] **Step 1: add-product-step-1 §7 item 11** — "**Barcode validation — resolved (#679).** The barcode stays optional, but a non-empty one must be a product barcode: 8, 12, 13 or 14 digits with a correct GS1 check digit (`Gtin` in `utils/gtin.dart`), and not a shop's in-store code (13 digits starting with 2, 02 or 04). The scanner reads only EAN-13, EAN-8, UPC-A and UPC-E and fills the field with the first valid code of a frame, in its canonical form (a UPC-A gets its leading zero); QR codes and misread numbers never reach the field. Error copy below the field, same style as item 6: "מספר הברקוד לא תקין. בדקו את הספרות ונסו שוב." or the in-store explanation "זה ברקוד שהחנות מדפיסה על מוצרים במשקל, והוא לא מזהה מוצר: חנות אחרת יכולה להשתמש באותו מספר למוצר אחר." It appears right after a scan or for a pre-filled barcode, and for typed input once the field loses focus. Continue stays disabled while the barcode is invalid. The server refuses the same (`BC001` invalid, `BC002` in-store) and the step-4 banner shows the same Hebrew text."
- [ ] **Step 2: search-scan §7.9 bullet** — "- **Only real product barcodes (#679).** The camera and the gallery read only EAN-13, EAN-8, UPC-A and UPC-E and use the first valid code (`ScannerService.retailBarcodeOf`); QR codes and misread numbers are ignored. A UPC-A is looked up in its 13-digit form. On web, manual entry shows "מספר הברקוד לא תקין. בדקו את הספרות ונסו שוב." under the field instead of looking the number up, and never opens this sheet. A shop's in-store code (13 digits starting with 2, 02 or 04) is not looked up: this sheet opens with the in-store explanation as its body and without "הוספת המוצר"."
- [ ] **Step 3: index.md rows (only these three).** Code stays ✓; V-Art cells unchanged (no golden changes).
  - Row 2, V-Spec cell: before its closing `)` (right after `a failed lookup keeps the "שגיאה בחיפוש מוצר" SnackBar (\`BarcodeLookup\`)`), append `; 2026-12-25 #679: only valid product barcodes are looked up (§7.9): camera and gallery read EAN-13/EAN-8/UPC-A/UPC-E only and take the first valid code, a UPC-A is looked up in its 13-digit form, web manual entry shows "מספר הברקוד לא תקין. בדקו את הספרות ונסו שוב." under the field, and an in-store code opens the sheet with its explanation and no "הוספת המוצר"`.
  - Row 6, V-Spec cell: before its closing `)` (right after `under the new \`brands_contributor_insert_unverified\` RLS policy`), append `; 2026-12-25 #679: a non-empty barcode must be a valid product barcode and not an in-store code (§7 item 11): Hebrew error under the field, Continue disabled, only valid scans fill the field, submit sends the canonical form, server refusals BC001/BC002 shown in Hebrew`.
  - Tier 2 row "add-product step-1 — inline validation", Code cell: before its closing `)` (right after `Covered by the invalid→valid transition test in \`add_product_test\``), append `; #679: the barcode field shows "מספר הברקוד לא תקין. בדקו את הספרות ונסו שוב." or the in-store explanation and blocks המשך, covered by \`add_product_barcode_validation_test\``.
  If PR #690 or #691 merged first and row 2 changed, keep their notes and add this one at the end of the same V-Spec cell.
- [ ] **Step 4: Check** `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` prints nothing.
- [ ] **Step 5: Commit**
  `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md`
  `git -C <repo> commit -m "docs(specs): barcode validation on step 1 and the Scan tab (#679)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 9: Full verification

- [ ] **Step 1:** `env -C <repo>/app flutter pub get` → exit 0.
- [ ] **Step 2:** `env -C <repo>/app flutter analyze lib test` → "No issues found!". Fix any finding in the files this plan touched, then re-run.
- [ ] **Step 3:** `env -C <repo>/app flutter test` → all tests pass (record the count for the PR). Goldens run in this suite on Linux; none should change. If a golden fails, do not regenerate it: find the cause (no screen in this plan changes in a golden state).
- [ ] **Step 4:** `env -C <repo>/app flutter analyze integration_test` → no issues (fixtures changed).
- [ ] **Step 5:** if anything had to be fixed, commit it: `git -C <repo> add <files>` then `git -C <repo> commit -m "fix: <what> (#679)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`.

### Task 10: Drift check, PR, issue comment (A7–A9)

- [ ] **Step 1 (A7):** `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Every listed commit must be this plan's (the plan commit plus Tasks 1–9). Any foreign commit → release the claim (`gh issue edit 679 --repo Maortz/allergy-detector --remove-label agent-in-progress`) and return `STOPPED foreign commits on branch`. If master moved and conflicts (see Risks), `git -C <repo> rebase origin/master`, resolve as the Risks section says, re-run Task 9 Steps 2–3.
- [ ] **Step 2 (A8):** `git -C <repo> push -u origin agent/issue-679-barcode-validation`, then `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-679-barcode-validation --title "fix(safety): only real product barcodes can be scanned, looked up or saved (#679)" --body-file <scratch>/pr.md`, where `<scratch>/pr.md` holds: `Closes #679`; a change summary (shared `Gtin` rule + canonical form; scanner retail formats + first valid code + UPC-E expansion; wizard error/Continue gating/canonical submit/BC001-BC002 Hebrew; Scan tab: ignored invalid scans, manual-entry error, in-store sheet; server: migration `20261225150000_validate_product_barcodes.sql` + `schema.sql`; E2E prefix `9520428`; specs + tracker rows); results of `flutter analyze lib test`, `flutter test` (count), the schema tests, and the Task 6 Step 6 SQL check (or why it was skipped) and parity; "Goldens: none changed"; "Not done: existing DB rows are not rewritten; `supabase/seed.sql` base products keep their old 8-digit codes"; the conflict note for PRs #690/#691. End the body with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. No absolute local paths anywhere.
- [ ] **Step 3 (A9):** `gh issue comment 679 --repo Maortz/allergy-detector --body "PR opened: <PR url>"`, then `gh issue edit 679 --repo Maortz/allergy-detector --remove-label agent-in-progress`.
- [ ] **Step 4:** return `PR_OPENED <url>`.
