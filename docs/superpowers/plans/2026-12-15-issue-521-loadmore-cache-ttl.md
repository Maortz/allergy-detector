# Load-more keeps the first page's cache time (#521) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Loading more search pages must never extend how long the earlier pages are served from `SearchCache`.

**Architecture:** `_SearchScreenContentState` (in `app/lib/screens/search_screen.dart`) remembers when page 0 of the shown query was fetched, using the injected `_clock`. `_loadMore` re-saves the whole list under that time instead of "now". It writes nothing when the new page is empty, when page 0's time is unknown (rows came from the offline cache), or when page 0 has already expired. `SearchCache` itself is not changed.

**Tech Stack:** Flutter/Dart, `shared_preferences` (mocked in tests), `flutter_test`, the issue #430 test seams (`AppServicesScope`, `E2EAppServices`, `ManualClock`).

**Spec:** GitHub issue #521 (`gh issue view 521 --repo Maortz/allergy-detector`). This is a non-visual logic fix. No Stitch screen spec covers cache timing.

## Pre-existing state (already done, do not redo)

- Branch `agent/issue-521-loadmore-cache-ttl` exists in a git worktree based on `origin/master` at `bdfb536`, which includes PR #516 (#512).
- `flutter pub get` has already run in `<repo>/app`.
- Execution starts at Task 1, Step 1. All paths below are relative to `<repo>`, the worktree root. Flutter commands run from `<repo>/app`, e.g. `env -C <repo>/app flutter test`.
- Host rule: run ONE shell command per Bash call. No `&&`, `;` or pipes. Use `git -C <repo>` instead of `cd`.

## Global Constraints

