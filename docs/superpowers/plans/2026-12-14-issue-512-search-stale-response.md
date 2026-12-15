# Issue #512: Search overlay stale-response fix (implementation plan)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stop `SearchScreenContent` from showing the unfiltered product list while a query is typed. Focusing the field must not start an extra load, and a slow older response must never replace newer results.

**Architecture:** A small pure-Dart `SearchRequestTracker` (in `app/lib/utils/`) numbers every list request and remembers the last requested trimmed query. `SearchScreenContent` asks it two things. Is the controller notification a new query? (If not, ignore it.) Is a response still the latest? (If not, drop it.) The explicit retry path skips the "new query" check, so retrying the same query still sends a request. Infinite-scroll `_loadMore` responses are checked against the latest id too, so a page of an old query is never appended to a new query's rows.

**Tech Stack:** Flutter 3.47.7 / Dart 3.13, `flutter_test`, `shared_preferences` mock store. No new dependencies.

**Spec:** GitHub issue #512 (`gh issue view 512 --repo Maortz/allergy-detector`). Related screen spec: `docs/superpowers/specs/2026-05-19-stitch-screens/active-search-results.md`. This is behaviour only: no layout, copy or token change.

**Branch / worktree:** The branch `agent/issue-512-search-stale-response` and its worktree already exist, based on `origin/master`. Execution starts at Task 1. Every path below is relative to `<repo>`, the worktree root. Run Flutter from `<repo>/app` (e.g. `env -C <repo>/app flutter test ...`). Use **one shell command per tool call**, with no `&&` or `;` chaining.

## Global Constraints

