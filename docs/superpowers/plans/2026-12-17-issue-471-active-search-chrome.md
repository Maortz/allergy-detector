# Issue #471 — Active-search chrome (AS1–AS5) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The active-search overlay (`SearchScreenContent`) shows the app-bar title "חיפוש מוצרים", a primary-blue `qr_code` scan badge inside the search field that returns to the scanner, and a results subtitle for a typed query. The "+" FAB and the "הצג רק מוצרים בטוחים" switch are gone, so filtering follows the profile's filter level only.

**Architecture:** The copy and the filtering move out of the widget into pure top-level functions in `app/lib/utils/search_results.dart` (`searchResultsSubtitle`, `productsVisibleTo`). The badge is a small stateless widget, `ScanModeBadge` (`app/lib/widgets/scan_mode_badge.dart`). It keeps a 48×48 tap target around the 28×28 visual tile. `SearchScreenContent` puts the badge in the field's `suffixIcon` and calls `Navigator.maybePop` on tap, which returns to the `SearchScanScreen` viewfinder that pushed it. The FAB's `onAddProductTap` plumbing is removed from `SearchScreenContent` and `SearchScanScreen`, and from one line of `MainContainer`. Add-product stays reachable from the Community tab.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`, platform goldens (`matchesGoldenFile`).

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/active-search-results.md` (§2.1, §2.3, §4.1, §4.2, §5.5, §7.4, §7.9 AS1–AS5). Issue: #471.

**Branch:** `agent/issue-471-active-search-chrome` is already created from an up-to-date `master`. Execution starts at Task 1. Commit this plan file with Task 1's commit.

**Path conventions:** `<repo>` = repository root. Flutter = `$HOME/development/flutter/bin/flutter`. Run every command on its own, one per tool call. Do not chain commands with `&&`, `;` or `|`.

## Global Constraints

