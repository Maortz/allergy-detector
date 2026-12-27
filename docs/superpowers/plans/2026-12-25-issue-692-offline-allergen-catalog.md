# Offline allergen catalog (#692) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A returning user gets into the app at once with their own allergens shown, whatever the connection is: the last loaded allergen catalog is kept on the device, refreshed in the background, and a late load reaches every screen without a restart.

**Architecture:** A new `AllergenCatalog` (`ChangeNotifier`, `app/lib/services/allergen_catalog.dart`) owns the catalog: it reads the stored copy (`AllergenCatalogStore`, SharedPreferences), refreshes from an injected fetcher, never replaces a stored list with a failed or empty answer, and exposes an `AllergenCatalogStatus` (`loading` / `ready` / `unavailable`). `AppShell` owns one instance, rebuilds on its changes, opens `MainContainer` without waiting for the network after onboarding, and runs the admin check in the background. `MainContainer` forwards the status and a retry callback to `HomeScreen` and the add-product wizard, and republishes the catalog to the routes it pushes (Settings, saved products, the wizard) through a `ValueNotifier`, so a list that arrives while one is open reaches it.

**Tech Stack:** Flutter / Dart 3.11, `shared_preferences`, `supabase_flutter`, `flutter_test`.

**Spec:** GitHub issue #692 (`gh issue view 692 --repo Maortz/allergy-detector`) and `docs/superpowers/specs/2026-05-19-stitch-screens/home-dashboard.md` (§2 Hero card, §5, §6).

**Branch:** `agent/issue-692-offline-allergen-catalog` already exists and holds this plan. Check it out (`git -C <repo> checkout agent/issue-692-offline-allergen-catalog`) and start at Task 1. `<repo>` is the repository root; substitute your checkout path when running a command, never write it into a committed file, commit message, PR or comment.

## Global Constraints

