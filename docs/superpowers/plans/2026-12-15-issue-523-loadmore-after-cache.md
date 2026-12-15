# No load-more on the cached offline list (#523) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A search result list served from `SearchCache` by the offline fallback is never extended with load-more pages that duplicate its rows.

**Architecture:** The offline fallback in `_SearchScreenContentState._search` (`app/lib/screens/search_screen.dart`) shows the cached list, which already holds every page that was loaded when it was saved, but leaves `_currentPage = 0` and `_hasMore = true`, so `_loadMore` fetches page 1 again and appends it. The fix sets `_hasMore = false` in the branch that shows the cached rows. `_loadMore` already returns early on `!_hasMore`, and the retry action ("נסה שוב") calls `_search`, which resets `_currentPage = 0` / `_hasMore = true` and re-derives `_hasMore` from the fresh page 0. `_loadMore` itself is not touched.

**Tech Stack:** Flutter/Dart, `shared_preferences` (mocked in tests), `flutter_test`.

**Spec:** GitHub issue #523 (`gh issue view 523 --repo Maortz/allergy-detector`). Non-visual logic fix; no Stitch screen spec covers paging state.

## Pre-existing state (already done, do not redo)

- Branch `agent/issue-523-loadmore-after-cache` exists in a git worktree based on `origin/master` at `bdfb536`, which includes PR #516 (#512, the offline fallback now lives in `_search`).
- `flutter pub get` has already run in `<repo>/app`.
- Execution starts at Task 1, Step 1. All paths are relative to `<repo>`, the worktree root. Flutter commands run from `<repo>/app`, e.g. `env -C <repo>/app flutter test`.
- Host rule: ONE shell command per Bash call. No `&&`, `;` or pipes. Use `git -C <repo>` instead of `cd`.

## Global Constraints

