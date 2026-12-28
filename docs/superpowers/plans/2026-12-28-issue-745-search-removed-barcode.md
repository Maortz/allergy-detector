# Issue #745: A Removed Product's Barcode Typed in Search Is Not Offered for Adding — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking. Run ONE shell command per Bash call (no `&&` chaining).

**Goal:** When a typed valid barcode finds no live product in the search overlay, the overlay asks whether the barcode belongs to a removed product and, if so, shows the removed copy with no "הוספת המוצר"; a failed or slow check shows the existing error state; a late answer for an older query is dropped.

**Architecture:** A small pure-Dart service `RemovedBarcodeCheck` (`app/lib/services/removed_barcode_check.dart`) owns the decision "does this query + these results need the removed check, and what is the answer within the timeout". `SearchScreenContent` gets a **required** `isRemovedBarcode` seam (same shape as `BarcodeLookup.isRemoved` / `DuplicateBarcodeChecker.isRemoved`), builds a `RemovedBarcodeCheck` from it, and awaits it inside `_search` after `searchProducts` succeeded, under the existing #512 `SearchRequestTracker` ordering. The only host, `SearchScanScreen._openSearch`, passes `_resolvedProductService.isRemovedBarcode`.

**Tech Stack:** Flutter / Dart, `flutter_test`, Supabase (`ProductService.isRemovedBarcode`, already on master from #737).

**Spec:** GitHub issue #745 (`gh issue view 745 --repo Maortz/allergy-detector`); screen spec `docs/superpowers/specs/2026-05-19-stitch-screens/active-search-results.md` §5.3 / §5.4.

## Global Constraints

- Branch `agent/issue-745-search-removed-barcode` already exists and is checked out (A3 done). This plan file is committed on it as the first commit (`docs(plan): ...`); the executor starts at Task 1.
- Removed copy is reused, never retyped: `BarcodeNotFoundSheet.removedTitle` ("המוצר הוסר מהמאגר"), `BarcodeNotFoundSheet.removedBody` ("אי אפשר להוסיף שוב מוצר שהוסר מהמאגר.").
- The seam is **required** on `SearchScreenContent` (`required this.isRemovedBarcode`), never a direct `Supabase.instance` call inside the check.
- The check runs **only after** `searchProducts` returned an empty list for a valid, non-in-store barcode (like `BarcodeLookup`); it uses the canonical barcode (`BarcodeSearch.barcode`).
- Timeout: `BarcodeLookup.defaultTimeout` (5 s), exposed as `RemovedBarcodeCheck.defaultTimeout`.
- A failed / timed-out check never offers "הוספת המוצר" and never falls back to `SearchCache` rows: it shows the overlay's existing error state (title "שגיאה בטעינת תוצאות", message from `_friendlyErrorMessage`, action "נסה שוב").
- Staff-level: business logic out of widgets (decision lives in `RemovedBarcodeCheck`), `const` constructors, no new controllers to dispose, theme tokens only (no new styling is introduced), Hebrew RTL copy only, no LTR test variants.
- Never `pumpAndSettle` in `search_screen_test.dart` (cursor blink + shimmer); use the group's `flush(tester)` helper.
- Every controlled removed check opened by a widget test must be answered, failed or timed out before the test ends (the `.timeout` Timer would otherwise be left pending and fail the test).
- No golden changes expected (no golden renders the barcode state). If a golden fails, stop and investigate; do not regenerate.
- Write `<repo>` for the repository root in every path and command you commit or publish; no absolute local paths anywhere.

## Review Focus

1. **Superseded barcode** — the user types barcode A, then B before A's search returns empty: A must not trigger a removed request at all (it is not the latest request). Pinned by Task 2 test `#745: a superseded barcode is not checked`.
2. **Retry after a failed check** — "נסה שוב" on the error state must re-run both the search and the removed check, not reuse a stale answer. Pinned by Task 2 test `#745: a failed removed check shows the error state and retry checks again`.
3. **Removed flag leaking to the next query** — after a removed barcode, typing another unknown barcode must show the normal not-found + add, never the removed copy. Pinned by Task 2 test `#745: a late removed answer for an older query is dropped` (B ends with the add button and no removed copy).
4. **Text query or found product** — no removed request for text, invalid barcodes, in-store codes or non-empty results (no extra network round trip on every search). Pinned by Task 1 unit tests.
5. **Check in flight** — between the empty search answer and the check answer, nothing is offered (skeleton stays). Pinned by Task 2 test `#745: a removed product's barcode says so and offers no add`.

---

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `app/lib/services/removed_barcode_check.dart` | Create | Decides whether a search needs the removed check and runs it with a timeout |
| `app/test/services/removed_barcode_check_test.dart` | Create | Unit tests for the above |
| `app/lib/screens/search_screen.dart` | Modify | Required `isRemovedBarcode` seam; `_barcodeRemoved` state; check inside `_search`; removed copy in `_barcodeNotFound` |
| `app/lib/screens/search_scan_screen.dart` | Modify (`_openSearch`, ~line 274) | Pass `isRemovedBarcode` |
| `app/test/search_screen_test.dart` | Modify | Pass the seam at every constructor; new #745 tests in the #701 group; `_ControlledRemovedCheck` fake |
| `app/test/widgets/e2e_keys_test.dart` (~240), `app/test/widgets/screens/detail_bar_title_test.dart` (~29), `app/test/e2e_fixtures/search_page_wait_test.dart` (~37), `app/test/a11y/ux_guidelines_test.dart` (~124), `app/test/goldens/active_search_golden_test.dart` (~26) | Modify | Pass `isRemovedBarcode: (_) async => false` |
| `docs/superpowers/specs/2026-05-19-stitch-screens/active-search-results.md` §5.3 | Modify | Describe the removed case |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` rows 3 and "active-search-results — empty" | Modify | V-Spec notes |

---

### Task 1: `RemovedBarcodeCheck` service

**Files:**
- Create: `app/lib/services/removed_barcode_check.dart`
- Test: `app/test/services/removed_barcode_check_test.dart`

**Interfaces:**
- Consumes: `SearchQuery.parse` / `BarcodeSearch` (`app/lib/utils/search_query.dart`), `BarcodeLookup.defaultTimeout` (`app/lib/services/barcode_lookup.dart`), `Product` (`app/lib/models/product.dart`).
- Produces:
  ```dart
  class RemovedBarcodeCheck {
    const RemovedBarcodeCheck({
      required Future<bool> Function(String barcode) isRemoved,
      Duration timeout = defaultTimeout,
    });
    static const Duration defaultTimeout = BarcodeLookup.defaultTimeout;
    final Duration timeout;
    /// Whether [query], whose search returned [results], is the barcode of a removed product.
    Future<bool> check(String query, List<Product> results);
  }
  ```
  Do **not** import `duplicate_barcode_checker.dart` in this file (it declares a `BarcodeLookup` typedef that clashes with the class).

- [ ] **Step 1: Write the failing tests** in `app/test/services/removed_barcode_check_test.dart` (plain `test`, real time):

```dart
import 'dart:async';

import 'package:app/models/product.dart';
import 'package:app/services/barcode_lookup.dart';
import 'package:app/services/removed_barcode_check.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RemovedBarcodeCheck (#745)', () {
    test('a valid barcode with no results is checked in its canonical form',
        () async {
      final calls = <String>[];
      final check = RemovedBarcodeCheck(isRemoved: (code) async {
        calls.add(code);
        return true;
      });
      expect(await check.check('042100005264', const []), isTrue);
      expect(calls, ['0042100005264']);
    });

    test('a barcode that is not removed answers false', () async {
      final check = RemovedBarcodeCheck(isRemoved: (_) async => false);
      expect(await check.check('7290000066318', const []), isFalse);
    });

    test('rows for the query are not checked', () async {
      final calls = <String>[];
      final check = RemovedBarcodeCheck(isRemoved: (code) async {
        calls.add(code);
        return true;
      });
      expect(
        await check.check(
            '7290000066318', [Product(id: 'p', nameHe: 'במבה')]),
        isFalse,
      );
      expect(calls, isEmpty);
    });

    test('text, an invalid barcode and an in-store code are not checked',
        () async {
      final calls = <String>[];
      final check = RemovedBarcodeCheck(isRemoved: (code) async {
        calls.add(code);
        return true;
      });
      expect(await check.check('במבה', const []), isFalse);
      expect(await check.check('7290000066319', const []), isFalse);
      expect(await check.check('2000000000008', const []), isFalse);
      expect(calls, isEmpty);
    });

    test('a failed check throws', () async {
      final check = RemovedBarcodeCheck(
        isRemoved: (_) async => throw Exception('offline'),
      );
      await expectLater(
        check.check('7290000066318', const []),
        throwsA(isA<Exception>()),
      );
    });

    test('a check with no answer in time throws a TimeoutException', () async {
      final never = Completer<bool>();
      final check = RemovedBarcodeCheck(
        isRemoved: (_) => never.future,
        timeout: const Duration(milliseconds: 10),
      );
      await expectLater(
        check.check('7290000066318', const []),
        throwsA(isA<TimeoutException>()),
      );
    });

    test("the default timeout is the Scan tab's", () {
      expect(RemovedBarcodeCheck.defaultTimeout, BarcodeLookup.defaultTimeout);
      expect(
        RemovedBarcodeCheck(isRemoved: (_) async => false).timeout,
        BarcodeLookup.defaultTimeout,
      );
    });
  });
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `env -C <repo>/app flutter test test/services/removed_barcode_check_test.dart`
Expected: FAIL — compile error, `removed_barcode_check.dart` does not exist.

