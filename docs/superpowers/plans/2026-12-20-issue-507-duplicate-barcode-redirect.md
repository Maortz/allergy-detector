# Issue #507: Duplicate Barcode Redirects to Product Details (Add-Product Step 1) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, with no sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When the step-1 barcode (typed or scanned) matches an existing product, dismiss the add-product wizard in favour of that product's `ProductDetailsScreen` and show the §7.5 toast "המוצר כבר קיים במאגר. הנה הפרטים שלו." with a "דווח על טעות" action.

**Architecture:** A new plain-Dart `DuplicateBarcodeChecker` (in `app/lib/services/`) owns all lookup logic: GTIN-shape guard, 500 ms debounce for typed input, immediate lookup for scans, stale-response suppression via a generation counter, and silent error handling. It calls the existing `ProductService.searchProduct(String barcode)` through an injected closure. The wizard only feeds it barcode changes and, on a match, does the navigation (`pushReplacement`) and the toast (`AppToast.info`).

**Tech Stack:** Flutter 3.47.7 / Dart 3.13, `supabase_flutter` (through `ProductService`), `flutter_test` (fake time through `testWidgets` + `tester.pump(duration)`).

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` §5 ("Product already in DB"), §7.5, §7.10 row S1-12. Issue: #507.

**Where to run:** the planning agent created the worktree `<repo>/.claude/worktrees/issue-507` on branch `agent/issue-507-duplicate-barcode-redirect` (from `origin/master` at `3f2fb1a`). In every command below, `<repo>` means **that worktree's root**. Do not switch branches in the main checkout. Flutter is `$HOME/development/flutter/bin/flutter`, run from `<repo>/app` with `env -C`. One shell command per tool call: never chain with `&&` or `;`.

## Global Constraints

- Toast copy, verbatim: `המוצר כבר קיים במאגר. הנה הפרטים שלו.`
- Toast action label, verbatim: `דווח על טעות`; it opens the report form (`FeedbackScreen`) for the matched product.
- Navigation: `Navigator.pushReplacement` to `ProductDetailsScreen`; the wizard is dismissed (popping the details returns to whatever pushed the wizard).
- Lookup goes through the existing `ProductService.searchProduct(String barcode)`. No new Supabase query, no schema change.
- Typed input is debounced 500 ms (`DuplicateBarcodeChecker.defaultDebounce`); scanned / injected barcodes are looked up immediately.
- Only GTIN-shaped barcodes are looked up: all digits, length 8, 12, 13 or 14 (`^(\d{8}|\d{12,14})$`). Anything else (partial input, QR text, store codes) never queries.
- Lookup errors are silent: stay on step 1, no toast, no banner. The step-4 submit-time `23505` banner `מוצר עם הברקוד הזה כבר קיים` stays as the fallback and must not change.
- A response for a barcode that is no longer current (edited, cleared, wizard disposed) is ignored.
- Redirect only while the wizard is mounted and on step 1, and at most once per wizard.
- Business logic stays out of widgets; theme tokens only (`AppToast` already uses them); all copy Hebrew; RTL only. Never add LTR test variants.
- No golden changes: step 1 renders exactly as before (no new UI on the step). Do not regenerate any golden image.
- E2E is **not run** in this pass (no local Supabase stack, no `scripts/e2e/run.sh`). Verification is widget/unit tests, `flutter analyze`, and the add-product golden check only.
- Every commit ends with exactly this trailer line: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`
- Never write an absolute local path in anything committed or published; use `<repo>` and `$HOME/...`.

## Review Focus

1. **Stale response after an edit.** User types a known barcode, then edits it before the lookup returns: no redirect for the old value. Pinned by Task 1 `stale response for an edited barcode is ignored` and Task 2 `a stale response for an edited barcode does not redirect`.
2. **Network failure while typing.** The lookup throws (offline, or `Supabase.instance` not initialised): user stays on step 1 with no error UI, submit-time `23505` still catches the duplicate. Pinned by Task 1 `lookup errors are swallowed (async and sync throws)` and Task 2 `a failed lookup is silent and stays on step 1`; Task 3 rewrites E2E ADD-05 to exercise exactly this fallback.
3. **Partial input / fast typing.** A per-keystroke query storm, or a redirect to a product whose barcode is a prefix of what the user is typing. Pinned by Task 1 `debounces typed input` / `ignores non-GTIN input` and Task 2 `partial barcodes and fast typing issue a single lookup`.
4. **Lookup resolves after the user left step 1.** No redirect from steps 2 to 4 (their data would be thrown away). Pinned by Task 2 `a lookup that resolves after leaving step 1 does not redirect`.
5. **Double redirect during the route transition.** A second scan arriving while the replacement animates must not push a second details route. Pinned by Task 2 `a second match during the transition does not redirect twice`.