- Every Flutter command runs from `app/`: use `env -C <repo>/app flutter …`. One shell command per tool call, no `&&` chaining.
- Never `pumpAndSettle` in any test that mounts `MainContainer` or `AppShell` (the Scan tab's laser `AnimationController` repeats forever). Pump fixed frames instead (`for 20 × pump(50 ms)`).
- All UI copy is hard-coded Hebrew, RTL only (no LTR test variants). Exact new copy:
  - `'לא ניתן לטעון את רשימת האלרגנים'`
  - `'האלרגנים שבחרת שמורים במכשיר ויוצגו כאן כשהחיבור יחזור.'`
  - `'נסה שוב'`
- "לא נבחרו אלרגנים" is shown only when `selectedAllergenIds` is empty.
- Colours via `Theme.of(context).colorScheme` / `context.colors`, type via `AppTypography`, spacing via `AppSpacing`. No literal colours or font sizes.
- Business logic (load, store, refresh, status) stays in `AllergenCatalog`; widgets only render a status and call a callback.
- New SharedPreferences key: `PrefsKeys.allergenCatalog = 'allergen_catalog'` (never rename once shipped).
- A failed or empty refresh never writes the stored catalog and never writes any profile key.
- Before onboarding with nothing stored, the app still waits for the server and keeps its error screen (`ElevatedButton` "נסה שוב"; the E2E harness and ONB-07 find it by that type).
- The admin flag defaults to `false`, comes only from `ProfileService.fetchIsAdmin` through `ProfileService.resolveAdminGate`, and never delays the first screen.
- Commit footer on every commit: `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`.

## Review Focus

1. **Upgrading users have nothing stored.** Every existing install starts its first post-upgrade session with no stored catalog; offline it must open Home with the loading skeleton, then the "could not load" state, never "לא נבחרו אלרגנים". Pinned in Task 4 (`nothing stored, request fails` and `nothing stored, request never answers`).
2. **A corrupt or foreign value under `allergen_catalog`** (truncated JSON, a map instead of a list, a row without `id`) must read as "nothing stored", not crash startup. Pinned in Task 1 (`corrupt stored value reads as nothing stored`).
3. **AppShell disposed while a refresh is in flight** (logout → relaunch in E2E, hot restart) must not throw "used after being disposed". Pinned in Task 1 (`a refresh that finishes after dispose does not throw`).
4. **Two retries at once** (Home "נסה שוב" tapped twice, or Home plus the wizard) must send one request. Pinned in Task 1 (`concurrent refreshes share one request`).
5. **Logout while the list is unavailable** must land on the onboarding error screen with "נסה שוב", not on an onboarding grid with no allergens. Pinned in Task 4 (`logout with no list shows the first-start error screen`).

## File map

| File | Change | Responsibility |
|---|---|---|
| `app/lib/models/allergen.dart` | modify | add `Map<String, dynamic> toJson()` (same keys as `fromJson`) |
| `app/lib/models/allergen_catalog_status.dart` | create | `enum AllergenCatalogStatus { loading, ready, unavailable }` |
| `app/lib/core/prefs_keys.dart` | modify | add `allergenCatalog` |
| `app/lib/services/allergen_catalog.dart` | create | `AllergenFetcher`, `AllergenCatalogStore`, `AllergenCatalog` |
| `app/lib/screens/home_screen.dart` | modify | catalog loading / unavailable states in the hero card |
| `app/lib/screens/main_container.dart` | modify | status + retry pass-through, live catalog for pushed routes |
| `app/lib/main.dart` | modify | `AppShell` uses `AllergenCatalog`, background admin check, injection seams |
| `app/lib/screens/allergen_management_screen.dart` | modify | stale comment only |
| `app/integration_test/support/harness/e2e_app.dart` | modify | wait for the background catalog load after launch |
| `app/test/unit/services/allergen_catalog_test.dart` | create | unit tests |
| `app/test/unit/core/prefs_keys_test.dart` | modify | pin the new key |
| `app/test/widgets/screens/home_screen_test.dart` | modify | hero catalog states |
| `app/test/widgets/screens/main_container_live_catalog_test.dart` | create | pass-through + pushed-route refresh |
| `app/test/widgets/screens/app_shell_catalog_test.dart` | create | startup, offline, late load, admin |
| `docs/superpowers/specs/2026-05-19-stitch-screens/home-dashboard.md` | modify | describe the states |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | modify | row 1 (home-dashboard) and `allergen-management` row only |

---

### Task 1: `AllergenCatalog` service, store and status

**Files:**
- Modify: `app/lib/models/allergen.dart`
- Create: `app/lib/models/allergen_catalog_status.dart`
- Modify: `app/lib/core/prefs_keys.dart`
- Create: `app/lib/services/allergen_catalog.dart`
- Test: `app/test/unit/services/allergen_catalog_test.dart`, `app/test/unit/core/prefs_keys_test.dart`

**Interfaces (Produces):**
```dart
// models/allergen.dart
Map<String, dynamic> toJson(); // keys: id, name_he, name_en, icon_url, emoji

// models/allergen_catalog_status.dart
enum AllergenCatalogStatus {
  loading,     // no usable list yet and a load is (or is about to be) in flight
  ready,       // a list is available (stored or fresh)
  unavailable, // no list, and the last load failed or returned nothing
}

// core/prefs_keys.dart
static const String allergenCatalog = 'allergen_catalog';

// services/allergen_catalog.dart
typedef AllergenFetcher = Future<List<Allergen>> Function();

abstract final class AllergenCatalogStore {
  /// The stored catalog; empty when nothing is stored or the value is unreadable.
  static Future<List<Allergen>> load();
  /// Stores [allergens] as a JSON list under PrefsKeys.allergenCatalog.
  static Future<void> save(List<Allergen> allergens);
}

class AllergenCatalog extends ChangeNotifier {
  AllergenCatalog({required AllergenFetcher fetch});
  List<Allergen> get allergens;        // unmodifiable, [] until a list is known
  AllergenCatalogStatus get status;    // starts at loading
  bool get hasList;                    // allergens.isNotEmpty
  Object? get lastError;               // error of the last failed refresh, null after a success
  Future<void> loadStored();
  Future<void> refresh();
}
```

- [ ] **Step 1: Write the failing tests**

In `app/test/unit/core/prefs_keys_test.dart`, add to the existing key test: `expect(PrefsKeys.allergenCatalog, 'allergen_catalog');`.

Create `app/test/unit/services/allergen_catalog_test.dart`:

```dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/prefs_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/allergen_catalog_status.dart';
import 'package:app/services/allergen_catalog.dart';

const _milk = Allergen(id: 'milk', nameHe: 'חלב', nameEn: 'Milk', emoji: '🥛');
const _egg = Allergen(id: 'egg', nameHe: 'ביצים');
const _sesame = Allergen(id: 'sesame', nameHe: 'שומשום');

List<String> _ids(List<Allergen> list) => list.map((a) => a.id).toList();

Future<String?> _storedRaw() async =>
    (await SharedPreferences.getInstance()).getString(PrefsKeys.allergenCatalog);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Allergen.toJson', () {
    test('round-trips through fromJson', () {
      final back = Allergen.fromJson(_milk.toJson());
      expect(back.id, 'milk');
      expect(back.nameHe, 'חלב');
      expect(back.nameEn, 'Milk');
      expect(back.emoji, '🥛');
      expect(back.iconUrl, isNull);
    });
  });

  group('AllergenCatalogStore', () {
    test('nothing stored reads as empty', () async {
      expect(await AllergenCatalogStore.load(), isEmpty);
    });

    test('save then load keeps order and fields', () async {
      await AllergenCatalogStore.save([_milk, _egg]);
      final loaded = await AllergenCatalogStore.load();
      expect(_ids(loaded), ['milk', 'egg']);
      expect(loaded.first.nameEn, 'Milk');
    });

    test('corrupt stored value reads as nothing stored', () async {
      for (final raw in ['[{"id":', '{"id":"milk"}', '[{"name_he":"חלב"}]']) {
        SharedPreferences.setMockInitialValues({PrefsKeys.allergenCatalog: raw});
        expect(await AllergenCatalogStore.load(), isEmpty, reason: raw);
      }
    });
  });

  group('AllergenCatalog', () {
    test('starts loading with no list', () {
      final catalog = AllergenCatalog(fetch: () async => [_milk]);
      addTearDown(catalog.dispose);
      expect(catalog.status, AllergenCatalogStatus.loading);
      expect(catalog.hasList, isFalse);
    });

    test('loadStored publishes the stored list as ready', () async {
      await AllergenCatalogStore.save([_milk, _egg]);
      final catalog = AllergenCatalog(fetch: () async => [_milk]);
      addTearDown(catalog.dispose);
      var notified = 0;
      catalog.addListener(() => notified++);
      await catalog.loadStored();
      expect(_ids(catalog.allergens), ['milk', 'egg']);
      expect(catalog.status, AllergenCatalogStatus.ready);
      expect(notified, 1);
    });

    test('a successful refresh publishes and stores the new list', () async {
      final catalog = AllergenCatalog(fetch: () async => [_sesame]);
      addTearDown(catalog.dispose);
      await catalog.refresh();
      expect(_ids(catalog.allergens), ['sesame']);
      expect(catalog.status, AllergenCatalogStatus.ready);
      expect(catalog.lastError, isNull);
      expect(_ids(await AllergenCatalogStore.load()), ['sesame']);
    });

    test('a failed refresh keeps the stored list and does not write it', () async {
      await AllergenCatalogStore.save([_milk, _egg]);
      final before = await _storedRaw();
      final catalog = AllergenCatalog(fetch: () async => throw Exception('SocketException'));
      addTearDown(catalog.dispose);
      await catalog.loadStored();
      await catalog.refresh();
      expect(_ids(catalog.allergens), ['milk', 'egg']);
      expect(catalog.status, AllergenCatalogStatus.ready);
      expect(catalog.lastError, isNotNull);
      expect(await _storedRaw(), before);
    });

    test('an empty refresh keeps the stored list and does not write it', () async {
      await AllergenCatalogStore.save([_milk]);
      final before = await _storedRaw();
      final catalog = AllergenCatalog(fetch: () async => const []);
      addTearDown(catalog.dispose);
      await catalog.loadStored();
      await catalog.refresh();
      expect(_ids(catalog.allergens), ['milk']);
      expect(catalog.status, AllergenCatalogStatus.ready);
      expect(await _storedRaw(), before);
    });

    test('a failed refresh with nothing stored is unavailable', () async {
      final catalog = AllergenCatalog(fetch: () async => throw Exception('down'));
      addTearDown(catalog.dispose);
      await catalog.refresh();
      expect(catalog.status, AllergenCatalogStatus.unavailable);
      expect(catalog.hasList, isFalse);
      expect(await _storedRaw(), isNull);
    });

    test('a fetcher that throws synchronously counts as a failed refresh', () async {
      final catalog = AllergenCatalog(fetch: () => throw StateError('no Supabase'));
      addTearDown(catalog.dispose);
      await catalog.refresh();
      expect(catalog.status, AllergenCatalogStatus.unavailable);
    });

    test('a retry after unavailable goes back to loading, then ready', () async {
      var calls = 0;
      final answer = Completer<List<Allergen>>();
      final catalog = AllergenCatalog(fetch: () {
        calls++;
        return calls == 1
            ? Future<List<Allergen>>.error(Exception('down'))
            : answer.future;
      });
      addTearDown(catalog.dispose);
      await catalog.refresh();
      expect(catalog.status, AllergenCatalogStatus.unavailable);
      final retry = catalog.refresh();
      expect(catalog.status, AllergenCatalogStatus.loading);
      answer.complete([_egg]);
      await retry;
      expect(catalog.status, AllergenCatalogStatus.ready);
    });

    test('concurrent refreshes share one request', () async {
      var calls = 0;
      final answer = Completer<List<Allergen>>();
      final catalog = AllergenCatalog(fetch: () {
        calls++;
        return answer.future;
      });
      addTearDown(catalog.dispose);
      final a = catalog.refresh();
      final b = catalog.refresh();
      answer.complete([_milk]);
      await Future.wait([a, b]);
      expect(calls, 1);
    });

    test('a refresh that finishes after dispose does not throw', () async {
      final answer = Completer<List<Allergen>>();
      final catalog = AllergenCatalog(fetch: () => answer.future);
      final pending = catalog.refresh();
      catalog.dispose();
      answer.complete([_milk]);
      await expectLater(pending, completes);
    });
  });
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/services/allergen_catalog_test.dart`
Expected: compile errors (`allergen_catalog.dart`, `allergen_catalog_status.dart`, `toJson` do not exist).

- [ ] **Step 3: Implement**

- `Allergen.toJson()` returns `{'id', 'name_he', 'name_en', 'icon_url', 'emoji'}`.
- `allergen_catalog_status.dart`: the enum above, each value with a one-line doc comment (copy the comments from the Interfaces block).
- `PrefsKeys.allergenCatalog = 'allergen_catalog'` with a doc comment: "The last allergen catalog loaded from the server, as a JSON list (#692). Not user data: logout keeps it."
- `AllergenCatalogStore.load()`: read the string; `null` → `[]`; `jsonDecode` inside `try`; anything other than a `List` of maps that `Allergen.fromJson` accepts → `[]` (catch every error, `debugPrint` it). `save()` writes `jsonEncode(allergens.map((a) => a.toJson()).toList())`.
- `AllergenCatalog`:
  - private `_allergens` (`const []`), `_status = AllergenCatalogStatus.loading`, `_lastError`, `Future<void>? _inFlight`, `bool _disposed`.
  - `loadStored()`: if `hasList` return (a refresh already won); `final stored = await AllergenCatalogStore.load();` if non-empty and still `!hasList` and not disposed → set `_allergens = List.unmodifiable(stored)`, `_status = ready`, notify.
  - `refresh()`: `return _inFlight ??= _refresh().whenComplete(() => _inFlight = null);`
  - `_refresh()`: if `!hasList` set `_status = loading` and notify. `try { final fetched = await _fetch(); if (fetched.isEmpty) throw StateError('empty allergen catalog'); ... success ... } catch (e) { _lastError = e; _status = hasList ? ready : unavailable; }` then notify. On success: `_allergens = List.unmodifiable(fetched)`, `_status = ready`, `_lastError = null`, then `await AllergenCatalogStore.save(fetched)` in its own `try` (a failed write is only logged). Every assignment + notify after an `await` is skipped when `_disposed`.
  - `_notify()` helper: `if (!_disposed) notifyListeners();`
  - `dispose()`: `_disposed = true; super.dispose();`
  - Class doc: what it owns, the never-overwrite rule, and that `AppShell` owns the one instance (#692).

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/allergen_catalog_test.dart`
Expected: all pass.

Run: `env -C <repo>/app flutter test test/unit/core/prefs_keys_test.dart`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/models/allergen.dart app/lib/models/allergen_catalog_status.dart app/lib/core/prefs_keys.dart app/lib/services/allergen_catalog.dart app/test/unit/services/allergen_catalog_test.dart app/test/unit/core/prefs_keys_test.dart
```
```bash
git -C <repo> commit -m "feat(catalog): keep the last allergen catalog on the device (#692)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: Home hero card catalog states

**Files:**
- Modify: `app/lib/screens/home_screen.dart`
- Test: `app/test/widgets/screens/home_screen_test.dart`

**Interfaces:**
- Consumes: `AllergenCatalogStatus` (Task 1).
- Produces on `HomeScreen`:
  ```dart
  final AllergenCatalogStatus catalogStatus; // default AllergenCatalogStatus.ready
  final VoidCallback? onRetryCatalog;        // null hides "נסה שוב"
  @visibleForTesting static const catalogLoadingKey = ValueKey<String>('home.catalogLoading');
  @visibleForTesting static const catalogUnavailableKey = ValueKey<String>('home.catalogUnavailable');
  ```

- [ ] **Step 1: Write the failing tests**

Extend `createWidgetUnderTest` in `home_screen_test.dart` with `List<Allergen>? allergens` (default `testAllergens`), `AllergenCatalogStatus catalogStatus = AllergenCatalogStatus.ready` and `VoidCallback? onRetryCatalog`, forwarded to `HomeScreen`. Import `package:app/models/allergen_catalog_status.dart`. Add to the group:

```dart
testWidgets('selected allergens, catalog unavailable: says so and offers "נסה שוב" (#692)',
    (tester) async {
  var retries = 0;
  await tester.pumpWidget(createWidgetUnderTest(
    allergens: const [],
    catalogStatus: AllergenCatalogStatus.unavailable,
    onRetryCatalog: () => retries++,
  ));
  final card = find.byKey(HomeScreen.heroCardKey);
  expect(find.descendant(of: card, matching: find.byKey(HomeScreen.catalogUnavailableKey)),
      findsOneWidget);
  expect(find.text('לא ניתן לטעון את רשימת האלרגנים'), findsOneWidget);
  expect(find.text('האלרגנים שבחרת שמורים במכשיר ויוצגו כאן כשהחיבור יחזור.'), findsOneWidget);
  expect(find.text('הפרופיל שלך פעיל'), findsOneWidget);
  expect(find.text('לא נבחרו אלרגנים'), findsNothing);
  // Tap by text: `TextButton.icon` may build a private TextButton subclass,
  // which `find.widgetWithText(TextButton, …)` (exact type) does not match.
  await tester.tap(find.text('נסה שוב'));
  expect(retries, 1);
});

testWidgets('without a retry callback the unavailable state has no button (#692)',
    (tester) async {
  await tester.pumpWidget(createWidgetUnderTest(
    allergens: const [],
    catalogStatus: AllergenCatalogStatus.unavailable,
  ));
  expect(find.byKey(HomeScreen.catalogUnavailableKey), findsOneWidget);
  expect(find.text('נסה שוב'), findsNothing);
});

testWidgets('selected allergens, catalog loading: chip skeleton, never "לא נבחרו אלרגנים" (#692)',
    (tester) async {
  await tester.pumpWidget(createWidgetUnderTest(
    allergens: const [],
    catalogStatus: AllergenCatalogStatus.loading,
  ));
  expect(find.byKey(HomeScreen.catalogLoadingKey), findsOneWidget);
  expect(find.text('הפרופיל שלך פעיל'), findsOneWidget);
  expect(find.text('לא נבחרו אלרגנים'), findsNothing);
  expect(find.byKey(HomeScreen.catalogUnavailableKey), findsNothing);
});

testWidgets('nothing selected reads "לא נבחרו אלרגנים" even when the catalog is unavailable (#692)',
    (tester) async {
  await tester.pumpWidget(createWidgetUnderTest(
    profile: testProfile.copyWith(selectedAllergenIds: <String>{}),
    allergens: const [],
    catalogStatus: AllergenCatalogStatus.unavailable,
  ));
  expect(find.text('לא נבחרו אלרגנים'), findsOneWidget);
  expect(find.byKey(HomeScreen.catalogUnavailableKey), findsNothing);
});

testWidgets('selected ids missing from a loaded catalog do not read as nothing selected (#692)',
    (tester) async {
  await tester.pumpWidget(createWidgetUnderTest(
    profile: testProfile.copyWith(selectedAllergenIds: {'missing'}),
  ));
  expect(find.text('לא נבחרו אלרגנים'), findsNothing);
  expect(find.byKey(HomeScreen.catalogUnavailableKey), findsOneWidget);
});
```

The existing tests (default `ready`, sample catalog) must keep passing unchanged.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/home_screen_test.dart`
Expected: compile errors (`catalogStatus`, `onRetryCatalog`, the keys).

- [ ] **Step 3: Implement**

In `_buildSafetyStatusContent`, after the status row and its `AppSpacing.md` gap:
- `selectedAllergenIds.isEmpty` → the existing "לא נבחרו אלרגנים" text (unchanged).
- else `selected` (catalog-resolved) non-empty → the existing count label + chips (unchanged).
- else (ids selected, none resolved): `catalogStatus == loading` → `const _CatalogChipsSkeleton(key: HomeScreen.catalogLoadingKey)`; otherwise → `_CatalogUnavailable(key: HomeScreen.catalogUnavailableKey, onRetry: widget.onRetryCatalog)`.

New private widgets at the bottom of `home_screen.dart`, both `const` constructors:
- `_CatalogChipsSkeleton`: `Column(start)` with `SkeletonBox(width: 140, height: 14)`, `SizedBox(height: AppSpacing.sm)`, a `Row` of three `SkeletonBox(width: 64, height: 28, borderRadius: 14)` with `AppSpacing.sm` gaps (same boxes as the bottom part of `_SafetyStatusSkeleton`).
- `_CatalogUnavailable({super.key, this.onRetry})`: `Column(start)`:
  - `Row`: `Icon(Icons.cloud_off, size: 20, color: colorScheme.onSurfaceVariant)`, `SizedBox(width: AppSpacing.sm)`, `Flexible(Text('לא ניתן לטעון את רשימת האלרגנים', style: AppTypography.labelBold.copyWith(color: colorScheme.onSurface)))`.
  - `SizedBox(height: AppSpacing.xs)`, `Text('האלרגנים שבחרת שמורים במכשיר ויוצגו כאן כשהחיבור יחזור.', style: AppTypography.bodyMd.copyWith(color: colorScheme.onSurfaceVariant))`.
  - if `onRetry != null`: `SizedBox(height: AppSpacing.sm)`, `TextButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('נסה שוב'))`. Use `TextButton`, not `ElevatedButton`: the E2E harness treats an `ElevatedButton` "נסה שוב" as the startup error screen.
- Doc comments on both fields and widgets cite `home-dashboard.md §2 "Hero card"` and #692.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/widgets/screens/home_screen_test.dart`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/screens/home_screen.dart app/test/widgets/screens/home_screen_test.dart
```
```bash
git -C <repo> commit -m "feat(home): say when the allergen list could not be loaded, with a retry (#692)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 3: `MainContainer` passes the status on and keeps pushed routes current

**Files:**
- Modify: `app/lib/screens/main_container.dart`
- Test: `app/test/widgets/screens/main_container_live_catalog_test.dart` (create)

**Interfaces:**
- Consumes: `AllergenCatalogStatus` (Task 1), `HomeScreen.catalogStatus` / `onRetryCatalog` (Task 2), the existing `AddProductWizard.onRetryCatalog`.
- Produces on `MainContainer` (both optional, so every existing test still compiles):
  ```dart
  final AllergenCatalogStatus allergenCatalogStatus; // default AllergenCatalogStatus.ready
  final VoidCallback? onRetryAllergens;               // reloads the catalog (AppShell)
  ```

- [ ] **Step 1: Write the failing tests**

Create `app/test/widgets/screens/main_container_live_catalog_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/models/allergen.dart';
import 'package:app/models/allergen_catalog_status.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/screens/home_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/widgets/brand_app_bar.dart';
import '../../helpers/test_fixtures.dart';

// Never pumpAndSettle here: the Scan tab's laser animation repeats forever.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const _profile = UserProfile(hasCompletedOnboarding: true, selectedAllergenIds: {'1'});

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<StateSetter> pumpHost(
    WidgetTester tester, {
    required List<Allergen> Function() allergens,
    AllergenCatalogStatus status = AllergenCatalogStatus.ready,
    VoidCallback? onRetry,
  }) async {
    await tester.binding.setSurfaceSize(const Size(440, 950));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late StateSetter setHost;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(builder: (context, setState) {
        setHost = setState;
        return MainContainer(
          userProfile: _profile,
          allergens: allergens(),
          allergenCatalogStatus: status,
          onRetryAllergens: onRetry,
          onProfileUpdated: (_) {},
          loadBrandNames: () async => const ['תנובה'],
        );
      }),
    ));
    await _frames(tester);
    return setHost;
  }

  testWidgets('Home gets the catalog status and the retry callback (#692)', (tester) async {
    var retries = 0;
    await pumpHost(tester,
        allergens: () => const [],
        status: AllergenCatalogStatus.unavailable,
        onRetry: () => retries++);
    final home = tester.widget<HomeScreen>(find.byType(HomeScreen));
    expect(home.catalogStatus, AllergenCatalogStatus.unavailable);
    home.onRetryCatalog!();
    expect(retries, 1);
  });

  testWidgets('a catalog that loads while Settings is open reaches it (#692)', (tester) async {
    var allergens = const <Allergen>[];
    final setHost = await pumpHost(tester, allergens: () => allergens);
    tester.widget<BrandAppBar>(find.byType(BrandAppBar).first).onProfilePressed!();
    await _frames(tester);
    expect(tester.widget<SettingsScreen>(find.byType(SettingsScreen)).allergens, isEmpty);

    setHost(() => allergens = TestFixtures.sampleAllergens);
    await _frames(tester);

    final settings = tester.widget<SettingsScreen>(find.byType(SettingsScreen));
    expect(settings.allergens, hasLength(5));
    // The profile the route was opened with is kept (no reset of its edits).
    expect(settings.userProfile, same(_profile));
  });

  testWidgets('the add-product wizard can retry the catalog and gets it when it loads (#692)',
      (tester) async {
    var retries = 0;
    var allergens = const <Allergen>[];
    final setHost = await pumpHost(tester,
        allergens: () => allergens, onRetry: () => retries++);
    tester
        .widget<CommunityScreen>(find.byType(CommunityScreen, skipOffstage: false))
        .onAddProductTap!();
    await _frames(tester);

    final wizard = tester.widget<AddProductWizard>(find.byType(AddProductWizard));
    expect(wizard.allergens, isEmpty);
    wizard.onRetryCatalog!();
    expect(retries, 1);

    setHost(() => allergens = TestFixtures.sampleAllergens);
    await _frames(tester);
    expect(tester.widget<AddProductWizard>(find.byType(AddProductWizard)).allergens,
        hasLength(5));
  });
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/main_container_live_catalog_test.dart`
Expected: compile errors (`allergenCatalogStatus`, `onRetryAllergens`).

- [ ] **Step 3: Implement**

- Add the two fields to `MainContainer` (doc: "Status of [allergens] from `AppShell`'s `AllergenCatalog` (#692)" / "Reloads the catalog; Home's and the wizard's 'נסה שוב'. Null hides those buttons").
- `HomeScreen(...)` in `build`: `catalogStatus: widget.allergenCatalogStatus, onRetryCatalog: widget.onRetryAllergens`.
- `MainContainerState`:
  - `late final ValueNotifier<List<Allergen>> _liveAllergens;` created in `initState` from `widget.allergens`; disposed in a new `dispose()` override (call `super.dispose()` last).
  - In `didUpdateWidget`, when `!identical(oldWidget.allergens, widget.allergens)`, publish after the frame. Pushed routes are not below `MainContainer`, so marking them dirty during its build asserts:
    ```dart
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _liveAllergens.value = widget.allergens;
    });
    ```
  - In `_pushUserDestination`, the `profile` and `savedProducts` cases: read every other constructor argument into locals first (so a later rebuild of the route keeps the values it was opened with, as today), then build the screen inside `ValueListenableBuilder<List<Allergen>>(valueListenable: _liveAllergens, builder: (_, allergens, _) => SettingsScreen(allergens: allergens, …))` (same for `SavedProductsScreen`).
  - In `_navigateToAddProduct`, wrap `AddProductWizard` the same way (`profile`, `brands`, `initialBarcode`, `origin` captured as locals before `Navigator.push`), and pass `onRetryCatalog: widget.onRetryAllergens` (captured too).
  - Doc comment on `_liveAllergens` explaining which routes read it and why (#692).

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/widgets/screens/main_container_live_catalog_test.dart`
Expected: all pass.

Run: `env -C <repo>/app flutter test test/widgets/screens/`
Expected: all pass (existing `MainContainer` tests unchanged).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/screens/main_container.dart app/test/widgets/screens/main_container_live_catalog_test.dart
```
```bash
git -C <repo> commit -m "feat(shell): a late allergen list reaches open screens and the wizard can retry it (#692)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 4: `AppShell` opens at once, refreshes in the background

**Files:**
- Modify: `app/lib/main.dart` (`AppShell` only; `main()` and `MyApp` unchanged)
- Modify: `app/lib/screens/allergen_management_screen.dart` (comment at the `body:` line only)
- Test: `app/test/widgets/screens/app_shell_catalog_test.dart` (create)

**Interfaces:**
- Consumes: `AllergenCatalog`, `AllergenFetcher`, `AllergenCatalogStatus` (Task 1); `MainContainer.allergenCatalogStatus` / `onRetryAllergens` (Task 3); existing `AdminCheck` and `ProfileService.resolveAdminGate` (`app/lib/services/profile_service.dart`).
- Produces on `AppShell` (optional; `MyApp` passes neither):
  ```dart
  final AllergenFetcher? fetchAllergens; // null → AllergenService(Supabase.instance.client).fetchAllergens()
  final AdminCheck? fetchIsAdmin;        // null → ProfileService(Supabase.instance.client).fetchIsAdmin()
  ```

- [ ] **Step 1: Write the failing tests**

Create `app/test/widgets/screens/app_shell_catalog_test.dart`:

```dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/prefs_keys.dart';
import 'package:app/main.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/home_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/onboarding_screen.dart';
import 'package:app/services/allergen_catalog.dart';
import 'package:app/services/profile_service.dart';
import '../../helpers/test_fixtures.dart';

// Never pumpAndSettle: MainContainer's Scan tab laser repeats forever.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

final _storedJson =
    jsonEncode(TestFixtures.sampleAllergens.map((a) => a.toJson()).toList());

void _seed({bool onboarded = true, bool stored = false}) =>
    SharedPreferences.setMockInitialValues({
      if (onboarded) PrefsKeys.selectedAllergenIds: ['1', '2'],
      if (onboarded) PrefsKeys.hasCompletedOnboarding: true,
      if (stored) PrefsKeys.allergenCatalog: _storedJson,
    });

Future<List<Allergen>> _never() => Completer<List<Allergen>>().future;
Future<List<Allergen>> _fails() async => throw Exception('SocketException: offline');

Future<void> _pumpShell(WidgetTester tester,
    {required AllergenFetcher fetch, AdminCheck? isAdmin}) async {
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    home: AppShell(
      onThemeModeChanged: (_) {},
      fetchAllergens: fetch,
      fetchIsAdmin: isAdmin ?? () async => false,
    ),
  ));
  await _frames(tester);
}

UserProfile _shellProfile(WidgetTester tester) =>
    tester.widget<MainContainer>(find.byType(MainContainer)).userProfile;

void main() {
  group('returning user (#692)', () {
    testWidgets('stored list, request never answers: Home opens with the saved allergens',
        (tester) async {
      _seed(stored: true);
      await _pumpShell(tester, fetch: _never);
      expect(find.byType(MainContainer), findsOneWidget);
      expect(find.text('גלוטן'), findsOneWidget);
      expect(find.text('חלב'), findsOneWidget);
      expect(find.text('לא נבחרו אלרגנים'), findsNothing);
    });

    testWidgets('nothing stored, request never answers: Home opens at once without "לא נבחרו אלרגנים"',
        (tester) async {
      _seed();
      await _pumpShell(tester, fetch: _never);
      expect(find.byType(MainContainer), findsOneWidget);
      expect(find.byKey(HomeScreen.catalogLoadingKey), findsOneWidget);
      expect(find.text('לא נבחרו אלרגנים'), findsNothing);
    });

    testWidgets('a late load reaches Home and is stored', (tester) async {
      _seed();
      final answer = Completer<List<Allergen>>();
      await _pumpShell(tester, fetch: () => answer.future);
      answer.complete(TestFixtures.sampleAllergens);
      await _frames(tester);
      expect(find.text('גלוטן'), findsOneWidget);
      expect(find.byKey(HomeScreen.catalogLoadingKey), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PrefsKeys.allergenCatalog), isNotNull);
    });

    testWidgets('nothing stored, request fails: Home says so and "נסה שוב" recovers',
        (tester) async {
      _seed();
      var calls = 0;
      await _pumpShell(tester, fetch: () async {
        calls++;
        if (calls == 1) throw Exception('SocketException: offline');
        return TestFixtures.sampleAllergens;
      });
      expect(find.text('לא ניתן לטעון את רשימת האלרגנים'), findsOneWidget);
      expect(find.text('לא נבחרו אלרגנים'), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'נסה שוב'), findsNothing);
      await tester.tap(find.text('נסה שוב'));
      await _frames(tester);
      expect(calls, 2);
      expect(find.text('גלוטן'), findsOneWidget);
    });

    testWidgets('a failed refresh keeps the stored list and the saved profile', (tester) async {
      _seed(stored: true);
      await _pumpShell(tester, fetch: _fails);
      expect(find.text('גלוטן'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PrefsKeys.allergenCatalog), _storedJson);
      expect(prefs.getStringList(PrefsKeys.selectedAllergenIds), ['1', '2']);
      expect(prefs.getBool(PrefsKeys.hasCompletedOnboarding), isTrue);
    });

    testWidgets('an empty refresh keeps the stored list', (tester) async {
      _seed(stored: true);
      await _pumpShell(tester, fetch: () async => const []);
      expect(find.text('גלוטן'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PrefsKeys.allergenCatalog), _storedJson);
    });

    testWidgets('logout with no list shows the first-start error screen', (tester) async {
      _seed();
      await _pumpShell(tester, fetch: _fails);
      tester
          .widget<MainContainer>(find.byType(MainContainer))
          .onProfileUpdated(const UserProfile());
      await _frames(tester);
      expect(find.widgetWithText(ElevatedButton, 'נסה שוב'), findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing);
    });
  });

  group('first start (#692)', () {
    testWidgets('waits for the server and keeps its error screen, which recovers',
        (tester) async {
      _seed(onboarded: false);
      var calls = 0;
      await _pumpShell(tester, fetch: () async {
        calls++;
        if (calls == 1) throw Exception('SocketException: offline');
        return TestFixtures.sampleAllergens;
      });
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.text('אין חיבור לאינטרנט'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'נסה שוב'));
      await _frames(tester);
      expect(find.byType(OnboardingScreen), findsOneWidget);
    });

    testWidgets('a request that never answers keeps the spinner', (tester) async {
      _seed(onboarded: false);
      await _pumpShell(tester, fetch: _never);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(MainContainer), findsNothing);
    });
  });

  group('admin check (#692)', () {
    testWidgets('never answering: the first screen opens, not admin', (tester) async {
      _seed(stored: true);
      await _pumpShell(tester,
          fetch: _never, isAdmin: () => Completer<bool>().future);
      expect(find.byType(MainContainer), findsOneWidget);
      expect(_shellProfile(tester).isAdmin, isFalse);
    });

    testWidgets('a failing check defaults to not admin', (tester) async {
      _seed(stored: true);
      await _pumpShell(tester,
          fetch: _never, isAdmin: () async => throw Exception('rls'));
      expect(_shellProfile(tester).isAdmin, isFalse);
    });

    testWidgets('a late answer applies and survives a profile update from a screen',
        (tester) async {
      _seed(stored: true);
      final admin = Completer<bool>();
      await _pumpShell(tester, fetch: _never, isAdmin: () => admin.future);
      admin.complete(true);
      await _frames(tester);
      expect(_shellProfile(tester).isAdmin, isTrue);

      tester.widget<MainContainer>(find.byType(MainContainer)).onProfileUpdated(
          TestFixtures.sampleProfile.copyWith(displayName: 'דניאל'));
      await _frames(tester);
      expect(_shellProfile(tester).isAdmin, isTrue);
      expect(_shellProfile(tester).displayName, 'דניאל');
    });
  });
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/app_shell_catalog_test.dart`
Expected: compile errors (`fetchAllergens`, `fetchIsAdmin` are not `AppShell` parameters).

- [ ] **Step 3: Implement `AppShell`**

- Add the two constructor fields (doc: "Injected for tests; null uses … on the Supabase client. `Supabase.instance` asserts when uninitialised; that throw lands in the catalog's failure path").
- `_AppShellState` state: `UserProfile _profile = const UserProfile()`, `bool _isReadingProfile = true`, `bool _isAdmin = false`, `late final AllergenCatalog _catalog` (created in `initState` with `widget.fetchAllergens ?? _liveFetchAllergens`). Remove `_allergens`, `_isLoading`, `_allergenLoadError`.
- `static Future<List<Allergen>> _liveFetchAllergens() => AllergenService(Supabase.instance.client).fetchAllergens();` and `static Future<bool> _liveFetchIsAdmin() => ProfileService(Supabase.instance.client).fetchIsAdmin();`.
- `initState`: create `_catalog`, `addListener(_onCatalogChanged)` (`if (mounted) setState(() {})`), then `_start()`.
- `dispose`: remove the listener, `_catalog.dispose()`, `super.dispose()`.
- `_start()` (replaces `_loadProfileAndAllergens`):
  1. `final profile = await _readProfile();` — the existing SharedPreferences reads, moved into `Future<UserProfile> _readProfile()`, with `isAdmin` left `false`.
  2. `await _catalog.loadStored();`
  3. `if (!mounted) return; setState(() { _profile = profile; _isReadingProfile = false; });`
  4. `unawaited(_catalog.refresh()); unawaited(_checkAdmin());` — neither awaited, so nothing network-bound delays the first screen.
- `_checkAdmin()`: `final isAdmin = await ProfileService.resolveAdminGate(widget.fetchIsAdmin ?? _liveFetchIsAdmin);` then, if mounted, `setState(() { _isAdmin = isAdmin; _profile = _profile.copyWith(isAdmin: isAdmin); })`.
- `_onProfileUpdated(profile)`: first `final applied = profile.hasCompletedOnboarding ? profile.copyWith(isAdmin: _isAdmin) : profile;`, then `setState(() => _profile = applied)` and persist exactly as today (persisting reads the same fields; `isAdmin` is never persisted). Comment: a screen may hold a profile copied before the admin answer arrived, so the server-sourced flag is re-applied here; a logged-out profile stays non-admin until onboarding completes.
- `build`:
  1. `_isReadingProfile` → the existing spinner.
  2. `!_profile.hasCompletedOnboarding && !_catalog.hasList` → `_catalog.status == AllergenCatalogStatus.unavailable ? _buildErrorScreen('${_catalog.lastError}') : spinner` (first start still needs the server).
  3. `!_profile.hasCompletedOnboarding` → `OnboardingScreen(allergens: _catalog.allergens, …)`.
  4. else `MainContainer(…, allergens: _catalog.allergens, allergenCatalogStatus: _catalog.status, onRetryAllergens: _retryCatalog, …)`.
  Extract the spinner into one `static const Widget _spinner` (the existing `Directionality` + `Scaffold` + `CircularProgressIndicator`).
- `_retryCatalog()` → `unawaited(_catalog.refresh());`. The error screen's `ElevatedButton.onPressed` calls `_retryCatalog` (the catalog flips to `loading`, which shows the spinner through rule 2). The error screen's copy and network sniffing stay as they are.
- Imports: add `dart:async`, `services/allergen_catalog.dart`, `models/allergen_catalog_status.dart`; keep `allergen_service.dart` and `profile_service.dart`.
- In `allergen_management_screen.dart`, replace the comment above `body:` ("…see main.dart — a post-onboarding load error is swallowed…") with: "An empty injected catalog means no list was ever loaded on this device and the last load failed (#692: `AppShell` keeps the last loaded list). Render an explicit error state instead of a blank grid (issue #256)."

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/widgets/screens/app_shell_catalog_test.dart`
Expected: all pass.