- Change only `app/lib/screens/search_screen.dart` and `app/test/search_screen_test.dart`. Do NOT modify `app/lib/services/search_cache.dart`, because open PR #519 (#515) rewrites it.
- Use only `SearchCache`'s public API, which master and PR #519 share: `SearchCache.save(String query, List<Product> products, {DateTime? now})`, `SearchCache.load(String query, {DateTime? now})`, `SearchCache.clear()`, `SearchCache.staleThreshold` (30 minutes). Tests must not read storage keys.
- Time comes from the injected `_clock` (`AppClock`), never `DateTime.now()` directly.
- Keep the diff in `_loadMore` small. Issue #523 will likely edit `_loadMore` and the offline fallback in the same file in a separate PR.
- No `pumpAndSettle` in `search_screen_test.dart` (the focused field's cursor blinks). Use the file's `flush` pattern (5 × `tester.pump()`).
- RTL only. No LTR test variants. No UI or copy changes.

## Review Focus

1. **Load-more after offline cached rows** (search failed, cached rows shown with the offline banner, user scrolls): the appended list must not be re-saved, because page 0's real fetch time is unknown. Pinned by Task 1 test `a page loaded onto offline rows is not cached`.
2. **Load-more after page 0 has already expired** (user idles more than 30 minutes, then scrolls): no write. Otherwise, on master, the shared timestamp moves back. After #519, the write would prune other fresh entries that are newer than page 0. Pinned by Task 1 test `a page loaded after the first page expired is not cached`.
3. **Empty next page** (end of results): no write at all. Pinned by Task 1 test `an empty next page writes nothing to the cache`.
4. **Query changed while a load-more is in flight**: the late page is dropped before any save, so it is never stored under a newer query's time. This is already pinned by the existing #512 test `late load-more page of an old query is dropped`. It must stay green.
5. **Device clock moved backwards between page 0 and load-more** (`now` earlier than page 0's time): the difference is negative, which is not greater than the threshold. The list is saved under page 0's time. That entry expires no later than page 0's own entry, so the acceptance criterion holds. No dedicated test.

---

## File Structure

- `app/lib/screens/search_screen.dart`: modify `_SearchScreenContentState`. Add one field, set it in `_search`, use it in `_loadMore`. No new files. The logic is three conditions on state the widget already owns, so a separate helper would add surface without making testing easier.
- `app/test/search_screen_test.dart`: add one `group('load-more cache TTL (#521)', …)` after the existing `request ordering (#512)` group. It reuses the file-level `_ControlledProductService` and `_product`. It has its own `host`/`flush` so the #512 group's lines stay untouched (less merge risk with #523).

---

### Task 1: Load-more re-saves under page 0's fetch time

**Files:**
- Modify: `app/lib/screens/search_screen.dart` (state fields around lines 78-79; `_loadMore` around lines 136-167; `_search` around lines 178-224)
- Test: `app/test/search_screen_test.dart` (imports at the top; new group appended before the closing `}` of `main()`, after the `request ordering (#512)` group)

**Interfaces:**
- Consumes: `AppServicesScope({required AppServices services, required Widget child})` (`package:app/core/app_services_scope.dart`); `E2EAppServices({ManualClock? clock})` and `E2EAppServices.defaultNow` (`package:app/e2e/e2e_app_services.dart`); `ManualClock(DateTime initial)`, `.advance(Duration)` (`package:app/e2e/manual_clock.dart`); the `SearchCache` API listed in Global Constraints.
- Produces: private state field `DateTime? _firstPageFetchedAt` on `_SearchScreenContentState`. No public API changes.

- [ ] **Step 1: Write the failing tests**

Add these imports to `app/test/search_screen_test.dart`, after `import 'package:app/core/app_keys.dart';`:

```dart
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/e2e/manual_clock.dart';
```

Append this group inside `main()`, after the closing `});` of `group('request ordering (#512)', …)`:

```dart
  // #521 — appending a load-more page re-saves the whole list under the query.
  // It must keep page 0's fetch time, so loading more never extends how long
  // the earlier pages are served from the cache.
  group('load-more cache TTL (#521)', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    final field = find.byKey(const ValueKey<String>(AppKeys.searchField));
    final firstFetch = E2EAppServices.defaultNow;

    Widget host(ProductService service, ManualClock clock) => AppServicesScope(
          services: E2EAppServices(clock: clock),
          child: MaterialApp(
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
          ),
        );

    /// Lets responses, the SharedPreferences-backed SearchCache and the
    /// resulting setState run. No pumpAndSettle: the focused field's cursor
    /// blinks.
    Future<void> flush(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
    }

    /// Searches 'abc' at [firstFetch] and answers with a full first page, so
    /// load-more can fire. Returns after page 0 is shown and cached.
    Future<void> searchFullPage(
      WidgetTester tester,
      _ControlledProductService service,
    ) async {
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, 'abc');
      await tester.pump();
      service.answer('abc', [for (var i = 0; i < 20; i++) _product('מוצר $i')]);
      await flush(tester);
    }

    /// Scrolls to the end and answers the page-1 request with [page].
    Future<void> loadMore(
      WidgetTester tester,
      _ControlledProductService service,
      List<Product> page,
    ) async {
      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pump();
      final pageOne = service.calls.singleWhere((c) => c.page == 1);
      expect(pageOne.query, 'abc');
      pageOne.completer.complete(page);
      await flush(tester);
    }

    testWidgets('a loaded page is cached but expires with the first page',
        (tester) async {
      final clock = ManualClock(firstFetch);
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service, clock));
      await tester.pump();
      await searchFullPage(tester, service);

      clock.advance(const Duration(minutes: 29));
      await loadMore(tester, service, [_product('עמוד שני')]);

      final beforeExpiry = await SearchCache.load(
        'abc',
        now: firstFetch.add(const Duration(minutes: 29)),
      );
      expect(beforeExpiry, hasLength(21));
      final afterExpiry = await SearchCache.load(
        'abc',
        now: firstFetch.add(const Duration(minutes: 31)),
      );
      expect(afterExpiry, isNull);
    });

    testWidgets('an empty next page writes nothing to the cache',
        (tester) async {
      final clock = ManualClock(firstFetch);
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service, clock));
      await tester.pump();
      await searchFullPage(tester, service);
      // Drop page 0's entry so any write by load-more would show up.
      await SearchCache.clear();

      clock.advance(const Duration(minutes: 29));
      await loadMore(tester, service, const []);

      expect(await SearchCache.load('abc', now: firstFetch), isNull);
    });

    testWidgets('a page loaded after the first page expired is not cached',
        (tester) async {
      final clock = ManualClock(firstFetch);
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service, clock));
      await tester.pump();
      await searchFullPage(tester, service);

      clock.advance(const Duration(minutes: 31));
      await loadMore(tester, service, [_product('עמוד שני')]);

      // Still only page 0, stored at its own fetch time.
      expect(await SearchCache.load('abc', now: firstFetch), hasLength(20));
    });

    testWidgets('a page loaded onto offline rows is not cached',
        (tester) async {
      final savedAt = firstFetch.subtract(const Duration(minutes: 5));
      await SearchCache.save(
        'abc',
        [for (var i = 0; i < 20; i++) _product('שמור $i')],
        now: savedAt,
      );
      final clock = ManualClock(firstFetch);
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service, clock));
      await tester.pump();
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, 'abc');
      await tester.pump();
      service.fail('abc', const SocketException('Connection refused'));
      await flush(tester);
      expect(find.text('מצב לא מקוון - מציג תוצאות שמורות'), findsOneWidget);

      await loadMore(tester, service, [_product('עמוד שני')]);

      // Still only the cached rows, stored at their own save time.
      expect(await SearchCache.load('abc', now: savedAt), hasLength(20));
    });
  });
```

- [ ] **Step 2: Run the new tests to verify they fail**

Run: `env -C <repo>/app flutter test test/search_screen_test.dart --plain-name "load-more cache TTL (#521)"`
Expected: 4 failures, all from the cache assertions, not from compile errors or missing finders:
- `a loaded page is cached but expires with the first page`: `Expected: null`, actual is a list of 21 products.
- `an empty next page writes nothing to the cache`: `Expected: null`, actual is a list of 20 products.
- `a page loaded after the first page expired is not cached`: expected length 20, actual length 21.
- `a page loaded onto offline rows is not cached`: expected length 20, actual length 21.

(This was confirmed during planning against master's `bdfb536`.)

- [ ] **Step 3: Implement the fix in `app/lib/screens/search_screen.dart`**

3a. Add this field to `_SearchScreenContentState`, directly after `bool _hasMore = true;`:

```dart
  /// When page 0 of the shown query was fetched; null while it loads or when
  /// the rows came from the offline cache. Load-more re-saves the list under
  /// this time so earlier pages keep their cache TTL (#521).
  DateTime? _firstPageFetchedAt;
```

3b. In `_search`, for the non-empty-query path:
- In the `setState` before the `try`, add `_firstPageFetchedAt = null;` after `_hasMore = true;`.
- In the `try`, capture the time once: `final fetchedAt = _clock.now();`. Pass it to the existing save: `await SearchCache.save(query, results, now: fetchedAt);`.
- In the success `setState`, after the `_isLatest` guard, add `_firstPageFetchedAt = fetchedAt;`.
- Leave the `catch` (offline fallback) branch unchanged. The field stays null there.

3c. In `_loadMore`, replace the `await SearchCache.save(query, _results, now: _clock.now());` call (after the `setState`) with:

```dart
      // Nothing new to cache for an empty page, rows served from the offline
      // cache, or a first page that has already expired.
      final fetchedAt = _firstPageFetchedAt;
      if (moreResults.isEmpty ||
          fetchedAt == null ||
          _clock.now().difference(fetchedAt) > SearchCache.staleThreshold) {
        return;
      }
      await SearchCache.save(query, _results, now: fetchedAt);
```

Read `_firstPageFetchedAt` only after the existing `if (!_isLatest(requestId)) return;` guard, so it belongs to the same request. Do not change `_loadInitialProducts`, the empty-query branch of `_search` (`_loadMore` returns early for an empty query), `_onSearchChanged`, `dispose`, or any UI code.

- [ ] **Step 4: Run the file's tests to verify they pass**

Run: `env -C <repo>/app flutter test test/search_screen_test.dart`
Expected: `All tests passed!` (15 tests in total: the 11 existing tests, including all #512 ones, plus the 4 new tests).

- [ ] **Step 5: Commit**

Run each command separately:

```bash
git -C <repo> add app/lib/screens/search_screen.dart app/test/search_screen_test.dart
```

```bash
git -C <repo> commit -m "fix(search): loading more pages keeps the first page's cache time (#521)" -m "_loadMore re-saved every loaded page with the current time, which restarted the 30-minute TTL for pages that were not fetched again. It now saves under page 0's fetch time, and skips the write for an empty page, offline-cached rows, or an already-expired first page." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Full verification, spec tracker, drift check, PR

**Files:**
- Read only: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`

**Interfaces:**
- Consumes: the Task 1 commit.
- Produces: pushed branch `agent/issue-521-loadmore-cache-ttl`, an open PR, and an issue comment.

- [ ] **Step 1: Install dependencies**

Run: `env -C <repo>/app flutter pub get`
Expected: exits 0.

- [ ] **Step 2: Analyze**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 3: Full test suite**

Run: `env -C <repo>/app flutter test`
Expected: all tests pass. Golden tests are unaffected (no UI change). If any golden test fails only because of platform pixel drift, re-run with `--exclude-tags golden`. Report both results in the PR body; do not regenerate goldens. Any non-golden failure blocks the PR. Investigate it with superpowers:systematic-debugging.

- [ ] **Step 4: A6 — spec tracker decision (no edit)**

This is a non-visual cache-timing fix in `search_screen.dart` (row 3, `active-search-results`). It changes no rendered UI, copy or layout. The row's Code (✓), V-Spec (✓) and V-Art (⚠ DD-4) values stay correct. **Do not edit `index.md`.** State this in the PR body.

- [ ] **Step 5: A7 — drift check**

Run: `git -C <repo> fetch origin`
Then run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: exactly two commits, this plan's `docs(plan)` commit and the Task 1 `fix(search)` commit. If any other commit shows up, STOP and report `STOPPED foreign commits on branch`. If `origin/master` has moved, that is fine; do not rebase unless the PR later shows conflicts.

- [ ] **Step 6: Absolute-path check**

Run: `git -C <repo> grep -n -e "/hom[e]/" -e "/tm[p]/" -- docs app/lib app/test`
Expected: no output for this branch's files (the plan and the two code files). Fix any hit before pushing.

- [ ] **Step 7: Push**

Run: `git -C <repo> push -u origin agent/issue-521-loadmore-cache-ttl`
Expected: the branch is created on origin. Never force-push.

- [ ] **Step 8: Open the PR**

Run (one command; put the real analyze/test results from Steps 2-3 in the body):

```bash
gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-521-loadmore-cache-ttl --title "fix(search): loading more pages keeps the first page's cache time (#521)" --body "Closes #521

## Change
- \`_SearchScreenContentState\` remembers when page 0 of the shown query was fetched (\`_firstPageFetchedAt\`, from the injected clock).
- \`_loadMore\` re-saves the list under that time instead of now, so loading more never extends how long earlier pages are served from the cache.
- No write for an empty next page, for rows served from the offline cache (fetch time unknown), or once page 0 has already expired.
- \`SearchCache\` is unchanged. Only its public \`save\`/\`load\` API is used, so this is independent of #519; the new tests were also checked against #519's \`SearchCache\`.

## Tests
4 new widget tests in \`app/test/search_screen_test.dart\` (group \`load-more cache TTL (#521)\`): expiry measured from the first fetch, empty page, expired first page, offline rows.

## Spec tracker
Non-visual logic fix; no row in \`docs/superpowers/specs/2026-05-19-stitch-screens/index.md\` changes.

## Verification
- \`flutter analyze lib test\`: <result>
- \`flutter test\`: <result>

🤖 Generated with [Claude Code](https://claude.com/claude-code)"
```

Expected: prints the PR URL. Never merge.

- [ ] **Step 9: A9 — comment on the issue and release the claim**

Run: `gh issue comment 521 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: load-more now re-saves under the first page's fetch time and skips the write for an empty page, offline rows or an expired first page."`
Then run: `gh issue edit 521 --repo Maortz/allergy-detector --remove-label agent-in-progress`
Expected: both exit 0.

---

## Risks and notes

- **Shared timestamp on master.** On master, `SearchCache` keeps one timestamp for all text queries. Saving under page 0's older time can only make other queries' entries expire earlier, never later. That is conservative: a cache miss means a network re-fetch, never stale data. After #519 lands, each entry has its own `saved_at`, and the effect is limited to this query.
- **Pruning after #519.** #519's `save` prunes entries that are stale relative to the `now` passed in, in either direction. The expired-page-0 guard in `_loadMore` avoids writing with a reference older than 30 minutes, so a late load-more cannot prune newer fresh entries.
- **Overlap with #523.** #523 will likely edit `_loadMore` and the offline fallback in this file. This diff touches only the save call at the end of `_loadMore`, plus three lines in `_search`, and adds a separate test group. A rebase there should be a small, local conflict at most. If #523 changes whether load-more can run on offline rows, the test `a page loaded onto offline rows is not cached` may need adjusting in that PR.
- **Open PRs checked during planning:** #519 (search_cache.dart, its tests), #518 and #524 (product_service.dart, product.dart), #502 (integration_test). None touches `search_screen.dart` or `search_screen_test.dart`. No shared hotspot files (`ux_guidelines_test.dart`, `ux_known_issues.dart`, spec `index.md`, DD numbers, goldens) are edited.
