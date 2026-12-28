# Issue #713: A Removed Product's Barcode Is Not Offered for Adding — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. In this pipeline the execution agent runs every task inline itself (no sub-agents).

**Goal:** When a scanned or typed barcode belongs to a removed product (archived, not merged into a live product), the Scan tab's sheet says the product was removed and does not offer "הוספת המוצר", and add-product step 1 shows a clear message under the barcode field and keeps Continue disabled, instead of letting the user fill in all four steps and fail on the `23505` unique-barcode error.

**Architecture:** `ProductService.searchProduct` keeps its #656 contract (null for a removed barcode, so search results never show it). A new `ProductService.isRemovedBarcode(barcode)` asks the one question `searchProduct` cannot answer: does an archived `products` row hold this barcode? (`products.barcode` is unique and the removed row keeps it.) It is asked only after `searchProduct` returned null. `BarcodeLookup` (scan) gains a third result `BarcodeRemoved`; `DuplicateBarcodeChecker` (wizard step 1) gains an `onRemoved` callback. The widgets only render the outcome. No database change: `products` is public-read (`products_public_read`, `using (true)`), so the client can already see archived rows; no RPC and no migration.

**Tech Stack:** Flutter / Dart, `supabase_flutter` (PostgREST), `flutter_test`.

**Spec:** issue #713 (body: "Suggested fix"), `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md` §7.9 / §7.10, `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` §5 / §7 item 5 and 11.

**Branch:** `agent/issue-713-removed-barcode` already exists (A3 done) and holds this plan. Start at Task 1. `<repo>` is the repository root; every `flutter` command runs from `<repo>/app` (use `env -C <repo>/app ...`), one command per tool call, no `&&` chaining.

## Global Constraints