Known, accepted behaviour (no test): `searchProduct` does not filter `is_archived`, so an archived product's barcode also redirects. This matches the Scan tab's behaviour, and `barcode` is unique across archived rows too, so that submit would fail with `23505` anyway.

## Overlap with open PRs (checked 2026-12-20)

- **#568 (issue #554)** edits `app/lib/screens/add_product_screen.dart` (`_onBackPressed`, about lines 365-375: adds `if (_isSubmitting) return;`) and `app/test/widgets/screens/add_product_submit_test.dart`. This plan does **not** touch `_onBackPressed` or `add_product_submit_test.dart`. Its insertions in `add_product_screen.dart` are at the imports, the fields, `initState`/`dispose`, `_handleBarcodeScan` (about line 312-319, with the new method placed directly after it, above `_nextStep`), and the barcode field's `onChanged` (about line 696). Expect a clean merge; if git reports a conflict near `_onBackPressed`, keep both sides.
- **#567** regenerates goldens (home, search_scan, favorites, nav drawers, add_product_success, review_next/all_clear, admin_brands, dialog_brand_delete) and edits `index.md` rows 1, 2, 10, 11, 13, 14, 20, 21. This plan edits `index.md` row **6** only (3 unchanged lines away from row 10, so no textual conflict expected) and changes no golden image.
- **#566** (TopAppBar removal) and **#396** (pipeline/docker) touch no file in this plan.

## File Structure

- Create `app/lib/services/duplicate_barcode_checker.dart`: `DuplicateBarcodeChecker`, the debounce, guard, stale and error logic. No Flutter widgets (`foundation.dart` only, for `debugPrint`).
- Create `app/test/services/duplicate_barcode_checker_test.dart`: unit tests for the checker (fake time via `testWidgets`).
- Modify `app/lib/screens/add_product_screen.dart`: own a checker, feed it typed and scanned barcodes, and redirect on a match.
- Create `app/test/widgets/screens/add_product_duplicate_barcode_test.dart`: wizard-level widget tests. It is a new file on purpose, to stay clear of #568's `add_product_submit_test.dart`.
- Modify `app/integration_test/suite_c_test.dart`: unskip ADD-05 (redirect) and rework ADD-05 (submit-time) to reach step 4 with the step-1 lookup failing.
- Modify docs: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` (§5 row, §7.10 S1-12), `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 6 only), `docs/testing/e2e-suite-c.md` (ADD-05 rows).

---

### Task 1: `DuplicateBarcodeChecker` service

**Files:**
- Create: `app/lib/services/duplicate_barcode_checker.dart`
- Test: `app/test/services/duplicate_barcode_checker_test.dart`

**Interfaces:**
- Consumes: `Product` from `app/lib/models/product.dart` (`const Product({required String id, required String nameHe, String? barcode, ...})`).
- Produces (used by Task 2 and Task 3):
  ```dart
  typedef BarcodeLookup = Future<Product?> Function(String barcode);

  class DuplicateBarcodeChecker {
    DuplicateBarcodeChecker({
      required BarcodeLookup lookup,
      required void Function(Product product) onDuplicate,
      Duration debounce = defaultDebounce,
    });
    static const Duration defaultDebounce = Duration(milliseconds: 500);
    void check(String raw, {bool immediate = false});
    void dispose();
  }
  ```

- [ ] **Step 1: Write the failing tests**

Create `app/test/services/duplicate_barcode_checker_test.dart`. Use `testWidgets` (not `test`) so `Timer`s run on fake time and advance with `tester.pump(duration)`. Shared helpers:

```dart
import 'dart:async';

import 'package:app/models/product.dart';
import 'package:app/services/duplicate_barcode_checker.dart';
import 'package:flutter_test/flutter_test.dart';

const _known = '2990428000003';
Product _product(String code) =>
    Product(id: 'id-$code', nameHe: 'חטיף תירס בוטנים', barcode: code);
```

Each test builds `final calls = <String>[]; final found = <Product>[];` and a checker whose `lookup` records `calls.add(code)` and returns the scripted result, with `onDuplicate: found.add`. Every test ends with `checker.dispose()`. Tests and their assertions:

