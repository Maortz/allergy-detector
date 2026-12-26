# Issue #678: Every scan asks the server first — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Execute inline, task by task, in this session; do NOT spawn sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking. Run every shell command as its own tool call (never `&&`/`;` chaining). `<repo>` is the repository root: substitute your checkout path when running a command, but keep writing `<repo>` in anything you commit or publish. The branch `agent/issue-678-scan-server-first` already exists and is checked out (A3 done); start at Task 1.

**Goal:** A barcode scan (camera, gallery, manual entry) always asks the server first and replaces the cached entry, so a correction made on the server shows at once; the barcode cache answers only when the server fails or is slow, and the user is told the data is saved and may be out of date.

**Architecture:** The order lives in `BarcodeLookup.lookup` (`app/lib/services/barcode_lookup.dart`), not in the widget: server with a timeout → save (hit) or remove (miss) → on an `Exception` (incl. `TimeoutException`) fall back to `SearchCache.loadBarcode`, else rethrow. `BarcodeFound` gains a `fromCache` flag; `SearchScanScreen._handleBarcodeScan` only reads the flag and shows a SnackBar before pushing the details screen. `SearchCache` gains `removeBarcode` and a rewritten `staleThreshold` comment.

**Tech Stack:** Flutter/Dart, `shared_preferences` (mocked in tests), `flutter_test`.

**Spec:** GitHub issue #678 (acceptance criteria below); `docs/superpowers/specs/2026-12-24-community-verification-design.md` §4.3 rule 4 (a credible allergen correction takes the green away at once); `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md` §5, §6, §7.9.

Issue #678 acceptance criteria (verbatim):
- Online, every scan (camera, gallery, manual entry) asks the server, and the result replaces the cached entry
- When the server cannot be reached, a cached entry is used, and the user can see that the data is saved and may be out of date
- A slow connection does not block the user forever: after a short timeout the offline rule applies
- A product the server no longer returns is removed from the cache and treated as not found
- Scanning the same barcode in consecutive camera frames still causes one lookup
- Unit tests for each case, including the steps above; `search-scan.md` and the comment on `SearchCache.staleThreshold` describe the new order