Run: `env -C <repo>/app flutter test test/widgets/app_services_wiring_test.dart test/widgets/max_content_width_test.dart`
Expected: all pass (they mount `MyApp()` without Supabase; the catalog load fails into the first-start error screen, as before).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/main.dart app/lib/screens/allergen_management_screen.dart app/test/widgets/screens/app_shell_catalog_test.dart
```
```bash
git -C <repo> commit -m "fix(safety): open at once with the saved allergen list and refresh it in the background (#692)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 5: E2E harness wait and spec docs (A6)

**Files:**
- Modify: `app/integration_test/support/harness/e2e_app.dart`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/home-dashboard.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (two rows only)

- [ ] **Step 1: E2E harness**

E2E personas clear SharedPreferences, so every launch starts with nothing stored and the catalog now arrives after `MainContainer` is shown. In `E2eApp._mount`, right after the existing `pumpUntil(... 'app shell to finish loading')` and before `settle(tester)`, add:

```dart
// The catalog loads in the background after onboarding (#692): wait until
// Home no longer shows its chip skeleton.
await pumpUntilGone(tester, find.byKey(HomeScreen.catalogLoadingKey));
```

and `import 'package:app/screens/home_screen.dart';`.

Run: `env -C <repo>/app flutter analyze integration_test`
Expected: `No issues found!`

