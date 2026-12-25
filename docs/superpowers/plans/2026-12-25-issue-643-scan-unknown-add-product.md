# Issue #643: Unknown barcode leads to adding the product — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, in one session (no sub-agents). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When a scanned / typed / gallery barcode is not in the catalog, the Scan tab shows a not-found sheet with the barcode and two actions, "הוספת המוצר" (opens the add-product wizard with the barcode filled in, through the same `MainContainer` entry as the Community tab) and "סריקה נוספת"; when the wizard ends the user is back on the Scan tab. A failed lookup keeps today's error SnackBar.

**Architecture:** The barcode lookup (cache → catalog) moves out of `SearchScanScreenState` into a small `BarcodeLookup` service returning a sealed `BarcodeLookupResult` (`BarcodeFound` / `BarcodeNotFound`); a failed lookup throws, so an error can never become "not found". A new `BarcodeNotFoundSheet` widget (modal bottom sheet) reports the not-found state. `SearchScanScreen` gains an `onAddProduct` callback that `MainContainer` wires to its existing `_navigateToAddProduct`, which now takes an `initialBarcode` and an `AddProductOrigin` (`community` / `scan`, pure enum with the bottom-nav `tabIndex`). The wizard pre-fills the barcode and forwards the origin to the success screen, whose CTA and active tab follow it.

**Tech Stack:** Flutter / Dart 3.11 (sealed classes, switch expressions, records), `mobile_scanner`, `shared_preferences` (via `SearchCache`), `flutter_test`, `integration_test`.

**Spec:** GitHub issue #643 (acceptance criteria below); `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md`; `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-success.md`; release context `docs/superpowers/specs/2026-12-24-community-verification-design.md` (A4, Wave 1, no blockers).

Issue #643 acceptance criteria (verbatim):
- When a barcode is not found (live scan, manual entry or barcode from an image), the app says so, shows the barcode, and offers "הוספת המוצר" and "סריקה נוספת"
- "הוספת המוצר" opens the add-product wizard with the barcode filled in and the brand list loaded, the same as from the Community tab
- After finishing or leaving the wizard the user is back on the Scan tab with scanning working
- A failed lookup (offline, server error) keeps the current error message and never claims that the product is missing
- `search-scan.md` describes the new state; widget tests cover found, not found and error (no `pumpAndSettle` in `search_scan_screen_test.dart`, see CLAUDE.md)
- Out of scope: asking the user to sign in before adding.