- Hebrew, RTL-first. New user-facing copy (no spec defines it; chosen to match the existing tone and the product page's "המוצר הוסר מהמאגר" notice from #656):
  - Scan sheet title for a removed barcode: `המוצר הוסר מהמאגר`
  - Scan sheet body for a removed barcode: `אי אפשר להוסיף שוב מוצר שהוסר מהמאגר.`
  - Step-1 barcode field error (and step-4 submit guard): `המוצר עם הברקוד הזה הוסר מהמאגר, ולכן אי אפשר להוסיף אותו שוב.`
- Theme tokens only (`AppColors` / `AppTypography` / `AppSpacing` / `context.colors`); no hard-coded colors or sizes. The sheet and the field reuse their existing styles.
- Business logic stays out of widgets: the removed/not-found decision lives in `BarcodeLookup` and `DuplicateBarcodeChecker`; widgets switch on results and render.
- `searchProduct` behaviour does not change (a removed barcode stays out of search results; open PR #726 relies on this).
- A lookup that failed never claims "not found" (search-scan.md §7.9 "Errors"): on the Scan tab a failed removed-check throws into the existing "שגיאה בחיפוש מוצר" SnackBar. On wizard step 1 lookup errors stay silent (spec §5 / #507): the step-4 `23505` banner remains the fallback.
- No golden image changes: no golden shows the not-found sheet, and the step-1 goldens never enter a removed barcode.
- Never `pumpAndSettle` in `search_scan_screen_test.dart` (perpetual laser animation; use the file's `pumpSheet` helper).
- Commit footer: `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`. Never write an absolute local path in anything committed or published; write `<repo>`.

## Review Focus

1. A barcode merged into a product that was later removed: `searchProduct` returns null and the source row is archived, so it must read as removed (Task 1 test `a barcode merged into a removed product is removed`).
2. A UPC-A typed or scanned for a removed product stored in its 13-digit form must be found as removed (Task 1 test `a UPC-A is checked in its 13-digit form`).
3. The removed-check fails or is slow on the Scan tab: the user must see the lookup error, never the not-found sheet with "הוספת המוצר", and never a stale cached product (Task 2 tests `a failed removed check throws ...`, `a slow removed check throws ...`; Task 3 test `a failed removed check shows the lookup error ...`).
4. The removed answer arrives after the user edited the barcode (stale) or after leaving step 1: a stale answer is ignored (Task 4 test `a stale removed answer is ignored`); a late answer still blocks the submit with the message instead of the `23505` banner (Task 5 test `a removed barcode blocks the submit with the message`).
5. The user corrects the barcode after the message: the message clears and Continue re-enables without a blur (Task 5 test `editing the barcode clears the message and enables Continue`).

---

### Task 1: `ProductService.isRemovedBarcode`

**Files:**
- Modify: `<repo>/app/lib/services/product_service.dart` (new method directly after `searchProduct`, before `_maxMergeHops`)
- Test: `<repo>/app/test/unit/services/product_service_moderation_test.dart` (new tests at the end of the existing group, after `getByIds also returns the targets ...`)

**Interfaces:**
- Produces: `Future<bool> ProductService.isRemovedBarcode(String barcode)` — Tasks 3 and 5 wire it; every test fake overrides it.

- [ ] **Step 1: Write the failing tests** (inside `group('ProductService and moderated products (#656)', ...)`, after the last test; reuse the file's `_RowsHttpClient`, `_serviceWith`, `_rows`, `_row`, ids)

```dart
    test('isRemovedBarcode: a removed product\'s barcode is removed (#713)',
        () async {
      expect(
        await _serviceWith(_RowsHttpClient(_rows()))
            .isRemovedBarcode('7290000066325'),
        isTrue,
      );
    });

    test('isRemovedBarcode: a barcode merged into a removed product is '
        'removed (#713)', () async {
      final rows = _rows();
      rows[hop] = {...rows[hop]!, 'barcode': '7290000066332'};
      expect(
        await _serviceWith(_RowsHttpClient(rows))
            .isRemovedBarcode('7290000066332'),
        isTrue,
      );
    });

    test('isRemovedBarcode: a live product\'s barcode or an unknown one is '
        'not removed (#713)', () async {
      final rows = _rows();
      rows[tgt] = {...rows[tgt]!, 'barcode': '7290000000091'};
      final service = _serviceWith(_RowsHttpClient(rows));
      expect(await service.isRemovedBarcode('7290000000091'), isFalse);
      expect(await service.isRemovedBarcode('7290000066349'), isFalse);
    });

    test('isRemovedBarcode: a UPC-A is checked in its 13-digit form and only '
        'is_archived is selected (#713)', () async {
      final rows = _rows();
      rows[gone] = {...rows[gone]!, 'barcode': '0042100005264'};
      final client = _RowsHttpClient(rows);
      expect(await _serviceWith(client).isRemovedBarcode('042100005264'),
          isTrue);
      final query = client.productRequests.single.url.queryParameters;
      expect(query['barcode'], 'eq.0042100005264');
      expect(query['select'], 'is_archived');
    });

    test('isRemovedBarcode: an invalid barcode sends no request (#713)',
        () async {
      final client = _RowsHttpClient(_rows());
      expect(await _serviceWith(client).isRemovedBarcode('7290000066319'),
          isFalse);
      expect(client.requests, isEmpty);
    });
```

(`7290000066349` is a valid EAN-13 no row holds; check digit 9.)

- [ ] **Step 2: Run to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/services/product_service_moderation_test.dart`
Expected: compile error — `The method 'isRemovedBarcode' isn't defined for the type 'ProductService'`.

- [ ] **Step 3: Implement `Future<bool> isRemovedBarcode(String barcode)` in `product_service.dart`**

Directly after `searchProduct`. `Gtin.canonical(barcode)`; null → `return false` with no request. Otherwise one request: `_client.from('products').select('is_archived').eq('barcode', code).maybeSingle()`; return `row?['is_archived'] == true`. Doc comment (copy):

```dart
  /// Whether [barcode] belongs to a removed product (#713): a `products` row
  /// holds it and is archived. [searchProduct] returns null for such a
  /// barcode (#656), yet `products.barcode` is unique and the removed row
  /// keeps it, so the barcode can never be added again. Callers ask this only
  /// after [searchProduct] found nothing. An invalid barcode sends no request
  /// and is never removed.
```

- [ ] **Step 4: Run to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/product_service_moderation_test.dart`
Expected: all tests pass.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/product_service.dart app/test/unit/services/product_service_moderation_test.dart
git -C <repo> commit -m "feat(products): tell a removed product's barcode from an unknown one (#713)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: `BarcodeRemoved` in `BarcodeLookup`

**Files:**
- Modify: `<repo>/app/lib/services/barcode_lookup.dart`
- Test: `<repo>/app/test/unit/services/barcode_lookup_test.dart` (append at the end of `main`)

**Interfaces:**
- Produces:
  - `final class BarcodeRemoved extends BarcodeLookupResult { const BarcodeRemoved(this.barcode); final String barcode; }`
  - `BarcodeLookup({required Future<Product?> Function(String barcode) fetch, Future<bool> Function(String barcode) isRemoved = _neverRemoved, Duration timeout = defaultTimeout})` — `_neverRemoved` is a private static `Future<bool> _neverRemoved(String _) async => false;` so the constructor stays `const` and existing callers/tests are unchanged.

- [ ] **Step 1: Write the failing tests** (append to `barcode_lookup_test.dart`)

```dart
  test('a removed product\'s barcode is BarcodeRemoved and its saved entry '
      'is dropped (#713)', () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final asked = <String>[];
    final lookup = BarcodeLookup(
      fetch: (_) async => null,
      isRemoved: (barcode) async {
        asked.add(barcode);
        return true;
      },
    );

    final result = await lookup.lookup(code, now: now);

    expect(result, isA<BarcodeRemoved>());
    expect((result as BarcodeRemoved).barcode, code);
    expect(asked, [code]);
    expect(await SearchCache.loadBarcode(code, now: now), isNull);
  });

  test('a barcode no product ever had is BarcodeNotFound (#713)', () async {
    final lookup = BarcodeLookup(
      fetch: (_) async => null,
      isRemoved: (_) async => false,
    );

    expect(await lookup.lookup(code, now: now), isA<BarcodeNotFound>());
  });

  test('a found product never asks whether the barcode was removed (#713)',
      () async {
    var asked = 0;
    final lookup = BarcodeLookup(
      fetch: (_) async => product,
      isRemoved: (_) async {
        asked++;
        return true;
      },
    );

    expect(await lookup.lookup(code, now: now), isA<BarcodeFound>());
    expect(asked, 0);
  });

  test('a failed removed check throws and never serves the cache (#713)',
      () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup = BarcodeLookup(
      fetch: (_) async => null,
      isRemoved: (_) async => throw Exception('offline'),
    );

    await expectLater(lookup.lookup(code, now: now), throwsException);
  });

  test('a slow removed check throws a TimeoutException (#713)', () async {
    final lookup = BarcodeLookup(
      fetch: (_) async => null,
      isRemoved: (_) => Completer<bool>().future,
      timeout: const Duration(milliseconds: 20),
    );

    await expectLater(
      lookup.lookup(code, now: now),
      throwsA(isA<TimeoutException>()),
    );
  });
```

- [ ] **Step 2: Run to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/services/barcode_lookup_test.dart`
Expected: compile error — `No named parameter with the name 'isRemoved'` / `BarcodeRemoved` undefined.

- [ ] **Step 3: Implement in `barcode_lookup.dart`**

- Add `BarcodeRemoved` after `BarcodeNotFound`, doc: `/// [barcode] belongs to a removed product (#713): the catalog no longer returns it, and it cannot be added again (\`products.barcode\` is unique). The saved entry for the barcode is removed from the cache.`
- Add the `isRemoved` constructor parameter (stored as `_isRemoved`) and `_neverRemoved` as described in Interfaces.
- In `lookup`, replace the `if (product == null) { ... return BarcodeNotFound(barcode); }` block: remove the cache entry first (as today), then `if (await _isRemoved(barcode).timeout(timeout)) return BarcodeRemoved(barcode);`, then `return BarcodeNotFound(barcode);`. The removed check is **outside** the cache-fallback `try`: the server already answered "no live product", so an exception from it propagates (no cache, never "not found"). Comment that reasoning in one line.
- Update the `lookup` doc: "No product removes the saved entry and yields [BarcodeRemoved] when [isRemoved] says the barcode belongs to a removed product, [BarcodeNotFound] otherwise; a failed or slow removed check throws."

- [ ] **Step 4: Run to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/barcode_lookup_test.dart`
Expected: all tests pass. (`search_scan_screen.dart` does not compile yet: its `switch` is no longer exhaustive. Task 3 fixes it; do not run the full suite until then.)

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/barcode_lookup.dart app/test/unit/services/barcode_lookup_test.dart
git -C <repo> commit -m "feat(scan): BarcodeLookup reports a removed product's barcode (#713)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

(Committing a red intermediate is acceptable here; Task 3 is the next commit. If a pre-commit hook runs analyze and blocks it, fold this commit into Task 3's.)

---

### Task 3: Scan tab — removed sheet without "הוספת המוצר"

**Files:**
- Modify: `<repo>/app/lib/widgets/barcode_not_found_sheet.dart`
- Modify: `<repo>/app/lib/screens/search_scan_screen.dart` (`initState` `BarcodeLookup(...)` at ~185; `switch (result)` at ~307)
- Test: `<repo>/app/test/widgets/widgets/barcode_not_found_sheet_test.dart`
- Test: `<repo>/app/test/widgets/screens/search_scan_screen_test.dart` (fake class + new tests)
- Modify (fake overrides only): `<repo>/app/test/widgets/screens/scan_camera_visibility_test.dart`, `<repo>/app/test/widgets/screens/search_scan_screen_e2e_mode_test.dart`, `<repo>/app/test/a11y/ux_fixtures.dart`, `<repo>/app/test/goldens/support/golden_fakes.dart`

**Interfaces:**
- Consumes: `ProductService.isRemovedBarcode` (Task 1), `BarcodeRemoved` / `BarcodeLookup(isRemoved:)` (Task 2).
- Produces:
  - `BarcodeNotFoundSheet.removedTitle = 'המוצר הוסר מהמאגר'`, `BarcodeNotFoundSheet.removedBody = 'אי אפשר להוסיף שוב מוצר שהוסר מהמאגר.'` (static const String)
  - `BarcodeNotFoundSheet({required String barcode, bool canAddProduct = true, String message = body, String heading = title})` — new field `final String heading;` (the name `title` is taken by the existing static const, so the instance field is `heading`).
  - `showBarcodeNotFoundSheet(context, {required String barcode, bool canAddProduct = true, String message = BarcodeNotFoundSheet.body, String heading = BarcodeNotFoundSheet.title})`.

- [ ] **Step 1: Make every scan-path fake answer `isRemovedBarcode` without the network**

A `ProductService` subclass that does not override `isRemovedBarcode` would send a real HTTP request in widget tests. Add to each fake below:

- `scan_camera_visibility_test.dart` `_CountingProductService`, after its `searchProduct` override:
  ```dart
  @override
  Future<bool> isRemovedBarcode(String barcode) async => false;
  ```
- `search_scan_screen_e2e_mode_test.dart` `_FakeProductService`, after its `searchProduct` override: the same override.
- `ux_fixtures.dart` `UxFakeProductService`, after `searchProduct`: `@override Future<bool> isRemovedBarcode(String barcode) async => false;` (expression-bodied, like its neighbours).
- `golden_fakes.dart` `GoldenProductService`, directly after the `searchProduct` line (before `addProduct`): the same one-liner.
- `search_scan_screen_test.dart` `_FakeProductService`: insert **between `int calls = 0;` and the `@override` of `searchProduct`** (not after `searchProduct`: open PR #726 appends a `searchProducts` override there):
  ```dart
  /// What [isRemovedBarcode] answers (#713).
  bool removed = false;

  /// When non-null, [isRemovedBarcode] throws it (#713).
  Object? removedError;
  final List<String> removedChecks = [];

  @override
  Future<bool> isRemovedBarcode(String barcode) async {
    removedChecks.add(barcode);
    final error = removedError;
    if (error != null) throw error;
    return removed;
  }

  ```

- [ ] **Step 2: Write the failing sheet test** (append to `barcode_not_found_sheet_test.dart`; give its top-level `_host` helper an optional `String heading = BarcodeNotFoundSheet.title` parameter that it passes to `showBarcodeNotFoundSheet`, then open with the file's `_open(tester)`)

Test `'a custom heading replaces the title (#713)'`: `_host(onResult: (_) {}, ...)` with `heading: BarcodeNotFoundSheet.removedTitle, message: BarcodeNotFoundSheet.removedBody, canAddProduct: false`; expect `find.text(BarcodeNotFoundSheet.removedTitle)` findsOneWidget, `find.text(BarcodeNotFoundSheet.title)` findsNothing, `find.text(BarcodeNotFoundSheet.removedBody)` findsOneWidget, `find.text(BarcodeNotFoundSheet.addProductLabel)` findsNothing, `find.text(BarcodeNotFoundSheet.scanAgainLabel)` findsOneWidget.

- [ ] **Step 3: Write the failing scan-screen tests** in `search_scan_screen_test.dart`, group `'barcode not found (#643)'`, inserted right after the test `'a UPC-A is looked up in its 13-digit form (#679)'` closes (before the in-store test). Use the group's `unknown`, `capture`, `stateOf` and the file's `pumpSheet`:

```dart
      testWidgets(
          'a removed product\'s barcode opens the removed sheet without the '
          'add action (#713)', (tester) async {
        final service = _FakeProductService()..removed = true;
        var added = 0;
        await tester.pumpWidget(createWidgetUnderTest(
          productService: service,
          onAddProduct: (_) async => added++,
        ));

        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);

        expect(service.removedChecks, [unknown]);
        expect(find.text(BarcodeNotFoundSheet.removedTitle), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.removedBody), findsOneWidget);
        expect(find.text(unknown), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.title), findsNothing);
        expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);

        await tester.tap(find.text(BarcodeNotFoundSheet.scanAgainLabel));
        await pumpSheet(tester);
        expect(find.byType(BarcodeNotFoundSheet), findsNothing);
        expect(added, 0);
      });

      testWidgets(
          'a failed removed check shows the lookup error, not the not-found '
          'sheet (#713)', (tester) async {
        final service = _FakeProductService()
          ..removedError = Exception('offline');
        await tester.pumpWidget(createWidgetUnderTest(
          productService: service,
          onAddProduct: (_) async {},
        ));

        await stateOf(tester).handleBarcodeScan(capture(unknown));
        await pumpSheet(tester);

        expect(find.byType(BarcodeNotFoundSheet), findsNothing);
        expect(find.text('שגיאה בחיפוש מוצר'), findsOneWidget);
      });