- [ ] **Step 3: Implement `RemovedBarcodeCheck` in `app/lib/services/removed_barcode_check.dart`**

Body of `check`: return `false` when `results` is non-empty; otherwise match `SearchQuery.parse(query)` against `BarcodeSearch(:final barcode, isInStore: false)` and return `await _isRemoved(barcode).timeout(timeout)`; any other query → `false`. Errors and `TimeoutException` propagate unchanged. Dartdoc on the class (cite #745, #713 and that `products.barcode` is unique) and on `check` (only an empty result for a valid non-in-store barcode is checked, with the canonical barcode; a failed or slow check throws and must never be taken as "not removed").

- [ ] **Step 4: Run to verify it passes**

Run: `env -C <repo>/app flutter test test/services/removed_barcode_check_test.dart`
Expected: All 7 tests pass.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/removed_barcode_check.dart app/test/services/removed_barcode_check_test.dart
git -C <repo> commit -m "feat(search): removed-barcode check for a typed search (#745)"
```
(two separate Bash calls; commit message footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`)

---

### Task 2: Search overlay asks the removed check

**Files:**
- Modify: `app/lib/screens/search_screen.dart` (constructor ~32–57, state fields ~71–105, `_search` ~276–331, `_barcodeNotFound` ~375–392)
- Modify: `app/lib/screens/search_scan_screen.dart` (`_openSearch`, ~270–283)
- Modify: every other `SearchScreenContent(` constructor (list in File Structure; re-check with `grep -rn "SearchScreenContent(" <repo>/app --include=*.dart`)
- Test: `app/test/search_screen_test.dart`