**State at hand-off:** the planning agent already created and checked out branch `agent/issue-643-scan-unknown-add-product` from an up-to-date `master` (A3 done). Execution starts at Task 1. This plan file is committed together with the change (Task 1's commit adds it).

## Global Constraints

- Run every command one at a time: no `&&` chaining, one shell command per tool call. `<repo>` is the repository root; substitute your checkout path when running, but write `<repo>` in anything committed or published (plan, docs, commit messages, PR body, issue comments). Never write an absolute local path anywhere committed.
- Flutter commands run in `<repo>/app` (e.g. `env -C <repo>/app flutter test ...`). Debug only: never a release-mode build. Do not touch the hosted Supabase database. Do not run the E2E runner locally (it resets the shared stack); E2E changes are verified in CI via the `run-e2e` PR label.
- **Never `pumpAndSettle` in `search_scan_screen_test.dart`** or in any test that mounts `MainContainer` / `SearchScanScreen` without `E2EAppServices`: the Scan laser repeats forever. Use `tester.pump()` + `tester.pump(const Duration(milliseconds: 300))` (sheet animation) or a loop of 50 ms pumps.
- All UI copy is hard-coded Hebrew, RTL-first: every new widget subtree that may be built outside the screen's own `Directionality` (a modal sheet is built by the root Navigator) wraps itself in `Directionality(textDirection: TextDirection.rtl)`. RTL-only testing: never add LTR variants.
- Theme tokens only: `AppSpacing`, `AppTypography`, `Theme.of(context).colorScheme` / `context.colors`. No hard-coded colours or font sizes.
- Business logic out of widgets (the lookup lives in `BarcodeLookup`), `const` constructors where possible, every controller disposed (no new controllers are introduced).
- Exact copy (do not paraphrase):
  - Sheet title: `מוצר לא נמצא במאגר` (same string as today's SnackBar)
  - Sheet body: `אפשר להוסיף את המוצר למאגר, והקהילה תבדוק אותו.`
  - Sheet barcode label: `ברקוד`
  - Actions: `הוספת המוצר` (icon `Icons.add`), `סריקה נוספת` (icon `Icons.qr_code_scanner`)
  - Lookup error SnackBar (unchanged): `שגיאה בחיפוש מוצר`
  - Success CTA for the scan origin: `חזרה לסריקה` (icon `Icons.qr_code_scanner`); community origin keeps `חזרה לקהילה` (icon `Icons.groups`)
- New `AppKeys` constants go next to the other scan keys (after `scanManualBarcode`), never at the end of the file.
- No new design-decision (DD) number, no migration, no golden regeneration expected (no existing golden renders a changed state).
- Commit footer on every commit: `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`.

## Review Focus

1. **Offline / server error during the lookup** → the `שגיאה בחיפוש מוצר` SnackBar, never the not-found sheet. Pinned in Task 1 (`a failed lookup throws, never not found`) and Task 3 (`a failed lookup keeps the error SnackBar and shows no sheet`).
2. **The camera keeps detecting the same unknown barcode while the sheet is open** → exactly one sheet and one lookup (`_scanBusy` stays true while the sheet is awaited). Pinned in Task 3 (`repeat detections while the sheet is open open no second sheet`).
3. **The user dismisses the sheet by tapping outside / system back** → treated as "סריקה נוספת", and the next scan runs a new lookup. Pinned in Task 2 (`tapping outside the sheet counts as scan again`) and Task 3 (`scan again closes the sheet and the next scan runs`).
4. **Leaving the wizard right after it opened with the pre-filled barcode** → no "discard your input?" (D-1) dialog, but an edited barcode still asks. Pinned in Task 4 (`the untouched pre-filled barcode exits without the D-1 dialog`, `an edited barcode still asks before leaving`).
5. **A host that does not wire `onAddProduct`** (anything other than `MainContainer`) → the sheet hides "הוספת המוצר" instead of showing a dead button. Pinned in Task 2 (`canAddProduct false hides the add action`) and Task 3 (`without onAddProduct the sheet offers only scan again`).

## Shared-file / open-PR risks (read before starting)

- **PR #622 (issue #505)** rewrites `MainContainerState._navigateToAddProduct` (brand loading, `_openingAddProduct` guard, `await Navigator.push`, brand reload). This plan changes the same method's signature and wizard arguments, so whichever merges second gets a conflict there. Resolution when rebasing/merging onto a master that has #622: keep #622's body entirely and add only (a) the `{String? initialBarcode, AddProductOrigin origin = AddProductOrigin.community}` parameters, (b) `initialBarcode: initialBarcode, origin: origin,` in the `AddProductWizard(...)` call, (c) `_onNavIndexChanged(origin.tabIndex)` instead of `_onNavIndexChanged(2)`. Because the Scan entry calls the very same method, the brand list #622 loads reaches the scan path too: that is how "brand list loaded, the same as from the Community tab" is satisfied (on today's master both entries pass no brands). Do NOT copy #622's brand loading into this branch.
- **PR #668 (issue #640)** edits `index.md` row 3 (the line right below row 2, which this plan edits): adjacent-line conflict, resolve by keeping both edits. It also edits `app/lib/core/app_keys.dart` (product-status doc line, not adjacent to the scan keys), `suite_b_test.dart` (SRC-16, far from SCN-02), `suite_b_shots.dart` (adds a shot near line 131; this plan edits the SCN-02 description near line 149) and `docs/testing/e2e-suites.md` (adds the SRC-16 row two rows above SCN-02). Those should merge cleanly; if not, keep both sides.
- **PR #666 (issue #642)** edits `index.md` rows 4/5 and `product_service.dart` / `search_cache.dart`. This plan does not edit `product_service.dart` or `search_cache.dart`.
- `index.md` row 6 (add-product step 1) is NOT edited by this plan (its status columns do not change, and #622 edits that row); the step-1 pre-fill behaviour is documented in `search-scan.md` §7.9.

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `app/lib/services/barcode_lookup.dart` | Create | `BarcodeLookupResult` (sealed) + `BarcodeLookup.lookup(barcode, now:)`: barcode cache first, then the catalog; errors propagate |
| `app/lib/models/add_product_origin.dart` | Create | `enum AddProductOrigin { community, scan }` with `tabIndex` (pure Dart) |
| `app/lib/widgets/barcode_not_found_sheet.dart` | Create | `BarcodeNotFoundAction`, `showBarcodeNotFoundSheet(...)`, `BarcodeNotFoundSheet` widget + copy constants |
| `app/lib/core/app_keys.dart` | Modify | `scanNotFoundAddProduct`, `scanNotFoundScanAgain` next to the scan keys |
| `app/lib/screens/search_scan_screen.dart` | Modify | uses `BarcodeLookup`; not-found → sheet; new `onAddProduct` param |
| `app/lib/screens/add_product_screen.dart` | Modify | `initialBarcode`, `origin` params; pre-fill; `_hasUnsavedData` ignores the untouched pre-fill; forwards `origin` |
| `app/lib/screens/add_product_success_screen.dart` | Modify | `origin` param drives CTA copy/icon and active bottom-nav tab |
| `app/lib/screens/main_container.dart` | Modify | `_navigateToAddProduct({initialBarcode, origin})`; wires `SearchScanScreen.onAddProduct` |
| `app/test/unit/services/barcode_lookup_test.dart` | Create | lookup unit tests |
| `app/test/widgets/widgets/barcode_not_found_sheet_test.dart` | Create | sheet tests |
| `app/test/widgets/screens/search_scan_screen_test.dart` | Modify | not-found / error / found coverage; fix the test that awaited the old SnackBar path |
| `app/test/widgets/screens/add_product_initial_barcode_test.dart` | Create | wizard pre-fill, no duplicate lookup, exit-dialog rules |
| `app/test/widgets/screens/add_product_success_screen_test.dart` | Modify | scan-origin CTA + tab |
| `app/test/widgets/screens/add_product_submit_test.dart` | Modify | wizard forwards `origin` to the success screen |
| `app/test/widgets/screens/main_container_scan_add_product_test.dart` | Create | Scan hand-off opens the wizard; leaving/finishing lands on Scan; Community unchanged |
| `app/integration_test/support/pages/scan_page.dart` | Modify | not-found sheet finders (replace `notFoundSnack`) |
| `app/integration_test/support/pages/add_product_page.dart` | Modify | `closeButton` finder |
| `app/integration_test/suite_b_test.dart` | Modify | SCN-02 asserts the sheet, the hand-off and the return |
| `app/integration_test/support/suite_b/suite_b_shots.dart` | Modify | SCN-02 shot description |
| `docs/testing/e2e-suites.md` | Modify | SCN-02 row |
| `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md` | Modify | §5 rows + new §7.9 |
| `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-success.md` | Modify | §1 exit note + new §7.8 |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Modify | rows 2 and 10 only |

---

### Task 1: `BarcodeLookup` service (errors never become "not found")

**Files:**
- Create: `app/lib/services/barcode_lookup.dart`
- Test: `app/test/unit/services/barcode_lookup_test.dart`
- Also commit: this plan file

**Interfaces:**
- Consumes: `SearchCache.loadBarcode(String barcode, {DateTime? now}) → Future<Product?>`, `SearchCache.saveBarcode(String barcode, Product product, {DateTime? now}) → Future<void>` (existing, `app/lib/services/search_cache.dart`, unchanged).
- Produces:
  - `sealed class BarcodeLookupResult { const BarcodeLookupResult(); }`
  - `final class BarcodeFound extends BarcodeLookupResult { const BarcodeFound(this.product); final Product product; }`
  - `final class BarcodeNotFound extends BarcodeLookupResult { const BarcodeNotFound(this.barcode); final String barcode; }`
  - `class BarcodeLookup { const BarcodeLookup({required Future<Product?> Function(String barcode) fetch}); Future<BarcodeLookupResult> lookup(String barcode, {required DateTime now}); }`

- [ ] **Step 1: Write the failing test** `app/test/unit/services/barcode_lookup_test.dart`

```dart
import 'package:app/services/barcode_lookup.dart';
import 'package:app/services/search_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_fixtures.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final now = DateTime(2026, 12, 25, 12);
  final product = TestFixtures.sampleProduct;
  final code = product.barcode!;

  test('a catalog hit is found and cached', () async {
    var calls = 0;
    final lookup = BarcodeLookup(fetch: (_) async {
      calls++;
      return product;
    });

    final result = await lookup.lookup(code, now: now);

    expect(result, isA<BarcodeFound>());
    expect((result as BarcodeFound).product.id, product.id);
    expect(calls, 1);
    expect(await SearchCache.loadBarcode(code, now: now), isNotNull);
  });

  test('a cached barcode skips the catalog', () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup = BarcodeLookup(
      fetch: (_) => throw StateError('catalog must not be asked'),
    );

    final result = await lookup.lookup(code, now: now);

    expect((result as BarcodeFound).product.id, product.id);
  });

  test('a completed lookup with no product is not found and not cached',
      () async {
    final lookup = BarcodeLookup(fetch: (_) async => null);

    final result = await lookup.lookup('0000000000000', now: now);

    expect(result, isA<BarcodeNotFound>());
    expect((result as BarcodeNotFound).barcode, '0000000000000');
    expect(await SearchCache.loadBarcode('0000000000000', now: now), isNull);
  });

  test('a failed lookup throws, never not found (#643)', () async {
    final lookup =
        BarcodeLookup(fetch: (_) async => throw Exception('offline'));

    await expectLater(lookup.lookup(code, now: now), throwsException);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `env -C <repo>/app flutter test test/unit/services/barcode_lookup_test.dart`
Expected: FAIL — compile error, `barcode_lookup.dart` does not exist.

- [ ] **Step 3: Implement `app/lib/services/barcode_lookup.dart`**

The Interfaces block fixes every signature. `lookup`: `SearchCache.loadBarcode` → hit returns `BarcodeFound`; miss calls `fetch`; `null` returns `BarcodeNotFound(barcode)` (left uncached on purpose, as today, issue #81); a product is saved with `SearchCache.saveBarcode(..., now: now)` and returned as `BarcodeFound`. No `try/catch`: a fetch error propagates. Doc comments: the sealed class says "Outcome of resolving a scanned barcode against the catalog (#643)"; `BarcodeNotFound` says only a completed lookup yields it, a failed one throws, so a network/server error is never reported as a missing product.

- [ ] **Step 4: Run test to verify it passes**

Run: `env -C <repo>/app flutter test test/unit/services/barcode_lookup_test.dart`
Expected: PASS (4 tests).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/barcode_lookup.dart app/test/unit/services/barcode_lookup_test.dart docs/superpowers/plans/2026-12-25-issue-643-scan-unknown-add-product.md
```
```bash
git -C <repo> commit -m "feat(scan): BarcodeLookup separates not found from a failed lookup (#643)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: `BarcodeNotFoundSheet` widget + E2E keys

**Files:**
- Create: `app/lib/widgets/barcode_not_found_sheet.dart`
- Modify: `app/lib/core/app_keys.dart` (insert after line 30, `scanManualBarcode`)
- Test: `app/test/widgets/widgets/barcode_not_found_sheet_test.dart`

**Interfaces:**
- Produces:
  - `AppKeys.scanNotFoundAddProduct = 'scan.notFound.addProduct'`, `AppKeys.scanNotFoundScanAgain = 'scan.notFound.scanAgain'`
  - `enum BarcodeNotFoundAction { addProduct, scanAgain }`
  - `Future<BarcodeNotFoundAction> showBarcodeNotFoundSheet(BuildContext context, {required String barcode, bool canAddProduct = true})` — `showModalBottomSheet<BarcodeNotFoundAction>(context: context, showDragHandle: true, builder: ...)`; a `null` result (barrier tap, swipe, system back) maps to `BarcodeNotFoundAction.scanAgain`.
  - `class BarcodeNotFoundSheet extends StatelessWidget { const BarcodeNotFoundSheet({super.key, required this.barcode, this.canAddProduct = true}); }` with `static const String title = 'מוצר לא נמצא במאגר'`, `body = 'אפשר להוסיף את המוצר למאגר, והקהילה תבדוק אותו.'`, `barcodeLabel = 'ברקוד'`, `addProductLabel = 'הוספת המוצר'`, `scanAgainLabel = 'סריקה נוספת'`.

- [ ] **Step 1: Write the failing test** `app/test/widgets/widgets/barcode_not_found_sheet_test.dart` (no laser here, so `pumpAndSettle` is fine)

```dart
import 'package:app/core/app_keys.dart';
import 'package:app/widgets/barcode_not_found_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _barcode = '7290000000001';

Widget _host({
  required ValueChanged<BarcodeNotFoundAction> onResult,
  bool canAddProduct = true,
}) =>
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async => onResult(await showBarcodeNotFoundSheet(
                context,
                barcode: _barcode,
                canAddProduct: canAddProduct,
              )),
              child: const Text('פתח'),
            ),
          ),
        ),
      ),
    );

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('פתח'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('says not found, shows the barcode and both actions, RTL',
      (tester) async {
    await tester.pumpWidget(_host(onResult: (_) {}));
    await _open(tester);

    expect(find.text(BarcodeNotFoundSheet.title), findsOneWidget);
    expect(find.text(BarcodeNotFoundSheet.body), findsOneWidget);
    expect(find.text(BarcodeNotFoundSheet.barcodeLabel), findsOneWidget);
    expect(find.text(_barcode), findsOneWidget);
    expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsOneWidget);
    expect(find.text(BarcodeNotFoundSheet.scanAgainLabel), findsOneWidget);
    expect(find.byKey(const ValueKey(AppKeys.scanNotFoundAddProduct)),
        findsOneWidget);
    expect(find.byKey(const ValueKey(AppKeys.scanNotFoundScanAgain)),
        findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text(BarcodeNotFoundSheet.title))),
      TextDirection.rtl,
    );
    // The digit run stays LTR inside the RTL sheet.
    expect(tester.widget<Text>(find.text(_barcode)).textDirection,
        TextDirection.ltr);
  });

  testWidgets('add product resolves to addProduct', (tester) async {
    BarcodeNotFoundAction? result;
    await tester.pumpWidget(_host(onResult: (a) => result = a));
    await _open(tester);

    await tester.tap(find.text(BarcodeNotFoundSheet.addProductLabel));
    await tester.pumpAndSettle();

    expect(result, BarcodeNotFoundAction.addProduct);
    expect(find.byType(BarcodeNotFoundSheet), findsNothing);
  });

  testWidgets('scan again resolves to scanAgain', (tester) async {
    BarcodeNotFoundAction? result;
    await tester.pumpWidget(_host(onResult: (a) => result = a));
    await _open(tester);

    await tester.tap(find.text(BarcodeNotFoundSheet.scanAgainLabel));
    await tester.pumpAndSettle();

    expect(result, BarcodeNotFoundAction.scanAgain);
  });

  testWidgets('tapping outside the sheet counts as scan again',
      (tester) async {
    BarcodeNotFoundAction? result;
    await tester.pumpWidget(_host(onResult: (a) => result = a));
    await _open(tester);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(result, BarcodeNotFoundAction.scanAgain);
  });

  testWidgets('canAddProduct false hides the add action', (tester) async {
    await tester.pumpWidget(_host(onResult: (_) {}, canAddProduct: false));
    await _open(tester);

    expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);
    expect(find.text(BarcodeNotFoundSheet.scanAgainLabel), findsOneWidget);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `env -C <repo>/app flutter test test/widgets/widgets/barcode_not_found_sheet_test.dart`
Expected: FAIL — compile error (file / keys missing).

- [ ] **Step 3: Add the keys** in `app/lib/core/app_keys.dart` right after `scanManualBarcode`:

```dart
  static const String scanNotFoundAddProduct = 'scan.notFound.addProduct';
  static const String scanNotFoundScanAgain = 'scan.notFound.scanAgain';
```

- [ ] **Step 4: Implement `app/lib/widgets/barcode_not_found_sheet.dart`**

Layout (top → bottom), wrapped in `Directionality(rtl)` → `SafeArea` → `Padding(EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg))` → `Column(mainAxisSize: min, crossAxisAlignment: stretch)`:
1. `Icon(Icons.search_off, size: 48, color: colorScheme.onSurfaceVariant)`
2. gap `AppSpacing.md`; `Text(title, textAlign: center, style: AppTypography.h3.copyWith(color: colorScheme.onSurface))`
3. gap `AppSpacing.sm`; `Text(barcodeLabel, textAlign: center, style: AppTypography.labelSm.copyWith(color: colorScheme.onSurfaceVariant))`
4. gap `AppSpacing.xs`; `Text(barcode, textAlign: center, textDirection: TextDirection.ltr, style: AppTypography.labelBold.copyWith(color: colorScheme.onSurface))`
5. gap `AppSpacing.sm`; `Text(body, textAlign: center, style: AppTypography.bodySm.copyWith(color: colorScheme.onSurfaceVariant))`
6. gap `AppSpacing.lg`; if `canAddProduct`: `E2ETarget(id: AppKeys.scanNotFoundAddProduct, child: FilledButton.icon(icon: const Icon(Icons.add), label: const Text(addProductLabel), onPressed: () => Navigator.of(context).pop(BarcodeNotFoundAction.addProduct)))` then gap `AppSpacing.sm`
7. `E2ETarget(id: AppKeys.scanNotFoundScanAgain, child: OutlinedButton.icon(icon: const Icon(Icons.qr_code_scanner), label: const Text(scanAgainLabel), onPressed: () => Navigator.of(context).pop(BarcodeNotFoundAction.scanAgain)))`

Doc comment on `showBarcodeNotFoundSheet`: search-scan.md §7.9, #643; dismissing counts as "scan again".

- [ ] **Step 5: Run test to verify it passes**

Run: `env -C <repo>/app flutter test test/widgets/widgets/barcode_not_found_sheet_test.dart`
Expected: PASS (5 tests).

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/core/app_keys.dart app/lib/widgets/barcode_not_found_sheet.dart app/test/widgets/widgets/barcode_not_found_sheet_test.dart
```
```bash
git -C <repo> commit -m "feat(scan): barcode-not-found sheet with add and scan-again actions (#643)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 3: Scan tab shows the sheet on not found, keeps the error SnackBar on failure

**Files:**
- Modify: `app/lib/screens/search_scan_screen.dart` (constructor ~31-89; `initState` ~150-172; `_handleBarcodeScan` ~209-263)
- Test: `app/test/widgets/screens/search_scan_screen_test.dart`

**Interfaces:**
- Consumes: Task 1 `BarcodeLookup` / `BarcodeFound` / `BarcodeNotFound`; Task 2 `showBarcodeNotFoundSheet`, `BarcodeNotFoundAction`, `BarcodeNotFoundSheet`.
- Produces: `SearchScanScreen.onAddProduct` — `final ValueChanged<String>? onAddProduct;` (new optional named constructor param). Doc: "Opens the add-product wizard for a barcode the catalog lacks (#643, search-scan.md §7.9). Null hides the sheet's 'הוספת המוצר' action."

- [ ] **Step 1: Update the test harness and fake** in `search_scan_screen_test.dart`

`_FakeProductService`: add `this.error` (`final Object? error;`) and `int calls = 0;`; `searchProduct` increments `calls`, records `lastBarcode`, throws `error` when non-null, else returns `product`.
`createWidgetUnderTest`: add `ValueChanged<String>? onAddProduct` and pass it to `SearchScanScreen`.
Add imports `package:app/widgets/barcode_not_found_sheet.dart`.

Add a helper inside `main()`:

```dart
    // Sheet open/close animation; never pumpAndSettle here (laser).
    Future<void> pumpSheet(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }
```

- [ ] **Step 2: Fix the test that awaited the old not-found path**

In group `barcode scan records history`, test `a barcode that resolves to no product records nothing`: the scan future now waits for the sheet, so replace `await state.handleBarcodeScan(...)` + `await tester.pump()` with `unawaited(state.handleBarcodeScan(...))` + `await pumpSheet(tester)`, and replace the SnackBar comment/assertion with:

```dart
        // Not found opens the #643 sheet and records nothing.
        expect(find.byType(BarcodeNotFoundSheet), findsOneWidget);
        expect(await ScanHistoryService.recentScans(), isEmpty);
```

In `a gallery barcode runs the scan lookup (SS4)` replace `expect(find.text('מוצר לא נמצא במאגר'), findsOneWidget);` with:

```dart
        expect(find.byType(BarcodeNotFoundSheet), findsOneWidget);
        expect(find.text('7290000000001'), findsOneWidget);
```

- [ ] **Step 3: Write the new failing tests** — a new group after `barcode scan records history`:

```dart
    group('barcode not found (#643)', () {
      setUp(() => SharedPreferences.setMockInitialValues({}));

      const unknown = '7290000000099';
      BarcodeCapture capture(String code) =>
          BarcodeCapture(barcodes: [Barcode(rawValue: code)]);
      SearchScanScreenState stateOf(WidgetTester tester) =>
          tester.state<SearchScanScreenState>(find.byType(SearchScanScreen));

      testWidgets('not found shows the sheet with the barcode, not a SnackBar',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest(
          productService: _FakeProductService(),
          onAddProduct: (_) {},
        ));

        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);

        expect(find.byType(BarcodeNotFoundSheet), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.title), findsOneWidget);
        expect(find.text(unknown), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.scanAgainLabel), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
      });

      testWidgets('add product hands the barcode to onAddProduct',
          (tester) async {
        String? added;
        await tester.pumpWidget(createWidgetUnderTest(
          productService: _FakeProductService(),
          onAddProduct: (code) => added = code,
        ));

        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);
        await tester.tap(find.text(BarcodeNotFoundSheet.addProductLabel));
        await pumpSheet(tester);

        expect(added, unknown);
        expect(find.byType(BarcodeNotFoundSheet), findsNothing);
      });

      testWidgets('scan again closes the sheet and the next scan runs',
          (tester) async {
        final service = _FakeProductService();
        String? added;
        await tester.pumpWidget(createWidgetUnderTest(
          productService: service,
          onAddProduct: (code) => added = code,
        ));

        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);
        await tester.tap(find.text(BarcodeNotFoundSheet.scanAgainLabel));
        await pumpSheet(tester);

        expect(find.byType(BarcodeNotFoundSheet), findsNothing);
        expect(added, isNull);

        unawaited(stateOf(tester).handleBarcodeScan(capture('7290000000100')));
        await pumpSheet(tester);
        expect(service.calls, 2);
        expect(service.lastBarcode, '7290000000100');
        expect(find.byType(BarcodeNotFoundSheet), findsOneWidget);
      });

      testWidgets('repeat detections while the sheet is open open no second '
          'sheet', (tester) async {
        final service = _FakeProductService();
        await tester.pumpWidget(createWidgetUnderTest(
          productService: service,
          onAddProduct: (_) {},
        ));

        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);
        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);

        expect(service.calls, 1);
        expect(find.byType(BarcodeNotFoundSheet), findsOneWidget);
      });

      testWidgets('without onAddProduct the sheet offers only scan again',
          (tester) async {
        await tester.pumpWidget(
          createWidgetUnderTest(productService: _FakeProductService()),
        );

        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);

        expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);
        expect(find.text(BarcodeNotFoundSheet.scanAgainLabel), findsOneWidget);
      });

      testWidgets('a failed lookup keeps the error SnackBar and shows no sheet',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest(
          productService: _FakeProductService(error: Exception('offline')),
          onAddProduct: (_) {},
        ));

        // The error path opens nothing, so this future completes.
        await stateOf(tester).handleBarcodeScan(capture(unknown));
        await tester.pump();

        expect(find.text('שגיאה בחיפוש מוצר'), findsOneWidget);
        expect(find.byType(BarcodeNotFoundSheet), findsNothing);
        expect(find.text(BarcodeNotFoundSheet.title), findsNothing);
      });
    });
```

(The "found" path stays covered by `a successful barcode scan records a history entry`; it must keep passing unchanged.)

- [ ] **Step 4: Run the file to verify the new tests fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/search_scan_screen_test.dart`
Expected: FAIL — compile error (`onAddProduct` is not a `SearchScanScreen` parameter).

- [ ] **Step 5: Implement in `search_scan_screen.dart`**

- Add the `onAddProduct` field + constructor param (Interfaces block).
- Imports: `../services/barcode_lookup.dart`, `../widgets/barcode_not_found_sheet.dart`. Drop the `search_cache.dart` import if nothing else uses it.
- Field `late final BarcodeLookup _barcodeLookup;` set in `initState` after `_productService = widget.productService;` as `BarcodeLookup(fetch: (code) => _resolvedProductService.searchProduct(code))` (the closure keeps the Supabase client lazy, as today).
- `_handleBarcodeScan`: keep the guard, `now`, `_scanBusy`, the single outer `try / catch / finally` and the catch body (`debugPrint` + `שגיאה בחיפוש מוצר` SnackBar) exactly as they are. Replace the cache/fetch lines and the `if/else` with:

```dart
      final result = await _barcodeLookup.lookup(barcode, now: now);
      if (!mounted) return;
      switch (result) {
        case BarcodeFound(:final product):
          // existing body of the old `resolved != null` branch:
          // ScanHistoryService.record → mounted check → onScanRecorded →
          // await Navigator.push(ProductDetailsScreen(...)), using `product`.
        case BarcodeNotFound():
          await _offerToAddProduct(barcode);
      }
```

- New private method (doc: #643, search-scan.md §7.9; awaited so `_scanBusy` keeps repeat detections out while the sheet is open):

```dart
  Future<void> _offerToAddProduct(String barcode) async {
    final onAddProduct = widget.onAddProduct;
    final action = await showBarcodeNotFoundSheet(
      context,
      barcode: barcode,
      canAddProduct: onAddProduct != null,
    );
    if (!mounted) return;
    if (action == BarcodeNotFoundAction.addProduct) onAddProduct?.call(barcode);
  }
```

The gallery path (`_scanFromGallery`) and web manual entry (`_buildManualBarcodeEntry`) already call `_handleBarcodeScan`, so all three sources get the sheet with no further change. Update the `handleBarcodeScan` test-seam doc: its future completes only after a pushed details route pops or the not-found sheet closes.

- [ ] **Step 6: Run the file to verify it passes**

Run: `env -C <repo>/app flutter test test/widgets/screens/search_scan_screen_test.dart`
Expected: PASS (all tests, including the unchanged `a successful barcode scan records a history entry`).

- [ ] **Step 7: Commit**

```bash
git -C <repo> add app/lib/screens/search_scan_screen.dart app/test/widgets/screens/search_scan_screen_test.dart
```
```bash
git -C <repo> commit -m "feat(scan): an unknown barcode opens the not-found sheet; errors keep the SnackBar (#643)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 4: Wizard pre-fill, origin, and success-screen return target

**Files:**
- Create: `app/lib/models/add_product_origin.dart`
- Modify: `app/lib/screens/add_product_screen.dart` (fields ~39-100; `initState` ~245-270; `_hasUnsavedData` ~468-475; `_submit` ~532-540)
- Modify: `app/lib/screens/add_product_success_screen.dart`
- Test: create `app/test/widgets/screens/add_product_initial_barcode_test.dart`; modify `app/test/widgets/screens/add_product_success_screen_test.dart`, `app/test/widgets/screens/add_product_submit_test.dart`

**Interfaces:**
- Produces:
  - `enum AddProductOrigin { community(tabIndex: 2), scan(tabIndex: 1); const AddProductOrigin({required this.tabIndex}); final int tabIndex; }` — pure Dart, doc: "Where the add-product wizard was opened from (#643); the flow returns to that bottom-nav tab." Doc each value (Community "הוספת מוצר חדש" / Scan not-found sheet "הוספת המוצר").
  - `AddProductWizard({..., String? initialBarcode, AddProductOrigin origin = AddProductOrigin.community})` — fields `final String? initialBarcode;` and `final AddProductOrigin origin;`.
  - `AddProductSuccessScreen({..., AddProductOrigin origin = AddProductOrigin.community})` — field `final AddProductOrigin origin;`.
  - Names unchanged: `onReturnToCommunity` keeps its name on both widgets (renaming would collide with PR #622); update its doc to "returns to the tab the flow started from ([origin]); the name predates #643".

- [ ] **Step 1: Write the failing tests**

(a) Create `app/test/widgets/screens/add_product_initial_barcode_test.dart`. Reuse the launcher pattern of `add_product_duplicate_barcode_test.dart` (a `_FakeProductService` recording `lookups` in `searchProduct` and returning `null`; `MaterialApp` with `GlobalMaterialLocalizations` / `GlobalWidgetsLocalizations` delegates; a `TextButton('פתח אשף')` that pushes `AddProductWizard(allergens: _catalog, brands: const ['תנובה'], productService: service, initialBarcode: _barcode)`; `setUp(() => SharedPreferences.setMockInitialValues({}))`; `pumpAndSettle` is fine here). Tests:

```dart
const _barcode = '7290000000099';
final barcodeField = find.widgetWithText(TextFormField, 'מספר ברקוד (ידני)');
final close = find.byTooltip(AddProductWizardState.wizardCloseTooltip);

testWidgets('the barcode from the scan is filled in', (tester) async {
  // pump host, open wizard
  expect(
    tester.widget<TextFormField>(barcodeField).controller!.text,
    _barcode,
  );
});

testWidgets('the pre-filled barcode is not looked up again', (tester) async {
  // pump host, open wizard
  await tester.pump(DuplicateBarcodeChecker.defaultDebounce);
  await tester.pumpAndSettle();
  expect(service.lookups, isEmpty);
});

testWidgets('the untouched pre-filled barcode exits without the D-1 dialog',
    (tester) async {
  // pump host, open wizard
  await tester.tap(close);
  await tester.pumpAndSettle();
  expect(find.text('לצאת מהוספת מוצר?'), findsNothing);
  expect(find.byType(AddProductWizard), findsNothing);
  expect(find.text('פתח אשף'), findsOneWidget);
});

testWidgets('an edited barcode still asks before leaving', (tester) async {
  // pump host, open wizard
  await tester.enterText(barcodeField, '7290000000100');
  await tester.pump();
  await tester.tap(close);
  await tester.pumpAndSettle();
  expect(find.text('לצאת מהוספת מוצר?'), findsOneWidget);
});
```

(b) In `add_product_success_screen_test.dart`: `buildSubject` gets `AddProductOrigin origin = AddProductOrigin.community` and passes it. Import `package:app/models/add_product_origin.dart`. Add:

```dart
    testWidgets('community origin: CTA "חזרה לקהילה", Community tab active',
        (tester) async {
      await tester.pumpWidget(buildSubject());
      expect(find.widgetWithText(FilledButton, 'חזרה לקהילה'), findsOneWidget);
      expect(tester.widget<BottomNavBar>(find.byType(BottomNavBar)).currentIndex,
          2);
    });

    testWidgets('scan origin (#643): CTA "חזרה לסריקה", Scan tab active',
        (tester) async {
      var tapped = false;
      await tester.pumpWidget(buildSubject(
        origin: AddProductOrigin.scan,
        onReturnToCommunity: () => tapped = true,
      ));

      final cta = find.widgetWithText(FilledButton, 'חזרה לסריקה');
      expect(cta, findsOneWidget);
      expect(find.text('חזרה לקהילה'), findsNothing);
      expect(
        find.descendant(of: cta, matching: find.byIcon(Icons.qr_code_scanner)),
        findsOneWidget,
      );
      expect(tester.widget<BottomNavBar>(find.byType(BottomNavBar)).currentIndex,
          1);

      await tester.tap(cta);
      await tester.pump();
      expect(tapped, isTrue);
    });
```

(c) In `add_product_submit_test.dart`: `host(...)` gets `AddProductOrigin origin = AddProductOrigin.community` and passes `origin: origin` to the wizard. Add imports `package:app/models/add_product_origin.dart` and `package:app/screens/add_product_success_screen.dart`. Add:

```dart
  testWidgets('a scan-origin submit returns to Scan on the success screen '
      '(#643)', (tester) async {
    await tester.pumpWidget(
        host(_FakeProductService(), origin: AddProductOrigin.scan));
    await goToStep4(tester);

    await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'סיום ושליחה'));
    await tester.tap(find.widgetWithText(ElevatedButton, 'סיום ושליחה'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(
      tester.widget<AddProductSuccessScreen>(find.byType(AddProductSuccessScreen))
          .origin,
      AddProductOrigin.scan,
    );
    expect(find.text('חזרה לסריקה'), findsOneWidget);
  });
```

- [ ] **Step 2: Run the three files to verify they fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_initial_barcode_test.dart`
Expected: FAIL — compile error (`initialBarcode` not a parameter).
Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_success_screen_test.dart`
Expected: FAIL — compile error (`add_product_origin.dart` missing).
Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_submit_test.dart`
Expected: FAIL — compile error.

- [ ] **Step 3: Implement**

- `app/lib/models/add_product_origin.dart`: the enum from the Interfaces block.
- `add_product_screen.dart`:
  - fields + constructor params `initialBarcode`, `origin` (Interfaces). Doc `initialBarcode`: "Barcode the Scan tab could not find (#643): shown in the step-1 field. Not looked up again (the scan just did), and not counted as unsaved input until the user edits it."
  - `initState`: after `_brands = ...`, `final initial = widget.initialBarcode; if (initial != null && initial.isNotEmpty) _barcodeController.text = initial;` — no `_checkDuplicate` call (setting `controller.text` does not fire `onChanged`).
  - `_hasUnsavedData`: replace `_barcodeController.text.trim().isNotEmpty` with `_barcodeController.text.trim() != (widget.initialBarcode ?? '').trim()`.
  - `_submit`: pass `origin: widget.origin` to `AddProductSuccessScreen`.
  - Import `../models/add_product_origin.dart`.
- `add_product_success_screen.dart`: add `origin` (Interfaces). CTA copy/icon via a private getter returning a record:

```dart
  /// CTA copy and icon for [origin] (add-product-success.md §7.8, #643).
  (String, IconData) get _returnAction => switch (origin) {
        AddProductOrigin.community => ('חזרה לקהילה', Icons.groups),
        AddProductOrigin.scan => ('חזרה לסריקה', Icons.qr_code_scanner),
      };
```

  `_buildCommunityButton` uses it for `label`/`icon`; `BottomNavBar(currentIndex: origin.tabIndex, ...)`. Everything else unchanged (community default renders exactly as before, so no golden changes).

- [ ] **Step 4: Run the three files to verify they pass**

Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_initial_barcode_test.dart`
Expected: PASS (4 tests).
Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_success_screen_test.dart`
Expected: PASS.
Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_submit_test.dart`
Expected: PASS.

- [ ] **Step 5: Run the other wizard tests (exit-dialog regression check)**

Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_screen_test.dart`
Expected: PASS.
Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_duplicate_barcode_test.dart`
Expected: PASS.
Run: `env -C <repo>/app flutter test test/add_product_test.dart`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/models/add_product_origin.dart app/lib/screens/add_product_screen.dart app/lib/screens/add_product_success_screen.dart app/test/widgets/screens/add_product_initial_barcode_test.dart app/test/widgets/screens/add_product_success_screen_test.dart app/test/widgets/screens/add_product_submit_test.dart
```
```bash
git -C <repo> commit -m "feat(add-product): pre-filled barcode and a return-to-Scan origin (#643)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 5: `MainContainer` wires the Scan hand-off through the Community entry

**Files:**
- Modify: `app/lib/screens/main_container.dart` (`_navigateToAddProduct` ~446-460; `SearchScanScreen(...)` ~544-552; imports)
- Test: create `app/test/widgets/screens/main_container_scan_add_product_test.dart`

**Interfaces:**
- Consumes: Task 3 `SearchScanScreen.onAddProduct`; Task 4 `AddProductOrigin`, `AddProductWizard.initialBarcode` / `.origin`.
- Produces: `void _navigateToAddProduct({String? initialBarcode, AddProductOrigin origin = AddProductOrigin.community})` (private). The Community `onAddProductTap: _navigateToAddProduct` tear-off stays as is.

- [ ] **Step 1: Write the failing test** `main_container_scan_add_product_test.dart` (harness of `main_container_add_product_profile_test.dart`; never `pumpAndSettle`)

```dart
import 'package:app/models/add_product_origin.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/search_scan_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Never pumpAndSettle here: the Scan tab's laser animation repeats forever.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const _barcode = '7290000000099';

Future<MainContainerState> _pumpOnScanTab(WidgetTester tester) async {
  await tester.pumpWidget(MaterialApp(
    home: MainContainer(
      userProfile: const UserProfile(hasCompletedOnboarding: true),
      allergens: const [],
      onProfileUpdated: (_) {},
    ),
  ));
  final state = tester.state<MainContainerState>(find.byType(MainContainer));
  state.setActiveTab(1);
  await _settle(tester);
  return state;
}

Future<void> _addFromScan(WidgetTester tester) async {
  tester
      .widget<SearchScanScreen>(find.byType(SearchScanScreen, skipOffstage: false))
      .onAddProduct!(_barcode);
  await _settle(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Scan "הוספת המוצר" opens the wizard with the barcode',
      (tester) async {
    await _pumpOnScanTab(tester);
    await _addFromScan(tester);

    final wizard =
        tester.widget<AddProductWizard>(find.byType(AddProductWizard));
    expect(wizard.initialBarcode, _barcode);
    expect(wizard.origin, AddProductOrigin.scan);
    expect(find.text(_barcode), findsOneWidget);
  });

  testWidgets('leaving the wizard lands back on the Scan tab', (tester) async {
    final state = await _pumpOnScanTab(tester);
    await _addFromScan(tester);

    await tester.tap(find.byTooltip(AddProductWizardState.wizardCloseTooltip));
    await _settle(tester);

    expect(find.byType(AddProductWizard), findsNothing);
    expect(state.currentIndex, 1);
  });

  testWidgets('finishing the wizard returns to the Scan tab', (tester) async {
    final state = await _pumpOnScanTab(tester);
    await _addFromScan(tester);

    tester
        .widget<AddProductWizard>(find.byType(AddProductWizard))
        .onReturnToCommunity!();
    await _settle(tester);

    expect(find.byType(AddProductWizard), findsNothing);
    expect(state.currentIndex, 1);
  });

  testWidgets('the Community entry is unchanged', (tester) async {
    final state = await _pumpOnScanTab(tester);
    tester
        .widget<CommunityScreen>(find.byType(CommunityScreen, skipOffstage: false))
        .onAddProductTap!();
    await _settle(tester);

    final wizard =
        tester.widget<AddProductWizard>(find.byType(AddProductWizard));
    expect(wizard.initialBarcode, isNull);
    expect(wizard.origin, AddProductOrigin.community);

    wizard.onReturnToCommunity!();
    await _settle(tester);
    expect(state.currentIndex, 2);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `env -C <repo>/app flutter test test/widgets/screens/main_container_scan_add_product_test.dart`
Expected: FAIL — `onAddProduct` is null (`Null check operator used on a null value`) in the Scan tests.

- [ ] **Step 3: Implement in `main_container.dart`**

- Import `../models/add_product_origin.dart`.
- `_navigateToAddProduct({String? initialBarcode, AddProductOrigin origin = AddProductOrigin.community})`: same push as today, plus `initialBarcode: initialBarcode, origin: origin,` in `AddProductWizard(...)`, and `_onNavIndexChanged(origin.tabIndex)` instead of `_onNavIndexChanged(2)` in `onReturnToCommunity`. Doc: both entry points (Community "הוספת מוצר חדש", Scan not-found "הוספת המוצר", #643) share this method so they open the same wizard with the same inputs.
- `SearchScanScreen(...)`: add `onAddProduct: (barcode) => _navigateToAddProduct(initialBarcode: barcode, origin: AddProductOrigin.scan),`.

Leaving with ✕ pops the wizard route only, so `_currentIndex` stays 1; the Scan camera is resumed by the existing `CameraSessionCoordinator` (#420) when the wizard's scanner releases its claim. No extra code.

- [ ] **Step 4: Run test to verify it passes**

Run: `env -C <repo>/app flutter test test/widgets/screens/main_container_scan_add_product_test.dart`
Expected: PASS (4 tests).
Run: `env -C <repo>/app flutter test test/widgets/screens/main_container_add_product_profile_test.dart`
Expected: PASS.
Run: `env -C <repo>/app flutter test test/widgets/screens/scan_camera_handoff_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/screens/main_container.dart app/test/widgets/screens/main_container_scan_add_product_test.dart
```
```bash
git -C <repo> commit -m "feat(scan): the not-found sheet opens add-product through the shared entry (#643)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 6: E2E SCN-02 and its docs

The nightly E2E SCN-02 asserts the old SnackBar and would fail. Not run locally (shared stack); CI runs it via the `run-e2e` label (Task 8).

**Files:**
- Modify: `app/integration_test/support/pages/scan_page.dart`
- Modify: `app/integration_test/support/pages/add_product_page.dart`
- Modify: `app/integration_test/suite_b_test.dart` (SCN-02, ~489-509)
- Modify: `app/integration_test/support/suite_b/suite_b_shots.dart` (`scn02NotFound`, ~146-150)
- Modify: `docs/testing/e2e-suites.md` (SCN-02 row, ~200)

**Interfaces:**
- Consumes: Task 2 `BarcodeNotFoundSheet`, `AppKeys.scanNotFoundAddProduct` / `scanNotFoundScanAgain`; Task 4 `AddProductWizardState.wizardCloseTooltip`.
- Produces: `ScanPage.notFoundSheet`, `ScanPage.addProductAction`, `ScanPage.scanAgainAction` (Finders); `AddProductPage.closeButton` (Finder).

- [ ] **Step 1: Page objects**

`scan_page.dart`: delete `notFoundSnack` and the comment above the two constants; keep `lookupErrorSnack` with a one-line doc ("The failed-lookup SnackBar: a lookup error never opens the not-found sheet (#643)"). Import `package:app/core/app_keys.dart` and `package:app/widgets/barcode_not_found_sheet.dart`; import `Key`/`ValueKey` via the existing `flutter/material.dart` show list (extend it to `show SnackBar, ValueKey`). Add:

```dart
  /// The not-found sheet (search-scan.md §7.9, #643).
  Finder get notFoundSheet => find.byType(BarcodeNotFoundSheet);
  Finder get addProductAction =>
      find.byKey(const ValueKey<String>(AppKeys.scanNotFoundAddProduct));
  Finder get scanAgainAction =>
      find.byKey(const ValueKey<String>(AppKeys.scanNotFoundScanAgain));
```

`add_product_page.dart`: import `package:app/screens/add_product_screen.dart`; add `Finder get closeButton => find.byTooltip(AddProductWizardState.wizardCloseTooltip);` next to `step(int n)`.

- [ ] **Step 2: Rewrite SCN-02** in `suite_b_test.dart` (add import `support/pages/add_product_page.dart` in the pages block). New name: `'SCN-02 an unknown barcode offers to add the product, and the wizard returns to the Scan tab'`. Body:

```dart
      final app = await E2eApp.launch(tester, persona: persona);
      final scan = ScanPage(app);

      await scan.open();
      await scan.inject(E2eBarcodes.unknown);
      await pumpUntilFound(tester, scan.notFoundSheet);
      await settle(tester);

      // search-scan.md §7.9 (#643): the sheet names the barcode and offers
      // both actions; a not-found is never the lookup-error SnackBar.
      expect(find.descendant(of: scan.notFoundSheet,
          matching: find.text(E2eBarcodes.unknown)), findsOneWidget);
      expect(scan.addProductAction, findsOneWidget);
      expect(scan.scanAgainAction, findsOneWidget);
      expect(scan.snack(ScanPage.lookupErrorSnack), findsNothing);
      expect(ProductDetailsPage(tester).screen, findsNothing);
      expect(MainShellPage(tester).selectedTab, 1);
      expect(tester.takeException(), isNull);
      await takeShot(tester, SuiteBShots.scn02NotFound);

      // "הוספת המוצר": the wizard opens with the barcode filled in.
      await tester.tap(scan.addProductAction);
      final wizard = AddProductPage(tester);
      await pumpUntilFound(tester, wizard.step(1));
      await settle(tester);
      expect(wizard.barcodeText, E2eBarcodes.unknown);

      // Leaving the untouched wizard asks nothing and lands on Scan.
      await tester.tap(wizard.closeButton);
      await pumpUntilGone(tester, wizard.step(1));
      await settle(tester);
      expect(MainShellPage(tester).selectedTab, 1);
      expect(scan.recentEmpty, findsOneWidget);

      // Scanning works again; "סריקה נוספת" closes the sheet.
      await scan.inject(E2eBarcodes.unknown);
      await pumpUntilFound(tester, scan.notFoundSheet);
      await settle(tester);
      await tester.tap(scan.scanAgainAction);
      await pumpUntilGone(tester, scan.notFoundSheet);
      expect(MainShellPage(tester).selectedTab, 1);
```

(Suite B still writes nothing to the stack: the wizard is closed on step 1.)

- [ ] **Step 3: Shot + doc row**

`suite_b_shots.dart`: `scn02NotFound` description → `'Unknown barcode: not-found sheet (#643)'` (id and screen unchanged).
`docs/testing/e2e-suites.md` SCN-02 row → `| SCN-02 | \`peanutMilk\` | Unknown barcode: the not-found sheet shows the barcode, \`הוספת המוצר\` and \`סריקה נוספת\` (search-scan §7.9, #643), never the lookup-error \`שגיאה בחיפוש מוצר\`; \`הוספת המוצר\` opens the wizard with the barcode filled in; ✕ returns to the Scan tab with no dialog; a repeat scan shows the sheet again and \`סריקה נוספת\` closes it; recent scans stay empty | run |`

- [ ] **Step 4: Analyze the integration tests (they are not compiled by `flutter test`)**

Run: `env -C <repo>/app flutter analyze integration_test`
Expected: `No issues found!`

- [ ] **Step 5: Run the manifest test**

Run: `env -C <repo>/app flutter test test/e2e_fixtures/suite_b_manifest_test.dart`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/integration_test/support/pages/scan_page.dart app/integration_test/support/pages/add_product_page.dart app/integration_test/suite_b_test.dart app/integration_test/support/suite_b/suite_b_shots.dart docs/testing/e2e-suites.md
```
```bash
git -C <repo> commit -m "test(e2e): SCN-02 covers the not-found sheet and the add-product hand-off (#643)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 7: Specs and tracker (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-success.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (rows 2 and 10 only)

- [ ] **Step 1: `search-scan.md`**

§5 table: after the "Barcode detected" row add
`| **Barcode not found** | A completed lookup (camera, web manual entry, gallery image) finds no product | Not-found bottom sheet, see §7.9; scanning pauses until it closes |`
`| **Lookup failed** | Network or server error during the lookup | SnackBar "שגיאה בחיפוש מוצר"; never the not-found sheet (§7.9) |`

Append `### 7.9 Barcode not found — add the product (#643)` at the end of §7 (after §7.8's "Remaining" paragraph) stating: the sheet (`widgets/barcode_not_found_sheet.dart`) shows `search_off`, the title "מוצר לא נמצא במאגר", the label "ברקוד" over the barcode (LTR), the body "אפשר להוסיף את המוצר למאגר, והקהילה תבדוק אותו.", a filled "הוספת המוצר" (`add`) and an outlined "סריקה נוספת" (`qr_code_scanner`); dismissing = "סריקה נוספת"; "הוספת המוצר" opens the add-product wizard through `MainContainer`'s shared add-product entry (same inputs as Community, incl. the brand list) with the barcode in the step-1 field, not looked up again, and not counted as unsaved input until edited (no D-1 dialog when leaving untouched); leaving or finishing returns to the Scan tab (the success CTA reads "חזרה לסריקה", add-product-success.md §7.8), and the camera resumes via `CameraSessionCoordinator` (#420); only a completed lookup with no product opens the sheet (`BarcodeLookup` throws on error), a failure keeps the "שגיאה בחיפוש מוצר" SnackBar; a host without `onAddProduct` shows only "סריקה נוספת"; no Stitch art and no golden for this state.

- [ ] **Step 2: `add-product-success.md`**

§1 "Exit points": append one sentence: "Opened from the Scan tab's not-found sheet (#643), the button reads "חזרה לסריקה" and returns to the Scan tab instead (§7.8)."
Append `### 7.8 Return target follows the entry point (#643)`: `AddProductSuccessScreen.origin` (`AddProductOrigin.community` default / `scan`); community: "חזרה לקהילה" + `groups`, "קהילה" active; scan: "חזרה לסריקה" + `qr_code_scanner`, "סריקה" active, the CTA returns to Scan; the community variant (and its goldens) is unchanged.

- [ ] **Step 3: `index.md` rows 2 and 10**

Status symbols (Code / V-Spec / V-Art) stay as they are. Row 2 V-Spec cell: before its closing `)`, append `; 2026-12-25 #643: an unknown barcode (camera, manual entry, gallery) opens the §7.9 not-found sheet (barcode, "הוספת המוצר" → the wizard with the barcode filled in through `MainContainer`'s shared add-product entry, "סריקה נוספת"); a failed lookup keeps the "שגיאה בחיפוש מוצר" SnackBar (`BarcodeLookup`)`. Row 2 V-Art cell: after `(web only, no golden change)` append `; #643 not-found sheet has no Stitch art and no golden`. Row 10 V-Spec cell: before its closing `)`, append `; #643: opened from the Scan tab's not-found sheet the CTA reads "חזרה לסריקה" (`qr_code_scanner`), returns to Scan and marks "סריקה" active (§7.8)`.

- [ ] **Step 4: Path check**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md docs/superpowers/specs/2026-05-19-stitch-screens/add-product-success.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
```
```bash
git -C <repo> commit -m "docs(scan): not-found state and the scan return target (#643)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 8: Verify, drift check (A7), PR (A8), hand-back (A9)

- [ ] **Step 1: Dependencies**

Run: `env -C <repo>/app flutter pub get`
Expected: exits 0.

- [ ] **Step 2: Analyze**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!` (fix any finding, re-run, amend nothing: add a fix commit).

- [ ] **Step 3: Full test suite (goldens excluded, as in CI's blocking step)**

Run: `env -C <repo>/app flutter test --exclude-tags golden`
Expected: all tests pass.

- [ ] **Step 4: Goldens (no regeneration expected)**

Run: `env -C <repo>/app flutter test --tags golden`
Expected: all pass. If any fail, inspect `app/test/goldens/failures/` first; only a screen this change alters may be regenerated, per `docs/testing/goldens.md` (Linux + Flutter 3.47.7), with `env -C <repo>/app flutter test --update-goldens <that golden test file>`, and the regenerated image names go in the PR body. A failure in an unrelated screen is not regenerated: investigate it.

- [ ] **Step 5: Debug build sanity (debug only, never release)**

Run: `env -C <repo>/app flutter build web --debug`
Expected: `✓ Built build/web`.

- [ ] **Step 6: A7 drift check**

Run: `git -C <repo> fetch origin`
Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: only the commits of Tasks 1-7 (and any fix commits made here). Any commit not made for this issue → release the claim (`gh issue edit 643 --repo Maortz/allergy-detector --remove-label agent-in-progress`) and return `STOPPED foreign commits on branch`.

- [ ] **Step 7: A8 push and PR**

Run: `git -C <repo> push -u origin agent/issue-643-scan-unknown-add-product`
Then `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-643-scan-unknown-add-product --label run-e2e --title "feat(scan): an unknown barcode leads to adding the product (#643)" --body-file <file>` with a body file written to the session scratchpad containing:
- `Closes #643`
- Summary: `BarcodeLookup` (sealed result; errors propagate, so a failure is never "not found"); `BarcodeNotFoundSheet` with the barcode, "הוספת המוצר", "סריקה נוספת"; `SearchScanScreen.onAddProduct`; `MainContainer._navigateToAddProduct({initialBarcode, origin})` shared by Community and Scan (so #622's brand list reaches the scan path when it lands); wizard pre-fill (no repeat lookup, no D-1 for an untouched pre-fill); success screen "חזרה לסריקה" + Scan tab for the scan origin; SCN-02 updated; specs search-scan §7.9, add-product-success §7.8, index rows 2 and 10.
- Merge note: conflicts expected with #622 in `_navigateToAddProduct` (keep #622's body, add the two params, the two wizard args and `origin.tabIndex`) and with #668 on the adjacent `index.md` row 3 (keep both).
- Results: the actual outputs of Steps 2-5 (analyze, test count, golden run, debug web build); "Goldens regenerated: none" (or the names, if Step 4 regenerated any); E2E not run locally, `run-e2e` label set for CI.
- Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`

- [ ] **Step 8: A9 comment and release the claim**

Run: `gh issue comment 643 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: an unknown barcode now opens a not-found sheet with the barcode, \"הוספת המוצר\" (wizard with the barcode filled in, same entry as Community) and \"סריקה נוספת\"; a failed lookup keeps the error SnackBar."`
Run: `gh issue edit 643 --repo Maortz/allergy-detector --remove-label agent-in-progress`
Return `PR_OPENED <PR URL>`.