```

Also add one line to the existing test `'not found shows the sheet with the barcode, not a SnackBar'`: change its `productService: _FakeProductService()` to a local `final service = _FakeProductService();` passed in, and add `expect(service.removedChecks, [unknown]);` after the sheet assertions (an unknown barcode is checked, and not removed, so the normal sheet shows).

- [ ] **Step 4: Run to verify they fail**

Run: `env -C <repo>/app flutter test test/widgets/widgets/barcode_not_found_sheet_test.dart`
Expected: compile error — `heading` / `removedTitle` undefined.

- [ ] **Step 5: Implement the sheet change** in `barcode_not_found_sheet.dart`

Add the two statics (with a `/// A removed product's barcode (#713).` doc), the `heading` field/parameter (doc: `/// The sheet's title; [title] unless the barcode belongs to a removed product (#713).`), pass `heading` through `showBarcodeNotFoundSheet`, and render `Text(heading, ...)` where `Text(title, ...)` is today (same style). Update the function doc to mention `heading`.

- [ ] **Step 6: Implement the screen change** in `search_scan_screen.dart`

- `initState`: `BarcodeLookup(fetch: (code) => _resolvedProductService.searchProduct(code), isRemoved: (code) => _resolvedProductService.isRemovedBarcode(code))` (closures keep the client lazy).
- `switch (result)`: add
  ```dart
        case BarcodeRemoved():
          // The barcode is taken by a removed product (#713): adding it
          // again would only fail on the unique barcode at the last step.
          await showBarcodeNotFoundSheet(
            context,
            barcode: barcode,
            canAddProduct: false,
            heading: BarcodeNotFoundSheet.removedTitle,
            message: BarcodeNotFoundSheet.removedBody,
          );
  ```
  between the `BarcodeFound` and `BarcodeNotFound` cases.