**Interfaces:**
- Consumes: `RemovedBarcodeCheck` (Task 1), `ProductService.isRemovedBarcode(String) → Future<bool>`.
- Produces: `SearchScreenContent({..., required Future<bool> Function(String barcode) isRemovedBarcode, ...})`.

- [ ] **Step 1: Make every test host compile with the new seam, and add the fake**

In `app/test/search_screen_test.dart`:
- Every `SearchScreenContent(` outside the #701 group (lines ~85, ~155, ~288, ~404, ~655, ~1001, ~1161) gains `isRemovedBarcode: (_) async => false,`.
- The #701 group's `host(...)` and `start(...)` gain an optional named parameter `Future<bool> Function(String)? isRemovedBarcode`; `start` forwards it to `host`; `host` passes `isRemovedBarcode: isRemovedBarcode ?? (_) async => false`.
- Add, next to `_ControlledProductService` at the bottom of the file:

```dart
/// Fake removed check (#745) that answers only when the test completes a
/// call, so tests can make answers arrive late or out of order.
class _ControlledRemovedCheck {
  final List<String> barcodes = <String>[];
  final Map<String, List<Completer<bool>>> _pending = {};

  Future<bool> call(String barcode) {
    barcodes.add(barcode);
    final completer = Completer<bool>();
    (_pending[barcode] ??= <Completer<bool>>[]).add(completer);
    return completer.future;
  }

  void answer(String barcode, bool removed) {
    for (final c in _pending.remove(barcode) ?? const <Completer<bool>>[]) {
      c.complete(removed);
    }
  }

  void fail(String barcode, Object error) {
    for (final c in _pending.remove(barcode) ?? const <Completer<bool>>[]) {
      c.completeError(error);
    }
  }
}
```