- App-bar title copy is exactly `חיפוש מוצרים` (§2.1 / AS1).
- Subtitle copy is exactly `מציג תוצאות עבור "<query>" בהתאם לפרופיל האלרגיות שלך`, with ASCII double quotes around the trimmed query (§2.3 / §4.2 / AS5). It is shown only when the results list is rendered for a non-empty trimmed query.
- Scan badge (§4.1 + §7.4): a 28×28 tile, `BorderRadius.circular(8)`, colour `colorScheme.primary` (light value `#00478D` = `AppColors.primary`), with an `Icons.qr_code` 16 pt icon in `colorScheme.onPrimary`. It sits in the field's RTL-trailing (left) suffix slot. Tap target ≥ 48×48 dp. Tooltip/semantic label `סריקת ברקוד`.
- The badge tap leaves the search overlay and returns to the Scan viewfinder (§5.5). Implement it as `Navigator.maybePop(context)`.
- No FAB (AS2) and no "הצג רק מוצרים בטוחים" switch (AS4). Results are filtered by `userProfile.productFilterLevel` only.
- RTL only: never add LTR test variants. Hebrew copy is hard-coded.
- Theme tokens only (`AppSpacing`, `AppTypography`, `colorScheme`/`context.colors`). No hard-coded colours or font sizes in widgets. The badge geometry is a named `static const` on the widget.
- Out of scope (do not touch): app-bar avatar/menu (shell chrome is #469 / PR #534), AS6 debounce, AS7/AS8 row design and the list separator.
- Do NOT run the E2E runner (`scripts/e2e/run.sh`, `just e2e*`): it wipes the shared local Supabase stack. No `integration_test` file needs a change.
- Never merge, approve, force-push or push to `master`.

## Review Focus

1. **Query with surrounding whitespace**: `"  במבה "` must produce a subtitle quoting `במבה`, not the spaces. Pinned in Task 3 (`subtitle quotes the trimmed query`).
2. **Long query at 2.0× text scale on a 320 dp phone**: the subtitle must wrap, not overflow. Pinned in Task 3 (`long subtitle wraps without overflow at 2x text`).
3. **Badge tapped when the overlay is the only route** (hosted directly, as in goldens and a11y): nothing happens and nothing throws. Pinned in Task 3 (`scan badge on a root route does nothing`).
4. **Clearing the query** must remove the subtitle, because the list is back to all products. Pinned in Task 3 (`clearing the query hides the subtitle`).
5. **No-results state**: no subtitle claiming "showing results" next to "לא נמצאו תוצאות". Pinned in Task 3 (`no subtitle in the no-results state`).

## Open-PR overlap (checked 2026-12-17)

- **#534** edits `app/lib/screens/main_container.dart` (hunks end near line 507) and `index.md` row 2 (`search-scan`). This plan deletes one line of `main_container.dart` (line 556, `onAddProductTap: _navigateToAddProduct,` in the `SearchScanScreen(...)` call): different hunks, low risk. It edits `index.md` row 3, the line right after row 2. If #534 merges first, git reports a trivial conflict on adjacent lines. Resolve it by keeping both rows.
- **#535** (product.dart / product_service.dart / search_cache.dart), **#536** (contact), **#537** (settings), **#396** (pipeline): no shared files.
- No open PR touches `app/test/a11y/ux_guidelines_test.dart` or `ux_known_issues.dart`. This plan removes one argument line from the `active-search-results` entry and adds or removes no skips or constants. No DD number is added.

---

### Task 1: Pure search-results helpers

**Files:**
- Create: `app/lib/utils/search_results.dart`
- Create: `app/test/unit/utils/search_results_test.dart`
- Add: `docs/superpowers/plans/2026-12-17-issue-471-active-search-chrome.md` (this plan)

**Interfaces:**
- Produces: `String searchResultsSubtitle(String query)`, which returns the §2.3 copy with `query` inserted verbatim. The caller passes the trimmed query.
- Produces: `List<Product> productsVisibleTo(UserProfile profile, List<Product> products)`, which keeps the products whose `profile.statusFor(p)` is admitted by `profile.productFilterLevel.allows(...)`, in order. Fast path: when the level is `ProductFilterLevel.showAll`, it returns `products` itself (the identical list) without computing a status.

- [ ] **Step 1: Write the failing tests** in `app/test/unit/utils/search_results_test.dart`

```dart
import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/utils/search_results.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('searchResultsSubtitle', () {
    test('embeds the query in the spec copy', () {
      expect(
        searchResultsSubtitle('במבה'),
        'מציג תוצאות עבור "במבה" בהתאם לפרופיל האלרגיות שלך',
      );
    });
  });

  // Moved from search_test.dart (#92): the profile filter level and the card
  // verdict share statusFor semantics. Since #471 the level is the only filter.
  group('productsVisibleTo', () {
    final caution = Product(
      id: 'p2',
      nameHe: 'עוגיות',
      allergens: [
        ProductAllergen(
            allergenId: 'a2', allergenNameHe: 'אגוזים', severity: 'may_contain'),
      ],
    );
    final avoid = Product(
      id: 'p3',
      nameHe: 'חטיף בוטנים',
      allergens: [
        ProductAllergen(
            allergenId: 'a2', allergenNameHe: 'אגוזים', severity: 'contains'),
      ],
    );
    final safe = Product(id: 'p1', nameHe: 'מים');

    test('cautionAndAbove keeps caution, hides avoid, keeps order', () {
      const profile = UserProfile(
        selectedAllergenIds: {'a2'},
        productFilterLevel: ProductFilterLevel.cautionAndAbove,
      );
      expect(profile.statusFor(caution), AllergenStatus.caution);
      expect(productsVisibleTo(profile, [safe, avoid, caution]), [safe, caution]);
    });

    test('safeOnly hides caution and avoid', () {
      const profile = UserProfile(
        selectedAllergenIds: {'a2'},
        productFilterLevel: ProductFilterLevel.safeOnly,
      );
      expect(productsVisibleTo(profile, [safe, avoid, caution]), [safe]);
    });

    test('non-matching product stays visible at safeOnly', () {
      const profile = UserProfile(
        selectedAllergenIds: {'a99'},
        productFilterLevel: ProductFilterLevel.safeOnly,
      );
      expect(productsVisibleTo(profile, [caution]), [caution]);
    });

    test('showAll returns the same list instance', () {
      const profile = UserProfile(
        selectedAllergenIds: {'a2'},
        productFilterLevel: ProductFilterLevel.showAll,
      );
      final all = [safe, avoid, caution];
      expect(identical(productsVisibleTo(profile, all), all), isTrue);
    });
  });
}
```

(`Product` needs only `id` + `nameHe`; `ProductAllergen` lives in `product.dart`, `AllergenStatus` in `allergen.dart`.)

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/utils/search_results_test.dart`
Expected: FAIL, compile error `Error when reading 'lib/utils/search_results.dart'` / undefined `searchResultsSubtitle`.

- [ ] **Step 3: Implement both functions in `app/lib/utils/search_results.dart`**

Top-level functions, each with a dartdoc citing `active-search-results.md` §2.3 / §6.4. Imports: `../models/product.dart`, `../models/user_profile.dart`. The subtitle body is fixed copy:

```dart
String searchResultsSubtitle(String query) =>
    'מציג תוצאות עבור "$query" בהתאם לפרופיל האלרגיות שלך';
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/utils/search_results_test.dart`
Expected: PASS (5 tests).

- [ ] **Step 5: Commit**

Run: `git -C <repo> add app/lib/utils/search_results.dart app/test/unit/utils/search_results_test.dart docs/superpowers/plans/2026-12-17-issue-471-active-search-chrome.md`
Run: `git -C <repo> commit -m "feat(search): pure subtitle copy + profile filter helpers (#471)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: `ScanModeBadge` widget

**Files:**
- Create: `app/lib/widgets/scan_mode_badge.dart`
- Create: `app/test/widgets/widgets/scan_mode_badge_test.dart`

**Interfaces:**
- Produces: `class ScanModeBadge extends StatelessWidget { const ScanModeBadge({super.key, required VoidCallback onPressed}); static const double tapTargetSize = 48; static const double tileSize = 28; static const double iconSize = 16; static const double radius = 8; static const String tooltip = 'סריקת ברקוד'; }`

- [ ] **Step 1: Write the failing tests** in `app/test/widgets/widgets/scan_mode_badge_test.dart`

Host: `MaterialApp(theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primary).copyWith(primary: AppColors.primary)), home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: Center(child: ScanModeBadge(onPressed: () => taps++)))))`.

```dart
testWidgets('renders a 16 pt qr_code icon on a 28x28 primary tile', (tester) async {
  // pump host
  final icon = tester.widget<Icon>(find.byIcon(Icons.qr_code));
  expect(icon.size, 16);
  final tile = find.ancestor(
    of: find.byIcon(Icons.qr_code),
    matching: find.byType(DecoratedBox),
  ).first;
  expect(tester.getSize(tile), const Size(28, 28));
  final deco = tester.widget<DecoratedBox>(tile).decoration as BoxDecoration;
  expect(deco.color, AppColors.primary);
  expect(deco.borderRadius, BorderRadius.circular(8));
});

testWidgets('tap target is 48x48 and carries the tooltip', (tester) async {
  expect(tester.getSize(find.byType(ScanModeBadge)), const Size(48, 48));
  expect(find.byTooltip('סריקת ברקוד'), findsOneWidget);
});

testWidgets('tap calls onPressed once', (tester) async {
  await tester.tap(find.byType(ScanModeBadge));
  await tester.pump();
  expect(taps, 1);
});

testWidgets('meets the Android tap-target guideline', (tester) async {
  final handle = tester.ensureSemantics();
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  handle.dispose();
});
```

- [ ] **Step 2: Run them to verify they fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/widgets/scan_mode_badge_test.dart`
Expected: FAIL, `ScanModeBadge` undefined.

- [ ] **Step 3: Implement `ScanModeBadge`**

Structure: `Tooltip(message: tooltip)` → `SizedBox.square(dimension: tapTargetSize)` → `Material(type: MaterialType.transparency)` → `InkWell(onTap: onPressed, customBorder: const CircleBorder())` → `Center` → `DecoratedBox(BoxDecoration(color: colorScheme.primary, borderRadius: BorderRadius.circular(radius)))` sized by `SizedBox.square(dimension: tileSize)` → `Icon(Icons.qr_code, size: iconSize, color: colorScheme.onPrimary)`. Use `Theme.of(context).colorScheme` so dark mode follows the theme. Add a dartdoc citing spec §4.1/§7.4.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/widgets/scan_mode_badge_test.dart`
Expected: PASS (4 tests).

- [ ] **Step 5: Commit**

Run: `git -C <repo> add app/lib/widgets/scan_mode_badge.dart app/test/widgets/widgets/scan_mode_badge_test.dart`
Run: `git -C <repo> commit -m "feat(search): ScanModeBadge for the active-search field (#471)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Active-search chrome — title, badge, subtitle; drop FAB + switch

**Files:**
- Modify: `app/lib/screens/search_screen.dart` (class `SearchScreenContent`: lines 23–62 fields/ctor/static, 75 `_filterByUserAllergens`, 266–279 `_filteredResults`, 286–322 app bar/FAB/field/switch, 412–473 list branch)
- Modify: `app/lib/screens/search_scan_screen.dart:63-65,75,183` (remove `onAddProductTap` field, ctor param and the forwarding line)
- Modify: `app/lib/screens/main_container.dart:556` (delete `onAddProductTap: _navigateToAddProduct,` from the `SearchScanScreen(...)` call ONLY. Line 564 for `CommunityScreen` stays.)
- Modify: `app/lib/screens/add_product_screen.dart:51` (comment: replace "fine for the current `SearchScreenContent` FAB caller" with "fine for a screen that pushed the wizard directly")
- Modify: `app/test/a11y/ux_guidelines_test.dart:125` (delete `onAddProductTap: () {},` from the `active-search-results` entry ONLY. Line 197 is `CommunityScreen` and stays.)
- Modify: `app/test/search_test.dart:85-163` (delete the `#92` comment + group, now covered by Task 1. Remove the `search_screen.dart` import and any import `flutter analyze` then reports unused.)
- Modify: `app/test/search_screen_test.dart:57-100` (replace the `overlay "+" FAB (#262)` group with the new group below. Drop the now-unused `community_screen.dart` import.)

**Interfaces:**
- Consumes: `searchResultsSubtitle`, `productsVisibleTo` (Task 1); `ScanModeBadge` (Task 2).
- Produces: `SearchScreenContent({super.key, required UserProfile userProfile, required List<Allergen> allergens, required ValueChanged<UserProfile> onProfileUpdated, ProductService? productService})`. `onAddProductTap` and `effectiveFilterLevel` no longer exist. `SearchScanScreen` loses `onAddProductTap`.

- [ ] **Step 1: Write the failing tests**: a new group in `app/test/search_screen_test.dart`, replacing the `#262` FAB group

Reuse the file's `_ControlledProductService`, `_product` and the per-group `host`/`flush` pattern (copy `host` from the `#512` group). The group has `setUp(() => SharedPreferences.setMockInitialValues({}))`. Constants: `const subtitlePrefix = 'מציג תוצאות עבור';` and `final field = find.byKey(const ValueKey<String>(AppKeys.searchField));`.

```dart
group('active-search chrome (#471)', () {
  testWidgets('title is חיפוש מוצרים, no FAB, no safe-only switch', (tester) async {
    final service = _ControlledProductService();
    await tester.pumpWidget(host(service));
    await tester.pump();
    service.answer('', [_product('כל המוצרים')]);
    await flush(tester);
    expect(find.text('חיפוש מוצרים'), findsOneWidget);
    expect(find.text('גלאי אלרגנים'), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.text('הצג רק מוצרים בטוחים'), findsNothing);
  });

  testWidgets('scan badge sits inside the search field', (tester) async {
    // pump + answer '' as above
    expect(
      find.descendant(of: field, matching: find.byType(ScanModeBadge)),
      findsOneWidget,
    );
  });

  testWidgets('scan badge pops back to the screen that pushed search', (tester) async {
    // Host: MaterialApp(he locale/delegates as in host()) whose home is a
    // Builder rendering Text('סורק') + a button that Navigator.push()es
    // MaterialPageRoute(builder: (_) => SearchScreenContent(... productService: service)).
    // Tap the button, pump, pump(const Duration(seconds: 1)), answer '' , flush.
    expect(find.byType(SearchScreenContent), findsOneWidget);
    await tester.tap(find.byType(ScanModeBadge));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SearchScreenContent), findsNothing);
    expect(find.text('סורק'), findsOneWidget);
  });

  testWidgets('scan badge on a root route does nothing', (tester) async {
    // host(service) directly, answer '' , flush
    await tester.tap(find.byType(ScanModeBadge));
    await tester.pump();
    expect(find.byType(SearchScreenContent), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('subtitle quotes the trimmed query', (tester) async {
    // answer '' , flush, enterText(field, '  במבה '), pump,
    // service.answer('במבה', [_product('במבה קלאסית')]), flush
    expect(
      find.text('מציג תוצאות עבור "במבה" בהתאם לפרופיל האלרגיות שלך'),
      findsOneWidget,
    );
  });

  testWidgets('no subtitle for the unfiltered initial list', (tester) async {
    // answer '' with [_product('כל המוצרים')], flush
    expect(find.textContaining(subtitlePrefix), findsNothing);
  });

  testWidgets('clearing the query hides the subtitle', (tester) async {
    // type 'abc', answer 'abc' [_product('התאמה')], flush -> subtitle present;
    // enterText(field, ''), pump, answer '' [_product('כל המוצרים')], flush
    expect(find.textContaining(subtitlePrefix), findsNothing);
  });

  testWidgets('no subtitle in the no-results state', (tester) async {
    // type 'xyz', answer 'xyz' const [], flush
    expect(find.text('לא נמצאו תוצאות'), findsOneWidget);
    expect(find.textContaining(subtitlePrefix), findsNothing);
  });

  testWidgets('long subtitle wraps without overflow at 2x text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // host wrapped with MaterialApp(builder: (c, child) => MediaQuery(
    //   data: MediaQuery.of(c).copyWith(textScaler: const TextScaler.linear(2)),
    //   child: child!)), answer '' , flush,
    // type 'קרקר כוסמין מלא אורגני ללא תוספת סוכר', answer it with [_product('קרקר')], flush
    expect(find.textContaining(subtitlePrefix), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
});
```

Add the imports `package:app/widgets/scan_mode_badge.dart`. Never use `pumpAndSettle` in this file (cursor blink / shimmer).

- [ ] **Step 2: Run them to verify they fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/search_screen_test.dart`
Expected: FAIL. The new chrome tests fail (title `גלאי אלרגנים`, no `ScanModeBadge`, no subtitle). The existing #523/#512/#521 groups still pass.

- [ ] **Step 3: Implement in `app/lib/screens/search_screen.dart`**

- Delete `onAddProductTap` (field, doc, ctor), `effectiveFilterLevel`, `_filterByUserAllergens`, the `floatingActionButton:` and the `SwitchListTile` together with the `SizedBox(height: 8)` before it. Keep one `SizedBox(height: AppSpacing.sm)` between the field and the content below it.
- `_filteredResults` → `productsVisibleTo(widget.userProfile, _results)`. Remove the inline fast-path comment, which now lives in the helper.
- `AppBar(title: const Text('חיפוש מוצרים'), backgroundColor: Theme.of(context).colorScheme.surface)`. Keep the implicit back button.
- Field decoration (no longer `const`): `hintText: 'חפש מוצר'`, `prefixIcon: const Icon(Icons.search)`, `suffixIcon: ScanModeBadge(onPressed: _returnToScanner)`, `border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))`.
- Add `void _returnToScanner() => Navigator.maybePop(context);` with a doc line: §5.5, the overlay is pushed over `SearchScanScreen`, so popping reveals the viewfinder.
- In `build`, compute `final query = _searchController.text.trim();`. The final `else` (list) branch becomes `Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (query.isNotEmpty) _ResultsSubtitle(query: query), Expanded(child: <existing ListView.builder unchanged>)]))`.
- Add a private `class _ResultsSubtitle extends StatelessWidget { const _ResultsSubtitle({required this.query}); final String query; }`. It renders `Padding(padding: EdgeInsets.only(bottom: AppSpacing.sm), child: Text(searchResultsSubtitle(query), textAlign: TextAlign.right, style: AppTypography.labelSmRegular.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)))`. No `maxLines`, so the text wraps.
- Imports: add `../utils/search_results.dart` and `../widgets/scan_mode_badge.dart`.

- [ ] **Step 4: Remove the add-product plumbing**: apply the `search_scan_screen.dart`, `main_container.dart:556`, `add_product_screen.dart:51`, `ux_guidelines_test.dart:125`, `search_test.dart` and `search_screen_test.dart` import edits from the Files list.

- [ ] **Step 5: Run the touched tests to verify they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/search_screen_test.dart`
Expected: PASS (all groups).
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/search_test.dart`
Expected: PASS.
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/a11y/ux_guidelines_test.dart`
Expected: PASS, including every `active-search-results` check (tap targets, labels, contrast, 1.3×/2.0×, 320 dp, RTL).
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`
Expected: `No issues found!` (fix any unused import it reports).

- [ ] **Step 6: Commit**

Run: `git -C <repo> add app/lib/screens/search_screen.dart app/lib/screens/search_scan_screen.dart app/lib/screens/main_container.dart app/lib/screens/add_product_screen.dart app/test/a11y/ux_guidelines_test.dart app/test/search_test.dart app/test/search_screen_test.dart`
Run: `git -C <repo> commit -m "fix(search): active-search title, scan badge and subtitle; drop FAB and safe-only switch (#471)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 4: Active-search goldens

