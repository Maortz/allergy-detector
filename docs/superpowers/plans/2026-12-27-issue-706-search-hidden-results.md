# Search: say when the filter hides results, and keep paging past hidden rows (#706) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. In this pipeline the execution agent runs the plan inline (superpowers:executing-plans) and spawns no sub-agents.

**Goal:** The active-search screen tells the user how many loaded matches the filter level hides, shows them with one tap for this search only, and keeps loading pages until the visible rows fill the screen or no matches are left, so cases A to D of issue #706 work.

**Architecture:** Filtering stays on the device, after each page is loaded. `app/lib/utils/search_results.dart` gains a small value class `SearchResultsView` (the rows to show plus the hidden count) and the Hebrew notice copy, so the logic is out of the widget. `SearchScreenContent` keeps a per-search `_showHidden` flag (never written to the profile), and after every page it schedules a post-frame "fill check" that calls the existing `_loadMore()` while there are more pages and the visible rows do not reach within 200 px of the list end (the same threshold as `_onScroll`). The existing guards stay: the latest-request check (#512), the `name_he, id` page order in `ProductService` (#522), and `_hasMore = false` for offline rows (#523).

**Tech Stack:** Flutter / Dart, `flutter_test` widget tests with the file's existing `_ControlledProductService` fake, SharedPreferences mock for `SearchCache`.

**Spec:** issue #706 (acceptance criteria), `docs/superpowers/specs/2026-05-19-stitch-screens/active-search-results.md` (§5 states, §6.4 verdict), `settings-profile.md` §4.2 / §7.4 ("רמת סינון מוצרים", default "בטוח חלקית").

The branch `agent/issue-706-search-hidden-results` already exists and holds this plan (A3 done). Execution starts at Task 1.

## Global Constraints

- All UI text is hard-coded Hebrew; RTL. Glossary term for the setting is "רמת סינון מוצרים" (`settings-profile.md` §4.2).
- New copy, verbatim (used by code, tests and the spec):
  - hidden, 1: `מוצר אחד מוסתר לפי רמת סינון המוצרים`
  - hidden, n ≥ 2: `{n} מוצרים מוסתרים לפי רמת סינון המוצרים`
  - shown, 1: `מוצג גם מוצר אחד שרמת סינון המוצרים מסתירה`
  - shown, n ≥ 2: `מוצגים גם {n} מוצרים שרמת סינון המוצרים מסתירה`
  - buttons: `הצג` (reveal) / `הסתר` (hide again)
  - offline, every saved row hidden: title `המסנן מסתיר את כל המוצרים השמורים`, message `נסה שוב כשתחזור למצב מקוון`
  - next page failed with no visible row: title `שגיאה בטעינת תוצאות`, message from the existing `_friendlyErrorMessage`, action `נסה שוב`
- The reveal never calls `onProfileUpdated` and never writes the filter level.
- The selected allergens are never sent to the server: `ProductService.searchProducts(query, {page, limit})` is not changed.
- Page size is 20; a page shorter than 20 is the last one.
- Theme tokens only (`AppSpacing`, `AppTypography`, `colorScheme.*`); `const` constructors where possible.
- Tests: never `pumpAndSettle` in `app/test/search_screen_test.dart` (focused field cursor + loading skeleton); use the file's `flush` pattern (5 × `pump()`).
- One shell command per tool call, no `&&` chaining. `flutter` runs from `<repo>/app` (use `env -C <repo>/app ...`). Do not run `flutter build` release variants; CI builds.
- Never write an absolute local path in anything committed or published; write `<repo>`.

## Review Focus

1. A next-page request that fails while no row is visible: the user must see an error with retry, not an endless skeleton and not "אין מוצרים העונים על המסנן". Pinned by Task 2 test `a failed next page with no visible rows offers retry`.
2. The user types a new query while the auto-fill chain is waiting for a page of the old query: the late page must be dropped and must not start more paging (#512). Pinned by Task 2 test `#512: a late next page of an older query is dropped`.
3. Rows that already fill the screen must not keep loading pages without a scroll (no runaway requests). Pinned by Task 2 test `control: show all, a full first page requests nothing more`.
4. A reveal must belong to one search: a new query starts hidden again. Pinned by Task 2 test `a new query hides the revealed rows again`.
5. The notice at 2x text on a 320 dp phone must wrap, not overflow. Pinned by Task 2 test `notice wraps at 2x text on a narrow phone`.

## File Structure

- Modify `app/lib/utils/search_results.dart`: add `searchPageSize`, `SearchResultsView`, `hiddenResultsNotice`, `shownHiddenResultsNotice`. Pure Dart, no widgets.
- Modify `app/test/unit/utils/search_results_test.dart`: unit tests for the above.
- Modify `app/lib/screens/search_screen.dart`: state (`_showHidden`, `_loadMoreError`), fill check, build branches, private `_HiddenResultsNotice` widget.
- Modify `app/test/search_screen_test.dart`: extend `_ControlledProductService` and add the group `hidden results (#706)`.
- Modify `docs/superpowers/specs/2026-05-19-stitch-screens/active-search-results.md` (§5.6 and new §5.7) and `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 3 only).

---

### Task 1: `SearchResultsView` and the notice copy

**Files:**
- Modify: `app/lib/utils/search_results.dart`
- Test: `app/test/unit/utils/search_results_test.dart`

**Interfaces:**
- Consumes: `productsVisibleTo(UserProfile, List<Product>)` (unchanged).
- Produces:
  - `const int searchPageSize = 20;`
  - `class SearchResultsView { factory SearchResultsView.of(UserProfile profile, List<Product> loaded, {bool showHidden = false}); final List<Product> shown; final int hiddenCount; }` with a `const` private constructor. `hiddenCount = loaded.length - productsVisibleTo(profile, loaded).length` in both modes; `shown` is `loaded` when `showHidden`, otherwise the visible list (order kept).
  - `String hiddenResultsNotice(int count)` and `String shownHiddenResultsNotice(int count)` returning the Global Constraints copy (singular for 1).

- [ ] **Step 1: Write the failing tests** — add to `search_results_test.dart`, reusing the `caution`, `avoid`, `safe` fixtures of the `productsVisibleTo` group (move them to the top of `main()` so both groups share them):

```dart
group('SearchResultsView (#706)', () {
  const profile = UserProfile(selectedAllergenIds: {'a2'}); // default level
  test('default level hides avoid and counts it', () {
    final view = SearchResultsView.of(profile, [safe, avoid, caution]);
    expect(view.shown, [safe, caution]);
    expect(view.hiddenCount, 1);
  });
  test('showHidden shows every loaded row in order, count unchanged', () {
    final view =
        SearchResultsView.of(profile, [safe, avoid, caution], showHidden: true);
    expect(view.shown, [safe, avoid, caution]);
    expect(view.hiddenCount, 1);
  });
  test('showAll hides nothing', () {
    const all = UserProfile(
        selectedAllergenIds: {'a2'},
        productFilterLevel: ProductFilterLevel.showAll);
    expect(SearchResultsView.of(all, [avoid]).hiddenCount, 0);
  });
});

group('hidden results copy (#706)', () {
  test('singular and plural', () {
    expect(hiddenResultsNotice(1), 'מוצר אחד מוסתר לפי רמת סינון המוצרים');
    expect(hiddenResultsNotice(20), '20 מוצרים מוסתרים לפי רמת סינון המוצרים');
    expect(shownHiddenResultsNotice(1),
        'מוצג גם מוצר אחד שרמת סינון המוצרים מסתירה');
    expect(shownHiddenResultsNotice(3),
        'מוצגים גם 3 מוצרים שרמת סינון המוצרים מסתירה');
  });
});
```

- [ ] **Step 2: Run to verify it fails**

Run: `env -C <repo>/app flutter test test/unit/utils/search_results_test.dart`
Expected: compile errors (`SearchResultsView`, `hiddenResultsNotice` not defined).

- [ ] **Step 3: Implement** the Produces items in `app/lib/utils/search_results.dart` with doc comments citing `active-search-results.md` §5.7 and #706.

- [ ] **Step 4: Run to verify it passes**

Run: `env -C <repo>/app flutter test test/unit/utils/search_results_test.dart`
Expected: all tests pass.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/utils/search_results.dart app/test/unit/utils/search_results_test.dart
git -C <repo> commit -m "feat(search): count the results the filter level hides (#706)"
```
(Commit body footer: see Task 4, Step 6.)

---

### Task 2: Search screen notice, reveal and fill-the-screen paging

**Files:**
- Modify: `app/lib/screens/search_screen.dart` (state at 60-76, `_onScroll` 121-126, `_loadMore` 128-163, `_onSearchChanged` 168-172, `_search` 174-227, `_filteredResults` 253-254, `build` 260-455; new private widget after `_ResultsSubtitle`)
- Test: `app/test/search_screen_test.dart`

**Interfaces:**
- Consumes: Task 1's `SearchResultsView.of`, `searchPageSize`, `hiddenResultsNotice`, `shownHiddenResultsNotice`.
- Produces: nothing public. Private: `bool _showHidden`, `String? _loadMoreError`, `SearchResultsView get _view`, `bool get _nearListEnd`, `void _scheduleFill()`, `void _fillScreen()`, `void _toggleHidden()`, `class _HiddenResultsNotice extends StatelessWidget` (`hiddenCount`, `showingHidden`, `onToggle`).

- [ ] **Step 1: Extend the fake** at the bottom of `search_screen_test.dart` (`_ControlledProductService`):

```dart
/// Pages requested for [query], in call order.
List<int> pagesFor(String query) =>
    [for (final c in calls) if (c.query == query) c.page];

void answerPage(String query, int page, List<Product> results) {
  for (final c in calls
      .where((c) => c.query == query && c.page == page && !c.completer.isCompleted)
      .toList()) {
    c.completer.complete(results);
  }
}

void failPage(String query, int page, Object error) { /* same filter, completeError */ }
```

And next to `_product` at the end of the file:

```dart
/// Checked, and contains peanuts: Avoid for a peanut-allergic profile.
Product _withPeanuts(String name) => Product(
      id: name,
      nameHe: name,
      verified: true,
      allergens: [
        ProductAllergen(
            allergenId: 'a-peanuts', allergenNameHe: 'בוטנים', severity: 'contains'),
      ],
    );

/// Checked, no allergen: Safe.
Product _checked(String name) => Product(id: name, nameHe: name, verified: true);
```

- [ ] **Step 2: Write the failing widget tests** — new group `hidden results (#706)` in `search_screen_test.dart` after the `#512` group. Shared setup in the group:
  - `setUp(() => SharedPreferences.setMockInitialValues({}));`, `field`, `flush` as in the other groups.
  - Profiles: `const peanuts = UserProfile(selectedAllergenIds: {'a-peanuts'});` (default level "בטוח חלקית"), `peanutsSafeOnly` (`ProductFilterLevel.safeOnly`), `peanutsShowAll` (`ProductFilterLevel.showAll`).
  - `host(service, profile, {List<UserProfile>? updates, TransitionBuilder? builder})` building `SearchScreenContent(userProfile: profile, onProfileUpdated: (p) => updates?.add(p), ...)` like the `#471` group's host.
  - `Future<void> searchFor(tester, service, profile, String query, {updates, builder})`: pump host, `pump()`, `service.answer('', const [])`, flush, `enterText(field, query)`, `pump()`.
  - `void tallView(tester)`: `tester.view.physicalSize = const Size(800, 3000); tester.view.devicePixelRatio = 1; addTearDown(tester.view.reset);` so every row of cases B to D is built.
  - `shownRowCount(tester)` as in the `#523` group.
  - Fixtures: `final hiddenPage = [for (var i = 0; i < 20; i++) _withPeanuts('במבה בוטנים $i')];`, `final safePage = [for (var i = 0; i < 5; i++) _checked('במבה בטוחה $i')];`.

  Tests and their assertions:

  1. `case A: a hidden avoid product is counted and one tap shows it` — answer `'במבה'` with `[_withPeanuts('במבה קלאסית'), _product('במבה מתוקה')]`, flush. Expect `find.text('במבה מתוקה')` one, `find.text('במבה קלאסית')` nothing, `find.text('מוצר אחד מוסתר לפי רמת סינון המוצרים')` one. Tap `find.text('הצג')`, pump. Expect `'במבה קלאסית'` one, `find.text('להימנע')` one, `find.text('מוצג גם מוצר אחד שרמת סינון המוצרים מסתירה')` one, `updates` empty, `service.pagesFor('במבה')` equals `[0]`. Tap `'הסתר'`, pump: `'במבה קלאסית'` nothing.
  2. `case B: an all-hidden first page loads the next page without scrolling` — `tallView`; answer `'במבה'` with `hiddenPage`, flush. Expect `pagesFor('במבה')` `[0, 1]`, `find.byType(SearchLoadingSkeleton)` one, `find.text('אין מוצרים העונים על המסנן')` nothing, `find.text('20 מוצרים מוסתרים לפי רמת סינון המוצרים')` one. `answerPage('במבה', 1, safePage)`, flush. Expect each `'במבה בטוחה $i'` one, `shownRowCount` 5 (#522: no repeated rows), `pagesFor('במבה')` still `[0, 1]` (short page is the last), the 20-hidden notice still one.
  3. `case C: two visible rows do not fill the screen, so the next page loads` — `tallView`; page 0 = 18 `_withPeanuts` + `_product('במבה מתוקה')` + `_product('במבה נוגט')`; flush; expect `pagesFor` `[0, 1]` with no drag; answer page 1 with `safePage`, flush; expect `shownRowCount` 7, all five safe names found, `find.text('18 מוצרים מוסתרים לפי רמת סינון המוצרים')` one.
  4. `case D: safe-only finds checked products behind an unchecked page` — `peanutsSafeOnly`, `tallView`; page 0 = 20 `_product('במבה $i')`; flush; `pagesFor` `[0, 1]`; page 1 = `safePage`; expect the five safe names and the 20-hidden notice.
  5. `control: show all, a full first page requests nothing more` — `peanutsShowAll`, default 800×600 view; page 0 = `hiddenPage`; flush. Expect `pagesFor('במבה')` `[0]`, `shownRowCount` 20, `find.textContaining('רמת סינון המוצרים')` nothing.
  6. `the no-match message appears only after the last page` — `peanuts`; page 0 = `hiddenPage`, flush: `'אין מוצרים העונים על המסנן'` nothing. `answerPage('במבה', 1, const [])`, flush: that title one, 20-hidden notice one. Tap `'הצג'`, pump: `shownRowCount` 20.
  7. `offline: a saved search with only hidden rows says the filter hides them` — `await SearchCache.save('במבה', [_withPeanuts('במבה קלאסית')]);` then `searchFor`, `service.fail('במבה', const SocketException('Connection refused'))`, flush. Expect `find.text('המסנן מסתיר את כל המוצרים השמורים')` one, `find.text('אין מוצרים שמורים תואמים')` nothing, the 1-hidden notice one. Tap `'הצג'`, pump: `'במבה קלאסית'` one, `find.text('מצב לא מקוון - מציג תוצאות שמורות')` one, `service.calls.where((c) => c.page > 0)` empty (#523).
  8. `#512: a late next page of an older query is dropped` — page 0 `hiddenPage`, flush (page 1 now pending). `enterText(field, 'ביסלי')`, pump, `service.answer('ביסלי', [_checked('ביסלי גריל')])`, flush. `answerPage('במבה', 1, [_checked('מאוחר')])`, flush. Expect `'מאוחר'` nothing, `'ביסלי גריל'` one, `find.byType(CircularProgressIndicator)` nothing, `pagesFor('במבה')` `[0, 1]`, `pagesFor('ביסלי')` `[0]`.
  9. `a failed next page with no visible rows offers retry` — page 0 `hiddenPage`, flush; `failPage('במבה', 1, const SocketException('Connection refused'))`, flush. Expect `find.text('שגיאה בטעינת תוצאות')` one, `find.text('אין חיבור לאינטרנט. בדוק את החיבור ונסה שוב.')` one, `'אין מוצרים העונים על המסנן'` nothing, `pagesFor` `[0, 1]` after two more `flush` calls (no automatic retry loop). Tap `find.text('נסה שוב')`, pump: `pagesFor` `[0, 1, 1]`; `answerPage('במבה', 1, safePage)`, flush: `'במבה בטוחה 0'` one.
  10. `a new query hides the revealed rows again` — case A data, tap `'הצג'`, pump; `enterText(field, 'במב')`, pump, `service.answer('במב', [_withPeanuts('במבה קלאסית'), _product('במבה מתוקה')])`, flush. Expect `'במבה קלאסית'` nothing and the 1-hidden notice one.
  11. `notice wraps at 2x text on a narrow phone` — `tester.view.physicalSize = const Size(320, 640)`, `devicePixelRatio = 1`, `addTearDown(tester.view.reset)`; `builder` with `TextScaler.linear(2)` (as in the `#471` long-subtitle test); case A data. Expect the 1-hidden notice one and `tester.takeException()` null.

- [ ] **Step 3: Run to verify they fail**

Run: `env -C <repo>/app flutter test test/search_screen_test.dart`
Expected: the new `hidden results (#706)` tests fail (no notice text, `pagesFor` stays `[0]`); every older test still passes.

- [ ] **Step 4: Implement state and paging in `search_screen.dart`**
  - Fields: `bool _showHidden = false;` (per search, never persisted) and `String? _loadMoreError;`.
  - Replace `_filteredResults` with `SearchResultsView get _view => SearchResultsView.of(widget.userProfile, _results, showHidden: _showHidden);`.
  - `bool get _nearListEnd` = `position.pixels >= position.maxScrollExtent - 200`; `_onScroll` uses it.
  - `_onSearchChanged`: set `_showHidden = false` before calling `_search(query)` (a retry of the same query keeps the reveal).
  - `_loadInitialProducts` and `_search`: clear `_loadMoreError` in their first `setState`; `_hasMore = results.length >= searchPageSize`. `_search` calls `_scheduleFill()` right after its success `setState`.
  - `_loadMore`: also return early when `_isLoading`; set `_loadMoreError = null` with `_isLoadingMore = true`; on success `_results = [..._results, ...moreResults]` (no in-place `addAll`, the list may be the service's own), `_currentPage++` only for a non-empty page, `_hasMore = moreResults.length >= searchPageSize`, then `_scheduleFill()` before the cache write; on failure (latest request only) `_isLoadingMore = false` and `_loadMoreError = _friendlyErrorMessage(e)`. Keep the #512 `_isLatest` checks and the #521 cache rules as they are.
  - `_scheduleFill()` adds a post-frame callback that runs `_fillScreen()`.
  - `_fillScreen()` returns when `!mounted || _isLoading || _isLoadingMore || !_hasMore || _isStaleData || _loadMoreError != null` or the trimmed query is empty, and also when `_view.shown.isNotEmpty && _scrollController.hasClients && !_nearListEnd`; otherwise it calls `_loadMore()`. Each successful page schedules the next check, so loading stops once rows reach the screen end or a short page arrives.
  - `_toggleHidden()`: `setState(() => _showHidden = !_showHidden)`; when the result is hidden again, `_scheduleFill()`.

- [ ] **Step 5: Implement the build branches and `_HiddenResultsNotice`**

In `build`, compute `final view = _view;` once; `final notice = query.isNotEmpty && view.hiddenCount > 0 ? _HiddenResultsNotice(hiddenCount: view.hiddenCount, showingHidden: _showHidden, onToggle: _toggleHidden) : null;`. The offline banner condition uses `view.shown.isNotEmpty`. Branch order (first match wins); each new "column" branch is `Expanded(Column(crossAxisAlignment: stretch, children: [if (notice != null) notice, Expanded(<state>)]))`:

| # | Condition | Shows |
|---|---|---|
| 1 | `_isLoading` | skeleton (unchanged) |
| 2 | `_error != null` | error StateView (unchanged) |
| 3 | `_isStaleData && view.shown.isEmpty` | column: StateView `Icons.cloud_off`, title `view.hiddenCount > 0 ? 'המסנן מסתיר את כל המוצרים השמורים' : 'אין מוצרים שמורים תואמים'`, message `'נסה שוב כשתחזור למצב מקוון'` |
| 4 | `query.isNotEmpty && _results.isNotEmpty && view.shown.isEmpty && _loadMoreError != null` | column: StateView `Icons.wifi_off`, title `'שגיאה בטעינת תוצאות'`, message `_loadMoreError`, actionLabel `'נסה שוב'`, onAction `_loadMore` |
| 5 | `query.isNotEmpty && _results.isNotEmpty && view.shown.isEmpty && _hasMore` | column: `const SearchLoadingSkeleton()` (more pages are being checked) |
| 6 | existing "אין מוצרים העונים על המסנן" condition | column: that StateView, unchanged copy (reached only after the last page) |
| 7-9 | existing "המסנן הנוכחי מסתיר…", "לא נמצאו תוצאות", "אין מוצרים במערכת" | unchanged, with `view.shown` for `filteredResults` |
| 10 | list | `_ResultsSubtitle`, then `if (notice != null) notice`, then the `ListView.builder` over `view.shown` |

`_HiddenResultsNotice` (`const` constructor; fields `final int hiddenCount; final bool showingHidden; final VoidCallback onToggle;`): a `Container` with `margin: EdgeInsets.only(bottom: AppSpacing.sm)`, `padding: EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs)`, `colorScheme.surfaceContainerHighest` with `BorderRadius.circular(8)`, holding a `Row`: `Icon(showingHidden ? Icons.visibility : Icons.visibility_off, size: 16, color: colorScheme.onSurfaceVariant)`, `SizedBox(width: AppSpacing.sm)`, `Expanded(Text(showingHidden ? shownHiddenResultsNotice(hiddenCount) : hiddenResultsNotice(hiddenCount), style: AppTypography.labelSm.copyWith(color: colorScheme.onSurface)))` (wraps, never truncates), `TextButton(onPressed: onToggle, child: Text(showingHidden ? 'הסתר' : 'הצג'))`. Doc comment: `active-search-results.md` §5.7, #706.

- [ ] **Step 6: Run the screen tests**

Run: `env -C <repo>/app flutter test test/search_screen_test.dart`
Expected: all tests pass, including the earlier `#471`, `#523`, `#512`, `#521`, `#509` groups.

- [ ] **Step 7: Run analyze**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 8: Commit**

```bash
git -C <repo> add app/lib/screens/search_screen.dart app/test/search_screen_test.dart
git -C <repo> commit -m "fix(safety): search says what the filter hides and finds results on later pages (#706)"
```

---

### Task 3: Spec and index (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/active-search-results.md` (§5.6, new §5.7 after it)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 3, `active-search-results`, only)

- [ ] **Step 1: §5.6** — append: "When the filter level hides rows, the screen does not wait for a scroll: after each page it loads the next one while the visible rows end within 200 px of the list end, until a page shorter than 20 rows arrives (#706). Offline rows never page (#523)."

- [ ] **Step 2: Add §5.7 "Hidden results (filter level)"** stating: the filter runs on the device after each page, and the selected allergens are never sent to the server; for a typed query with at least one hidden loaded row, a notice sits under the subtitle (above the state view when no row is visible) with the Global Constraints copy and the `הצג` / `הסתר` button; the reveal is for this search only, shows hidden rows with their normal red, orange or grey verdict, and does not change "רמת סינון מוצרים"; while no row is visible and more pages remain, the loading skeleton shows; "אין מוצרים העונים על המסנן" appears only after the last page; a failed next page with no visible row shows "שגיאה בטעינת תוצאות" with "נסה שוב"; offline, when every saved row is hidden, the title is "המסנן מסתיר את כל המוצרים השמורים" (message "נסה שוב כשתחזור למצב מקוון"). The unfiltered initial list (empty query) does not page and keeps "המסנן הנוכחי מסתיר את כל המוצרים".

- [ ] **Step 3: index.md row 3** — in the Code / V-Spec cell (the long `⚠ (V-Spec …)` text), append before its closing `)`: `; 2026-12-27 #706: a typed search says how many loaded matches the filter level hides ("{n} מוצרים מוסתרים לפי רמת סינון המוצרים") with a one-tap "הצג" for this search only (saved level unchanged), keeps loading pages until the visible rows fill the screen or a short page arrives, shows "אין מוצרים העונים על המסנן" only after the last page, and offline says "המסנן מסתיר את כל המוצרים השמורים" (§5.6, §5.7)`. Leave V-Art and all other rows unchanged (no goldens change: the `active_search` goldens use `showAll` or no rows).

- [ ] **Step 4: Path check**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/active-search-results.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(search): hidden-results notice and fill-the-screen paging (#706)"
```

---

### Task 4: Full verification, drift check, PR, release (A7 to A9)

- [ ] **Step 1:** `env -C <repo>/app flutter pub get` — expect success.
- [ ] **Step 2:** `env -C <repo>/app flutter analyze lib test` — expect `No issues found!`.
- [ ] **Step 3:** `env -C <repo>/app flutter test --exclude-tags golden` — expect all tests pass.
- [ ] **Step 4:** `env -C <repo>/app flutter test --tags golden test/goldens/active_search_golden_test.dart` — expect pass (no image changed). If it fails only because the local Flutter is not 3.47.7 on Linux (`docs/testing/goldens.md`), do not regenerate; say so in the PR body.
- [ ] **Step 5 (A7 drift check):** `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this plan's commit and the Task 1 to 3 commits. Any foreign commit → release the claim (Step 9 command) and return `STOPPED foreign commits on branch`.
- [ ] **Step 6 (A8 commit footer):** every commit message of this branch ends with `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>` (issue-implementer skill, A8).
- [ ] **Step 7 (A8 push + PR):** `git -C <repo> push -u origin agent/issue-706-search-hidden-results`, then `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-706-search-hidden-results --title "fix(safety): search says what the filter hides and finds results on later pages (#706)" --body-file <tmp file>` with body: `Closes #706`; summary (notice with count, one-tap reveal for this search only, fill-the-screen paging, empty message only after the last page, offline text, allergens stay on the device); tests added (cases A to D, control, offline, #512, retry, reset, 2x text); analyze / test / golden results; "No goldens changed"; risks below; ending with the PR attribution line from the session instructions.
- [ ] **Step 8 (A9 comment):** `gh issue comment 706 --repo Maortz/allergy-detector --body "PR: <url>"`.
- [ ] **Step 9 (A9 release):** `gh issue edit 706 --repo Maortz/allergy-detector --remove-label agent-in-progress`.

## Risks and expected conflicts

- **#701 (search by brand or barcode)** changes `search_screen.dart` / `ProductService.searchProducts`. It is `blocked` with no branch or PR, so no conflict now; whoever goes second rebases on the other (the issue says so).
- **Open PRs checked on 2026-12-27:** none of #717, #716, #715, #712, #711, #697, #696, #695, #694, #691, #689, #396 changes `search_screen.dart`, `search_results.dart`, `search_screen_test.dart`, `search_results_test.dart` or `active-search-results.md`. `index.md` is changed by #716, #711, #697, #696, #695, #694, #691, but none of them edits row 3, so only a line-level rebase is expected. No `ux_guidelines_test.dart` / `ux_known_issues.dart` change is planned (the a11y screen uses the empty query, which shows no notice), and no DD number is taken.
- **Goldens:** `active_search__populated` uses `GoldenFixtures.activeUser` (`showAll`), `no_results` has no rows: no image should change. If one does, stop and report rather than regenerate.
- **E2E (`app/integration_test/support/pages/search_page.dart`):** a typed query whose first page is all hidden now shows the loading skeleton while the next pages load. Suites wait on rows / StateViews, so no change is expected; CI's E2E jobs confirm.
- **Request count:** a search where nearly every match is hidden may fetch many pages in a row. That is the accepted cost of keeping the allergens on the device (AC); each step is one page of 20 and stops at a short page or a failure.