In the other five test files listed in File Structure, add `isRemovedBarcode: (_) async => false,` to the `SearchScreenContent(` call (after `productService:`).

- [ ] **Step 2: Write the failing #745 tests** at the end of the `search by brand or barcode (#701)` group (after `a barcode hidden by the filter level does not offer to add it`). Add `import 'package:app/services/removed_barcode_check.dart';` to the imports.

```dart
    // #745 — a typed barcode with no live product asks whether a removed
    // product holds it, like the Scan tab (#713).
    group('removed barcode (#745)', () {
      const a = '7290000066318';
      const b = '4006381333931';

      testWidgets("#745: a removed product's barcode says so and offers no add",
          (tester) async {
        final removed = _ControlledRemovedCheck();
        final service = _ControlledProductService();
        await start(tester, service,
            onAddProduct: (_) async {}, isRemovedBarcode: removed.call);
        await search(tester, service, a, a, const []);

        // The check is in flight: nothing is offered yet.
        expect(removed.barcodes, [a]);
        expect(find.byType(SearchLoadingSkeleton), findsOneWidget);
        expect(addButton, findsNothing);

        removed.answer(a, true);
        await flush(tester);
        expect(find.text(BarcodeNotFoundSheet.removedTitle), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.removedBody), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.title), findsNothing);
        expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);
      });

      testWidgets('#745: a barcode that is not removed still offers to add',
          (tester) async {
        final removed = _ControlledRemovedCheck();
        final service = _ControlledProductService();
        await start(tester, service,
            onAddProduct: (_) async {}, isRemovedBarcode: removed.call);
        await search(tester, service, a, a, const []);
        removed.answer(a, false);
        await flush(tester);

        expect(find.text(BarcodeNotFoundSheet.title), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.body), findsOneWidget);
        expect(addButton, findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.removedTitle), findsNothing);
      });

      testWidgets(
          '#745: a failed removed check shows the error state and retry '
          'checks again', (tester) async {
        final removed = _ControlledRemovedCheck();
        final service = _ControlledProductService();
        await start(tester, service,
            onAddProduct: (_) async {}, isRemovedBarcode: removed.call);
        await search(tester, service, a, a, const []);
        removed.fail(a, Exception('boom'));
        await flush(tester);

        expect(find.text('שגיאה בטעינת תוצאות'), findsOneWidget);
        expect(find.text('שגיאה לא צפויה. נסה שוב.'), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.title), findsNothing);
        expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);

        await tester.tap(find.text('נסה שוב'));
        await flush(tester);
        expect(service.queries.where((q) => q == a), hasLength(2));
        service.answer(a, const []);
        await flush(tester);
        expect(removed.barcodes, [a, a]);
        removed.answer(a, false);
        await flush(tester);
        expect(addButton, findsOneWidget);
      });

      testWidgets('#745: a removed check with no answer in time shows the '
          'error state', (tester) async {
        final removed = _ControlledRemovedCheck();
        final service = _ControlledProductService();
        await start(tester, service,
            onAddProduct: (_) async {}, isRemovedBarcode: removed.call);
        await search(tester, service, a, a, const []);

        await tester.pump(RemovedBarcodeCheck.defaultTimeout);
        await flush(tester);
        expect(find.text('שגיאה בטעינת תוצאות'), findsOneWidget);
        expect(find.text('הבקשה ארכה יותר מדי זמן. נסה שוב.'), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);
      });

      testWidgets('#745: a late removed answer for an older query is dropped',
          (tester) async {
        final removed = _ControlledRemovedCheck();
        final service = _ControlledProductService();
        await start(tester, service,
            onAddProduct: (_) async {}, isRemovedBarcode: removed.call);
        await search(tester, service, a, a, const []);
        expect(removed.barcodes, [a]);

        await search(tester, service, b, b, const []);
        expect(removed.barcodes, [a, b]);

        // A's answer arrives after B was asked: ignored.
        removed.answer(a, true);
        await flush(tester);
        expect(find.byType(SearchLoadingSkeleton), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.removedTitle), findsNothing);

        removed.answer(b, false);
        await flush(tester);
        expect(find.text(BarcodeNotFoundSheet.title), findsOneWidget);
        expect(addButton, findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.removedTitle), findsNothing);
      });

      testWidgets('#745: a superseded barcode is not checked', (tester) async {
        final removed = _ControlledRemovedCheck();
        final service = _ControlledProductService();
        await start(tester, service,
            onAddProduct: (_) async {}, isRemovedBarcode: removed.call);

        await tester.enterText(field, a);
        await tester.pump(searchDebounce);
        await tester.enterText(field, b);
        await tester.pump(searchDebounce);
        expect(service.queries, ['', a, b]);

        service.answer(a, const []);
        await flush(tester);
        expect(removed.barcodes, isEmpty);

        service.answer(b, [_product('במבה')]);
        await flush(tester);
        expect(find.text('במבה'), findsOneWidget);
        expect(removed.barcodes, isEmpty);
      });
    });
```