- [ ] **Step 7: Run to verify they pass**

Run: `env -C <repo>/app flutter test test/widgets/widgets/barcode_not_found_sheet_test.dart`
Expected: all pass.

Run: `env -C <repo>/app flutter test test/widgets/screens/search_scan_screen_test.dart`
Expected: all pass.

Run: `env -C <repo>/app flutter test test/widgets/screens/scan_camera_visibility_test.dart`
Expected: all pass.

Run: `env -C <repo>/app flutter test test/widgets/screens/search_scan_screen_e2e_mode_test.dart`
Expected: all pass.

- [ ] **Step 8: Commit**

```bash
git -C <repo> add app/lib/widgets/barcode_not_found_sheet.dart app/lib/screens/search_scan_screen.dart app/test/widgets/widgets/barcode_not_found_sheet_test.dart app/test/widgets/screens/search_scan_screen_test.dart app/test/widgets/screens/scan_camera_visibility_test.dart app/test/widgets/screens/search_scan_screen_e2e_mode_test.dart app/test/a11y/ux_fixtures.dart app/test/goldens/support/golden_fakes.dart
git -C <repo> commit -m "fix(scan): a removed product's barcode says it was removed and offers no add (#713)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 4: `DuplicateBarcodeChecker` reports a removed barcode

**Files:**
- Modify: `<repo>/app/lib/services/duplicate_barcode_checker.dart`
- Test: `<repo>/app/test/services/duplicate_barcode_checker_test.dart` (append at the end of `main`)

**Interfaces:**
- Produces: `DuplicateBarcodeChecker({required BarcodeLookup lookup, required void Function(Product product) onDuplicate, Future<bool> Function(String barcode)? isRemoved, void Function(String barcode)? onRemoved, Duration debounce = defaultDebounce})`. `onRemoved` receives the **canonical** barcode.

- [ ] **Step 1: Write the failing tests** (append; `testWidgets` for fake time, like the rest of the file)

```dart
  testWidgets('reports a removed barcode through onRemoved (#713)',
      (tester) async {
    final found = <Product>[];
    final removed = <String>[];
    final checker = DuplicateBarcodeChecker(
      lookup: (_) async => null,
      isRemoved: (_) async => true,
      onDuplicate: found.add,
      onRemoved: removed.add,
    );

    checker.check(_known, immediate: true);
    await tester.pump();

    expect(removed, [_known]);
    expect(found, isEmpty);
    checker.dispose();
  });

  testWidgets('a live product never asks isRemoved (#713)', (tester) async {
    var asked = 0;
    final found = <Product>[];
    final checker = DuplicateBarcodeChecker(
      lookup: (code) async => _product(code),
      isRemoved: (_) async {
        asked++;
        return true;
      },
      onDuplicate: found.add,
      onRemoved: (_) {},
    );

    checker.check(_known, immediate: true);
    await tester.pump();

    expect(found.single.barcode, _known);
    expect(asked, 0);
    checker.dispose();
  });

  testWidgets('an unknown barcode that was not removed reports nothing (#713)',
      (tester) async {
    final removed = <String>[];
    final checker = DuplicateBarcodeChecker(
      lookup: (_) async => null,
      isRemoved: (_) async => false,
      onDuplicate: (_) {},
      onRemoved: removed.add,
    );

    checker.check(_known, immediate: true);
    await tester.pump();

    expect(removed, isEmpty);
    checker.dispose();
  });

  testWidgets('a failed removed check is silent (#713)', (tester) async {
    final removed = <String>[];
    final checker = DuplicateBarcodeChecker(
      lookup: (_) async => null,
      isRemoved: (_) async => throw Exception('offline'),
      onDuplicate: (_) {},
      onRemoved: removed.add,
    );

    checker.check(_known, immediate: true);
    await tester.pump();

    expect(removed, isEmpty);
    expect(tester.takeException(), isNull);
    checker.dispose();
  });

  testWidgets('a stale removed answer is ignored (#713)', (tester) async {
    final gate = Completer<bool>();
    final removed = <String>[];
    final checker = DuplicateBarcodeChecker(
      lookup: (_) async => null,
      isRemoved: (_) => gate.future,
      onDuplicate: (_) {},
      onRemoved: removed.add,
    );

    checker.check(_known, immediate: true);
    await tester.pump();
    checker.check(''); // the user cleared the field
    gate.complete(true);
    await tester.pump();

    expect(removed, isEmpty);
    checker.dispose();
  });