**Files:**
- Modify: `app/test/goldens/active_search_golden_test.dart:25-46`
- Regenerate (all 10, every one shows the new chrome): `app/test/goldens/images/active_search__populated__{light,dark}__{phone,wide}.png`, `active_search__loading__{light,dark}__phone.png`, `active_search__no_results__{light,dark}__phone.png`, `active_search__error__{light,dark}__phone.png`

- [ ] **Step 1: Edit the golden test**
  - Remove `onAddProductTap: () {},` from `search(...)`.
  - Delete the line `// divergence: #471 title, FAB over last row, filter switch, no subtitle (AS1-AS5).`
  - Give the `populated` case an `arrange` that types a query, so the §2.3 subtitle is captured (the Stitch populated state has a query):

```dart
arrange: (t) async {
  await t.enterText(
    find.byKey(const ValueKey<String>(AppKeys.searchField)),
    'חטיף',
  );
  FocusManager.instance.primaryFocus?.unfocus();
  await settleGolden(t);
},
```

- [ ] **Step 2: Confirm the toolchain**

Run: `$HOME/development/flutter/bin/flutter --version`
Expected: `Flutter 3.47.7`, on Linux. If not, STOP: goldens must not be regenerated.

- [ ] **Step 3: Run the goldens to see the expected diffs**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/active_search_golden_test.dart`
Expected: FAIL on the active_search cases only (pixel diffs).

- [ ] **Step 4: Regenerate only this file's baselines**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/active_search_golden_test.dart`
Expected: PASS.