- [ ] **Step 3: Run to verify they fail**

Run: `env -C <repo>/app flutter test test/search_screen_test.dart`
Expected: FAIL — compile error, `SearchScreenContent` has no parameter `isRemovedBarcode`.

- [ ] **Step 4: Implement in `app/lib/screens/search_screen.dart`**

1. Import `../services/removed_barcode_check.dart`.
2. Widget field, after `onAddProduct`, `required this.isRemovedBarcode` in the constructor:
   ```dart
   /// Whether a typed barcode with no live product belongs to a removed
   /// product (#745, as the Scan tab's `BarcodeLookup`, #713). Required, so a
   /// host cannot forget it and offer to add a barcode that can never be saved.
   final Future<bool> Function(String barcode) isRemovedBarcode;
   ```
3. State: `late final _removedCheck = RemovedBarcodeCheck(isRemoved: widget.isRemovedBarcode);` and `bool _barcodeRemoved = false;` with dartdoc ("the shown barcode query belongs to a removed product: the barcode state says so and offers no 'הוספת המוצר' (#745)").
4. `_search` (non-empty query branch): reset `_barcodeRemoved = false` in the first `setState`. Restructure so the removed check runs **outside** the cache-fallback `try`, in this order (this ordering is the algorithm; keep it exactly):
   ```dart
   final List<Product> results;
   final DateTime fetchedAt;
   try {
     results = await _productService.searchProducts(query);
     fetchedAt = _clock.now();
     await SearchCache.save(query, results, now: fetchedAt);
   } catch (e) {
     // existing cache fallback body, unchanged (load, _isLatest check, setState)
     return;
   }
   // A superseded query is not worth a second request.
   if (!_isLatest(requestId)) return;
   // Outside the cache fallback: the server already said "no live product",
   // so a failed or slow removed check is an error, never saved rows (#745).
   final bool removed;
   try {
     removed = await _removedCheck.check(query, results);
   } catch (e) {
     if (!_isLatest(requestId)) return;
     setState(() {
       _results = [];
       _error = _friendlyErrorMessage(e);
       _isLoading = false;
     });
     return;
   }
   if (!_isLatest(requestId)) return;
   setState(() {
     _firstPageFetchedAt = fetchedAt;
     _results = results;
     _barcodeRemoved = removed;
     _isLoading = false;
     _hasMore = results.length >= searchPageSize;
   });
   _scheduleFill();
   ```