```

- [ ] **Step 2: Run to verify they fail**

Run: `env -C <repo>/app flutter test test/services/duplicate_barcode_checker_test.dart`
Expected: compile error — `No named parameter with the name 'isRemoved'`.

- [ ] **Step 3: Implement in `duplicate_barcode_checker.dart`**

Store `_isRemoved` / `_onRemoved`. In `_run`, inside the existing `try`: after `product = await _lookup(barcode);`, when `product == null`, `_isRemoved != null` and the generation is still current (skip the request for a superseded barcode), set `removed = await _isRemoved(barcode)`. The existing `catch` keeps both failures silent (same log line, no barcode). After the `try`, keep the current guard (`_disposed || generation != _generation` → return); then `product != null` → `_onDuplicate(product)`; else `removed` → `_onRemoved?.call(barcode)`. Add a bullet to the class doc: `/// * A barcode of a removed product (no product, but an archived row holds it, #713) is reported through onRemoved, so the wizard can explain why it cannot be added; a failed check is as silent as a failed lookup.`

- [ ] **Step 4: Run to verify they pass**

Run: `env -C <repo>/app flutter test test/services/duplicate_barcode_checker_test.dart`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/duplicate_barcode_checker.dart app/test/services/duplicate_barcode_checker_test.dart
git -C <repo> commit -m "feat(add-product): the step-1 barcode check reports a removed product (#713)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 5: Add-product step 1 — message under the field, Continue disabled

