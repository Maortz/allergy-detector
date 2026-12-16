# SearchCache Fidelity + Per-Entry TTL (#515) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make `SearchCache` round-trip every `Product` field and give each cached text query / barcode its own freshness timestamp, so cached products keep ingredients, kosher mark and brand id, and saving one entry never revives another stale one.

**Architecture:** All changes stay inside `app/lib/services/search_cache.dart` (public API unchanged: `save`, `load`, `isStale`, `saveBarcode`, `loadBarcode`, `clear`, `staleThreshold`). Storage moves to new versioned keys (`search_cache_v2`, `search_cache_barcode_v2`) whose values are maps of `entryKey -> {"saved_at": <ISO-8601 UTC>, "products"|"product": ...}`. The four legacy keys are never read; they are removed on every write and on `clear()`, so old-format data can never be misparsed.

**Tech Stack:** Flutter / Dart (SDK `>=3.11.0`), `shared_preferences`, `flutter_test`.

**Spec:** GitHub issue #515 (`gh issue view 515 --repo Maortz/allergy-detector`). No screen spec applies: this is a service-level fix with no visual change.

## State at hand-off

- Branch `agent/issue-515-search-cache-fidelity` and its worktree already exist (based on `origin/master` at `7eed976`). This plan file is the only commit on it. **Execution starts at Task 1.** Do not create another branch or worktree.
- All `flutter` / `dart` commands run from `<repo>/app` (use `env -C <repo>/app ...`). One shell command per tool call; no `&&` / `;` chaining; `git -C <repo>` instead of `cd`.
- Flutter is at `$HOME/development/flutter/bin/flutter` (on PATH as `flutter`).

## Global Constraints