- [ ] **Step 5: Inspect the new images** (Read tool): `active_search__populated__light__phone.png`, `active_search__populated__dark__wide.png`, `active_search__no_results__light__phone.png`. They must show title "חיפוש מוצרים", a blue `qr_code` tile at the left end of the field, no switch, no FAB. The populated images also show the subtitle `מציג תוצאות עבור "חטיף" …` above the cards. No `דווח בעיה` is covered. If anything else looks wrong, fix the code (never just the baseline).

- [ ] **Step 6: Verify the whole golden suite is unaffected elsewhere**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden`
Expected: PASS (no other screen hosts `SearchScreenContent`).
Run: `git -C <repo> status --short`
Expected: only the golden test file and the 10 `active_search__*.png` files are modified. Delete `app/test/goldens/failures/` if it exists (git-ignored): `rm -rf <repo>/app/test/goldens/failures`.

- [ ] **Step 7: Commit**

Run: `git -C <repo> add app/test/goldens/active_search_golden_test.dart app/test/goldens/images`
Run: `git -C <repo> commit -m "test(goldens): regenerate active_search baselines for #471 chrome" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 5 (A6): Tracker row + full verification

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` row `| 3 | חיפוש פעיל - תוצאות (Active Search) |` ONLY (#534, #536 and #537 edit other rows of this file).

- [ ] **Step 1: Edit row 3**
  - Code column: stays `✓`.
  - V-Spec column: change to `⚠ (V-Spec 2026-07-01: AS1–AS8 marked resolved — #92, #262; V-Art ✓ 2026-06-14 independently confirmed; DD-4 nav artifact accepted; 2026-12-17 #471: AS1–AS5 fixed in code — title "חיפוש מוצרים", "+" FAB and "הצג רק מוצרים בטוחים" switch removed (profile filter level only, `productsVisibleTo`), primary-blue `qr_code` `ScanModeBadge` in the field pops back to the Scan viewfinder, results subtitle shown for a typed query; still open: AS6 no 300 ms debounce, AS8 `ListView.builder` without the 8 pt separator)`.
  - V-Art column: keep the existing text but replace the trailing `divergence #471` with `#471 title/FAB/switch/scan badge/subtitle fixed`.

- [ ] **Step 2: Full verification, one command per call**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`. Expected: `Got dependencies!`
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`. Expected: `No issues found!`
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: `All tests passed!`
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/active_search_golden_test.dart`. Expected: PASS.
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test`. Expected: `All tests passed!`
Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`. Expected: no output.
E2E: **skipped**. The runner resets the shared local Supabase stack. No `integration_test` file changed.

- [ ] **Step 3: Commit**

Run: `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/index.md`
Run: `git -C <repo> commit -m "docs(index): record #471 active-search chrome fix on row 3" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### A7: Drift check

- [ ] Run: `git -C <repo> fetch origin`
- [ ] Run: `git -C <repo> log origin/master..HEAD --oneline`
  Expected: exactly the 5 commits of Tasks 1–5, all for #471. If any foreign commit appears, STOP with `STOPPED foreign commits on branch` and release the claim (A9's `gh issue edit` command).

### A8: Push and open the PR

- [ ] Run: `git -C <repo> push -u origin agent/issue-471-active-search-chrome`
- [ ] Write the PR body to a temp file outside the repo (e.g. the session scratchpad) containing:
  - `Closes #471`
  - Summary: title "חיפוש מוצרים" (AS1); FAB removed (AS2), so add-product stays reachable via the Community tab; `ScanModeBadge` in the field pops to the scanner (AS3); safe-only switch removed and filtering by profile level via `productsVisibleTo` (AS4); results subtitle `searchResultsSubtitle` (AS5). `onAddProductTap` removed from `SearchScreenContent`/`SearchScanScreen` (one line in `main_container.dart`). Out of scope: AS6 debounce, AS7/AS8 rows/separator, app-bar avatar/menu (#469).
  - Results: `flutter analyze lib test`: no issues; `flutter test --exclude-tags golden`, `flutter test --tags golden test/goldens/active_search_golden_test.dart` and the full `flutter test`: pass (with counts).
  - Goldens regenerated (Linux, Flutter 3.47.7): list all 10 `active_search__*.png`. Before/after: see GitHub's image diff in the Files tab for each PNG.
  - Overlap note: `main_container.dart` (different hunk from #534) and `index.md` row 3 (adjacent to #534's row 2 edit, trivial conflict possible).
  - `E2E: skipped — the runner wipes the shared local Supabase stack; no integration_test changes.`
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-471-active-search-chrome --title "fix(search): active-search title, scan badge, subtitle; drop FAB and safe-only switch (#471)" --body-file <tempfile>`

### A9: Hand back the issue

- [ ] Run: `gh issue comment 471 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: AS1–AS5 (title, FAB + safe-only switch removed, scan badge, results subtitle); 10 active_search goldens regenerated."`
- [ ] Run: `gh issue edit 471 --repo Maortz/allergy-detector --remove-label agent-in-progress`