5. `_barcodeNotFound`: `canAdd = !search.isInStore && !_barcodeRemoved && widget.onAddProduct != null`; title `_barcodeRemoved ? BarcodeNotFoundSheet.removedTitle : BarcodeNotFoundSheet.title`; message in-store → `BarcodeProblem.inStore.message`, else removed → `BarcodeNotFoundSheet.removedBody`, else `BarcodeNotFoundSheet.body`. Icon stays `Icons.search_off` (the sheet uses it for the removed case too). Update its dartdoc to mention the removed case (#745).

In `app/lib/screens/search_scan_screen.dart` `_openSearch`, add after `productService: widget.productService,`:
```dart
          isRemovedBarcode: (code) => _resolvedProductService.isRemovedBarcode(code),
```
(the closure keeps the Supabase client lazy, as `_barcodeLookup` does) and extend `_openSearch`'s dartdoc: it also shares the removed check (#745).

- [ ] **Step 5: Run to verify they pass**

Run: `env -C <repo>/app flutter test test/search_screen_test.dart`
Expected: All tests pass, including the 6 new `#745` tests and the existing #701 tests unchanged.

- [ ] **Step 6: Run the other touched tests**

Run (one per call):
- `env -C <repo>/app flutter test test/widgets/e2e_keys_test.dart`
- `env -C <repo>/app flutter test test/widgets/screens/detail_bar_title_test.dart`
- `env -C <repo>/app flutter test test/e2e_fixtures/search_page_wait_test.dart`
- `env -C <repo>/app flutter test test/a11y/ux_guidelines_test.dart`
- `env -C <repo>/app flutter test test/widgets/screens/search_scan_screen_test.dart`

Expected: all pass.

- [ ] **Step 7: Commit**

```bash
git -C <repo> add app/lib/screens/search_screen.dart app/lib/screens/search_scan_screen.dart app/test/search_screen_test.dart app/test/widgets/e2e_keys_test.dart app/test/widgets/screens/detail_bar_title_test.dart app/test/e2e_fixtures/search_page_wait_test.dart app/test/a11y/ux_guidelines_test.dart app/test/goldens/active_search_golden_test.dart
git -C <repo> commit -m "fix(search): a removed product's barcode typed in search is not offered for adding (#745)"
```
(two Bash calls; footer `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`)

---

### Task 3: Spec and status table (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/active-search-results.md` §5.3
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` — row 3 and row "active-search-results — empty" only (V-Spec column; Code / V-Art unchanged: no visual change, no golden change)

- [ ] **Step 1: Spec §5.3** — append, as a new paragraph directly after the "**Barcode not found (#701).** …" paragraph:

```markdown
**Removed product's barcode (#745).** Once the search found nothing for a typed valid product barcode (not an in-store code), the overlay asks whether a removed product holds it (`ProductService.isRemovedBarcode`, through the required `isRemovedBarcode` seam, as the Scan tab does, #713). The loading skeleton stays until the answer. Removed: `search_off`, "המוצר הוסר מהמאגר", "אי אפשר להוסיף שוב מוצר שהוסר מהמאגר." and no "הוספת המוצר". Not removed: the #701 state above. A check that fails or gives no answer within 5 s shows the §5.4 error state with "נסה שוב" (which searches and checks again), never "הוספת המוצר". An answer for a query that is no longer the latest is dropped (#512).
```

- [ ] **Step 2: index.md row 3** — replace the unique text `hint "חפש מוצר, מותג או ברקוד") |` with:

```
hint "חפש מוצר, מותג או ברקוד"; 2026-12-28 #745: a typed barcode with no live product is checked against removed products — removed shows "המוצר הוסר מהמאגר" / "אי אפשר להוסיף שוב מוצר שהוסר מהמאגר." with no "הוספת המוצר"; a failed or slow (5 s) check shows the error state; required `isRemovedBarcode` seam (§5.3)) |
```

- [ ] **Step 3: index.md "active-search-results — empty" row** — replace the unique text `(in-store code: explanation, no action)) |` with:

```
(in-store code: explanation, no action); 2026-12-28 #745: a removed product's barcode shows "המוצר הוסר מהמאגר" and no add) |
```

- [ ] **Step 4: Check no local paths leaked**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/active-search-results.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(spec): search overlay removed-barcode state (#745)"
```