- [ ] **Step 2: `home-dashboard.md`**

- §2 "Hero card": after the "Allergen chip `Wrap`" bullet, add a bullet **Catalog states (#692)**: the chips come from the allergen catalog, which `AppShell` keeps on the device (SharedPreferences `allergen_catalog`, the last list that loaded) and refreshes in the background on every start; a failed or empty refresh keeps the stored list. When allergens are selected but none resolves: while the load is in flight a chip skeleton (`HomeScreen.catalogLoadingKey`) replaces the count label and chips; otherwise `cloud_off` (20, `onSurfaceVariant`) + "לא ניתן לטעון את רשימת האלרגנים" (`AppTypography.labelBold`, `onSurface`), "האלרגנים שבחרת שמורים במכשיר ויוצגו כאן כשהחיבור יחזור." (`AppTypography.bodyMd`, `onSurfaceVariant`) and a `TextButton.icon` (`refresh`) "נסה שוב" that reloads the list. The status row stays. "לא נבחרו אלרגנים" only when nothing is selected. No Stitch art for these states.
- §5 table: add rows `| Catalog loading | Allergens selected, no list stored yet, load in flight | Chip skeleton under the status row in the hero card |` and `| Catalog unavailable | Allergens selected, no list stored, load failed | "לא ניתן לטעון את רשימת האלרגנים" + "נסה שוב" in the hero card; a later load replaces it without a restart |`.
- §6 "Inputs from `AppShell`": add `AllergenCatalogStatus catalogStatus` (from `AllergenCatalog`) and `VoidCallback? onRetryCatalog` (reloads the catalog).

- [ ] **Step 3: `index.md` (A6)**

Change only these two cells; the other rows are edited by open PRs.
- Row 1 (`home-dashboard`) V-Spec cell: replace `HD8 not re-checked)` with `HD8 not re-checked; 2026-12-25 #692: the catalog is kept on the device and refreshed in the background, so Home shows the saved allergens offline; with allergens selected and no list stored the hero card shows a chip skeleton while loading, then "לא ניתן לטעון את רשימת האלרגנים" + "נסה שוב" (§2 "Catalog states", §5), never "לא נבחרו אלרגנים"; no golden change)`.
- `allergen-management` row V-Art cell: replace `AppShell's retry screen still surface real failures)` with `AppShell's retry screen still surface real failures; #692: AppShell keeps the last loaded catalog on the device and refreshes it in the background, so this screen gets the list offline, and a list that loads while Settings is open is used the next time "נהל אלרגיות" opens, without a restart)`.

- [ ] **Step 4: Path check**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/integration_test/support/harness/e2e_app.dart docs/superpowers/specs/2026-05-19-stitch-screens/home-dashboard.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
```
```bash
git -C <repo> commit -m "docs(home): describe the offline allergen-list states (#692)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 6: Full verification

- [ ] **Step 1:** Run `env -C <repo>/app flutter pub get` — expected: exits 0.
- [ ] **Step 2:** Run `env -C <repo>/app flutter analyze lib test` — expected: `No issues found!`. Fix any finding in the files this plan touches and commit the fix.
- [ ] **Step 3:** Run `env -C <repo>/app flutter test` — expected: all tests pass. Goldens are not expected to change (the default Home state is unchanged). If only `golden`-tagged tests fail, run `env -C <repo>/app flutter test --exclude-tags golden` (must pass) and check the same golden tests fail on `master` before treating them as environment drift (the baselines need Linux + Flutter 3.47.7); never regenerate goldens for this change.
- [ ] **Step 4:** Record the analyze summary and the test pass count for the PR body.

### Task 7: Drift check (A7)

- [ ] **Step 1:** Run `git -C <repo> fetch origin`.
- [ ] **Step 2:** Run `git -C <repo> log origin/master..HEAD --oneline` — expected: only this branch's commits (the plan commit and Tasks 1–5). Any commit you did not make → stop, release the claim (A9 step 2) and return `STOPPED foreign commits on branch`.

### Task 8: Push and PR (A8)

- [ ] **Step 1:** Run `git -C <repo> push -u origin agent/issue-692-offline-allergen-catalog`.
- [ ] **Step 2:** Open the PR with `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-692-offline-allergen-catalog --title "fix(safety): open at once with the saved allergen list, offline too (#692)" --body-file <file>`, the body file written to the session scratchpad, containing:
  - `Closes #692`
  - Summary: `AllergenCatalog` keeps the last loaded list on the device (`allergen_catalog`), `AppShell` opens after onboarding without waiting and refreshes in the background; a failed or empty refresh never replaces the stored list or touches the profile; Home shows saved allergens offline, a chip skeleton while loading and "לא ניתן לטעון את רשימת האלרגנים" + "נסה שוב" when nothing is stored; late loads reach Home, Settings → "נהל אלרגיות", product pages, saved products and the add-product wizard (which can now retry) without a restart; first start before onboarding still waits for the server with its error screen; the admin check runs in the background and defaults to not admin; E2E harness waits for the background load; `home-dashboard.md` and `index.md` updated. No golden changes.
  - Test plan: the `flutter analyze lib test` result and the `flutter test` count from Task 6; the new test files.
  - Known overlap: PR #672 edits the same `SettingsScreen(...)` call in `MainContainer._pushUserDestination` (adds `account:`), so whichever merges second resolves a small conflict.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`

### Task 9: Close out (A9)

- [ ] **Step 1:** `gh issue comment 692 --repo Maortz/allergy-detector --body "Implementation in <PR URL>: the allergen list is kept on the device and refreshed in the background; Home shows saved allergens offline, and a retry state when nothing is stored."`
- [ ] **Step 2:** `gh issue edit 692 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **Step 3:** `git -C <repo> checkout master` so the working tree is left clean.

## Risks

- **PR #672 (email sign-in, unmerged):** changes `app/lib/screens/main_container.dart` in the same `DrawerDestination.profile` case (adds `account: _account` to `SettingsScreen(...)`), plus the logout handlers and imports, and `settings_screen.dart`. Expect a textual conflict in `_pushUserDestination`; do not depend on its code.
- **PR #691 (camera on Scan tab):** adds `isActive:` to the `SearchScanScreen(...)` call in `MainContainer.build`, a few lines from the `HomeScreen(...)` arguments this plan adds; a conflict is unlikely but possible.
- **`index.md`:** PRs #694, #691, #690, #685 and #672 edit other rows (search-scan, add-product step 1, onboarding, community-review, settings-profile). This plan edits only row 1 and the `allergen-management` row, so no row overlaps.
- **No `ux_guidelines_test.dart`, `ux_known_issues.dart`, DD number or golden image changes.**
- **E2E** (nightly, needs the local Supabase stack) is not run by this plan; the harness change is checked by `flutter analyze integration_test` only. Personas with no selected allergens never show the chip skeleton, so for them `_mount` does not wait for the catalog; the local stack answers in milliseconds, so later steps see the list.
- **An already-open "נהל אלרגיות"** keeps the list it was opened with; the next open gets the new one (Settings itself is refreshed). Accepted under "without a restart".
- **`AllergenService` retries** (3 × 15 s) still apply to the background load, so with a hanging connection the Home skeleton lasts up to ~46 s before the retry state; the rest of the app is usable meanwhile.