- Change only `app/lib/screens/search_screen.dart` and `app/test/search_screen_test.dart`.
- Do NOT edit `_loadMore`: open PR #525 (#521) rewrites its save call. Do NOT modify `app/lib/services/search_cache.dart` (open PR #519) or `app/lib/services/product_service.dart` (open PR #518).
- Tests use only `SearchCache`'s public API, shared by master and #519: `SearchCache.save(String query, List<Product> products, {DateTime? now})`, `SearchCache.load(String query, {DateTime? now})`. Never read storage keys.
- No `pumpAndSettle` in `search_screen_test.dart` (the focused field's cursor blinks, the skeleton shimmers). Use the file's `flush` pattern (5 × `tester.pump()`).
- RTL only; no LTR variants. No UI, layout or copy changes. Comments may quote the existing Hebrew copy.

## Review Focus

1. **Scrolling the cached fallback list while back online** (the issue's scenario: 40 rows cached, search fails, user scrolls before retry): no page>0 request, 40 rows shown, 40 unique rows saved. Pinned by Task 1 test `scrolling the cached list does not append duplicate pages`.
2. **Retry after the fallback**: "נסה שוב" refetches page 0, the offline banner goes away and paging works again (`_hasMore` derived from the fresh page). Pinned by Task 1 test `retry refetches page 0 and paging works again`.
3. **Typing a new query after the fallback**: `_search` resets `_hasMore = true` before the request, so the new query pages normally. Covered by the same reset path as retry; the existing #512 test `late load-more page of an old query is dropped` stays green.
4. **Fallback with no cached rows** (error view): no list is rendered, so no scroll and no load-more; `_hasMore` is left as is there on purpose (smallest diff). No new test.
5. **Clearing the field after the fallback**: the empty-query branch of `_search` resets `_hasMore = true` and `_loadMore` returns early for an empty query anyway. No new test.

---

## File Structure

- `app/lib/screens/search_screen.dart`: one assignment (plus a 3-line comment) in the cached-rows branch of the `catch` in `_search`. No new fields or helpers.
- `app/test/search_screen_test.dart`: one new `group('load more after the offline fallback (#523)', …)` inserted **between** the `overlay "+" FAB (#262)` group and the `request ordering (#512)` group, not appended at the end of `main()`, because #525 appends its `load-more cache TTL (#521)` group after the #512 group. The new group has its own `host`/`flush` helpers (same as the #512 group's) so no existing lines change, and it needs no new imports (#525 adds imports after `app_keys.dart`; leave the import block untouched). It reuses the file-level `_ControlledProductService`, `_Call` and `_product`.

---

### Task 1: The offline fallback stops paging on cached rows

**Files:**
- Modify: `app/lib/screens/search_screen.dart` (the `catch (e)` block of `_search`, around lines 209-223, the `if (cached != null && cached.isNotEmpty)` branch)
- Test: `app/test/search_screen_test.dart` (insert before the comment line `// #512 — focusing the field must not reload the unfiltered list, and a late`, around line 99)

**Interfaces:**
- Consumes: `_ControlledProductService` (`calls`, `answer(query, results)`, `fail(query, error)`), `_Call` (`query`, `page`, `completer`), `_product(String name)`; `AppKeys.searchField`; `SearchCache.save` / `SearchCache.load`.
- Produces: nothing public. Private state `_hasMore` is `false` while cached fallback rows are shown.

- [ ] **Step 1: Write the failing tests**

Insert this group into `main()` of `app/test/search_screen_test.dart`, directly after the closing `});` of `group('overlay "+" FAB (#262)', …)` and before the `// #512 — …` comment, separated by one blank line on each side:

```dart
  // #523 — the offline fallback shows the cached list, which already holds
  // every page that was loaded when it was saved. Scrolling it must not fetch
  // page 1 again and append rows the list already has. "נסה שוב" refetches
  // from page 0 and turns paging back on.
  group('load more after the offline fallback (#523)', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    final field = find.byKey(const ValueKey<String>(AppKeys.searchField));
    final offlineBanner = find.text('מצב לא מקוון - מציג תוצאות שמורות');

    /// Every product matching 'abc' on the server: two full pages of 20.
    final matching = [for (var i = 0; i < 40; i++) _product('מוצר $i')];

    Widget host(ProductService service) => MaterialApp(
          locale: const Locale('he'),
          supportedLocales: const [Locale('he')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: SearchScreenContent(
            userProfile: const UserProfile(),
            allergens: const [],
            onProfileUpdated: (_) {},
            productService: service,
          ),
        );

    /// Lets responses, the SharedPreferences-backed SearchCache and the
    /// resulting setState run. No pumpAndSettle: the focused field's cursor
    /// blinks and the loading skeleton shimmers.
    Future<void> flush(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
    }

    /// Rows the result list is built with (its `itemCount`).
    int shownRowCount(WidgetTester tester) {
      final list = tester.widget<ListView>(find.byType(ListView));
      return (list.childrenDelegate as SliverChildBuilderDelegate).childCount!;
    }

    /// Answers every pending load-more call the way a server that is back
    /// online would: page n holds rows n*20 .. n*20+19 of [matching].
    void answerLoadMore(_ControlledProductService service) {
      final pending = service.calls
          .where((c) => c.page > 0 && !c.completer.isCompleted)
          .toList();
      for (final c in pending) {
        c.completer.complete(matching.skip(c.page * 20).take(20).toList());
      }
    }

    /// Caches all 40 matching rows, searches 'abc' and fails the request, so
    /// the offline fallback shows the cached list.
    Future<void> showCachedFallback(
      WidgetTester tester,
      _ControlledProductService service,
    ) async {
      await SearchCache.save('abc', matching);
      await tester.pumpWidget(host(service));
      await tester.pump();
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, 'abc');
      await tester.pump();
      service.fail('abc', const SocketException('Connection refused'));
      await flush(tester);
      expect(offlineBanner, findsOneWidget);
      expect(shownRowCount(tester), 40);
    }

    testWidgets('scrolling the cached list does not append duplicate pages',
        (tester) async {
      final service = _ControlledProductService();
      await showCachedFallback(tester, service);

      // Connectivity is back; the user scrolls to the end before tapping
      // "נסה שוב". Any load-more request is answered by the server.
      for (var i = 0; i < 3; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -10000));
        await tester.pump();
        answerLoadMore(service);
        await flush(tester);
      }

      expect(shownRowCount(tester), 40);
      final saved = await SearchCache.load('abc');
      expect(saved, hasLength(40));
      expect({for (final p in saved!) p.id}, hasLength(40));
      expect(service.calls.where((c) => c.page > 0), isEmpty);
    });

    testWidgets('retry refetches page 0 and paging works again',
        (tester) async {
      final service = _ControlledProductService();
      await showCachedFallback(tester, service);

      await tester.tap(find.text('נסה שוב'));
      await tester.pump();
      expect(service.calls.last.query, 'abc');
      expect(service.calls.last.page, 0);
      service.answer('abc', matching.take(20).toList());
      await flush(tester);
      expect(offlineBanner, findsNothing);
      expect(shownRowCount(tester), 20);

      await tester.drag(find.byType(ListView), const Offset(0, -10000));
      await tester.pump();
      final pageOne = service.calls.singleWhere((c) => c.page == 1);
      expect(pageOne.query, 'abc');
      answerLoadMore(service);
      await flush(tester);

      expect(shownRowCount(tester), 40);
      final saved = await SearchCache.load('abc');
      expect({for (final p in saved!) p.id}, hasLength(40));
    });
  });
```

The retry test is a regression guard: it already passes on master and must stay green after the fix.

- [ ] **Step 2: Run the new group to verify the scenario test fails**

Run: `env -C <repo>/app flutter test test/search_screen_test.dart --plain-name "load more after the offline fallback (#523)"`
Expected: exactly 1 failure, `scrolling the cached list does not append duplicate pages`, with `Expected: <40>` / `Actual: <60>` at the first `shownRowCount` assertion after the scroll loop (pages 1 and 2 were appended). `retry refetches page 0 and paging works again` passes. (Confirmed during planning against `bdfb536`.) A compile error or a missing-finder failure means the test was pasted wrong; fix the test, not the app.

- [ ] **Step 3: Implement the fix in `app/lib/screens/search_screen.dart`**

In `_search`, inside the `catch (e)` block's `setState`, in the `if (cached != null && cached.isNotEmpty)` branch, add after `_error = null;`:

```dart
          // The cached list already holds every page loaded when it was
          // saved, so paging on from page 1 would append duplicate rows.
          // "נסה שוב" refetches from page 0 and turns paging back on (#523).
          _hasMore = false;
```

Do not change the `else` branch, `_loadMore`, `_loadInitialProducts`, `_retrySearch`, `_onSearchChanged` or any UI code.

- [ ] **Step 4: Run the file's tests to verify they pass**

Run: `env -C <repo>/app flutter test test/search_screen_test.dart`
Expected: `All tests passed!` with 14 tests (12 existing, including all 9 `request ordering (#512)` tests, plus the 2 new ones).

- [ ] **Step 5: Commit**

Run each command separately:

```bash
git -C <repo> add app/lib/screens/search_screen.dart app/test/search_screen_test.dart
```

```bash
git -C <repo> commit -m "fix(search): no load-more on the cached offline list (#523)" -m "The offline fallback showed the cached list, which already holds every page loaded when it was saved, but left paging on. Scrolling it once back online fetched page 1 again and appended and cached duplicate rows. The fallback now turns paging off; \"retry\" refetches from page 0 and turns it back on." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Verification, spec tracker, drift check, PR

**Files:**
- Read only: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`

**Interfaces:**
- Consumes: the Task 1 commit.
- Produces: pushed branch `agent/issue-523-loadmore-after-cache`, an open PR, an issue comment, the released claim.

- [ ] **Step 1: Install dependencies**

Run: `env -C <repo>/app flutter pub get`
Expected: exits 0.

- [ ] **Step 2: Analyze**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 3: Full test suite**

Run: `env -C <repo>/app flutter test`
Expected: all tests pass. Goldens are unaffected (no UI change). If a golden test fails only from platform pixel drift, re-run with `env -C <repo>/app flutter test --exclude-tags golden`, report both results in the PR body, and do not regenerate goldens. Any non-golden failure blocks the PR; investigate it with superpowers:systematic-debugging.

- [ ] **Step 4: A6 — spec tracker decision (no edit)**

Non-visual paging-state fix in `search_screen.dart` (`index.md` row 3, `active-search-results`, and its empty/error/loading state rows). No rendered UI, copy or layout changes, so every value in those rows stays correct. **Do not edit `index.md`** (and no DD numbers, goldens or a11y hotspot files are touched, so no hotspot coordination is needed). State this in the PR body.

- [ ] **Step 5: A7 — drift check**

Run: `git -C <repo> fetch origin`
Then run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: exactly two commits, this plan's `docs(plan)` commit and the Task 1 `fix(search)` commit. Any other commit → STOP and report `STOPPED foreign commits on branch`. A moved `origin/master` is fine; do not rebase unless the PR shows conflicts.

- [ ] **Step 6: Absolute-path check**

Run: `git -C <repo> grep -n -e "/hom[e]/" -e "/tm[p]/" -- docs/superpowers/plans/2026-12-15-issue-523-loadmore-after-cache.md app/lib/screens/search_screen.dart app/test/search_screen_test.dart`
Expected: no output. Fix any hit (amend with a new commit, never force-push) before pushing.

- [ ] **Step 7: Push**

Run: `git -C <repo> push -u origin agent/issue-523-loadmore-after-cache`
Expected: branch created on origin. Never force-push.

- [ ] **Step 8: Open the PR**

Run (one command; replace the two `<result>` markers with the real Step 2-3 output):

```bash
gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-523-loadmore-after-cache --title "fix(search): no load-more on the cached offline list (#523)" --body "Closes #523

## Change
- The offline fallback in \`_search\` now sets \`_hasMore = false\` when it shows cached rows. That list already holds every page loaded when it was saved, so paging from page 1 appended (and re-cached) duplicate rows.
- \"נסה שוב\" still calls \`_search\`, which refetches page 0 and re-derives \`_hasMore\` from the fresh results, so paging comes back after retry.
- \`_loadMore\`, \`SearchCache\` and \`ProductService\` are unchanged.

## Tests
New group \`load more after the offline fallback (#523)\` in \`app/test/search_screen_test.dart\`:
- the issue's scenario (40 rows cached, offline fallback, back online, scroll): 40 rows shown, 40 unique rows saved, no page>0 request (failed on master with 60 rows);
- retry refetches page 0 and paging appends page 1 again.

## Spec tracker
Non-visual logic fix; no row in \`docs/superpowers/specs/2026-05-19-stitch-screens/index.md\` changes.

## Overlap with #525 (#521)
No textual overlap expected: this PR does not touch \`_loadMore\` or the imports, and its test group sits before the #512 group while #525 appends after it. Semantic overlap: #525's test \`a page loaded onto offline rows is not cached\` scrolls offline cached rows and expects a page-1 request (\`singleWhere((c) => c.page == 1)\`). With this fix no such request is made, so whichever PR merges second must adjust that test (for example, assert that no page-1 request is made and the cache still holds the cached rows).

## Verification
- \`flutter analyze lib test\`: <result>
- \`flutter test\`: <result>

🤖 Generated with [Claude Code](https://claude.com/claude-code)"
```

Expected: prints the PR URL. Never merge.

- [ ] **Step 9: A9 — comment on the issue and release the claim**

Run: `gh issue comment 523 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: the offline fallback turns paging off while it shows cached rows, so they are never extended with duplicate pages; retry refetches page 0 and turns paging back on."`
Then run: `gh issue edit 523 --repo Maortz/allergy-detector --remove-label agent-in-progress`
Expected: both exit 0.

---

## Risks and notes

- **Option chosen.** The issue offers two fixes: guard `_loadMore` on `_isStaleData`, or set `_hasMore = false` when the cached list is shown. The second is chosen: it is one line in the fallback, leaves `_loadMore` (rewritten by #525) untouched, and reuses the existing `!_hasMore` early return. Both are equivalent for every path that sets `_isStaleData = true`, because that only happens in this branch, and every path that clears it (`_search` for a new query, retry or an empty query) also resets `_hasMore`.
- **Conflict risk with #525 (#521).** Textual: low. #525 edits `_loadMore`'s save call, adds a field and two lines to `_search`'s `try`/pre-request `setState`, adds three imports, and appends its group after the #512 group. This plan edits only the `catch` branch and inserts its group before the #512 group. Semantic: #525's `a page loaded onto offline rows is not cached` test will fail once both are on master (its `loadMore` helper's `singleWhere((c) => c.page == 1)` finds no call). Whichever PR lands second must update that test; the PR body says so.
- **#519 / #518.** Not touched. Tests use only `SearchCache.save`/`load` without storage keys, so they hold under #519's rewrite. #518 changes only product ordering in `ProductService`, which the fake service replaces.
- **Real clock in tests.** The new group uses no `AppServicesScope`, so the widget uses the production clock and the test saves/loads with the default `now`, as the existing #512 test `a late failure of an older typed query does not show its cached rows` does. All reads happen within seconds of the save, well inside the 30-minute TTL.