---

### Task 4: Full verification

- [ ] `env -C <repo>/app flutter pub get` — Expected: "Got dependencies!" (or no changes).
- [ ] `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] `env -C <repo>/app flutter --version` — note the version for the PR body.
- [ ] `env -C <repo>/app flutter test` — Expected: all green. If only golden-tagged tests fail and the Flutter version is not 3.47.7 (goldens are pinned to Linux + 3.47.7), run `env -C <repo>/app flutter test --exclude-tags golden` (CI's blocking step), confirm it is green, and say in the PR body that goldens were not run on a matching Flutter version. This change alters no rendered golden state; never regenerate goldens for it.
- [ ] `env -C <repo>/app flutter build web --debug` — Expected: build succeeds (record in PR body). Release builds are out of scope.

---

### Task 5: Drift check, PR, issue (A7–A9)

- [ ] **A7 drift:** `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's commits (plan, Task 1, Task 2, Task 3). Any foreign commit → stop, release the claim (A9 second command) and report `STOPPED foreign commits on branch`.
- [ ] **A8 push:** `git -C <repo> push -u origin agent/issue-745-search-removed-barcode`
- [ ] **A8 PR:** `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-745-search-removed-barcode --title "fix(search): a removed product's barcode typed in search is not offered for adding (#745)" --body-file <file>` where the body (written to a scratch file outside the repo) is:

```markdown
Closes #745

## Summary
- New `RemovedBarcodeCheck` (`app/lib/services/removed_barcode_check.dart`): after a typed search found nothing for a valid, non-in-store barcode, asks `isRemoved` for the canonical barcode within 5 s (`BarcodeLookup.defaultTimeout`).
- `SearchScreenContent` gets a required `isRemovedBarcode` seam; `SearchScanScreen` passes `ProductService.isRemovedBarcode`.
- Removed → "המוצר הוסר מהמאגר" / "אי אפשר להוסיף שוב מוצר שהוסר מהמאגר.", no "הוספת המוצר". Failed / slow check → existing error state with "נסה שוב". Late answers for older queries are dropped (#512); a superseded barcode is not checked.
- Spec `active-search-results.md` §5.3 and `index.md` (row 3, "active-search-results — empty") updated.
- No golden images changed.

## Verification
- `flutter analyze lib test`: <result>
- `flutter test`: <result, count>
- `flutter build web --debug`: <result>
- Flutter <version>

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
Fill the `<result>` slots with the actual outputs from Task 4 before creating the PR.

- [ ] **A9:** `gh issue comment 745 --repo Maortz/allergy-detector --body "Implemented in <PR URL>."` then `gh issue edit 745 --repo Maortz/allergy-detector --remove-label agent-in-progress`.

---

## Risks

- **`index.md` is a shared hotspot.** Open PRs #740, #741, #742 edit it, but on other rows (add-product rows near lines 29–33 and ~102–105; report-issue row). This plan edits only line 27 (row 3) and line 95 ("active-search-results — empty"); a textual conflict is unlikely. If one appears on rebase, keep both sides' notes.
- **`app/test/a11y/ux_guidelines_test.dart`** is also edited by #740 (around lines 73 and 182). This plan touches only the `SearchScreenContent(` call at ~124–129 (adds one argument; no skip or constant changes). Expect a clean merge.
- **`app/test/widgets/e2e_keys_test.dart`** is also edited by #740 (imports at ~3 and a block at ~282). This plan touches ~240–245 only.
- **PR #739** changes `Gtin` in-store rules for zero-padded 8-digit codes; the barcodes used here (`7290000066318`, `4006381333931`, `042100005264`, `2000000000008`, `7290000066319`) are unaffected.
- No open PR changes `search_screen.dart`, `search_screen_test.dart` or `search_scan_screen.dart` `_openSearch` (#739 touches only `search_scan_screen_test.dart`).
- No DD number is introduced; no golden image changes.
- Any future host of `SearchScreenContent` fails to compile until it passes `isRemovedBarcode` — intended (acceptance criterion: "required, so a host cannot forget it").