Out of scope: history and recent scans (#641, PR #688), full offline support, the text-search cache.

## Global Constraints

- Decided values (not fixed by the issue, chosen here and documented in the spec):
  - Timeout: `BarcodeLookup.defaultTimeout = Duration(seconds: 5)`.
  - Saved-data notice (SnackBar, default duration): `'מצב לא מקוון - מוצג מידע שמור שייתכן שאינו עדכני'`, exposed as `SearchScanScreen.savedDataNotice`. It mirrors text search's `'מצב לא מקוון - מציג תוצאות שמורות'`.
  - Offline fallback uses only an entry younger than `SearchCache.staleThreshold` (30 min, unchanged), exactly as text search does (`SearchCache.load`). No unbounded offline cache (full offline support is out of scope).
  - Fallback triggers on `Exception` only (network, Postgrest, `TimeoutException`). An `Error` (a bug, e.g. `TypeError` while parsing) is not hidden by the cache and keeps the "שגיאה בחיפוש מוצר" SnackBar.
- A failed lookup with no usable saved entry still throws, so the screen keeps the "שגיאה בחיפוש מוצר" SnackBar and never opens the not-found sheet (#643 rule).
- Business logic stays in `BarcodeLookup`/`SearchCache`; the widget only switches on the result. Hebrew, RTL-first; `const` where possible; no hard-coded colors or font sizes (the SnackBar uses theme defaults like the existing ones on this screen).
- Never `pumpAndSettle` in `search_scan_screen_test.dart` (the laser animation repeats forever).
- No golden changes: the Scan screen's default render is unchanged; the SnackBar appears only on the offline path, which no golden covers.

## Review Focus

1. **Same barcode, rapid frames, now that every scan does a network round-trip:** `_scanBusy` must be set synchronously before the first `await`. Pinned by Task 2 "consecutive frames of one barcode cause one lookup".
2. **A slow server and nothing saved:** after the timeout the user gets the error SnackBar, not an endless wait and not the not-found sheet. Pinned by Task 1 "a slow server with nothing saved throws a TimeoutException" and Task 2 "a slow server with nothing saved shows the error SnackBar".
3. **Offline with an entry older than 30 minutes:** must not be served (fails like no entry). Pinned by Task 1 "offline, an entry older than staleThreshold is not used".
4. **A bug inside the fetch (an `Error`) with a saved entry:** must not be masked by old data. Pinned by Task 1 "an Error from the server call is not hidden by the cache".
5. **Removing a barcode must not touch other entries:** pinned by Task 1 "removeBarcode drops only that barcode".

## Risks / shared files

- **PR #688 (#641)** edits `app/test/widgets/screens/search_scan_screen_test.dart` at one line (~669, the history-status assertion) and the `ScanHistoryScreen` row of `index.md`. This plan edits the `_FakeProductService` class at the top of that test file and adds a new group after the `barcode not found (#643)` group; it edits only the Search & Scan row (row "| 2 | חיפוש וסריקה") of `index.md`. No overlapping lines are expected; if #688 merges first, a rebase is a textual merge only.
- PRs #672, #685, #686 edit other `index.md` rows only. No open PR touches `barcode_lookup.dart`, `search_cache.dart`, `search_scan_screen.dart` or `search-scan.md`.
- No `ux_guidelines_test.dart`, `ux_known_issues.dart`, DD number or golden image changes.
- `duplicate_barcode_checker.dart` declares an unrelated `typedef BarcodeLookup`; do not import it next to `services/barcode_lookup.dart`.

## File structure

- Modify `app/lib/services/search_cache.dart` — add `removeBarcode`; rewrite the `staleThreshold` doc comment; reword the `loadBarcode` doc.
- Modify `app/lib/services/barcode_lookup.dart` — server-first order, timeout, `fromCache`.
- Modify `app/lib/screens/search_scan_screen.dart` — `savedDataNotice`, SnackBar on `fromCache`, comments.
- Modify tests: `app/test/unit/services/search_cache_barcode_test.dart`, `app/test/unit/services/barcode_lookup_test.dart`, `app/test/widgets/screens/search_scan_screen_test.dart`.
- Modify docs: `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md`, `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (Search & Scan row only).
- This plan file: commit it on the branch with Task 1 (it is currently uncommitted).

---

### Task 1: Server-first `BarcodeLookup` + `SearchCache.removeBarcode`

**Files:**
- Modify: `<repo>/app/lib/services/search_cache.dart` (doc at lines 34-44, `loadBarcode` doc at 119-123, new method after `loadBarcode`)
- Modify: `<repo>/app/lib/services/barcode_lookup.dart`
- Test: `<repo>/app/test/unit/services/search_cache_barcode_test.dart`, `<repo>/app/test/unit/services/barcode_lookup_test.dart`

**Interfaces:**
- Produces:
  - `static Future<void> SearchCache.removeBarcode(String barcode)` — drops that barcode's entry; no-op when absent; leaves other entries untouched.
  - `final class BarcodeFound extends BarcodeLookupResult { const BarcodeFound(this.product, {this.fromCache = false}); final Product product; final bool fromCache; }` — `fromCache` is true only when the server failed/timed out and a saved entry stood in.
  - `class BarcodeLookup { const BarcodeLookup({required Future<Product?> Function(String) fetch, this.timeout = defaultTimeout}); static const Duration defaultTimeout = Duration(seconds: 5); final Duration timeout; Future<BarcodeLookupResult> lookup(String barcode, {required DateTime now}); }`

- [ ] **Step 1: Write the failing `removeBarcode` tests** — append inside the `group('SearchCache barcode cache', ...)` in `search_cache_barcode_test.dart`:

```dart
    test('removeBarcode drops only that barcode (#678)', () async {
      await SearchCache.saveBarcode('111', _product('111'));
      await SearchCache.saveBarcode('222', _product('222'));

      await SearchCache.removeBarcode('111');

      expect(await SearchCache.loadBarcode('111'), isNull);
      expect(await SearchCache.loadBarcode('222'), isNotNull);
    });

    test('removeBarcode of a missing barcode is a no-op (#678)', () async {
      await SearchCache.saveBarcode('222', _product('222'));

      await SearchCache.removeBarcode('111');

      expect(await SearchCache.loadBarcode('222'), isNotNull);
    });
```

- [ ] **Step 2: Rewrite `barcode_lookup_test.dart`** with these tests (keep the existing imports and add `import 'dart:async';`, `import 'package:app/models/product.dart';`; keep `setUp`, `now`, `product`, `code`). Add one fixture next to `product`:

```dart
  // The issue's step 2: the server now lists a `contains` allergen and the
  // product lost its check.
  final corrected = Product(
    id: product.id,
    nameHe: product.nameHe,
    barcode: code,
    verified: false,
    allergens: [
      ProductAllergen(
          allergenId: '9', allergenNameHe: 'בוטנים', severity: 'contains'),
    ],
  );
```

Tests (names and assertions are the contract):

```dart
  test('a catalog hit is found, not from the cache, and cached', () async {
    var calls = 0;
    final lookup = BarcodeLookup(fetch: (_) async {
      calls++;
      return product;
    });

    final result = await lookup.lookup(code, now: now) as BarcodeFound;

    expect(result.product.id, product.id);
    expect(result.fromCache, isFalse);
    expect(calls, 1);
    expect(await SearchCache.loadBarcode(code, now: now), isNotNull);
  });

  test('an online scan asks the server even when the barcode is cached, '
      'and replaces the entry (#678)', () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup = BarcodeLookup(fetch: (_) async => corrected);

    final result = await lookup.lookup(code, now: now) as BarcodeFound;

    expect(result.fromCache, isFalse);
    expect(result.product.containsAllergens.single.allergenId, '9');
    final saved = await SearchCache.loadBarcode(code, now: now);
    expect(saved!.containsAllergens.single.allergenId, '9');
    expect(saved.verified, isFalse);
  });

  test('issue steps: a rescan within 30 minutes returns the corrected '
      'product (#678)', () async {
    var served = product;
    var calls = 0;
    final lookup = BarcodeLookup(fetch: (_) async {
      calls++;
      return served;
    });

    await lookup.lookup(code, now: now);
    served = corrected;
    final second = await lookup.lookup(
      code,
      now: now.add(const Duration(minutes: 5)),
    ) as BarcodeFound;

    expect(calls, 2);
    expect(second.product.containsAllergens, isNotEmpty);
  });

  test('offline, a saved entry is served and marked fromCache', () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup =
        BarcodeLookup(fetch: (_) async => throw Exception('offline'));

    final result = await lookup.lookup(
      code,
      now: now.add(const Duration(minutes: 10)),
    ) as BarcodeFound;

    expect(result.fromCache, isTrue);
    expect(result.product.id, product.id);
  });

  test('offline with nothing saved throws, never not found (#643)', () async {
    final lookup =
        BarcodeLookup(fetch: (_) async => throw Exception('offline'));

    await expectLater(lookup.lookup(code, now: now), throwsException);
  });

  test('offline, an entry older than staleThreshold is not used', () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup =
        BarcodeLookup(fetch: (_) async => throw Exception('offline'));

    await expectLater(
      lookup.lookup(
        code,
        now: now.add(SearchCache.staleThreshold + const Duration(minutes: 1)),
      ),
      throwsException,
    );
  });

  test('a slow server falls back to the saved entry after the timeout',
      () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup = BarcodeLookup(
      fetch: (_) => Completer<Product?>().future,
      timeout: const Duration(milliseconds: 20),
    );

    final result = await lookup.lookup(code, now: now) as BarcodeFound;

    expect(result.fromCache, isTrue);
  });

  test('a slow server with nothing saved throws a TimeoutException',
      () async {
    final lookup = BarcodeLookup(
      fetch: (_) => Completer<Product?>().future,
      timeout: const Duration(milliseconds: 20),
    );

    await expectLater(
      lookup.lookup(code, now: now),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('the default timeout is 5 seconds', () {
    expect(BarcodeLookup.defaultTimeout, const Duration(seconds: 5));
  });

  test('a product the server no longer returns is removed from the cache '
      'and not found (#678)', () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup = BarcodeLookup(fetch: (_) async => null);

    final result = await lookup.lookup(code, now: now);

    expect(result, isA<BarcodeNotFound>());
    expect((result as BarcodeNotFound).barcode, code);
    expect(await SearchCache.loadBarcode(code, now: now), isNull);
  });

  test('an Error from the server call is not hidden by the cache', () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup = BarcodeLookup(fetch: (_) async => throw StateError('bug'));

    await expectLater(lookup.lookup(code, now: now), throwsStateError);
  });
```

Delete the old `'a cached barcode skips the catalog'` test (it asserts the behaviour this issue removes) and the old `'a completed lookup with no product…'` / `'a failed lookup throws…'` tests (replaced above).

- [ ] **Step 3: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/services/barcode_lookup_test.dart test/unit/services/search_cache_barcode_test.dart`
Expected: compile errors — `removeBarcode`, `fromCache`, `timeout`, `defaultTimeout` are not defined.

- [ ] **Step 4: Implement `SearchCache.removeBarcode(String barcode)`** in `search_cache.dart`, directly after `loadBarcode`. Read the store with `_readStore(prefs, _barcodeCacheKey)`; return early when `store.remove(barcode) == null`; otherwise `prefs.setString(_barcodeCacheKey, jsonEncode(store))`. Doc: the catalog no longer returns the product, so the offline fallback must not bring it back (#678).

  Replace the `staleThreshold` doc comment (keep the constant `Duration(minutes: 30)`) with:

```dart
  /// How long a cached result may stand in for the server.
  ///
  /// Text search and barcode scans both ask the server first and write its
  /// answer here (#678). A cached entry is read only when the server cannot
  /// be reached (an error, or for a scan no answer within
  /// `BarcodeLookup.defaultTimeout`), and only while it is younger than this
  /// threshold. An online scan therefore always shows the server's current
  /// data, so a correction takes the green away at once (community
  /// verification design §4.3, rule 4); 30 minutes bounds how old the offline
  /// fallback can be. The allergen status itself is never cached: it is
  /// recomputed at render time against the live profile
  /// (`UserProfile.verdictFor`).
```

  In the `loadBarcode` doc add one line: "The offline fallback of `BarcodeLookup` (#678); an online scan never reads it first."

- [ ] **Step 5: Implement the new `BarcodeLookup`** in `barcode_lookup.dart`:
  - `BarcodeFound`: add `final bool fromCache;` with the named constructor parameter `{this.fromCache = false}`; doc: "True when the server could not be reached and the saved entry stood in; the data may be out of date (#678)."
  - `BarcodeNotFound` doc: also say a saved entry for the barcode is removed.
  - Class doc: "Resolves a scanned barcode: the catalog first, the barcode cache only when the catalog cannot be reached (#678)."
  - Constructor/fields/constant exactly as in Interfaces.
  - `lookup` order (the one algorithm the tests do not fully pin, so here it is):

```dart
    final Product? product;
    try {
      product = await _fetch(barcode).timeout(timeout);
    } on Exception {
      // Offline, a server error or no answer in time (TimeoutException).
      final cached = await SearchCache.loadBarcode(barcode, now: now);
      if (cached == null) rethrow;
      return BarcodeFound(cached, fromCache: true);
    }
    if (product == null) {
      await SearchCache.removeBarcode(barcode);
      return BarcodeNotFound(barcode);
    }
    await SearchCache.saveBarcode(barcode, product, now: now);
    return BarcodeFound(product);
```

  Update the `lookup` doc comment to describe that order (replaces the issue-#81 "serves from the cache" wording).

- [ ] **Step 6: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/barcode_lookup_test.dart test/unit/services/search_cache_barcode_test.dart`
Expected: all tests pass.

- [ ] **Step 7: Run the other cache tests** (they must be unaffected)

Run: `env -C <repo>/app flutter test test/unit/services/search_cache_test.dart test/unit/services/search_cache_clock_test.dart test/unit/services/search_cache_verified_test.dart`
Expected: all pass.

- [ ] **Step 8: Commit**

```bash
git -C <repo> add app/lib/services/barcode_lookup.dart app/lib/services/search_cache.dart app/test/unit/services/barcode_lookup_test.dart app/test/unit/services/search_cache_barcode_test.dart docs/superpowers/plans/2026-12-25-issue-678-scan-server-first.md
```
```bash
git -C <repo> commit -m "fix(scan): every barcode lookup asks the server first (#678)" -m "The barcode cache now answers only when the server fails or takes longer than 5 s, and a barcode the server no longer returns is dropped from the cache." -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: Scan screen shows the saved-data notice

**Files:**
- Modify: `<repo>/app/lib/screens/search_scan_screen.dart` (constants near line 76-83; `_barcodeLookup` doc at 118; `_handleBarcodeScan` at 227-272)
- Test: `<repo>/app/test/widgets/screens/search_scan_screen_test.dart`

**Interfaces:**
- Consumes: `BarcodeFound.fromCache`, `BarcodeLookup.defaultTimeout` (Task 1).
- Produces: `static const String SearchScanScreen.savedDataNotice = 'מצב לא מקוון - מוצג מידע שמור שייתכן שאינו עדכני';`

- [ ] **Step 1: Extend the test double.** In `_FakeProductService` (top of the test file): make `product` mutable (`Product? product;`), add `final Completer<Product?>? pending;` to the constructor (`_FakeProductService({this.product, this.error, this.pending})`). In `searchProduct`, after `calls++` and `lastBarcode = barcode`: `if (pending != null) return pending.future;` (use a local), then the existing error/product logic. Add imports: `package:app/screens/product_details.dart`, `package:app/services/barcode_lookup.dart`, `package:app/services/search_cache.dart`.

- [ ] **Step 2: Write the failing widget tests** — a new group placed directly after the `group('barcode not found (#643)', ...)` group closes (before the dark-theme test). Verdict strings come from `ProductDetailsScreen`: copy `'ללא אלרגנים עבורך'` (safe, `product_details.dart` ~line 283) and `'הימנע – מכיל אלרגנים'` (avoid banner, ~line 337, note the en dash) byte-for-byte from that file.

```dart
    group('every scan asks the server (#678)', () {
      setUp(() => SharedPreferences.setMockInitialValues({}));

      const code = '7290000000678';
      const safeText = 'ללא אלרגנים עבורך';
      const avoidText = 'הימנע – מכיל אלרגנים';
      BarcodeCapture capture() =>
          const BarcodeCapture(barcodes: [Barcode(rawValue: code)]);
      SearchScanScreenState stateOf(WidgetTester tester) =>
          tester.state<SearchScanScreenState>(
            find.byType(SearchScanScreen, skipOffstage: false),
          );
      // Lookup, history write, route push and SnackBar entrance.
      Future<void> pumpRoute(WidgetTester tester) async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      // Checked, no allergen of the profile (gluten '1', milk '2').
      final checked = Product(
          id: 'p-678', nameHe: 'חטיף', barcode: code, verified: true);
      // The issue's step 2 with the test profile's allergen: gluten
      // `contains`, no longer checked.
      final corrected = Product(
        id: 'p-678',
        nameHe: 'חטיף',
        barcode: code,
        allergens: [
          ProductAllergen(
              allergenId: '1', allergenNameHe: 'גלוטן', severity: 'contains'),
        ],
      );
      ...
    });
```

Tests in the group:

1. `'a rescan within 30 minutes shows the corrected verdict'` — service `_FakeProductService(product: checked)`; scan, `pumpRoute`; expect `find.text(safeText)` findsOneWidget; pop with `Navigator.of(tester.element(find.byType(ProductDetailsScreen))).pop()` then `pumpRoute`; set `service.product = corrected`; scan, `pumpRoute`; expect `service.calls == 2`, `find.text(avoidText)` findsOneWidget, `find.text(safeText)` findsNothing, `find.text(SearchScanScreen.savedDataNotice)` findsNothing.
2. `'offline, the saved entry opens with the saved-data notice'` — `await SearchCache.saveBarcode(code, checked);` then service `_FakeProductService(error: Exception('offline'))`; scan, `pumpRoute`; expect `find.byType(ProductDetailsScreen)` findsOneWidget, `find.text(SearchScanScreen.savedDataNotice)` findsWidgets (the SnackBar can be built in more than one root Scaffold), `find.text('שגיאה בחיפוש מוצר')` findsNothing.
3. `'a slow server falls back to the saved entry after the timeout'` — save as in 2; service `_FakeProductService(pending: Completer<Product?>())`; scan, `await tester.pump()`; expect `find.byType(ProductDetailsScreen)` findsNothing; `await tester.pump(BarcodeLookup.defaultTimeout)`; `pumpRoute`; expect details findsOneWidget and the notice findsWidgets.
4. `'a slow server with nothing saved shows the error SnackBar'` — no save; pending service; scan; `await tester.pump(BarcodeLookup.defaultTimeout)`; `pumpRoute`; expect `find.text('שגיאה בחיפוש מוצר')` findsOneWidget, `find.byType(BarcodeNotFoundSheet)` findsNothing, details findsNothing.
5. `'a barcode the server dropped opens the not-found sheet'` — save `checked`; service `_FakeProductService()` (returns null); scan (`unawaited`), `pumpRoute`; expect `find.byType(BarcodeNotFoundSheet)` findsOneWidget; `expect(await SearchCache.loadBarcode(code), isNull)`.
6. `'consecutive frames of one barcode cause one lookup'` — service `_FakeProductService(product: checked)`; call `unawaited(stateOf(tester).handleBarcodeScan(capture()))` twice with no pump between; `pumpRoute`; expect `service.calls == 1` and `find.byType(ProductDetailsScreen)` findsOneWidget.

Every scan call is `unawaited(stateOf(tester).handleBarcodeScan(capture()))` (its future completes only when the pushed route pops). No `pumpAndSettle`.

- [ ] **Step 3: Run the new group to verify it fails**

Run: `env -C <repo>/app flutter test test/widgets/screens/search_scan_screen_test.dart --plain-name "every scan asks the server"`
Expected: compile error, `savedDataNotice` is not defined.

- [ ] **Step 4: Implement in `search_scan_screen.dart`:**
  - Add `static const String savedDataNotice = 'מצב לא מקוון - מוצג מידע שמור שייתכן שאינו עדכני';` next to the other statics, doc: "SnackBar shown when a scan falls back to the saved entry (#678, search-scan.md §7.10)."
  - `_barcodeLookup` doc: "Catalog → barcode-cache resolution (#678); a failed lookup with no saved entry throws."
  - In `_handleBarcodeScan`: the comment above `lookup` becomes "Server first; the barcode cache answers only when the server fails or is slow (#678). A failed lookup with no saved entry throws into the catch below, never into the not-found branch (#643)." The case becomes `case BarcodeFound(:final product, :final fromCache):`; after `widget.onScanRecorded?.call();` and before `Navigator.push`, when `fromCache`, `ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(SearchScanScreen.savedDataNotice)));`. The existing `if (!mounted) return;` above covers the context use. Leave `_scanBusy` handling as is (it is already set synchronously before the first `await`).

- [ ] **Step 5: Run the whole screen test file**

Run: `env -C <repo>/app flutter test test/widgets/screens/search_scan_screen_test.dart`
Expected: all pass (old and new).

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/screens/search_scan_screen.dart app/test/widgets/screens/search_scan_screen_test.dart
```
```bash
git -C <repo> commit -m "fix(scan): tell the user when a scan shows saved data (#678)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 3: Spec and index (A6)

**Files:**
- Modify: `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md` (§5 table line ~144, §6 line ~176, §7.9 line ~252, new §7.10 at the end)
- Modify: `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row `| 2 | חיפוש וסריקה (Search & Scan) |` only)

- [ ] **Step 1: `search-scan.md` §5.** Replace the "Lookup failed" row with these two rows:

```markdown
| **Lookup failed** | Network or server error, or no answer within 5 s, and no saved entry younger than 30 min | SnackBar "שגיאה בחיפוש מוצר"; never the not-found sheet (§7.9) |
| **Offline, saved entry** | Network or server error, or no answer within 5 s, and the barcode was saved in the last 30 min | Product details from the saved entry, plus the SnackBar "מצב לא מקוון - מוצג מידע שמור שייתכן שאינו עדכני" (§7.10) |
```

- [ ] **Step 2: §6.** Replace `- TTL 30 min, SharedPreferences-backed.` with `- TTL 30 min, SharedPreferences-backed. Barcode entries are only an offline fallback: every scan asks the server first (§7.10).`

- [ ] **Step 3: §7.9 Errors bullet.** Replace "`BarcodeLookup` throws on a network or server error, and a failure keeps" with "`BarcodeLookup` throws on a network or server error or a timeout when no saved entry can stand in (§7.10), and a failure keeps".

- [ ] **Step 4: Append §7.10:**

```markdown
### 7.10 Every scan asks the server (#678)

A scan (camera, web manual entry or gallery image) always asks the server first, so a correction made on the server shows at once (community verification design §4.3, rule 4). `BarcodeLookup` owns the order:

1. Ask the server, waiting at most 5 s (`BarcodeLookup.defaultTimeout`).
2. A product: it replaces the saved entry for the barcode and opens product details.
3. No product: the saved entry for the barcode is removed and the not-found sheet opens (§7.9).
4. An error or no answer in time: a saved entry younger than 30 min (`SearchCache.staleThreshold`) opens product details with the SnackBar "מצב לא מקוון - מוצג מידע שמור שייתכן שאינו עדכני"; with no such entry the "שגיאה בחיפוש מוצר" SnackBar shows.

Text search follows the same order (server first, the cache only offline). Repeat detections of one barcode still cause one lookup: the scan is busy from the first detection until the details screen or the sheet closes. History and recent scans are #641. No Stitch art and no golden exist for the SnackBar.
```

- [ ] **Step 5: `index.md` Search & Scan row (line ~26).** In the V-Spec column, replace the ending `a failed lookup keeps the "שגיאה בחיפוש מוצר" SnackBar (`BarcodeLookup`))` with:

```
a failed lookup keeps the "שגיאה בחיפוש מוצר" SnackBar (`BarcodeLookup`); 2026-12-25 #678: every scan asks the server first (5 s timeout) and replaces the saved entry, a barcode the server no longer returns is dropped from the cache, and only offline or after the timeout a saved entry (≤ 30 min) opens with the "מצב לא מקוון - מוצג מידע שמור שייתכן שאינו עדכני" SnackBar (§7.10))
```

  In the V-Art column, replace `#643 not-found sheet has no Stitch art and no golden |` with `#643 not-found sheet has no Stitch art and no golden; #678 saved-data SnackBar has no Stitch art and no golden |`. Code column stays ✓. Touch no other row.

- [ ] **Step 6: Path check**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 7: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
```
```bash
git -C <repo> commit -m "docs(scan): server-first scan order in search-scan.md and index (#678)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 4: Full verification

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get` — Expected: "Got dependencies!" (or no changes).
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] **Step 3:** Run: `env -C <repo>/app flutter test` — Expected: all tests pass. If only `golden`-tagged tests fail and the local Flutter is not 3.47.7 on Linux, confirm with `env -C <repo>/app flutter test --exclude-tags golden` (CI's blocking step) and note it in the PR; this change alters no golden, so regenerate none.
- [ ] **Step 4:** Run: `env -C <repo>/app flutter build web` — Expected: `✓ Built build/web`. Record the result for the PR body.

### Task 5: Drift check (A7)

- [ ] **Step 1:** Run: `git -C <repo> fetch origin`
- [ ] **Step 2:** Run: `git -C <repo> log origin/master..HEAD --oneline` — Expected: only the three commits of this plan (Tasks 1-3). Any other commit → stop and return `STOPPED foreign commits on branch`.

### Task 6: Push and PR (A8)

- [ ] **Step 1:** Run: `git -C <repo> push -u origin agent/issue-678-scan-server-first`
- [ ] **Step 2:** Create the PR (write the body to a scratch file first, then):

Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-678-scan-server-first --title "fix(safety): every scan asks the server first, the cache only offline (#678)" --body-file <scratch>/pr-678.md`

Body content:

```markdown
Closes #678

## Change
- `BarcodeLookup` now asks the server first on every scan (camera, gallery, manual entry) and replaces the saved entry, so a correction on the server shows at once (verification design §4.3, rule 4).
- The barcode cache is only the offline fallback: on an error, or no answer within 5 s (`BarcodeLookup.defaultTimeout`), a saved entry younger than 30 min opens with the SnackBar "מצב לא מקוון - מוצג מידע שמור שייתכן שאינו עדכני" (`BarcodeFound.fromCache`); with none, the "שגיאה בחיפוש מוצר" SnackBar shows as before.
- A barcode the server no longer returns is removed from the cache (`SearchCache.removeBarcode`) and opens the not-found sheet.
- Repeat detections of one barcode still cause one lookup (`_scanBusy`, now pinned by a test).
- `SearchCache.staleThreshold` comment, `search-scan.md` (§5, §6, §7.9, new §7.10) and the Search & Scan row of `index.md` describe the new order.

Decided here: 5 s timeout; the notice wording mirrors text search's "מצב לא מקוון - מציג תוצאות שמורות"; an `Error` (a bug) is not masked by saved data.

## Verification
- `flutter analyze lib test`: <result>
- `flutter test`: <result>
- `flutter build web`: <result>
- Goldens: none changed.

Note: PR #688 (#641) edits one line of `search_scan_screen_test.dart` and another `index.md` row; no overlapping lines.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Replace each `<result>` with the actual outcome from Task 4.

### Task 7: Hand back (A9)

- [ ] **Step 1:** Run: `gh issue comment 678 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: every scan asks the server first (5 s timeout); the barcode cache is used only offline, with a saved-data notice; a barcode the server dropped is removed from the cache."`
- [ ] **Step 2:** Run: `gh issue edit 678 --repo Maortz/allergy-detector --remove-label agent-in-progress`