1. `debounces typed input`: `checker.check(_known)`, then `await tester.pump(const Duration(milliseconds: 499))`, so `calls` is empty. Then `await tester.pump(const Duration(milliseconds: 1))`, so `calls == [_known]` and `found.single.barcode == _known` (the lookup returns `_product(code)`).
2. `only the last of rapid edits is looked up`: `check('299042800000')` (12 digits), `pump(100 ms)`, `check(_known)`, `pump(DuplicateBarcodeChecker.defaultDebounce)`, so `calls == [_known]`.
3. `ignores non-GTIN input`: for each of `''`, `'   '`, `'1234567'`, `'123456789'`, `'12345678901'`, `'123456789012345'`, `'abc45678'`, `'2990428 000003'`, call `check(value)`, then `check(value, immediate: true)`. Then `pump(const Duration(seconds: 1))`, so `calls` is empty.
4. `accepts GTIN lengths 8, 12, 13 and 14`: `check(x, immediate: true)` for `'72900001'`, `'299042800000'`, `_known`, `'12990428000003'`, each followed by `await tester.pump()`, so `calls` equals those four in order. Also `check('  $_known  ', immediate: true)` plus `pump()` records `_known`, because input is trimmed.
5. `immediate skips the debounce`: `check(_known, immediate: true); await tester.pump();`, so `calls == [_known]` and `found` has one product.
6. `no match does not call onDuplicate`: the lookup returns `null`, so after `check(_known, immediate: true)` and `pump()`, `found` is empty.
7. `stale response for an edited barcode is ignored`: the lookup returns `gate.future` (a `Completer<Product?>`) for `_known` and `null` otherwise. `check(_known, immediate: true)`, `pump()`, `check('2990428999999', immediate: true)`, `gate.complete(_product(_known))`, `pump()`, so `found` is empty.
8. `clearing the field cancels a pending lookup`: `check(_known)`, `check('')`, `pump(1 s)`, so `calls` is empty.
9. `lookup errors are swallowed (async and sync throws)`: (a) the lookup is `(_) async => throw Exception('offline')`; (b) the lookup is `(_) => throw StateError('no client')`, a synchronous throw like an uninitialised `Supabase.instance`. For each, `check(_known, immediate: true)` and `pump()`. Expect `found` empty and `tester.takeException()` to be `isNull`.
10. `dispose cancels pending and in-flight lookups`: (a) `check(_known)`, `dispose()`, `pump(1 s)`, so `calls` is empty. (b) With a gated lookup: `check(_known, immediate: true)`, `pump()`, `dispose()`, `gate.complete(_product(_known))`, `pump()`, so `found` is empty. After `dispose()`, `check(_known, immediate: true)` records no call.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/services/duplicate_barcode_checker_test.dart`
Expected: FAIL to compile with `Target of URI doesn't exist: 'package:app/services/duplicate_barcode_checker.dart'`.

- [ ] **Step 3: Implement `DuplicateBarcodeChecker` in `app/lib/services/duplicate_barcode_checker.dart`**