**Files:**
- Modify: `<repo>/app/lib/screens/add_product_screen.dart` (statics near `duplicateBarcodeToast` ~129; `_barcodeValid` / `_barcodeErrorText` ~216-231; `initState` checker ~308; new `_showRemovedBarcode` after `_redirectToExistingProduct`; `_submit` ~579)
- Create: `<repo>/app/test/widgets/screens/add_product_removed_barcode_test.dart`
- Modify (fake overrides only): `<repo>/app/test/widgets/screens/add_product_barcode_validation_test.dart`, `<repo>/app/test/widgets/screens/add_product_duplicate_barcode_test.dart`, `<repo>/app/test/widgets/screens/add_product_initial_barcode_test.dart`

**Interfaces:**
- Consumes: `ProductService.isRemovedBarcode` (Task 1); `DuplicateBarcodeChecker(isRemoved:, onRemoved:)` (Task 4).
- Produces: `AddProductWizardState.removedBarcodeError = 'המוצר עם הברקוד הזה הוסר מהמאגר, ולכן אי אפשר להוסיף אותו שוב.'` (static const String).

- [ ] **Step 1: Make the existing wizard fakes answer without the network**

Add after the `searchProduct` override of each `_FakeProductService` in `add_product_barcode_validation_test.dart`, `add_product_duplicate_barcode_test.dart` and `add_product_initial_barcode_test.dart`:

```dart
  @override
  Future<bool> isRemovedBarcode(String barcode) async => false;
```

- [ ] **Step 2: Write the failing tests** — new file `add_product_removed_barcode_test.dart`

Copy the harness of `add_product_barcode_validation_test.dart` (imports, `host` with `mobileScannerBuilder: (_, _) => const SizedBox.shrink()`, `stateOf`, `barcodeField`, `continueButton`, `fillNameAndBrand`, `scan`, `continueToStep4`-free) with this fake:

```dart
/// Issue #713: a barcode held by a removed product cannot be added again.
class _FakeProductService extends ProductService {
  _FakeProductService()
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  final Set<String> removed = {_removed};
  int addCalls = 0;

  @override
  Future<Product?> searchProduct(String barcode) async => null;

  @override
  Future<bool> isRemovedBarcode(String barcode) async =>
      removed.contains(barcode);

  @override
  Future<Product> addProduct({
    required String nameHe,
    String? brandName,
    String? barcode,
    String? ingredients,
    bool isKosher = false,
    List<String> containAllergenIds = const [],
    List<String> mayContainAllergenIds = const [],
    String? imageUrl,
    String? labelPhotoPath,
  }) async {
    addCalls++;
    return const Product(id: 'new-id', nameHe: 'x');
  }
}

const _removed = '7290000066325';
const _unknown = '7290000066318';
const _message = AddProductWizardState.removedBarcodeError;
```

Tests (each: `pumpWidget(host(service))`, `fillNameAndBrand(tester)` first unless noted):

1. `'a typed removed barcode shows the message at once and blocks Continue (#713)'` — `enterText(barcodeField, _removed)`; `pump(DuplicateBarcodeChecker.defaultDebounce)`; `pump()`. Field still focused (no blur). Expect `find.text(_message)` findsOneWidget; `continueButton(tester)` isNull; `find.text('שלב 1 מתוך 4')` findsOneWidget.
2. `'a scanned removed barcode shows the message (#713)'` — `scan(tester, _removed)`; `pump()`. Expect `find.text(_message)` findsOneWidget; `continueButton` isNull.
3. `'editing the barcode clears the message and enables Continue (#713)'` — as test 1, then `enterText(barcodeField, _unknown)`; `pump()` → expect `find.text(_message)` findsNothing at once; `pump(DuplicateBarcodeChecker.defaultDebounce)`; `pump()` → `continueButton` isNotNull, message still absent.
4. `'an unknown barcode that was not removed shows no message (#713)'` — `enterText(barcodeField, _unknown)`; `pump(defaultDebounce)`; `pump()`; expect message findsNothing, `continueButton` isNotNull.
5. `'a removed barcode blocks the submit with the message (#713)'` — as test 1 (message shown), then `stateOf(tester).goToStepForTest(4)`; `pump()`; tap `find.widgetWithText(ElevatedButton, 'סיום ושליחה')` (after `ensureVisible`); `pump()`. Expect `service.addCalls == 0`; `find.text(_message)` findsOneWidget; `find.text('שלב 4 מתוך 4')` findsOneWidget.

