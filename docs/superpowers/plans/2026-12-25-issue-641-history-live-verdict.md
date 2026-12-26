# Issue #641: Recent scans and history show the verdict for the current profile and newest data — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Execute inline, task by task, in this session; do NOT spawn sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking. Run every shell command as its own tool call (never `&&`/`;` chaining). `<repo>` is the repository root: substitute your checkout path when running a command, but keep writing `<repo>` in anything you commit or publish.

**Goal:** Scan history, the home "פעילות אחרונה" feed and the Scan tab's "נסרק לאחרונה" row always show the verdict for the current profile and the newest product data the app has, never a verdict frozen at scan time.

**Architecture:** `ScanHistoryEntry` stops storing a verdict. It stores the product snapshot the verdict needs (allergens with severity, `verified`), and every surface asks `entry.statusFor(profile)`, which builds a `Product` and delegates to `UserProfile.statusFor` (the only place that decides a verdict, #640). Entries saved by older versions have no allergen data, so they read as an unverified product with no allergens: grey "לא נבדק". Online, `ScanHistoryService.refresh` re-fetches every entry in one request (`ProductService.getByIds`, allergens embedded) and rewrites the snapshots; offline it changes nothing. `MainContainer` refreshes once after its first local load; `ScanHistoryScreen` refreshes when opened.

**Tech Stack:** Flutter / Dart 3.11, `supabase_flutter` (postgrest 2.9.1, `inFilter`), `shared_preferences`, `flutter_test`, `package:http` fake client for PostgREST.

**Spec:** GitHub issue #641 (`gh issue view 641 --repo Maortz/allergy-detector`). Builds on #640 (PR #668, merged): `AllergenStatus.unchecked`, `Product.verified`, `UserProfile.verdictFor`. Tracker row: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`, §5 row `| ScanHistoryScreen |`.

**Branch:** `agent/issue-641-history-live-verdict` (already created from up-to-date `master`, A3 done; this plan is its first commit). Execution starts at Task 1.

## Global Constraints

- Acceptance criteria (verbatim from #641):
  - After a profile change, all three surfaces show the new verdict without a new scan
  - When online, entries are refreshed from the server, in one batched request and not one request per entry; a product that lost its check stops being green
  - When offline, the verdict is recomputed from the allergens saved with the entry
  - Entries saved by older versions, which have no allergen data, show the unchecked grey state until refreshed, never green
  - The home feed's filter uses the recomputed verdict
  - Unit tests for each case above and a widget test for the profile change
- Out of scope: syncing history to the server. No schema change, no new UI, no copy change.
- `UserProfile.verdictFor` stays the only place that decides a verdict; `ScanHistoryEntry` must not contain its own allergen-matching logic.
- Business logic stays out of widgets: snapshot/verdict in `ScanHistoryEntry`, persistence and refresh in `ScanHistoryService`, the query in `ProductService`. Widgets only call them.
- Keep `ScanHistoryService.record(Product product, UserProfile profile, {DateTime? now})` with this exact signature: open PR #669 rewrites the Scan-tab call site and must still compile after either PR merges. `profile` is no longer used to store anything; say so in its doc comment.
- Keep `MainContainerState._loadScanHistory` (name, `Future<void> Function()`, local-only) and the `recentScans: _recentScans, onScanRecorded: _loadScanHistory,` lines unchanged: #669 adds lines right after them.
- RTL only; no LTR tests. Theme tokens only; no new colours or sizes.
- `flutter`/`dart` commands run in `<repo>/app` (`env -C <repo>/app ...`). Never `pumpAndSettle` while the Scan tab (`SearchScanScreen`) is in the tree (perpetual laser animation): `MainContainer` tests pump in a loop.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- No absolute local paths in anything committed or published; `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` must print nothing.

## Review Focus

1. **Corrupt allergen data must not turn green.** A stored entry whose `allergens` field is not a list (hand-edited or truncated prefs) but whose `verified` is `true` must read as unchecked, not safe. Test: Task 1 `a malformed allergens field reads as unchecked, never safe`.
2. **A scan recorded while a refresh is in flight must not be lost.** `refresh` re-reads storage after the fetch and merges, instead of saving the list it read before. Test: Task 3 `a scan recorded during the fetch survives the refresh`.
3. **One malformed id must not sink the whole batch.** `products.id` is a uuid; the E2E HIS-02 seed records ids like `e2e-his02-01`, and a single non-uuid in a PostgREST `in` filter fails the entire request (22P02). `getByIds` skips non-uuid ids. Test: Task 2 `skips ids that are not uuids`.
4. **Offline must not blank or wipe history.** A thrown fetch returns `null`, leaves storage untouched, and the surfaces keep the saved-allergen verdict. Tests: Task 3 `offline: returns null and keeps the stored entries` and the `MainContainer` offline widget test.
5. **A product the server no longer returns (deleted, hidden by RLS) keeps its entry** rather than vanishing from history. Test: Task 3 `an entry whose product the server did not return is kept`.

Design decision for the reviewer (follows the AC literally): a legacy entry that stored `status: 'avoid'` also reads as grey unchecked until refreshed. Its stored verdict was computed against an old profile and may be wrong in either direction; the AC asks for unchecked, never green. Pinned by Task 1 `an entry saved before #641 reads as unchecked for every profile`.

## Shared hotspot files / risks

Open PRs checked 2026-12-25 (#686, #685, #684, #683, #672, #669, #396):

- `app/lib/screens/main_container.dart`: #669 (imports at line 5, `_navigateToAddProduct` ~489-520, adds `onAddProduct:` after `onScanRecorded: _loadScanHistory,` ~613) and #672 (imports after `user_profile.dart`, `this.account` after `this.onProfileUpdated` in the constructor, `_account` after `_reviewController` ~141, `account: _account,` after `onThemeModeChanged: widget.onThemeModeChanged,` ~343). This plan's edits are placed to avoid those lines: the new import goes right after `import '../services/scan_history_service.dart';`, the new constructor parameter after `this.loadBrandNames,`, the new state field right after `List<ScanHistoryEntry>? _scanHistory;`, and the `ScanHistoryScreen` push line (two lines below #672's insertion). Expect at most a trivial rebase conflict.
- `app/lib/screens/search_scan_screen.dart`: #669 rewrites the `ScanHistoryService.record` call. This plan does not touch the file.
- `app/test/widgets/screens/search_scan_screen_test.dart`: #669 changes from line ~684 on. This plan changes line 672 only.
- `app/test/widgets/screens/tier3_user_destinations_test.dart`: #686 adds an import after `package:app/models/product.dart` and a HelpCenter test. This plan adds its `user_profile.dart` import after `import 'package:app/screens/weekly_tip_screen.dart';` (no ordering lint) and edits line 29 only.
- `app/test/a11y/ux_guidelines_test.dart`: #672 adds settings/sign-in entries around line 240. This plan edits the `scan-history` entry (line 362) only; no skip list changes.
- `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: #669 edits rows 2 and 10, #686 the HelpCenterScreen row, #685/#672 other rows. Edit only the `ScanHistoryScreen` row (not the home or search-scan rows, which sit next to #669's row).
- Goldens: no image should change (the recomputed verdict equals the stored one for the golden fixtures, which are recorded against the same `GoldenFixtures.activeUser`). Do NOT run `--update-goldens`. No `DD-<n>` is added.

---

### Task 1: The verdict is computed for the current profile from a saved product snapshot

Covers AC 1, 3, 4, 5 and the profile-change widget test.

**Files:**
- Modify: `app/lib/models/scan_history_entry.dart` (whole class)
- Modify: `app/lib/services/scan_history_service.dart:25-48` (`record` builds the snapshot)
- Modify: `app/lib/screens/main_container.dart:250`, `:273` (`status:` in `_recentActivity` / `_recentScans`), `:346` (push)
- Modify: `app/lib/screens/scan_history_screen.dart` (new `userProfile` parameter; row gets its status)
- Modify (call sites of the new required parameter / removed field): `app/test/widgets/screens/tier3_user_destinations_test.dart:29`, `app/test/widgets/screens/tier3_detail_bar_title_test.dart:17`, `app/test/widgets/screens/clock_driven_ui_test.dart:58`, `app/test/a11y/ux_guidelines_test.dart:362`, `app/test/goldens/scan_history_golden_test.dart:21,26`, `app/test/widgets/unchecked_never_safe_test.dart:64-72`, `app/test/widgets/screens/search_scan_screen_test.dart:672`
- Test: `app/test/unit/services/scan_history_service_test.dart`, new `app/test/widgets/screens/scan_history_live_verdict_test.dart`

**Interfaces:**
- Consumes: `UserProfile.statusFor(Product)`, `Product`, `ProductAllergen` (unchanged).
- Produces:
  - `ScanHistoryEntry({required String productId, required String nameHe, String? brandNameHe, String? imageUrl, List<ProductAllergen> allergens = const [], bool verified = false, required DateTime scannedAt})` (const). The `status` field is **removed**.
  - `factory ScanHistoryEntry.fromProduct(Product product, {required DateTime scannedAt})`
  - `Product toProduct()` — `Product(id: productId, nameHe, brandNameHe, imageUrl, allergens, verified)`.
  - `AllergenStatus statusFor(UserProfile profile) => profile.statusFor(toProduct());`
  - JSON keys: `product_id`, `name_he`, `brand_name_he`, `image_url`, `allergens` (list of `{allergen_id, allergen_name_he, severity}` — the same shape `SearchCache` uses), `verified`, `scanned_at`. No `status` key is written; a stored `status` is ignored.
  - `ScanHistoryScreen({Key? key, required UserProfile userProfile})` (Task 3 adds an optional `fetchProductsByIds`).

- [ ] **Step 1: Write the failing unit tests**

In `scan_history_service_test.dart` add `import 'dart:convert';` and helpers:

```dart
ProductAllergen _pa(String id, String severity) =>
    ProductAllergen(allergenId: id, allergenNameHe: 'אלרגן $id', severity: severity);
const peanutProfile = UserProfile(selectedAllergenIds: {'peanut'});
```

Replace the test `'stores the status computed against the profile'` and `'stores unchecked for an unverified product with no match (#640)'` with:

```dart
test('the verdict follows the profile it is read with (#641)', () async {
  await ScanHistoryService.record(
    _product('a', allergens: [_pa('peanut', 'contains')], verified: true),
    emptyProfile,
  );
  await ScanHistoryService.record(
    _product('b', allergens: [_pa('peanut', 'may_contain')], verified: true),
    emptyProfile,
  );
  final byId = {for (final e in await ScanHistoryService.recentScans()) e.productId: e};
  expect(byId['a']!.statusFor(emptyProfile), AllergenStatus.safe);
  expect(byId['a']!.statusFor(peanutProfile), AllergenStatus.avoid);
  expect(byId['b']!.statusFor(peanutProfile), AllergenStatus.caution);
});

test('an unverified product with no match reads as unchecked (#640)', () async {
  await ScanHistoryService.record(_product('a'), emptyProfile);
  await ScanHistoryService.record(_product('b', verified: true), emptyProfile);
  final byId = {
    for (final e in await ScanHistoryService.recentScans())
      e.productId: e.statusFor(emptyProfile),
  };
  expect(byId, {'a': AllergenStatus.unchecked, 'b': AllergenStatus.safe});
});

test('allergens and verified round-trip through storage (#641)', () async {
  await ScanHistoryService.record(
    _product('a', allergens: [_pa('milk', 'may_contain')], verified: true),
    emptyProfile,
  );
  final entry = (await ScanHistoryService.recentScans()).single;
  expect(entry.verified, isTrue);
  expect(entry.allergens.single.allergenId, 'milk');
  expect(entry.allergens.single.allergenNameHe, 'אלרגן milk');
  expect(entry.allergens.single.severity, 'may_contain');
});
```

Replace the whole group `'ScanHistoryEntry status persistence (#640)'` with group `'ScanHistoryEntry stored data (#641)'`:

```dart
Map<String, dynamic> legacy(String status) => {
      'product_id': 'p',
      'name_he': 'מוצר',
      'brand_name_he': null,
      'image_url': null,
      'status': status,
      'scanned_at': '2026-01-01T12:00:00.000Z',
    };

test('no verdict is stored', () {
  final entry = ScanHistoryEntry(productId: 'p', nameHe: 'מוצר', scannedAt: DateTime.utc(2026));
  expect(entry.toJson().containsKey('status'), isFalse);
});

test('an entry saved before #641 reads as unchecked for every profile', () async {
  for (final status in ['safe', 'avoid', 'caution', 'unchecked']) {
    SharedPreferences.setMockInitialValues({
      'scan_history': jsonEncode([legacy(status)]),
    });
    final entry = (await ScanHistoryService.recentScans()).single;
    expect(entry.statusFor(emptyProfile), AllergenStatus.unchecked, reason: status);
    expect(entry.statusFor(peanutProfile), AllergenStatus.unchecked, reason: status);
  }
});

test('a malformed allergens field reads as unchecked, never safe', () {
  final entry = ScanHistoryEntry.fromJson({
    ...legacy('safe'),
    'allergens': 'peanut',
    'verified': true,
  });
  expect(entry.allergens, isEmpty);
  expect(entry.statusFor(emptyProfile), AllergenStatus.unchecked);
});
```

- [ ] **Step 2: Write the failing widget tests**

Create `app/test/widgets/screens/scan_history_live_verdict_test.dart`. Setup: `SharedPreferences.setMockInitialValues({})` in `setUp`; a `_settle(tester)` that pumps 20 × 50 ms (never `pumpAndSettle`, the Scan tab is in the tree); a host `MaterialApp(home: MainContainer(userProfile: p, allergens: const [], onProfileUpdated: (_) {}))`; product `peanutBar = Product(id: 'p-peanut', nameHe: 'חטיף בוטנים', brandNameHe: 'במבה', verified: true, allergens: [ProductAllergen(allergenId: 'peanut', allergenNameHe: 'בוטנים', severity: 'contains')])`; base profile `const UserProfile(hasCompletedOnboarding: true, productFilterLevel: ProductFilterLevel.showAll)`. Read the shell's view models with `tester.widget<HomeScreen>(find.byType(HomeScreen)).recentActivity` and `tester.widget<SearchScanScreen>(find.byType(SearchScanScreen, skipOffstage: false)).recentScans` (the Scan tab is offstage inside the `IndexedStack`). Tests (group `'verdict follows the current profile (#641)'`):

1. `'home feed and Scan recent row show the new verdict after a profile change, without a new scan'`: `record(peanutBar, base)`; pump host with `base`; `_settle`; both `.single.status == AllergenStatus.safe`. Pump host again with `base.copyWith(selectedAllergenIds: {'peanut'})` (same tree → `didUpdateWidget`); `_settle`; both `== AllergenStatus.avoid`; and `tester.widget<StatusBadge>(find.descendant(of: find.byType(HomeScreen), matching: find.byType(StatusBadge))).status == AllergenStatus.avoid`.
2. `'the home feed filter uses the recomputed verdict'`: profile `const UserProfile(hasCompletedOnboarding: true)` (default `cautionAndAbove`); `find.descendant(of: find.byType(HomeScreen), matching: find.text('חטיף בוטנים'))` finds one; re-pump with `{'peanut'}` selected → finds nothing.
3. `'scan history screen shows the verdict for the profile it is given'`: `record(peanutBar, base)`; pump `MaterialApp(home: ScanHistoryScreen(userProfile: const UserProfile(selectedAllergenIds: {'peanut'})))`, `pumpAndSettle` (no laser here); the `StatusBadge` status is `avoid`. Same with `const UserProfile()` → `safe`.
4. `'an entry saved before #641 shows grey on all three surfaces'`: seed prefs `{'scan_history': jsonEncode([{'product_id': 'p-old', 'name_he': 'מוצר ישן', 'status': 'safe', 'scanned_at': '2026-01-01T12:00:00.000Z'}])}`; MainContainer with `base`: home and Scan `.single.status == AllergenStatus.unchecked`; `ScanHistoryScreen(userProfile: base)`: badge `unchecked`, `find.text('בטוח')` finds nothing.

- [ ] **Step 3: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/services/scan_history_service_test.dart`
Expected: compilation errors (`statusFor`, `allergens`, `verified` not defined on `ScanHistoryEntry`).

Run: `env -C <repo>/app flutter test test/widgets/screens/scan_history_live_verdict_test.dart`
Expected: compilation error (`ScanHistoryScreen` has no `userProfile`).

- [ ] **Step 4: Implement the snapshot in `scan_history_entry.dart`**

Fields, constructor, `fromProduct`, `toProduct`, `statusFor` as in Interfaces. Doc comment: the entry keeps what the verdict needs, never the verdict, so it is always computed for the current profile (#641); an entry from an older version has no allergen data and reads as unchecked. `toJson` writes the keys listed in Interfaces (`allergens` as `{allergen_id, allergen_name_he, severity}` maps with the raw `severity`). `fromJson`: when `json['allergens']` is a `List`, map each element to `ProductAllergen(allergenId:, allergenNameHe:, severity:)` and read `verified` as `json['verified'] as bool? ?? false`; when `allergens` is absent **or not a List**, use `const []` and `verified: false` (fail-safe: Review Focus 1). Ignore any `status` key. Keep `relativeTime` unchanged. Import `product.dart` and `user_profile.dart`.

- [ ] **Step 5: `record` stores the snapshot (`scan_history_service.dart`)**

Build the entry with `ScanHistoryEntry.fromProduct(product, scannedAt: now ?? DateTime.now())`. Keep the signature. Rewrite its doc comment: records the product's snapshot (name, brand, image, allergens, check state); [profile] is kept for existing call sites and no longer used, the verdict is computed when read (#641).

- [ ] **Step 6: Consumers compute the verdict**

- `main_container.dart` `_recentActivity` and `_recentScans`: `status: e.statusFor(widget.userProfile),`. Both getters run in `build`, so a new profile from `AppShell` updates them without reloading.
- `main_container.dart:346`: `screen = ScanHistoryScreen(userProfile: widget.userProfile);`
- `scan_history_screen.dart`: add `final UserProfile userProfile;` (required, doc: the profile the verdicts are computed for, #641); `_ScanHistoryRow` gets a required `final AllergenStatus status;` and renders `StatusBadge(status: status)`; the list builder passes `status: entries[index].statusFor(widget.userProfile)`.
- Test call sites:
  - `tier3_user_destinations_test.dart`: add `import 'package:app/models/user_profile.dart';` right after `import 'package:app/screens/weekly_tip_screen.dart';`; line 29 → `const ScanHistoryScreen(userProfile: UserProfile())`.
  - `tier3_detail_bar_title_test.dart`: add `import 'package:app/models/user_profile.dart';` as the first import; line 17 → `const ScanHistoryScreen(userProfile: UserProfile())`.
  - `clock_driven_ui_test.dart:58` → `const ScanHistoryScreen(userProfile: UserProfile())`.
  - `ux_guidelines_test.dart:362` → `() => const ScanHistoryScreen(userProfile: UxFixtures.profile),`.
  - `scan_history_golden_test.dart:21,26` → `() => const ScanHistoryScreen(userProfile: GoldenFixtures.activeUser),`.
  - `unchecked_never_safe_test.dart:64-72`: `final status = entry.statusFor(profile);` and use it in `StatusBadge(status: status)` and `expect(status, AllergenStatus.unchecked)`.
  - `search_scan_screen_test.dart:672` → `expect(history.single.statusFor(testProfile), testProfile.statusFor(product));`.

- [ ] **Step 7: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/scan_history_service_test.dart`
Expected: all pass.

Run: `env -C <repo>/app flutter test test/widgets/screens/scan_history_live_verdict_test.dart`
Expected: all pass.

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!` (catches any remaining `.status` use on an entry).

- [ ] **Step 8: Commit**

```bash
git -C <repo> add app/lib/models/scan_history_entry.dart app/lib/services/scan_history_service.dart app/lib/screens/main_container.dart app/lib/screens/scan_history_screen.dart app/test
git -C <repo> commit -m "fix(safety): recent scans and history show the verdict for the current profile (#641)" -m "Entries keep the product's allergens and check state instead of a verdict; entries from older versions read as grey 'לא נבדק'." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

### Task 2: `ProductService.getByIds` fetches many products in one request

**Files:**
- Modify: `app/lib/services/product_service.dart` (new method after `getById`, ~line 298)
- Test: new `app/test/unit/services/product_service_by_ids_test.dart`

**Interfaces:**
- Produces: `Future<List<Product>> getByIds(List<String> ids)` on `ProductService`. One `GET /rest/v1/products` with `select=*, brands(name_he), product_allergens(allergen_id, severity, allergens(name_he))` and `.inFilter('id', <deduplicated uuid ids>)`; each row → `Product.fromJson(row, allergens: [for (final pa in row['product_allergens'] as List? ?? const []) ProductAllergen.fromJson(pa as Map<String, dynamic>)])`. Ids that are not uuids are skipped; no valid id → returns `const []` with no request. Products the server does not return are simply absent. No order guarantee.

- [ ] **Step 1: Write the failing tests**

Copy the private `_RecordingHttpClient` / `_serviceWith` / `_row` pattern from `product_service_verified_test.dart` (keep the copies private to this file). Ids: `const a = '11111111-1111-4111-8111-111111111111'; const b = '22222222-2222-4222-8222-222222222222';`. Products body: `[_row(a, {'verified': true, 'product_allergens': [{'allergen_id': 'peanut', 'severity': 'contains', 'allergens': {'name_he': 'בוטנים'}}]}), _row(b)]`. Group `'ProductService.getByIds (#641)'`:

1. `'one request for all ids, allergens embedded'`: `getByIds([a, b, a])`; `requests` has length 1; `requests.single.url.path` ends with `/rest/v1/products`; `url.queryParameters['id']` starts with `in.(` and contains `a` and `b`; `url.queryParameters['select']` contains `product_allergens(`; result by id: `a` is `verified` with one `containsAllergens` entry `peanut` / `בוטנים`; `b` is not verified with no allergens (row without the `product_allergens` key).
2. `'skips ids that are not uuids'`: `getByIds(['e2e-his02-01', a])` → one request whose `id` parameter does not contain `e2e-his02-01`.
3. `'no valid id makes no request'`: `getByIds(['e2e-his02-01'])` and `getByIds(const [])` both return empty and `requests` stays empty.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/services/product_service_by_ids_test.dart`
Expected: compilation error (`getByIds` not defined).

- [ ] **Step 3: Implement `getByIds`**

As in Interfaces. Uuid check: `static final _uuid = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');`, ids deduplicated with `toSet()`. Doc comment: one request for scan-history refresh (#641), allergens embedded instead of a second query; why non-uuids are skipped (one bad id fails the whole `in` filter). History is capped at 50 entries, so the URL stays short.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/product_service_by_ids_test.dart`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/product_service.dart app/test/unit/services/product_service_by_ids_test.dart
git -C <repo> commit -m "feat(product): getByIds fetches many products with their allergens in one request (#641)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

### Task 3: History refreshes from the server in one batched request

Covers AC 2 and AC 3 (offline).

**Files:**
- Modify: `app/lib/models/scan_history_entry.dart` (add `refreshedFrom`)
- Modify: `app/lib/services/scan_history_service.dart` (typedef + `refresh`)
- Modify: `app/lib/screens/main_container.dart` (import, constructor parameter, state field, init, push)
- Modify: `app/lib/screens/scan_history_screen.dart` (optional fetcher, refresh after load)
- Test: `app/test/unit/services/scan_history_service_test.dart`, `app/test/widgets/screens/scan_history_live_verdict_test.dart`

**Interfaces:**
- Consumes: `ScanHistoryEntry.fromProduct/statusFor` (Task 1), `ProductService.getByIds` (Task 2).
- Produces:
  - In `scan_history_service.dart`: `typedef ProductsByIdsFetcher = Future<List<Product>> Function(List<String> ids);`
  - `ScanHistoryEntry refreshedFrom(Product product)` — same `productId` and `scannedAt`; `nameHe`, `brandNameHe`, `imageUrl`, `allergens`, `verified` from [product].
  - `static Future<List<ScanHistoryEntry>?> refresh(ProductsByIdsFetcher fetchProducts)` on `ScanHistoryService`. Behaviour: empty history → returns `const []` without calling the fetcher; calls the fetcher **once** with every entry's id, newest first; on any thrown error → `debugPrint` and return `null` without writing; otherwise re-read storage (entries recorded during the fetch must survive), replace each entry whose product came back with `entry.refreshedFrom(product)`, keep the rest unchanged and in order, save, and return the saved list.
  - `MainContainer({..., ProductsByIdsFetcher? fetchProductsByIds})`: null → `ProductService(Supabase.instance.client).getByIds`, or no refresh when Supabase is not initialised (widget tests, goldens).
  - `ScanHistoryScreen({Key? key, required UserProfile userProfile, ProductsByIdsFetcher? fetchProductsByIds})`: null → no refresh.

- [ ] **Step 1: Write the failing unit tests**

In `scan_history_service_test.dart`, group `'ScanHistoryService.refresh (#641)'`, with a recording fetcher (`final calls = <List<String>>[];`, `Future<List<Product>> fetch(List<String> ids) async { calls.add(ids); return server; }`):

1. `'one fetch with every entry id, newest first'`: record `a` then `b`; `refresh` → `calls` equals `[['b', 'a']]`.
2. `'a product that lost its check stops being green'`: record `_product('a', verified: true)`; server returns `_product('a')` (unverified) → returned and re-read (`recentScans()`) entry `statusFor(emptyProfile) == AllergenStatus.unchecked`.
3. `'server allergen data and name replace the saved snapshot'`: record `_product('a', name: 'ישן', verified: true)`; server returns `_product('a', name: 'חדש', allergens: [_pa('peanut', 'contains')], verified: true)` → `nameHe == 'חדש'`, `statusFor(peanutProfile) == avoid`, `scannedAt` unchanged.
4. `'offline: returns null and keeps the stored entries'`: record `_product('a', allergens: [_pa('peanut', 'contains')], verified: true)`; fetcher throws `Exception('offline')` → `refresh` returns `null`; stored entry still `statusFor(peanutProfile) == avoid` and `statusFor(emptyProfile) == safe`.
5. `'an entry whose product the server did not return is kept'`: record `a`, `b`; server returns only `a` → result ids `['b', 'a']`, `b` unchanged.
6. `'empty history makes no request'`: `refresh` returns empty and `calls` is empty.
7. `'a scan recorded during the fetch survives the refresh'`: record `a`; the fetcher first awaits `ScanHistoryService.record(_product('c'), emptyProfile)` and then returns `[_product('a', verified: true)]` → stored ids `['c', 'a']`, `a` refreshed (`verified` true).
8. `'an entry saved before #641 is unchecked until refreshed, then follows the server'`: seed the legacy JSON from Task 1 (`product_id: 'p'`); server returns `_product('p', verified: true)` → after refresh `statusFor(emptyProfile) == safe`.

- [ ] **Step 2: Write the failing widget tests**

In `scan_history_live_verdict_test.dart`, group `'server refresh (#641)'`:

1. `'MainContainer refreshes every entry in one request'`: record `peanutBar` and a second verified product; host `MainContainer(..., fetchProductsByIds: fetch)` where `fetch` records its calls and returns both products with `verified: false`; `_settle` → exactly one call containing both ids; `HomeScreen.recentActivity` statuses are all `AllergenStatus.unchecked`.
2. `'offline, MainContainer keeps the verdict from the saved allergens'`: record `peanutBar`; fetcher throws; profile with `{'peanut'}` and `showAll` → home `.single.status == AllergenStatus.avoid`; Scan recent row too.
3. `'ScanHistoryScreen shows refreshed data'`: record `peanutBar`; `ScanHistoryScreen(userProfile: const UserProfile(), fetchProductsByIds: (_) async => [unverified copy of peanutBar named 'חטיף בוטנים חדש'])`; `pumpAndSettle` → text `'חטיף בוטנים חדש'` shown, badge `unchecked`.

- [ ] **Step 3: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/services/scan_history_service_test.dart`
Expected: compilation error (`refresh` not defined).

Run: `env -C <repo>/app flutter test test/widgets/screens/scan_history_live_verdict_test.dart`
Expected: compilation error (`fetchProductsByIds` not defined).

- [ ] **Step 4: Implement `refreshedFrom` and `refresh`**

As in Interfaces. Merge with a collection if-case so the list keeps its order: `[for (final e in current) if (byId[e.productId] case final p?) e.refreshedFrom(p) else e]`. Import `package:flutter/foundation.dart` for `debugPrint`. Doc comment names the AC (one batched request, not one per entry; offline leaves stored data).

- [ ] **Step 5: Wire `MainContainer`**

- Import `'../services/product_service.dart'` right after `import '../services/scan_history_service.dart';`.
- Field `final ProductsByIdsFetcher? fetchProductsByIds;` (doc: newest product data for scan history, #641; null → the live `ProductService` when Supabase is initialised, else no refresh) declared after `loadBrandNames`; constructor `this.fetchProductsByIds,` right after `this.loadBrandNames,`.
- State, right after `List<ScanHistoryEntry>? _scanHistory;`: `late final ProductsByIdsFetcher? _fetchProductsByIds = widget.fetchProductsByIds ?? _liveProductsByIds();` and `static ProductsByIdsFetcher? _liveProductsByIds()` that returns `ProductService(Supabase.instance.client).getByIds` inside `try`, `null` in `catch (_)` (same guard as `_reviewController`).
- `initState`: replace `_loadScanHistory();` with `_loadThenRefreshScanHistory();`. Add after `_loadScanHistory`: `Future<void> _refreshScanHistory()` (no fetcher → return; `refresh` returns null → keep; else `if (mounted) setState(() => _scanHistory = refreshed)`) and `Future<void> _loadThenRefreshScanHistory()` (await load, then await refresh, so a slow local read cannot overwrite refreshed data). Tab switches keep calling the local-only `_loadScanHistory` (no request per tab switch).
- Push: `screen = ScanHistoryScreen(userProfile: widget.userProfile, fetchProductsByIds: _fetchProductsByIds);`

- [ ] **Step 6: Wire `ScanHistoryScreen`**

Optional `final ProductsByIdsFetcher? fetchProductsByIds;` (doc: null → no refresh). `_load`: set the local entries first (the list appears immediately), then, if there is a fetcher and the list is not empty, `await ScanHistoryService.refresh(fetch)` and `setState` with the result when it is not null and the screen is still mounted.

- [ ] **Step 7: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/scan_history_service_test.dart`
Expected: all pass.

Run: `env -C <repo>/app flutter test test/widgets/screens/scan_history_live_verdict_test.dart`
Expected: all pass.

- [ ] **Step 8: Commit**

```bash
git -C <repo> add app/lib/models/scan_history_entry.dart app/lib/services/scan_history_service.dart app/lib/screens/main_container.dart app/lib/screens/scan_history_screen.dart app/test/unit/services/scan_history_service_test.dart app/test/widgets/screens/scan_history_live_verdict_test.dart
git -C <repo> commit -m "fix(safety): scan history refreshes from the server in one request (#641)" -m "A product that lost its check stops being green; offline the saved allergens decide." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

### Task 4: Verify, tracker row, drift check, PR, issue hand-off

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row `| ScanHistoryScreen |` only)

- [ ] **Step 1: Install dependencies**

Run: `env -C <repo>/app flutter pub get`
Expected: exits 0.

- [ ] **Step 2: Analyze**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!`

Run: `env -C <repo>/app flutter analyze integration_test`
Expected: `No issues found!` (the E2E pages read `StatusBadge.status`, not the entry, and `record` kept its signature).

- [ ] **Step 3: Full test suite**

Run: `env -C <repo>/app flutter test --exclude-tags golden`
Expected: `All tests passed!`

- [ ] **Step 4: Goldens that render history (Linux + Flutter 3.47.7 only)**

Run: `env -C <repo>/app flutter test --tags golden test/goldens/scan_history_golden_test.dart test/goldens/home_dashboard_golden_test.dart test/goldens/search_scan_golden_test.dart`
Expected: all pass with no image diff. If any image differs, stop and find why (the verdicts must equal the old stored ones for `GoldenFixtures.activeUser`); do NOT run `--update-goldens`. On another platform or Flutter version, skip this step and say so in the PR body.

- [ ] **Step 5: A6, the ScanHistoryScreen tracker row**

In `index.md`, replace this unique text (old):

```text
per DD-15) | ⚠ (V-Art 2026-07-01, #378: app-bar "היסטוריית סריקה"
```

with (new):

```text
per DD-15; 2026-12-25 #641: the rows, the home "פעילות אחרונה" feed and the Scan tab's "נסרק לאחרונה" row show the verdict for the current profile (`ScanHistoryEntry.statusFor` → `UserProfile.verdictFor`), computed from the allergens and check state saved with each entry; online, `ScanHistoryService.refresh` updates every entry in one `ProductService.getByIds` request, so a product that lost its check turns grey; entries saved before #641 show grey "לא נבדק" until refreshed) | ⚠ (V-Art 2026-07-01, #378: app-bar "היסטוריית סריקה"
```

Code/V-Spec/V-Art symbols stay as they are. Do not edit the home-dashboard or search-scan rows (#669 edits row 2).

- [ ] **Step 6: Path hygiene**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 7: Commit the tracker row**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(spec): scan history row notes the live verdict and refresh (#641)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

- [ ] **Step 8: A7 drift check**

Run: `git -C <repo> fetch origin`
Then: `git -C <repo> log origin/master..HEAD --oneline`
Expected: only this branch's commits (plan, the three task commits, the docs commit). Any other commit is foreign: release the claim (Step 10 release command) and return `STOPPED foreign commits on branch`.

- [ ] **Step 9: A8 push and open the PR**

Run: `git -C <repo> push -u origin agent/issue-641-history-live-verdict`

Write the body to a file in the session scratchpad (not in the repo), then run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-641-history-live-verdict --title "fix(safety): recent scans and history show the verdict for the current profile (#641)" --body-file <scratch file>`. Body:

```markdown
Closes #641

## Summary
- `ScanHistoryEntry` no longer stores a verdict. It keeps the product's allergens (with severity) and check state; `entry.statusFor(profile)` delegates to `UserProfile.verdictFor`, so scan history, the home "פעילות אחרונה" feed (and its filter) and the Scan tab's "נסרק לאחרונה" row follow profile changes without a new scan.
- Entries saved by older versions have no allergen data and show grey "לא נבדק" until refreshed, also when they had stored "avoid" (the stored value was for an old profile).
- `ProductService.getByIds`: one request with allergens embedded; ids that are not uuids are skipped.
- `ScanHistoryService.refresh`: one fetch for all entries, merged into what is stored at the end (a scan recorded meanwhile is kept); offline it changes nothing and the saved allergens decide. `MainContainer` refreshes once after its first load; `ScanHistoryScreen` when opened. Tab switches stay local.
- `ScanHistoryService.record` keeps its signature (open PR #669 edits that call site); its profile argument is no longer used.
- `ScanHistoryScreen` now requires `userProfile`.
- `index.md`: ScanHistoryScreen row.
- Goldens: no image changed.

## Results
- `flutter analyze lib test`: <result>
- `flutter analyze integration_test`: <result>
- `flutter test --exclude-tags golden`: <result>
- History goldens (scan_history, home_dashboard, search_scan): <result or "skipped: not Linux + Flutter 3.47.7">

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Expected: a PR URL is printed.

- [ ] **Step 10: A9 comment on the issue and release the claim**

Run: `gh issue comment 641 --repo Maortz/allergy-detector --body "PR opened: <PR URL>. History, the home feed and the Scan tab's recent row now compute the verdict for the current profile from the saved allergens, and refresh from the server in one request."`
Then: `gh issue edit 641 --repo Maortz/allergy-detector --remove-label agent-in-progress`

- [ ] **Step 11: Clean tree**

Run: `git -C <repo> status --short`
Expected: nothing from this change (an untracked `.claude/jobs/` that predates the branch may remain; leave it alone).

Return `PR_OPENED <url>`.