Write a dartdoc on the class covering the spec §7.5 link (#507), why it debounces and guards, and that errors are silent because the step-4 `23505` banner is the fallback. Private state: `Timer? _timer`, `int _generation = 0`, `bool _disposed = false`, `static final RegExp _gtin = RegExp(r'^(\d{8}|\d{12,14})$')`. The algorithm the tests pin:

```dart
void check(String raw, {bool immediate = false}) {
  if (_disposed) return;
  _timer?.cancel();
  final generation = ++_generation; // invalidates any in-flight lookup
  final barcode = raw.trim();
  if (!_gtin.hasMatch(barcode)) return;
  if (immediate) {
    unawaited(_run(barcode, generation));
  } else {
    _timer = Timer(_debounce, () => _run(barcode, generation));
  }
}

Future<void> _run(String barcode, int generation) async {
  Product? product;
  try {
    product = await _lookup(barcode);
  } catch (e, st) {
    debugPrint('duplicate-barcode lookup ($barcode) failed: $e\n$st');
    return;
  }
  if (_disposed || generation != _generation || product == null) return;
  _onDuplicate(product);
}
```

`dispose()` sets `_disposed = true`, increments `_generation`, and cancels `_timer`. Keep `_onDuplicate` outside the `try`, so a navigation bug in the callback is not swallowed as a "lookup error".

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/services/duplicate_barcode_checker_test.dart`
Expected: `All tests passed!` (10 tests).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/duplicate_barcode_checker.dart app/test/services/duplicate_barcode_checker_test.dart
```
```bash
git -C <repo> commit -m "feat(add-product): duplicate-barcode checker service (#507)" -m "Debounced, GTIN-guarded, stale-safe lookup through ProductService.searchProduct; errors stay silent." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Wire the checker into the wizard and redirect (§7.5)

**Files:**
- Modify: `app/lib/screens/add_product_screen.dart` (imports; state fields near `_productService`, about line 106; `initState` about 211-229; `dispose` about 240-248; `_handleBarcodeScan` about 312-319; a new method right after `_handleBarcodeScan`; the barcode `TextFormField.onChanged` about 696)
- Test: `app/test/widgets/screens/add_product_duplicate_barcode_test.dart`

**Interfaces:**
- Consumes: `DuplicateBarcodeChecker` (Task 1); `ProductService.searchProduct(String) -> Future<Product?>`; `ProductDetailsScreen({required Product product, required UserProfile userProfile, List<Allergen> allergenCatalog})` (`app/lib/screens/product_details.dart`); `FeedbackScreen({required String productId, required String productName, required String? productBarcode, required String? productImageUrl, required onSubmit})` (`app/lib/screens/feedback_screen.dart`); `AppToast.info(BuildContext, String, {SnackBarAction? action, ScaffoldMessengerState? messenger})` (`app/lib/utils/app_toast.dart`).
- Produces (used by Task 3): `AddProductWizardState.duplicateBarcodeToast = 'המוצר כבר קיים במאגר. הנה הפרטים שלו.'` and `AddProductWizardState.reportMistakeLabel = 'דווח על טעות'` (public `static const String`, next to `wizardCloseTooltip`).

- [ ] **Step 1: Write the failing widget tests**

Create `app/test/widgets/screens/add_product_duplicate_barcode_test.dart`. Setup:
- `setUp(() => SharedPreferences.setMockInitialValues({}))`, because `ProductDetailsScreen` reads favourites.
- `_FakeProductService extends ProductService`, built like the fake in `add_product_submit_test.dart` (`super(SupabaseClient('http://localhost', 'anon-key', authOptions: const AuthClientOptions(autoRefreshToken: false)))`). Fields: `final Map<String, Product> products`, `bool fail = false`, `final List<String> lookups = []`, `final Map<String, Completer<Product?>> gates = {}`. It overrides `searchProduct(String barcode)`: record the barcode in `lookups`, return `gates[barcode]!.future` if gated, throw `Exception('offline')` if `fail`, otherwise return `products[barcode]`.
- Fixtures: `const _known = '2990428000003'`, `const _unknown = '2990428999999'`, `const _other = '72900001'`; `_knownProduct = Product(id: 'p-known', nameHe: 'חטיף תירס בוטנים', barcode: _known)`, `_otherProduct = Product(id: 'p-other', nameHe: 'במבה', barcode: _other)`; catalog `[Allergen(id: 'a0000000-0000-0000-0000-000000000001', nameHe: 'חלב')]`, brands `['תנובה']`.
- `host(service, {observers = const <NavigatorObserver>[]})` is a `MaterialApp` with the two `Global*Localizations` delegates and `navigatorObservers: observers`. Its `home` is a `Builder` holding a `Scaffold` with one `TextButton('פתח אשף')` that `Navigator.push`es `AddProductWizard(allergens: catalog, brands: brands, productService: service)`. The launcher route lets the tests prove `pushReplacement`.
- `openWizard(tester)`: tap `'פתח אשף'`, then `pumpAndSettle()`.
- `final barcodeField = find.widgetWithText(TextFormField, 'מספר ברקוד (ידני)');`
- `Finder toastAction() => find.descendant(of: find.byType(SnackBar), matching: find.text('דווח על טעות'));` This is needed because `ProductDetailsScreen` has its own "דווח על טעות" button.
- `class _ReplaceCounter extends NavigatorObserver { int replaces = 0; @override void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => replaces++; }`

Tests (RTL only, Hebrew copy verbatim):

1. `typing a known barcode replaces the wizard with its details and the §7.5 toast`: `enterText(barcodeField, _known)`, `pump(DuplicateBarcodeChecker.defaultDebounce)`, `pumpAndSettle()`. Expect `find.byType(ProductDetailsScreen)` findsOneWidget, `find.byType(AddProductWizard)` findsNothing, `find.text('המוצר כבר קיים במאגר. הנה הפרטים שלו.')` findsOneWidget, `toastAction()` findsOneWidget, `find.text('חטיף תירס בוטנים')` findsWidgets, `service.lookups == [_known]`. Then `Navigator.of(tester.element(find.byType(ProductDetailsScreen))).pop()` and `pumpAndSettle()`: `find.text('פתח אשף')` findsOneWidget and `find.byType(AddProductWizard)` findsNothing, so the wizard was dismissed, not covered.
2. `the toast action opens the report form for that product`: after the redirect from test 1, `tap(toastAction())`, `pumpAndSettle()`. Expect `find.byType(FeedbackScreen)` findsOneWidget and `tester.widget<FeedbackScreen>(find.byType(FeedbackScreen)).productId == 'p-known'`.
3. `a scanned known barcode redirects without waiting for the debounce`: get the state with `tester.state<AddProductWizardState>(find.byType(AddProductWizard))`, then `state.handleBarcodeScan(const BarcodeCapture(barcodes: [Barcode(rawValue: _known)]))` and `await tester.pump()`. Expect `service.lookups == [_known]`. Then `pumpAndSettle()`, and `find.byType(ProductDetailsScreen)` findsOneWidget.
4. `partial barcodes and fast typing issue a single lookup`: `enterText(barcodeField, '2990428')`, `pump(1 s)`, so `lookups` is empty. Then `enterText(barcodeField, '299042800000')`, `pump(100 ms)`, `enterText(barcodeField, _known)`, `pump(100 ms)`, so `lookups` is empty. Then `pump(DuplicateBarcodeChecker.defaultDebounce)`, so `lookups == [_known]`. Then `pumpAndSettle()`.
5. `an unknown barcode keeps the wizard on step 1`: `enterText(barcodeField, _unknown)`, `pump(defaultDebounce)`, `pumpAndSettle()`. Expect `AddProductWizard` findsOneWidget, `find.text('שלב 1 מתוך 4')` findsOneWidget, `find.byType(SnackBar)` findsNothing, `find.text(_unknown)` findsOneWidget.
6. `a failed lookup is silent and stays on step 1`: same flow as test 5 with `service.fail = true` and `_known`. Expect the wizard on step 1, `find.byType(SnackBar)` findsNothing, `find.byType(ProductDetailsScreen)` findsNothing, `tester.takeException()` isNull.
7. `a stale response for an edited barcode does not redirect`: `service.gates[_known] = Completer()`. `enterText(_known)`, `pump(defaultDebounce)` (the lookup is now in flight), `enterText(_unknown)`, `service.gates[_known]!.complete(_knownProduct)`, `pump(defaultDebounce)`, `pumpAndSettle()`. Expect the wizard on step 1 and `find.byType(ProductDetailsScreen)` findsNothing.
8. `a lookup that resolves after leaving step 1 does not redirect`: gate `_known`. `enterText(_known)`, `pump(defaultDebounce)`, `state.goToStepForTest(2)`, `pump()`, `gates[_known]!.complete(_knownProduct)`, `pumpAndSettle()`. Expect `find.text('שלב 2 מתוך 4')` findsOneWidget and `find.byType(ProductDetailsScreen)` findsNothing.
9. `a second match during the transition does not redirect twice`: use `host(service, observers: [counter])`. `state.handleBarcodeScan(... _known)`, `await tester.pump()` (the redirect has fired and the transition has started, so the wizard is still mounted), `state.handleBarcodeScan(... _other)` on the same state object, `pumpAndSettle()`. Expect `counter.replaces == 1`, `find.text('חטיף תירס בוטנים')` findsWidgets, `find.text('במבה')` findsNothing.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/add_product_duplicate_barcode_test.dart`
Expected: tests 1, 2, 3 and 9 FAIL (no `ProductDetailsScreen`, `lookups` empty). Tests 4 to 8 may already pass, because nothing queries yet.

- [ ] **Step 3: Implement the wiring in `app/lib/screens/add_product_screen.dart`**

1. Imports, alphabetically within the existing groups: `'../models/product.dart'`, `'../services/duplicate_barcode_checker.dart'`, `'../utils/app_toast.dart'`, `'feedback_screen.dart'`, `'product_details.dart'`.
2. Next to `wizardCloseTooltip`, add `static const String duplicateBarcodeToast = 'המוצר כבר קיים במאגר. הנה הפרטים שלו.';` and `static const String reportMistakeLabel = 'דווח על טעות';`, each with a one-line `///` citing spec §7.5.
3. Below `_productService`, add `late final DuplicateBarcodeChecker _duplicateChecker;` and `bool _redirectedToExisting = false;`, with a short doc on each.
4. In `initState`, after `_brands = ...`, add `_duplicateChecker = DuplicateBarcodeChecker(lookup: (code) => _productService.searchProduct(code), onDuplicate: _redirectToExistingProduct);`. Comment that the closure keeps `_productService` lazy, so a wizard that never sees a GTIN-shaped barcode never touches `Supabase.instance`.
5. In `dispose`, add `_duplicateChecker.dispose();` before `_barcodeController.dispose()`.
6. In `_handleBarcodeScan`, after the existing `setState(...)`, add `_duplicateChecker.check(barcode, immediate: true);`, so scans and E2E-injected barcodes skip the debounce. Keep the early return for an unchanged barcode.
7. Barcode field: change `onChanged: (_) => setState(() {}),` to `onChanged: (value) { setState(() {}); _duplicateChecker.check(value); },`. Keep the existing comment and add one line saying a typed barcode also drives the §7.5 lookup (debounced).
8. Add `void _redirectToExistingProduct(Product product)` directly after `_handleBarcodeScan`, above `_nextStep` (keep away from `_onBackPressed`, which #568 edits). Give it a dartdoc citing spec §5 and §7.5 and #507. Behaviour:
   - Return if `!mounted || _redirectedToExisting || _currentStep != 1`; otherwise set `_redirectedToExisting = true`.
   - Capture `final navigator = Navigator.of(context);` and `final messenger = ScaffoldMessenger.of(context);` before navigating.
   - `navigator.pushReplacement(MaterialPageRoute(builder: (_) => ProductDetailsScreen(product: product, userProfile: widget.profile ?? const UserProfile(), allergenCatalog: widget.allergens)));`
   - `AppToast.info(context, duplicateBarcodeToast, messenger: messenger, action: SnackBarAction(label: reportMistakeLabel, onPressed: () => navigator.push(MaterialPageRoute(builder: (_) => FeedbackScreen(productId: product.id, productName: product.nameHe, productBarcode: product.barcode, productImageUrl: product.imageUrl, onSubmit: (type, message, image) async {})))))`. The no-op `onSubmit` mirrors `ProductDetailsScreen._buildReportRow`. `pushReplacement` bypasses the wizard's `PopScope`, so no exit dialog appears.

Do not touch `_onBackPressed`, `_submit` or `_friendlySubmitError`. The submit-time `23505` copy stays as the fallback.

- [ ] **Step 4: Run the new tests to verify they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/add_product_duplicate_barcode_test.dart`
Expected: `All tests passed!` (9 tests).

- [ ] **Step 5: Run the existing wizard tests (no regressions)**

These tests mount the wizard without a `productService`, and some enter or scan 13-digit barcodes: `add_product_screen_test.dart:135`, `add_product_test.dart:378`, and `add_product_e2e_mode_test.dart`. The lookup then fails inside the checker's `try` (uninitialised `Supabase.instance`), and the checker swallows the error. Do **not** modify those tests. Run each file in its own command:

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/add_product_test.dart`
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/add_product_screen_test.dart`
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/add_product_e2e_mode_test.dart`
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/add_product_submit_test.dart`
Expected: each prints `All tests passed!`. If a test fails with `A Timer is still pending even after the widget tree was disposed`, `dispose()` is not cancelling the debounce timer: fix the checker, not the test.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/screens/add_product_screen.dart app/test/widgets/screens/add_product_duplicate_barcode_test.dart
```
```bash
git -C <repo> commit -m "fix(add-product): redirect a duplicate step-1 barcode to its details (#507)" -m "Spec add-product-step-1-barcode.md §7.5: pushReplacement to ProductDetailsScreen with the 'המוצר כבר קיים במאגר. הנה הפרטים שלו.' toast and a 'דווח על טעות' action to the report form." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 3: E2E suite C (ADD-05) and docs (A6)

**Files:**
- Modify: `app/integration_test/suite_c_test.dart:231-253`
- Modify: `docs/testing/e2e-suite-c.md:53-54`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` (§5 table row "Product already in DB", line 259; §7.10 row S1-12, line 344)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 6, line 30, **only**)

**Interfaces:**
- Consumes: `DuplicateBarcodeChecker.defaultDebounce` (Task 1); `AddProductPage` helpers (`openFromCommunity`, `enterBarcode`, `enterName`, `addBrandByName`, `waitForDialogClosed`, `continueTo`, `skipPhotos`, `toggleContains`, `toggleMayContain`, `submit`, `step`, `isEnabled`, `duplicateError`, `duplicateRedirectToast`); `E2eBackend.network.goDown()` / `comeBack()`; `pumpUntilFound` / `pumpUntilGone` (`support/harness/e2e_waits.dart`).

E2E is **not run** in this pass. These edits only have to compile (checked by `flutter analyze` in Task 4).

- [ ] **Step 1: Rework ADD-05 (submit-time)**

With #507 a known barcode redirects on step 1, so `_wizardToStep4(tester, E2eBarcodes.known, ...)` would leave the wizard. Make the step-1 lookup fail instead. That is the fallback path this case should pin now. Rename the test to `'ADD-05 step-1 lookup offline: submit still refuses a second product'`, then replace its body up to `await w.submit();` with:

```dart
addTearDown(E2eBackend.network.comeBack);
final before = await suiteDb.productCount();
await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
final w = AddProductPage(tester);
await w.openFromCommunity();
// #507: with the backend down the step-1 duplicate lookup fails silently,
// so the wizard stays open and only the submit-time 23505 guard is left.
E2eBackend.network.goDown();
await w.enterBarcode(E2eBarcodes.known);
await tester.pump(DuplicateBarcodeChecker.defaultDebounce * 4);
expect(w.step(1), findsOneWidget);
E2eBackend.network.comeBack();
await w.enterName(SuiteCData.productName('ADD-05'));
await w.addBrandByName(_brand);
await w.waitForDialogClosed();
await w.continueTo(2);
await w.skipPhotos();
await w.toggleContains(_peanut);
await w.continueTo(4);
await w.toggleMayContain(_milk);
```

Keep the rest of the test (`submit`, `duplicateError`, `step(4)`, screenshot `add05DuplicateError`, both DB count asserts) unchanged. Add `import 'package:app/services/duplicate_barcode_checker.dart';` in alphabetical order among the `package:app/...` imports.

- [ ] **Step 2: Unskip ADD-05 (redirect)**

Delete the `// Skipped: spec divergence, see #507.` line and `skip: true,`. After `await pumpUntilFound(tester, find.byType(ProductDetailsScreen));`, insert `await pumpUntilGone(tester, find.byType(AddProductWizard));`, so the replacement transition is finished before the toast and wizard asserts. Leave everything else as is.

- [ ] **Step 3: Update `docs/testing/e2e-suite-c.md` (rows ADD-05 and ADD-05 (redirect))**

Replace the two rows with:

```
| ADD-05 | Backend down while the known barcode is typed in step 1 (the #507 lookup fails silently, wizard stays), backend back: the submit shows the duplicate error, still exactly one product, total count unchanged | runs |
| ADD-05 (redirect) | Known barcode in step 1 opens its details with the §7.5 toast; the wizard is gone | runs (unskipped by #507; first run against a live stack pending) |
```

- [ ] **Step 4: Update the step-1 spec**

In `add-product-step-1-barcode.md`:
- §5 row "Product already in DB": replace the third cell with `Wizard is replaced (\`pushReplacement\`) by that product's \`ProductDetailsScreen\` with the §7.5 toast; typed barcodes are looked up after a 500 ms pause, scans at once, GTIN lengths (8/12/13/14) only (#507)`.
- §7.10 row S1-12: replace `Not implemented` with `Implemented (#507): \`DuplicateBarcodeChecker\` (\`services/duplicate_barcode_checker.dart\`) calls \`ProductService.searchProduct\`; match → \`pushReplacement\` to \`ProductDetailsScreen\` + \`AppToast.info\` "המוצר כבר קיים במאגר. הנה הפרטים שלו." with a "דווח על טעות" action to \`FeedbackScreen\`; lookup errors stay silent on step 1 (step-4 \`23505\` banner is the fallback)`.

- [ ] **Step 5: Update `index.md` row 6 only**

In row 6 (`add-product-step-1-barcode`), V-Spec column: replace the text `hands it back on dispose — §6 camera lifecycle)` with:

```
hands it back on dispose — §6 camera lifecycle; 2026-12-20 #507: S1-12 had been listed resolved but was not implemented — a typed (500 ms debounce, GTIN length) or scanned barcode matching an existing product now replaces the wizard with its `ProductDetailsScreen` and the §7.5 toast + "דווח על טעות" action; lookup errors stay silent on step 1, the step-4 `23505` banner remains the fallback)
```

Leave every other row, including the step-4 "submit loading + error" row that #568 edits and the rows #567 edits, byte-for-byte untouched. Check with: `git -C <repo> diff --stat -- docs/superpowers/specs/2026-05-19-stitch-screens/index.md`. Expected: `1 file changed, 1 insertion(+), 1 deletion(-)`.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/integration_test/suite_c_test.dart docs/testing/e2e-suite-c.md docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
```
```bash
git -C <repo> commit -m "test(e2e): unskip ADD-05 redirect, pin the offline submit fallback (#507)" -m "Docs: step-1 spec §5/§7.10 S1-12, index row 6, suite C case table." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Verify, drift check, PR, issue hand-off (A7-A9)

- [ ] **Step 1: Dependencies**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`
Expected: `Got dependencies!` (no pubspec change in this plan).

- [ ] **Step 2: Analyze (whole package: covers `lib`, `test` and `integration_test`)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze`
Expected: `No issues found!`

- [ ] **Step 3: Full test suite (CI's blocking set)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`
Expected: `All tests passed!`

- [ ] **Step 4: Add-product goldens unchanged (verification only, no `--update-goldens`)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/add_product_golden_test.dart`
Expected: `All tests passed!`. If any add-product golden fails, stop and investigate: this change must not alter step-1 rendering. Do **not** regenerate goldens.

- [ ] **Step 5: Path hygiene**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs app`
Expected: no output.

- [ ] **Step 6: A7 drift check**

Run: `git -C <repo> fetch origin`
Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: only this branch's commits: the plan commit (`docs(plan): issue #507 ...`) plus the three task commits. Any other commit → return `STOPPED foreign commits on branch`. If `origin/master` moved (for example #568 merged), rebasing is not required; GitHub reports conflicts on the PR.

- [ ] **Step 7: A8 push and open the PR**

Run: `git -C <repo> push -u origin agent/issue-507-duplicate-barcode-redirect`

Run (one command; fill in the real analyze/test results from steps 2-4):

```bash
gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-507-duplicate-barcode-redirect --title "fix(add-product): redirect a duplicate step-1 barcode to its details (#507)" --body "Closes #507

## Summary
- New \`DuplicateBarcodeChecker\` (\`app/lib/services/duplicate_barcode_checker.dart\`): GTIN-shaped barcodes only (8/12/13/14 digits), 500 ms debounce for typed input, immediate for scans, stale responses ignored, lookup errors silent. Uses the existing \`ProductService.searchProduct\`.
- Add-product step 1 (spec \`add-product-step-1-barcode.md\` §7.5, S1-12): a match \`pushReplacement\`s to \`ProductDetailsScreen\` with the toast \"המוצר כבר קיים במאגר. הנה הפרטים שלו.\" and a \"דווח על טעות\" action to the report form. The step-4 \`23505\` banner stays as the fallback.
- E2E suite C: ADD-05 (redirect) unskipped; ADD-05 (submit-time) now reaches step 4 with the backend down during the step-1 lookup. **E2E was not run in this pass**; verification is widget/unit tests.
- Docs: step-1 spec §5/§7.10, \`index.md\` row 6 only, \`docs/testing/e2e-suite-c.md\`.
- Goldens: none changed or regenerated (step 1 renders as before).

## Overlap
- #568 also edits \`add_product_screen.dart\` (\`_onBackPressed\`); this PR does not touch that method, so a clean merge is expected.

## Verification
- \`flutter analyze\`: <result>
- \`flutter test --exclude-tags golden\`: <result>
- \`flutter test --tags golden test/goldens/add_product_golden_test.dart\`: <result>

🤖 Generated with [Claude Code](https://claude.com/claude-code)"
```

Replace each `<result>` with the actual output line (for example `No issues found!`, `All tests passed!`) before running. Expected: the command prints the PR URL.

- [ ] **Step 8: A9 comment on the issue and release the claim**

Run: `gh issue comment 507 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: step-1 duplicate barcodes now redirect to the product details with the §7.5 toast. E2E ADD-05 (redirect) is unskipped but was not run in this pass."`
Run: `gh issue edit 507 --repo Maortz/allergy-detector --remove-label agent-in-progress`
Expected: the comment URL is printed, and the label is removed.

Return `PR_OPENED <PR URL>`.