Add `import 'package:app/services/duplicate_barcode_checker.dart';` for `defaultDebounce`.

- [ ] **Step 3: Run to verify they fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_removed_barcode_test.dart`
Expected: compile error — `removedBarcodeError` isn't defined.

- [ ] **Step 4: Implement in `add_product_screen.dart`**

- Static: `/// Step-1 barcode error when the barcode belongs to a removed product (#713). Also the step-4 submit guard.` + `static const String removedBarcodeError = 'המוצר עם הברקוד הזה הוסר מהמאגר, ולכן אי אפשר להוסיף אותו שוב.';` after `reportMistakeLabel`.
- State: `String? _removedBarcode;` (doc: canonical barcode the step-1 check reported as removed, #713; the error is derived from it, so editing the field clears it and re-entering the same number shows it again at once).
- `bool get _barcodeRemoved => _removedBarcode != null && Gtin.canonical(_barcodeController.text) == _removedBarcode;`
- `_barcodeValid => _barcodeProblem == null && !_barcodeRemoved;`
- `_barcodeErrorText`: keep the problem branch first; then `if (_barcodeRemoved) return removedBarcodeError;` (shown regardless of focus: it is a server answer after the debounce, not half-typed input); else null.
- `initState`: `DuplicateBarcodeChecker(lookup: (code) => _productService.searchProduct(code), isRemoved: (code) => _productService.isRemovedBarcode(code), onDuplicate: _redirectToExistingProduct, onRemoved: _showRemovedBarcode)`.
- `void _showRemovedBarcode(String barcode) { if (!mounted) return; setState(() => _removedBarcode = barcode); }` with a doc line (spec §5 "Barcode of a removed product", #713).
- `_submit`: right after the `barcodeProblem` guard, `if (_barcodeRemoved) { setState(() => _submitError = removedBarcodeError); return; }`.

- [ ] **Step 5: Run to verify they pass**

Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_removed_barcode_test.dart`
Expected: all pass.

Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_duplicate_barcode_test.dart`
Expected: all pass.

Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_barcode_validation_test.dart`
Expected: all pass.

Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_initial_barcode_test.dart`
Expected: all pass.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/screens/add_product_screen.dart app/test/widgets/screens/add_product_removed_barcode_test.dart app/test/widgets/screens/add_product_barcode_validation_test.dart app/test/widgets/screens/add_product_duplicate_barcode_test.dart app/test/widgets/screens/add_product_initial_barcode_test.dart
git -C <repo> commit -m "fix(add-product): step 1 refuses a removed product's barcode with a message (#713)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 6: Specs and `index.md` (A6)

**Files:**
- Modify: `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md`
- Modify: `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md`
- Modify: `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (rows 2 and 6 only)

- [ ] **Step 1: `search-scan.md` §7.9** — insert a new bullet directly after the line `- A host that does not wire \`SearchScanScreen.onAddProduct\` shows only "סריקה נוספת".` (and before `- No Stitch art and no golden exist for this state.`; do not touch the `Only real product barcodes (#679)` bullet, open PR #731 edits it):

```markdown
- **Removed product (#713).** When the barcode belongs to a removed product (archived, and not merged into a live product), `BarcodeLookup` returns `BarcodeRemoved` (`ProductService.isRemovedBarcode`, asked only after `searchProduct` found nothing) and the same sheet opens with the title "המוצר הוסר מהמאגר", the body "אי אפשר להוסיף שוב מוצר שהוסר מהמאגר." and only "סריקה נוספת": `products.barcode` is unique and the removed row keeps it, so adding it again would fail at the last wizard step. A failed or slow removed check is a failed lookup ("שגיאה בחיפוש מוצר"). Search results never show a removed product.
```

- [ ] **Step 2: `search-scan.md` §7.10 item 3** — replace `3. No product: the saved entry for the barcode is removed and the not-found sheet opens (§7.9).` with `3. No product: the saved entry for the barcode is removed and the not-found sheet opens (§7.9); for a removed product's barcode the sheet says the product was removed and offers no "הוספת המוצר" (#713).`

- [ ] **Step 3: `add-product-step-1-barcode.md` §5** — insert a table row directly after the `| Product already in DB | ... |` row:

```markdown
| Barcode of a removed product | Barcode scan/entry matches a removed (archived, not merged) product (#713) | Error below the barcode field, same style as §7 item 11: "המוצר עם הברקוד הזה הוסר מהמאגר, ולכן אי אפשר להוסיף אותו שוב." It shows as soon as the lookup answers (typed: after the 500 ms pause; scanned: at once), also while the field has focus; Continue stays disabled; editing the number clears it. If the answer arrives after step 1, step-4 submit shows the same text instead of saving. Lookup errors stay silent (the step-4 `23505` banner is the fallback) |
```

- [ ] **Step 4: `index.md`** — change only rows 2 (`search-scan`) and 6 (`add-product-step-1-barcode`), V-Spec column:
  - Row 2: inside the V-Spec cell, before its closing `)` (the cell currently ends `... and an in-store code opens the sheet with its explanation and no "הוספת המוצר")`), append `; 2026-12-27 #713: a removed product's barcode opens the sheet as "המוצר הוסר מהמאגר" + "אי אפשר להוסיף שוב מוצר שהוסר מהמאגר." without "הוספת המוצר" (`BarcodeRemoved`, `ProductService.isRemovedBarcode`); a failed removed check keeps "שגיאה בחיפוש מוצר"; no golden change`.
  - Row 6: inside the V-Spec cell, before its closing `)` (the cell currently ends `... server refusals BC001/BC002 shown in Hebrew)`), append `; 2026-12-27 #713: a typed or scanned barcode of a removed product shows "המוצר עם הברקוד הזה הוסר מהמאגר, ולכן אי אפשר להוסיף אותו שוב." under the field and keeps Continue disabled (§5); the submit refuses it with the same text; no golden change`.
  - Code / V-Art columns unchanged (✓ / ⚠ stay; no art exists for these states).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(specs): a removed product's barcode on scan and add-product step 1 (#713)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 7: Verify

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get` — Expected: `Got dependencies!` (or "no changes"), exit 0.
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`. Fix any issue in the files this plan touched, then re-run.
- [ ] **Step 3:** Run: `env -C <repo>/app flutter test --exclude-tags golden` — Expected: `All tests passed!`.
- [ ] **Step 4:** Run: `env -C <repo>/app flutter test --tags golden test/goldens/` — Expected: all pass with no image regenerated (only `golden_fakes.dart` gained an override). Do **not** run `--update-goldens`. If failures appear and `flutter --version` is not 3.47.7 on Linux, they are environment drift: note it in the PR body and do not regenerate.
- [ ] **Step 5:** Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` — Expected: no output.
- [ ] **Step 6:** If Steps 2-4 required fixes, commit them: `git -C <repo> commit -am "fix: analyze/test follow-ups (#713)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`.

### Task 8: Drift check, PR, issue (A7 / A8 / A9)

- [ ] **Step 1 (A7):** `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's commits (the plan commit and Tasks 1-7). Any commit not made for #713 → STOP, release the claim (Step 5 command), return `STOPPED foreign commits on branch`.
- [ ] **Step 2 (A8):** `git -C <repo> push -u origin agent/issue-713-removed-barcode`
- [ ] **Step 3 (A8):** `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-713-removed-barcode --title "fix(scan): a removed product's barcode is not offered for adding (#713)" --body-file <file>` where the body (written to a scratch file) contains:
  - `Closes #713`
  - Summary: `ProductService.isRemovedBarcode` (one `select is_archived` by canonical barcode, only after `searchProduct` found nothing; no DB change, `products` is public-read); `BarcodeLookup` → `BarcodeRemoved` (cache entry dropped; a failed/slow check is a failed lookup); Scan sheet "המוצר הוסר מהמאגר" / "אי אפשר להוסיף שוב מוצר שהוסר מהמאגר." without "הוספת המוצר" (`BarcodeNotFoundSheet.heading`); `DuplicateBarcodeChecker.onRemoved` → step-1 field error "המוצר עם הברקוד הזה הוסר מהמאגר, ולכן אי אפשר להוסיף אותו שוב.", Continue disabled, submit guard; `searchProduct` unchanged so search results still never show a removed product; specs + index rows 2 and 6.
  - New Hebrew copy is not defined by any spec; chosen to match #656's "המוצר הוסר מהמאגר".
  - Results: the exact `flutter analyze lib test` and `flutter test --exclude-tags golden` outcome lines, and the golden run outcome. Golden images regenerated: none.
  - Note: open PR #726 adds a typed-barcode lookup in the search overlay that offers "הוספת המוצר" when `searchProducts` finds nothing; once both merge, a removed barcode typed there would still be offered for adding. Follow-up, not in this PR's scope.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **Step 4 (A9):** `gh issue comment 713 --repo Maortz/allergy-detector --body "PR: <url> — scan and add-product step 1 now tell a removed product's barcode from an unknown one. Follow-up to watch: #726's typed-barcode path in search."`
- [ ] **Step 5 (A9):** `gh issue edit 713 --repo Maortz/allergy-detector --remove-label agent-in-progress`

## Risks / conflicts with open PRs

- **#726 (search by brand/barcode)** edits `product_service.dart` (`searchProducts` only; Task 1 adds after `searchProduct`, no overlap), `search_scan_screen.dart` (other regions; Task 3 touches `initState` and the `switch`), `search_scan_screen_test.dart` (appends a `searchProducts` override after the fake's `searchProduct` — Task 3 inserts its override **before** `searchProduct` to avoid that hunk; #726 also appends tests at the file end, Task 3 inserts mid-file), `search-scan.md` (adds a bullet after the `Only real product barcodes` bullet; Task 6 inserts before `No Stitch art ...`), and **`index.md` row 2** — same line as Task 6's row-2 edit: whichever merges second gets a conflict on that row; resolve by keeping both appended notes.
- **#731 (RCN-8)** edits `search-scan.md` (the `Only real product barcodes` bullet) and `add-product-step-1-barcode.md` §7 item 11; Task 6 does not touch either line (it edits §5 only).
- **#733 (ADD-02 E2E)** touches integration-test files only; no overlap. **#735 / #727** are DB-only; this plan has no migration.
- No hotspot a11y files, no DD number, no golden image changes.