- The app is Hebrew and RTL only. Do not add LTR variants or LTR tests.
- Keep business logic out of widgets. Request ordering lives in `SearchRequestTracker`. The widget only calls it.
- No hard-coded colours or font sizes (`AppColors` / `AppTypography` / `AppSpacing`). This change adds no UI.
- Use `const` constructors wherever possible. Do not add any new disposable resources (the tracker holds no streams or timers).
- Change no Hebrew copy.
- Do not add a debounce. Spec divergence AS6 (300 ms debounce, `active-search-results.md` §7.7) is a separate issue and stays open.
- CI's blocking test step is `flutter test --exclude-tags golden`. Do not weaken CI. iOS stays a blocking check.
- Never use `pumpAndSettle` in `app/test/widgets/screens/search_scan_screen_test.dart` (its laser animation repeats forever). This plan does not touch that file. The new tests in `app/test/search_screen_test.dart` also avoid `pumpAndSettle` (the focused field's cursor blinks and the loading skeleton shimmers) and use explicit `pump()` calls.

## Review Focus

1. **Retry with an unchanged query.** "נסה שוב" after a failed `abc` search must request `abc` again, even though the query did not change. Pinned by the `retry re-requests the same query` test (Task 2).
2. **Clearing the field after a query.** Going from `abc` back to empty must reload the unfiltered list (`''` ≠ `'abc'`). Pinned by the `clearing the query reloads the unfiltered list` test (Task 2).
3. **Whitespace-only edits.** Typing `abc ` after `abc` trims to the same query, so it sends no request. This is intended (the issue asks for the *trimmed* query) and is covered by the tracker unit test `isNewQuery compares the exact string it is given` plus the widget's `trim()`.
4. **A late `_loadMore` page.** A page-1 response for `abc` that arrives after the user typed `xyz` must not be appended to the `xyz` rows, and `_isLoadingMore` must not stay stuck at `true`. Pinned by the `late load-more page of an old query is dropped` test (Task 2).
5. **A late failure of an older request.** An older request that *fails* after a newer one succeeded must not show the error StateView over the good rows. Pinned by the `late failure of an older request does not show an error` test (Task 2).

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `app/lib/utils/search_request_tracker.dart` | Create | Pure-Dart request numbering and last-query memory. |
| `app/test/utils/search_request_tracker_test.dart` | Create | Unit tests for the tracker. |
| `app/lib/screens/search_screen.dart` | Modify (`_SearchScreenContentState`, lines ~63–216) | Use the tracker in `_loadInitialProducts`, `_onSearchChanged`, `_retrySearch` and `_loadMore`. |
| `app/test/search_screen_test.dart` | Modify (append a new `group`) | Widget tests with a controllable fake `ProductService`. |
| `docs/superpowers/plans/2026-12-14-issue-512-search-stale-response.md` | Already committed | This plan. |

---

### Task 1: `SearchRequestTracker`

**Files:**
- Create: `app/lib/utils/search_request_tracker.dart`
- Test: `app/test/utils/search_request_tracker_test.dart`

**Interfaces:**
- Consumes: nothing.
- Produces (used by Task 2):
  - `class SearchRequestTracker` with an unnamed, non-const constructor (it holds mutable state).
  - `String? get lastQuery`: query of the latest `begin`, `null` before the first one.
  - `bool isNewQuery(String query)`: `query != lastQuery`.
  - `int begin(String query)`: records `query` as `lastQuery` and returns the next id. Ids start at 1 and strictly increase.
  - `int get latestId`: id of the latest `begin`, `0` before the first one. It does **not** start a request (used by `_loadMore` to tag a page request).
  - `bool isLatest(int id)`: `id == latestId`.

- [ ] **Step 1: Write the failing test** in `app/test/utils/search_request_tracker_test.dart`:

```dart
import 'package:app/utils/search_request_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SearchRequestTracker (#512)', () {
    test('starts with no request', () {
      final tracker = SearchRequestTracker();
      expect(tracker.lastQuery, isNull);
      expect(tracker.latestId, 0);
      expect(tracker.isNewQuery(''), isTrue);
    });

    test('begin returns strictly increasing ids; only the newest is latest',
        () {
      final tracker = SearchRequestTracker();
      final first = tracker.begin('');
      final second = tracker.begin('abc');

      expect(second, greaterThan(first));
      expect(tracker.latestId, second);
      expect(tracker.isLatest(first), isFalse);
      expect(tracker.isLatest(second), isTrue);
    });

    test('begin records the query as lastQuery', () {
      final tracker = SearchRequestTracker()..begin('abc');
      expect(tracker.lastQuery, 'abc');
      expect(tracker.isNewQuery('abc'), isFalse);
      expect(tracker.isNewQuery(''), isTrue);
      expect(tracker.isNewQuery('abcd'), isTrue);
    });

    test('isNewQuery compares the exact string it is given', () {
      // Callers trim first; the tracker itself does not normalise.
      final tracker = SearchRequestTracker()..begin('abc');
      expect(tracker.isNewQuery('abc '), isTrue);
    });

    test('reading latestId does not start a request', () {
      final tracker = SearchRequestTracker();
      final id = tracker.begin('abc');
      expect(tracker.latestId, id);
      expect(tracker.latestId, id);
      expect(tracker.isLatest(id), isTrue);
    });
  });
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `env -C <repo>/app flutter test test/utils/search_request_tracker_test.dart`
Expected: FAIL with a compile error (`search_request_tracker.dart` / `SearchRequestTracker` not found).

- [ ] **Step 3: Implement `SearchRequestTracker`** in `app/lib/utils/search_request_tracker.dart` with exactly the members in the Interfaces block (private `int _latestId = 0;` and `String? _lastQuery;`). Add a class dartdoc that says why it exists. The controller also notifies on selection-only changes (the caret placed on first focus) and responses can arrive out of order, so a request is applied only while it is the latest (#512).

- [ ] **Step 4: Run the test to verify it passes**

Run: `env -C <repo>/app flutter test test/utils/search_request_tracker_test.dart`
Expected: PASS (5 tests).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/utils/search_request_tracker.dart app/test/utils/search_request_tracker_test.dart
```
```bash
git -C <repo> commit -m "feat(search): add SearchRequestTracker for latest-request ordering (#512)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Wire the tracker into `SearchScreenContent`

**Files:**
- Modify: `app/lib/screens/search_screen.dart` (`_SearchScreenContentState`: fields ~71–78, `_loadInitialProducts` ~89–112, `_loadMore` ~130–161, `_onSearchChanged` ~163–211, `_retrySearch` ~216)
- Test: `app/test/search_screen_test.dart` (append a new top-level `group` inside `main()`, after the existing `overlay "+" FAB (#262)` group)

**Interfaces:**
- Consumes: `SearchRequestTracker` from Task 1 (`begin`, `isNewQuery`, `latestId`, `isLatest`).
- Produces: no public API change. `SearchScreenContent`'s constructor, `effectiveFilterLevel`, `SearchLoadingSkeleton` and `SearchLoadingSkeletonRow` stay unchanged.

- [ ] **Step 1: Write the failing widget tests.** Append to `app/test/search_screen_test.dart`. Add these imports at the top of the file (keep the existing ones): `dart:async`, `dart:io` (for `SocketException`), `package:app/core/app_keys.dart`, `package:app/models/product.dart`, `package:app/services/product_service.dart`. Add these top-level helpers below `main()`:

```dart
/// One recorded `searchProducts` call whose response the test controls.
class _Call {
  _Call(this.query, this.page);
  final String query;
  final int page;
  final Completer<List<Product>> completer = Completer<List<Product>>();
}

/// Fake [ProductService] that answers only when the test completes a call,
/// so tests can make responses arrive in any order (#512).
class _ControlledProductService extends ProductService {
  _ControlledProductService()
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  final List<_Call> calls = <_Call>[];

  List<String> get queries => [for (final c in calls) c.query];

  /// Page-0 calls for [query] that have not been answered yet.
  Iterable<_Call> _pending(String query) => calls.where(
      (c) => c.query == query && c.page == 0 && !c.completer.isCompleted);

  void answer(String query, List<Product> results) {
    for (final c in _pending(query).toList()) {
      c.completer.complete(results);
    }
  }

  void fail(String query, Object error) {
    for (final c in _pending(query).toList()) {
      c.completer.completeError(error);
    }
  }

  @override
  Future<List<Product>> searchProducts(
    String query, {
    int page = 0,
    int limit = 20,
  }) {
    final call = _Call(query, page);
    calls.add(call);
    return call.completer.future;
  }
}

Product _product(String name) => Product(id: name, nameHe: name);
```

Then add this group inside `main()`:

```dart
  // #512 — focusing the field must not reload the unfiltered list, and a late
  // older response must never overwrite newer results.
  group('request ordering (#512)', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    final field = find.byKey(const ValueKey<String>(AppKeys.searchField));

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

    testWidgets('focusing the empty field does not reload the list',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      service.answer('', [_product('כל המוצרים')]);
      await flush(tester);
      expect(service.queries, ['']);

      await tester.showKeyboard(field);
      await flush(tester);

      expect(service.queries, ['']);
    });

    testWidgets('typing after the initial load sends only the typed query',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      service.answer('', [_product('כל המוצרים')]);
      await flush(tester);

      await tester.enterText(field, 'abc');
      await tester.pump();

      expect(service.queries, ['', 'abc']);
    });

    testWidgets('a late initial load does not overwrite the typed results',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      // The initial '' load is still in flight when the user types.
      await tester.enterText(field, 'abc');
      await tester.pump();

      service.answer('abc', [_product('התאמה')]);
      await flush(tester);
      expect(find.text('התאמה'), findsOneWidget);

      service.answer('', [_product('כל המוצרים')]);
      await flush(tester);

      expect(find.text('התאמה'), findsOneWidget);
      expect(find.text('כל המוצרים'), findsNothing);
    });

    testWidgets('late failure of an older request does not show an error',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      await tester.enterText(field, 'abc');
      await tester.pump();

      service.answer('abc', [_product('התאמה')]);
      await flush(tester);
      service.fail('', const SocketException('Connection refused'));
      await flush(tester);

      expect(find.text('התאמה'), findsOneWidget);
      expect(find.text('שגיאה בטעינת תוצאות'), findsNothing);
    });

    testWidgets('retry re-requests the same query', (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, 'abc');
      await tester.pump();
      service.fail('abc', const SocketException('Connection refused'));
      await flush(tester);
      expect(find.text('שגיאה בטעינת תוצאות'), findsOneWidget);

      await tester.tap(find.text('נסה שוב'));
      await tester.pump();

      expect(service.queries.where((q) => q == 'abc'), hasLength(2));
    });

    testWidgets('clearing the query reloads the unfiltered list',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, 'abc');
      await tester.pump();
      service.answer('abc', [_product('התאמה')]);
      await flush(tester);

      await tester.enterText(field, '');
      await tester.pump();

      expect(service.queries, ['', 'abc', '']);
    });

    testWidgets('late load-more page of an old query is dropped',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, 'abc');
      await tester.pump();
      // A full page (20 rows) so _hasMore is true and load-more can fire.
      service.answer('abc', [for (var i = 0; i < 20; i++) _product('מוצר $i')]);
      await flush(tester);

      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pump();
      final pageOne = service.calls.singleWhere((c) => c.page == 1);
      expect(pageOne.query, 'abc');

      await tester.enterText(field, 'xyz');
      await tester.pump();
      service.answer('xyz', [_product('חדש')]);
      await flush(tester);
      pageOne.completer.complete([_product('מאוחר')]);
      await flush(tester);

      expect(find.text('חדש'), findsOneWidget);
      expect(find.text('מאוחר'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/search_screen_test.dart`
Expected: FAIL. At minimum, `focusing the empty field does not reload the list` (actual `['', '']`), `typing after the initial load sends only the typed query` (actual `['', '', 'abc']`), `a late initial load does not overwrite the typed results`, `late failure of an older request does not show an error` and `late load-more page of an old query is dropped` fail. `retry re-requests the same query` and `clearing the query reloads the unfiltered list` are regression guards and may already pass. The existing 3 tests still pass. If a "should fail" test passes here, stop and investigate with superpowers:systematic-debugging before you change any app code.

- [ ] **Step 3: Implement the fix in `app/lib/screens/search_screen.dart`.**
  - Import `../utils/search_request_tracker.dart`. Add a field `final _requests = SearchRequestTracker();` next to the other state fields, with a one-line comment that references #512.
  - Add a private helper `bool _isLatest(int requestId) => mounted && _requests.isLatest(requestId);`.
  - `_loadInitialProducts()`: first line `final requestId = _requests.begin('');`. Add `_isLoadingMore = false;` to its opening `setState`. In both the success and the `catch` branches, replace `if (mounted)` with `if (!_isLatest(requestId)) return;` and then the existing `setState`.
  - Make `_onSearchChanged` a plain `void` listener: read `final query = _searchController.text.trim();`, `if (!_requests.isNewQuery(query)) return;`, then `_search(query);`. Add a comment: the controller also notifies on selection-only changes (caret placed on first focus), and those must not start a request (#512).
  - Move the old body of `_onSearchChanged` into `Future<void> _search(String query)`, unchanged except for the following. The empty-query branch stays as it is (reset `_error`/`_isStaleData`/`_currentPage`/`_hasMore`, then `_loadInitialProducts()`, which calls `begin('')` itself). In the non-empty branch, `final requestId = _requests.begin(query);` comes before the opening `setState`, and that `setState` also sets `_isLoadingMore = false`. Keep `await SearchCache.save(query, results, now: ...)` before the latest check (a correct result for its own query may still be cached). Then use `if (!_isLatest(requestId)) return;` in place of each `if (mounted)`, both after the save and after `SearchCache.load` in the `catch`.
  - `_retrySearch()` becomes `void _retrySearch() => _search(_searchController.text.trim());`. Update its dartdoc: retry skips the unchanged-query check on purpose, so the same query is requested again.
  - `_loadMore()`: after the early-return guard, capture `final requestId = _requests.latestId;` and `final query = _searchController.text.trim();`. Use `query` for both `searchProducts(query, page: ...)` and `SearchCache.save(query, ...)`. In the success and `catch` branches, replace `if (mounted)` with `if (!_isLatest(requestId)) return;`. A newer search has already reset `_isLoadingMore` in its own `setState`, so the dropped page leaves no spinner behind.
  - Leave unchanged: the build method, copy, and the `result == true` → `_loadInitialProducts()` call in the product-card `onTap` (`ProductDetailsScreen` never pops `true` today; see Risks).

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/search_screen_test.dart`
Expected: PASS (all 10 tests: 3 existing + 7 new).

- [ ] **Step 5: Run the active-search goldens to confirm no visual change** (this host runs Linux with Flutter 3.47.7, so baselines are comparable)

Run: `env -C <repo>/app flutter test --tags golden test/goldens/active_search_golden_test.dart`
Expected: PASS. Do **not** regenerate goldens. If it fails, inspect the diff images under `app/test/goldens/failures/`. A real pixel change means the fix changed the rendered state, so investigate and do not update baselines.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/screens/search_screen.dart app/test/search_screen_test.dart
```
```bash
git -C <repo> commit -m "fix(search): ignore caret-only changes and drop stale search responses (#512)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Full verification

- [ ] **Step 1:** `env -C <repo>/app flutter pub get`. Expected: exit 0.
- [ ] **Step 2:** `env -C <repo>/app flutter analyze lib test`. Expected: `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app flutter test --exclude-tags golden`. Expected: all tests pass (this is CI's blocking step).
- [ ] **Step 4:** `env -C <repo>/app flutter test`. Expected: all tests pass. If only golden tests unrelated to the search screen fail, note them in the PR body as already failing (compare by running the same command on `origin/master` in a scratch worktree). Do not regenerate them.

---

### A6: Spec index

`docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not materially affected**. The fix changes only request ordering in `search_screen.dart` (row 3, `active-search-results`). It changes no rendered state, layout, copy or spec divergence, and AS6 (debounce) stays open. Leave the Code / V-Spec / V-Art columns unchanged. No DD is added. `app/test/a11y/ux_guidelines_test.dart` and `ux_known_issues.dart` are untouched. No goldens are regenerated.

### A7: Drift check

- [ ] `git -C <repo> fetch origin`
- [ ] `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's commits (plan, Task 1, Task 2). If any other commit appears, **STOP** and report `STOPPED foreign commits on branch`.

### A8: Commit, push, PR

- [ ] `git -C <repo> status --short`. Expected: clean (everything is committed in Tasks 1–2).
- [ ] `git -C <repo> push -u origin agent/issue-512-search-stale-response`
- [ ] Open the PR with `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-512-search-stale-response --title "fix(search): focusing the field no longer reloads the list; stale responses are dropped (#512)" --body-file <file>`. Write the body to a scratch file first. It contains:
  - `Closes #512`
  - Summary: the new `SearchRequestTracker` (`app/lib/utils/`); the `_onSearchChanged` change (selection-only notifications ignored); latest-request checks in the initial load, query search and `_loadMore`; retry still re-requests the same query.
  - Tests: 5 tracker unit tests and 7 widget tests with a controllable fake `ProductService`.
  - Results: paste the `flutter analyze lib test` summary line and the `flutter test` pass count.
  - Goldens: none regenerated (`active_search_golden_test.dart` passes unchanged).
  - Notes: PR #502 (`search_page.dart`, the extra wait after focusing) and PR #511 (`product_flow_page.dart`) work around this bug in their page objects. Their waits still pass with the fix (a "load finished" wait is satisfied immediately when no load starts), and they can be simplified in a follow-up.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- Never merge, never force-push.

### A9: Close out

- [ ] `gh issue comment 512 --repo Maortz/allergy-detector --body "Fix in PR #<n>: <pr-url>"`
- [ ] `gh issue edit 512 --repo Maortz/allergy-detector --remove-label agent-in-progress`

---

## Risks

- **Open-PR overlap: none at file level.** The open PRs' changed files were checked on 2026-12-14. #502 (`integration_test/support/pages/search_page.dart`, suite B), #508 (suite C, runner scripts), #511 (suite D, `integration_test/support/pages/product_flow_page.dart`), #493 (runner script, E2E docs, `CLAUDE.md`, docker) and #396 (pipeline skills, CI, docker) touch none of `app/lib/screens/search_screen.dart`, `app/test/search_screen_test.dart` or the new `app/lib/utils/` / `app/test/utils/` files. There are no merge conflicts to expect. Behavioural coupling: #502's `SearchPage.open()` shows the keyboard and then waits for "skeleton gone and (cards or StateView present)". After this fix no second load starts, so that wait returns at once and still passes.
- **`ActiveSearchScreen` (`app/lib/screens/active_search_screen.dart`) is not touched.** The bug and the fix are in `SearchScreenContent` only.
- **Same trimmed query, no request.** Typing a trailing space no longer re-queries. This is intended (issue: "return early when the trimmed query equals the last one that was requested"). Explicit retry still re-queries.
- **`result == true` reload after product details.** The `onTap` handler reloads the *unfiltered* list when `ProductDetailsScreen` returns `true`, even with a query typed. Today `ProductDetailsScreen` never pops `true`, so this path is dead. It is left as it is (out of scope). With this fix it would at least be numbered and could not be overwritten by an older response.
- **Debounce (AS6) is still missing.** Every keystroke still sends a request. Out-of-order responses can no longer win, but the request count is unchanged.