- Hebrew, RTL-only app. This change has no UI; add no LTR variants and touch no widget.
- Public `SearchCache` API stays source-compatible: callers in `app/lib/screens/search_screen.dart`, `app/lib/screens/search_scan_screen.dart`, `app/lib/screens/app_preferences_screen.dart` must compile unchanged.
- `staleThreshold` stays `Duration(minutes: 30)`; an entry is stale when `now - saved_at > staleThreshold` (exactly 30 min is still fresh, same as today).
- `now` stays injectable on every method that has it today (issue #430, E2E `ManualClock`).
- Text-search keys stay lower-cased (`query.toLowerCase()`); barcode keys stay verbatim.
- Storing a `null` barcode product stays unsupported (no "not found" caching).
- Never call `pumpAndSettle` in `search_scan_screen_test.dart` (not touched by this plan anyway).
- No mockito changes: `Product` is not mocked, so `build_runner` is not needed.
- Goldens: none regenerated — no screen visibly changes.

## Review Focus

1. **Legacy data on upgrade** — a device that has old `search_cache` / `search_cache_timestamp` / `search_cache_barcode*` values must get a cache miss (not a crash, not a stale hit), and the legacy keys must disappear after the next write. Test: Task 2 `legacy keys are ignored and dropped on the next save`.
2. **Corrupt stored JSON** — a non-JSON or non-map string under a v2 key must read as an empty cache, not throw out of `load` (which runs inside the search screen's offline `catch`). Test: Task 2 `corrupt v2 payload reads as a miss`.
3. **Envelope missing/garbled `saved_at`** — treat as a miss. Test: Task 2 `entry without a parsable saved_at is a miss`.
4. **Trust score written as an integer** (`4` instead of `4.0`) — must load as `4.0`, not throw a cast error. Test: Task 1 `integer trust score loads as double`.
5. **Unbounded growth** — every distinct query used to accumulate forever; stale entries are now pruned on each write. Test: Task 2 `save prunes entries that are already stale`.

---

### Task 1: Round-trip every `Product` field

**Files:**
- Modify: `app/lib/services/search_cache.dart` (`_productToJson` / `_productFromJson`, lines 148-182)
- Create: `app/test/unit/services/search_cache_test.dart`

**Interfaces:**
- Consumes: `Product` (`app/lib/models/product.dart`) — fields `id`, `nameHe`, `barcode`, `brandId`, `brandNameHe`, `brandTrustScore`, `imageUrl`, `ingredients`, `isKosher`, `allergens`, `isArchived`, `allergenIds`.
- Produces: private `static Map<String, dynamic> _productToJson(Product p)` and `static Product _productFromJson(Map<String, dynamic> json)` (names unchanged) used by Task 2.

- [ ] **Step 1: Write the failing tests** in `app/test/unit/services/search_cache_test.dart`

```dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/models/product.dart';
import 'package:app/services/search_cache.dart';

final _t0 = DateTime.utc(2026, 1, 15, 9);

Product _fullProduct() => Product(
      id: 'p-full',
      nameHe: 'חטיף שוקולד',
      barcode: '7290000000001',
      brandId: 'brand-1',
      brandNameHe: 'מותג',
      brandTrustScore: 4.5,
      imageUrl: 'https://example.test/p.png',
      ingredients: 'סוכר, קקאו, אגוזי לוז',
      isKosher: true,
      isArchived: true,
      allergenIds: const ['milk', 'hazelnut'],
      allergens: [
        ProductAllergen(
            allergenId: 'milk', allergenNameHe: 'חלב', severity: 'contains'),
        ProductAllergen(
            allergenId: 'hazelnut',
            allergenNameHe: 'אגוזי לוז',
            severity: 'may_contain'),
      ],
    );

void _expectSameProduct(Product actual, Product expected) {
  expect(actual.id, expected.id);
  expect(actual.nameHe, expected.nameHe);
  expect(actual.barcode, expected.barcode);
  expect(actual.brandId, expected.brandId);
  expect(actual.brandNameHe, expected.brandNameHe);
  expect(actual.brandTrustScore, expected.brandTrustScore);
  expect(actual.imageUrl, expected.imageUrl);
  expect(actual.ingredients, expected.ingredients);
  expect(actual.isKosher, expected.isKosher);
  expect(actual.isArchived, expected.isArchived);
  expect(actual.allergenIds, expected.allergenIds);
  expect(actual.allergens.map((a) => a.allergenId).toList(),
      expected.allergens.map((a) => a.allergenId).toList());
  expect(actual.allergens.map((a) => a.allergenNameHe).toList(),
      expected.allergens.map((a) => a.allergenNameHe).toList());
  expect(actual.allergens.map((a) => a.severity).toList(),
      expected.allergens.map((a) => a.severity).toList());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('SearchCache product fidelity (#515)', () {
    test('text cache round-trips every Product field', () async {
      final product = _fullProduct();
      await SearchCache.save('שוקולד', [product], now: _t0);

      final hit = await SearchCache.load('שוקולד', now: _t0);
      expect(hit, hasLength(1));
      _expectSameProduct(hit!.single, product);
    });

    test('barcode cache round-trips every Product field', () async {
      final product = _fullProduct();
      await SearchCache.saveBarcode('7290000000001', product, now: _t0);

      final hit = await SearchCache.loadBarcode('7290000000001', now: _t0);
      expect(hit, isNotNull);
      _expectSameProduct(hit!, product);
    });

    test('optional fields stay null / default through a round-trip', () async {
      const product = Product(id: 'p-min', nameHe: 'מינימלי');
      await SearchCache.save('מינימלי', [product], now: _t0);

      final hit = (await SearchCache.load('מינימלי', now: _t0))!.single;
      expect(hit.brandId, isNull);
      expect(hit.ingredients, isNull);
      expect(hit.isKosher, isFalse);
      expect(hit.isArchived, isFalse);
      expect(hit.allergenIds, isNull);
      expect(hit.allergens, isEmpty);
    });

    test('integer trust score loads as double', () async {
      SharedPreferences.setMockInitialValues({
        'search_cache_barcode_v2': jsonEncode({
          '111': {
            'saved_at': _t0.toIso8601String(),
            'product': {
              'id': 'p',
              'name_he': 'מוצר',
              'brand_trust_score': 4,
            },
          },
        }),
      });

      final hit = await SearchCache.loadBarcode('111', now: _t0);
      expect(hit!.brandTrustScore, 4.0);
    });
  });
}
```

Note: the last test already uses the Task 2 storage shape; it is expected to fail until Task 2 lands. That is fine — Task 1's gate is the three round-trip tests.

- [ ] **Step 2: Run the tests to verify the round-trip ones fail**

Run: `env -C <repo>/app flutter test test/unit/services/search_cache_test.dart`
Expected: FAIL — `brandId` / `ingredients` / `isKosher` / `isArchived` / `allergenIds` mismatches (e.g. `Expected: 'brand-1' Actual: <null>`), plus `integer trust score loads as double` failing.

- [ ] **Step 3: Extend the private codec in `app/lib/services/search_cache.dart`**

`_productToJson` adds these keys (snake_case, matching the Supabase column names already used by `Product.fromJson`): `brand_id`, `ingredients`, `is_kosher`, `is_archived`, `allergen_ids` (the `List<String>?` as-is). `_productFromJson` reads them back: `brandId` / `ingredients` as `String?`; `isKosher` / `isArchived` as `bool? ?? false`; `allergenIds` as `(json['allergen_ids'] as List?)?.cast<String>().toList()` (keep `null` when absent); and change `brandTrustScore` to `(json['brand_trust_score'] as num?)?.toDouble()`.

- [ ] **Step 4: Run the round-trip tests to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/search_cache_test.dart --plain-name "round-trip"`
Expected: PASS for `text cache round-trips every Product field`, `barcode cache round-trips every Product field`, `optional fields stay null / default through a round-trip`. (`integer trust score loads as double` is excluded by the name filter and goes green in Task 2.)

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/search_cache.dart app/test/unit/services/search_cache_test.dart
git -C <repo> commit -m "fix(cache): SearchCache round-trips ingredients, kosher, brand id and every Product field (#515)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Per-entry timestamps under versioned keys

**Files:**
- Modify: `app/lib/services/search_cache.dart` (keys, `save`, `load`, `isStale`, `saveBarcode`, `loadBarcode`, `clear`, `_getFullCache`, `_getBarcodeCache`)
- Modify: `app/test/unit/services/search_cache_test.dart` (add group)
- Modify: `app/test/unit/services/search_cache_barcode_test.dart` (TTL tests + key name)
- Unchanged but must stay green: `app/test/unit/services/search_cache_clock_test.dart`, `app/test/widgets/screens/app_preferences_screen_test.dart`

**Interfaces:**
- Consumes: `_productToJson` / `_productFromJson` from Task 1.
- Produces (public, signatures unchanged):
  - `static Future<void> save(String query, List<Product> products, {DateTime? now})`
  - `static Future<List<Product>?> load(String query, {DateTime? now})`
  - `static Future<bool> isStale({DateTime? now})` — now means "no text-search entry is fresh" (true when empty)
  - `static Future<void> saveBarcode(String barcode, Product product, {DateTime? now})`
  - `static Future<Product?> loadBarcode(String barcode, {DateTime? now})`
  - `static Future<void> clear()`
- Storage contract (tests pin these literal strings):
  - `search_cache_v2` → `{"<lowercased query>": {"saved_at": "<ISO-8601 UTC>", "products": [<product json>, ...]}}`
  - `search_cache_barcode_v2` → `{"<barcode>": {"saved_at": "<ISO-8601 UTC>", "product": <product json>}}`
  - Legacy keys, removed on every write and on `clear()`: `search_cache`, `search_cache_timestamp`, `search_cache_barcode`, `search_cache_barcode_timestamp`.

- [ ] **Step 1: Add the failing tests** — append this group inside `main()` of `app/test/unit/services/search_cache_test.dart`

```dart
  group('SearchCache per-entry freshness (#515)', () {
    const a = Product(id: 'a', nameHe: 'א', barcode: '111');
    const b = Product(id: 'b', nameHe: 'ב', barcode: '222');

    test('saving query B does not refresh query A', () async {
      await SearchCache.save('alpha', [a], now: _t0);
      await SearchCache.save('beta', [b],
          now: _t0.add(const Duration(minutes: 20)));

      final later = _t0.add(const Duration(minutes: 31));
      expect(await SearchCache.load('alpha', now: later), isNull);
      expect(await SearchCache.load('beta', now: later), hasLength(1));
    });

    test('saving barcode B does not refresh barcode A', () async {
      await SearchCache.saveBarcode('111', a, now: _t0);
      await SearchCache.saveBarcode('222', b,
          now: _t0.add(const Duration(minutes: 20)));

      final later = _t0.add(const Duration(minutes: 31));
      expect(await SearchCache.loadBarcode('111', now: later), isNull);
      expect((await SearchCache.loadBarcode('222', now: later))?.id, 'b');
    });

    test('an entry exactly at the threshold is still fresh', () async {
      await SearchCache.save('alpha', [a], now: _t0);
      expect(
        await SearchCache.load('alpha', now: _t0.add(SearchCache.staleThreshold)),
        hasLength(1),
      );
    });

    test('isStale is false while any text entry is fresh', () async {
      expect(await SearchCache.isStale(now: _t0), isTrue);
      await SearchCache.save('alpha', [a], now: _t0);
      await SearchCache.save('beta', [b],
          now: _t0.add(const Duration(minutes: 20)));
      expect(
          await SearchCache.isStale(now: _t0.add(const Duration(minutes: 31))),
          isFalse);
      expect(
          await SearchCache.isStale(now: _t0.add(const Duration(minutes: 51))),
          isTrue);
    });

    test('save prunes entries that are already stale', () async {
      await SearchCache.save('alpha', [a], now: _t0);
      await SearchCache.save('beta', [b],
          now: _t0.add(const Duration(minutes: 31)));

      final prefs = await SharedPreferences.getInstance();
      final stored =
          jsonDecode(prefs.getString('search_cache_v2')!) as Map<String, dynamic>;
      expect(stored.keys, ['beta']);
    });

    test('stores a per-entry saved_at under the v2 keys', () async {
      await SearchCache.save('Alpha', [a], now: _t0);
      await SearchCache.saveBarcode('111', a, now: _t0);

      final prefs = await SharedPreferences.getInstance();
      final text =
          jsonDecode(prefs.getString('search_cache_v2')!) as Map<String, dynamic>;
      final barcode = jsonDecode(prefs.getString('search_cache_barcode_v2')!)
          as Map<String, dynamic>;
      expect(text['alpha']['saved_at'], _t0.toIso8601String());
      expect(text['alpha']['products'], hasLength(1));
      expect(barcode['111']['saved_at'], _t0.toIso8601String());
      expect(barcode['111']['product']['id'], 'a');
    });

    test('legacy keys are ignored and dropped on the next save', () async {
      SharedPreferences.setMockInitialValues({
        'search_cache': jsonEncode({
          'alpha': [
            {'id': 'old', 'name_he': 'ישן'},
          ],
        }),
        'search_cache_timestamp': _t0.toIso8601String(),
        'search_cache_barcode': jsonEncode({
          '111': {'id': 'old', 'name_he': 'ישן'},
        }),
        'search_cache_barcode_timestamp': _t0.toIso8601String(),
      });

      expect(await SearchCache.load('alpha', now: _t0), isNull);
      expect(await SearchCache.loadBarcode('111', now: _t0), isNull);

      await SearchCache.save('beta', [b], now: _t0);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('search_cache'), isNull);
      expect(prefs.getString('search_cache_timestamp'), isNull);
      expect(prefs.getString('search_cache_barcode'), isNull);
      expect(prefs.getString('search_cache_barcode_timestamp'), isNull);
    });

    test('corrupt v2 payload reads as a miss', () async {
      SharedPreferences.setMockInitialValues({
        'search_cache_v2': 'not json',
        'search_cache_barcode_v2': '[1, 2]',
      });

      expect(await SearchCache.load('alpha', now: _t0), isNull);
      expect(await SearchCache.loadBarcode('111', now: _t0), isNull);
      expect(await SearchCache.isStale(now: _t0), isTrue);
      await SearchCache.save('alpha', [a], now: _t0);
      expect(await SearchCache.load('alpha', now: _t0), hasLength(1));
    });

    test('entry without a parsable saved_at is a miss', () async {
      SharedPreferences.setMockInitialValues({
        'search_cache_v2': jsonEncode({
          'alpha': {
            'products': [
              {'id': 'a', 'name_he': 'א'},
            ],
          },
          'beta': {
            'saved_at': 'yesterday',
            'products': [
              {'id': 'b', 'name_he': 'ב'},
            ],
          },
        }),
      });

      expect(await SearchCache.load('alpha', now: _t0), isNull);
      expect(await SearchCache.load('beta', now: _t0), isNull);
    });

    test('clear removes v2 and legacy keys', () async {
      SharedPreferences.setMockInitialValues({
        'search_cache': '{}',
        'search_cache_timestamp': _t0.toIso8601String(),
        'search_cache_barcode': '{}',
        'search_cache_barcode_timestamp': _t0.toIso8601String(),
      });
      await SearchCache.save('alpha', [a], now: _t0);
      await SearchCache.saveBarcode('111', a, now: _t0);

      await SearchCache.clear();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
    });
  });
```

(A `SharedPreferences.setMockInitialValues` call inside a test replaces the empty store from `setUp`; the next `getInstance()` returns the seeded store.)

- [ ] **Step 2: Update `app/test/unit/services/search_cache_barcode_test.dart` for the new storage**

1. Delete the `_ageBarcodeCache` helper (it writes the legacy `search_cache_barcode_timestamp`, which no longer drives freshness).
2. Replace the two TTL tests with injected-clock versions (same names):

```dart
    test('entry within TTL is still served', () async {
      final t0 = DateTime.utc(2026, 1, 15, 9);
      await SearchCache.saveBarcode('111', _product('111'), now: t0);
      expect(
        await SearchCache.loadBarcode('111',
            now: t0.add(SearchCache.staleThreshold - const Duration(minutes: 1))),
        isNotNull,
      );
    });

    test('entry past TTL expires (returns null)', () async {
      final t0 = DateTime.utc(2026, 1, 15, 9);
      await SearchCache.saveBarcode('111', _product('111'), now: t0);
      expect(
        await SearchCache.loadBarcode('111',
            now: t0.add(SearchCache.staleThreshold + const Duration(minutes: 1))),
        isNull,
      );
    });
```

3. In `stored payload is valid JSON under the barcode key`, change the key read from `'search_cache_barcode'` to `'search_cache_barcode_v2'`.

- [ ] **Step 3: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/services/search_cache_test.dart`
Expected: FAIL — at least `saving query B does not refresh query A`, `saving barcode B does not refresh barcode A`, `stores a per-entry saved_at under the v2 keys`, `legacy keys are ignored…`, `corrupt v2 payload…`, `integer trust score loads as double`.

- [ ] **Step 4: Rework storage in `app/lib/services/search_cache.dart`**

Constants (replace the four current key constants; keep the existing doc comments on `staleThreshold` and the barcode section, updating "their own freshness timestamp" to "a per-entry freshness timestamp (#515)"):

```dart
  // v2 (#515): each entry carries its own `saved_at`. v1 used one shared
  // timestamp per map, so saving any query revived every stale entry.
  static const _cacheKey = 'search_cache_v2';
  static const _barcodeCacheKey = 'search_cache_barcode_v2';
  static const _legacyKeys = [
    'search_cache',
    'search_cache_timestamp',
    'search_cache_barcode',
    'search_cache_barcode_timestamp',
  ];
  static const _savedAtField = 'saved_at';
  static const _productsField = 'products';
  static const _productField = 'product';
```

Private helpers (replace `_getFullCache` / `_getBarcodeCache`):

- `static Map<String, dynamic> _readStore(SharedPreferences prefs, String key)` — `{}` when the value is null, `jsonDecode` throws `FormatException`, or the decoded value is not a `Map<String, dynamic>`.
- `static DateTime? _savedAt(Object? entry)` — returns the parsed `saved_at` (`DateTime.tryParse`) when `entry` is a `Map` with a `String` `saved_at`; otherwise `null`.
- `static bool _isFresh(Object? entry, DateTime reference)` — `final savedAt = _savedAt(entry); return savedAt != null && reference.difference(savedAt) <= staleThreshold;`
- `static Future<void> _writeEntry(SharedPreferences prefs, String storeKey, String entryKey, String payloadField, Object payload, DateTime reference)` — algorithm:

```dart
    final store = _readStore(prefs, storeKey)
      ..removeWhere((_, entry) => !_isFresh(entry, reference))
      ..[entryKey] = {
        _savedAtField: reference.toUtc().toIso8601String(),
        payloadField: payload,
      };
    await prefs.setString(storeKey, jsonEncode(store));
    for (final key in _legacyKeys) {
      await prefs.remove(key);
    }
```

- `static Object? _freshPayload(SharedPreferences prefs, String storeKey, String entryKey, String payloadField, DateTime reference)` — reads the store, returns `null` unless `_isFresh(entry, reference)`, else `(entry as Map)[payloadField]`.

Public methods:
- `save` → `_writeEntry(prefs, _cacheKey, query.toLowerCase(), _productsField, products.map(_productToJson).toList(), reference)`.
- `load` → `_freshPayload(..., _cacheKey, query.toLowerCase(), _productsField, ...)`; return `null` unless it is a `List`; map each element (`as Map<String, dynamic>`) through `_productFromJson`.
- `saveBarcode` → `_writeEntry(prefs, _barcodeCacheKey, barcode, _productField, _productToJson(product), reference)`.
- `loadBarcode` → `_freshPayload(..., _barcodeCacheKey, barcode, _productField, ...)`; return `null` unless it is a `Map<String, dynamic>`; else `_productFromJson`.
- `isStale` → `!_readStore(prefs, _cacheKey).values.any((e) => _isFresh(e, reference))`. Update its doc comment: "True when no text-search entry is fresh (including an empty cache)."
- `clear` → remove `_cacheKey`, `_barcodeCacheKey` and every key in `_legacyKeys`. Keep the #188 doc comment.

Keep the `[now] is injectable…` doc comments on every public method.

- [ ] **Step 5: Run all SearchCache tests to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/search_cache_test.dart test/unit/services/search_cache_barcode_test.dart test/unit/services/search_cache_clock_test.dart test/widgets/screens/app_preferences_screen_test.dart`
Expected: PASS, all tests (the app-preferences clear-cache test still seeds the legacy `search_cache` key and expects it removed — `clear()` drops legacy keys).

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/services/search_cache.dart app/test/unit/services/search_cache_test.dart app/test/unit/services/search_cache_barcode_test.dart
git -C <repo> commit -m "fix(cache): per-entry SearchCache TTL under versioned keys (#515)" -m "Each text query and barcode now stores its own saved_at under search_cache_v2 / search_cache_barcode_v2, so saving one entry no longer revives stale ones. Legacy keys are never read and are removed on every write and on clear(). Stale entries are pruned on write." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Full verification

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get` — Expected: `Got dependencies!` (or "Resolving dependencies… Got dependencies").
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`. Fix any lint (e.g. line length, `prefer_const`) in the files this plan touched only, then re-run.
- [ ] **Step 3:** Run: `env -C <repo>/app flutter test --exclude-tags golden` — Expected: `All tests passed!`. If something outside the four SearchCache-related test files fails, check whether it also fails on `origin/master` before touching it.
- [ ] **Step 4:** If Step 2 or 3 required fixes, commit them: `git -C <repo> add <changed files>` then `git -C <repo> commit -m "fix(cache): analyzer/test follow-up (#515)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`.

No goldens are regenerated: no screen changes visually. No mockito regeneration: no mocked type changed. No E2E suite (`app/integration_test/`, `scripts/e2e/`) is changed.

---

### A6: Spec index

None. `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not** edited: the fix is inside `SearchCache` (a service), no screen's code, layout or V-Spec/V-Art status changes.

### A7: Drift check

- [ ] Run: `git -C <repo> fetch origin`
- [ ] Run: `git -C <repo> log origin/master..HEAD --oneline` — Expected: only this branch's commits (the plan commit plus Task 1/2/3 commits, all `(#515)`). If any foreign commit appears → stop and report `STOPPED foreign commits on branch`.

### A8: Push + PR

- [ ] Run: `git -C <repo> push -u origin agent/issue-515-search-cache-fidelity` (never force-push).
- [ ] Run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-515-search-cache-fidelity --title "[fix] SearchCache keeps every Product field and a per-entry TTL (#515)" --body-file <file>` with a body file (written to the scratchpad, not the repo) containing:

```markdown
Closes #515

## Changes
- `SearchCache` now round-trips every `Product` field: adds `brand_id`, `ingredients`, `is_kosher`, `is_archived`, `allergen_ids`; trust score reads any JSON number.
- Each cached text query and barcode stores its own `saved_at` under new keys `search_cache_v2` / `search_cache_barcode_v2`. Saving query B no longer refreshes query A.
- Legacy keys (`search_cache`, `search_cache_timestamp`, `search_cache_barcode`, `search_cache_barcode_timestamp`) are never read; they are removed on every write and by `clear()`. Stale entries are pruned on write.
- Corrupt stored JSON or an entry without a parsable `saved_at` reads as a cache miss instead of throwing.
- Public API unchanged. `isStale()` now means "no text entry is fresh".

## Tests
- New `app/test/unit/services/search_cache_test.dart`: full-field round trip (text + barcode), "saving query B does not refresh query A" (and the barcode twin), threshold boundary, pruning, legacy-key migration, corrupt data, `clear()`.
- `search_cache_barcode_test.dart`: TTL tests use the injected clock instead of rewriting the old shared timestamp key.

## Verification
- `flutter analyze lib test`: <paste result, expected "No issues found!">
- `flutter test --exclude-tags golden`: <paste pass count>

## E2E
No E2E suite (`app/integration_test/`, `scripts/e2e/`) was changed or re-run. Suite B (#502) SRC-14/15 use only `SearchCache.staleThreshold` and the public API, which keep their behaviour.

No goldens changed (no visual change).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Replace the two `<paste …>` lines with the actual output from Task 3 before creating the PR.

### A9: Close the loop on the issue

- [ ] Run: `gh issue comment 515 --repo Maortz/allergy-detector --body "Implementation PR: <PR URL from A8>"`
- [ ] Run: `gh issue edit 515 --repo Maortz/allergy-detector --remove-label agent-in-progress`

---

## Risks

- **Open PRs — no file overlap.** Checked on 2026-12-15: #518 (`product_service.dart`, `product_service_test.dart`), #517 (`e2e_runner_script_test.dart`), #516 (`search_screen.dart`, `utils/search_request_tracker.dart`, `search_screen_test.dart`), #511 / #508 / #502 (E2E suites, harness, docs), #493 (runner, docker, CLAUDE.md), #396 (pipeline skills, CI). None touch `search_cache.dart`, `product.dart` or the SearchCache tests. No conflicts expected.
- **#516 (search_screen.dart)** calls `SearchCache.save/load` with the same signatures; this plan keeps them source-compatible, so both PRs merge in either order.
- **#502 (Suite B SRC-14/15)** relies on "fresh entry served offline" and "advancing the clock past `staleThreshold` makes it stale". Both still hold per entry. Its harness resets prefs with `persona.applyTo` (clears all keys), so the key rename does not matter there.
- **Behavioural change of `isStale()`**: no production caller (only `search_cache_clock_test.dart`), whose single-save expectations still hold.
- **Upgrade**: users lose their existing (≤30-min) cache once on upgrade; acceptable, it is a cache.
