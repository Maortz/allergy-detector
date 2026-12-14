# Search results in ascending name order (#514) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `ProductService.searchProducts` returns products sorted by `name_he` ascending (א to ת, `01` before `12`) for both the initial list and a typed query, with a unit test that pins the PostgREST `order` parameter.

**Architecture:** One-line fix in each branch of `searchProducts`: pass `ascending: true` to `.order('name_he')`. `postgrest` 2.9.2 declares `order(String column, {bool ascending = false, ...})` and emits `order=<column>.desc.nullslast` by default, so today both lists come back Z to A. A new service test runs the real `SupabaseClient` → PostgREST builder chain against a recording `http.BaseClient` (the pattern already used in `app/test/unit/services/community_review_controller_test.dart`) and asserts the `order` query parameter, so the direction cannot silently regress.

**Tech Stack:** Flutter / Dart, `supabase_flutter` (`postgrest` 2.9.2), `package:http`, `flutter_test`.

**Spec:** GitHub issue #514 (`gh issue view 514 --repo Maortz/allergy-detector`). No screen spec in `docs/superpowers/specs/2026-05-19-stitch-screens/` prescribes a search ordering, so no spec doc changes.

**Branch / worktree:** Already created by the planner: branch `agent/issue-514-search-order-ascending`, worktree based on `origin/master` at `7eed976`. In this plan `<repo>` means that worktree's root. Execution starts at Task 1; do not create another branch or worktree.

## Global Constraints

- Host rules: ONE shell command per Bash call (no `&&` / `;`), absolute paths, `git -C <repo>` instead of `cd`. Flutter commands run from `app/`: `env -C <repo>/app flutter ...` (Flutter is `$HOME/development/flutter/bin/flutter`, on PATH as `flutter`).
- Never merge a PR, never force-push. Do not touch the main checkout.
- App is Hebrew RTL-only; this change adds no UI and no LTR anything.
- CI gates: `flutter analyze lib test` must report 0 issues; `flutter test --exclude-tags golden` must pass. iOS build is a blocking CI check — do not touch CI config.
- Services take a `SupabaseClient` in their constructor; keep it that way (no singletons, no logic moved into widgets).
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- No `index.md` / DD / `ux_guidelines_test.dart` / `ux_known_issues.dart` changes (see A6).
- No golden regeneration: every golden and widget test injects a fake `ProductService` whose `searchProducts` override returns a canned list (`app/test/goldens/support/golden_fakes.dart:39`, `app/test/a11y/ux_fixtures.dart:132`, `app/test/widgets/e2e_keys_test.dart:51`), so no fixture's visible order changes.

## Review Focus

1. **Typed query branch forgotten** — only one branch fixed. Covered: Task 1 has one test per branch.
2. **Pagination (`page > 0`)** — the order must hold on every page, else page 2 restarts from the other end. Covered: Task 1's typed-query test calls with `page: 1` and asserts both the order and the `offset`/`limit` params.
3. **Client reorders the server rows** — the mapping in `searchProducts` must keep the server order (no `Map`/`Set` reordering when attaching allergens). Covered: Task 1 test `keeps the server row order when attaching allergens`.
4. **Hebrew query text encoding** — the `like` filter must still carry the Hebrew pattern intact next to the new order param. Covered: typed-query test asserts `name_he` = `like.%חלב%`.
5. **Search cache serving stale descending lists** — `SearchCache` (30-min TTL) may hold a list fetched before the upgrade; it expires on its own and no migration is needed. No test; noted in the PR body.

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `app/lib/services/product_service.dart` | Modify lines 18 and 26 | `searchProducts` orders by `name_he` ascending in both branches |
| `app/test/unit/services/product_service_test.dart` | Modify (add a recording HTTP client + a new `group`) | Pins the PostgREST `order` param and the preserved row order |
| `docs/testing/e2e-suites.md` | Modify only if PR #502 has merged (Task 2) | Flip the "`name_he`, descending" note to ascending |
| `docs/superpowers/plans/2026-12-15-issue-514-search-order-ascending.md` | Already committed | This plan |

---

### Task 1: Order search results by `name_he` ascending

**Files:**
- Modify: `app/lib/services/product_service.dart:18` and `:26`
- Test: `app/test/unit/services/product_service_test.dart`

**Interfaces:**
- Consumes: `ProductService(SupabaseClient client)`; `Future<List<Product>> searchProducts(String query, {int page = 0, int limit = 20})` — signature unchanged.
- Produces: nothing new for later tasks.

- [ ] **Step 1: Write the failing tests**

In `app/test/unit/services/product_service_test.dart` add these imports at the top (keep the existing ones):

```dart
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/services/product_service.dart';
```

Add above `void main()` a private recording client and a factory (same shape as `_RecordingHttpClient` in `community_review_controller_test.dart`; do not import from that file — it is private there):

```dart
/// Captures every PostgREST request and answers with a canned JSON body, so
/// the tests exercise the real `.from().select().order()` chain.
class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient(this._bodyForRequest);

  final String Function(http.BaseRequest request) _bodyForRequest;
  final List<http.Request> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    return http.StreamedResponse(
      Stream.value(utf8.encode(_bodyForRequest(request))),
      200,
      request: request,
      headers: {'content-type': 'application/json'},
    );
  }
}

ProductService _serviceWith(_RecordingHttpClient httpClient) => ProductService(
      SupabaseClient(
        'http://localhost',
        'anon-key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );

bool _isProducts(http.BaseRequest r) =>
    r.url.path.endsWith('/rest/v1/products');
```

Inside `main()`, after the existing `group('ProductService', ...)`, add:

```dart
  group('ProductService.searchProducts ordering (#514)', () {
    test('an empty query orders by name_he ascending', () async {
      final httpClient = _RecordingHttpClient((_) => '[]');

      await _serviceWith(httpClient).searchProducts('');

      final uri = httpClient.requests.single.url;
      expect(uri.path, endsWith('/rest/v1/products'));
      expect(uri.queryParameters['order'], startsWith('name_he.asc.'));
    });

    test('a typed query orders by name_he ascending on every page', () async {
      final httpClient = _RecordingHttpClient((_) => '[]');

      await _serviceWith(httpClient).searchProducts('חלב', page: 1);

      final uri = httpClient.requests.single.url;
      expect(uri.queryParameters['order'], startsWith('name_he.asc.'));
      expect(uri.queryParameters['name_he'], 'like.%חלב%');
      expect(uri.queryParameters['offset'], '20');
      expect(uri.queryParameters['limit'], '20');
    });

    test('keeps the server row order when attaching allergens', () async {
      final httpClient = _RecordingHttpClient((req) => _isProducts(req)
          ? jsonEncode([
              {'id': 'p1', 'name_he': 'סדרת בדיקה 01', 'brands': null},
              {'id': 'p2', 'name_he': 'סדרת בדיקה 02', 'brands': null},
              {'id': 'p3', 'name_he': 'סדרת בדיקה 12', 'brands': null},
            ])
          : jsonEncode([
              {
                'product_id': 'p3',
                'allergen_id': 'milk',
                'severity': 'contains',
                'allergens': {'name_he': 'חלב'},
              },
              {
                'product_id': 'p1',
                'allergen_id': 'gluten',
                'severity': 'may_contain',
                'allergens': {'name_he': 'גלוטן'},
              },
            ]));

      final results = await _serviceWith(httpClient).searchProducts('סדרת');

      expect(results.map((p) => p.nameHe),
          ['סדרת בדיקה 01', 'סדרת בדיקה 02', 'סדרת בדיקה 12']);
      expect(results.first.allergens.single.allergenId, 'gluten');
      expect(results.last.allergens.single.allergenId, 'milk');
    });
  });
```

(`postgrest` 2.9.2's `range(from, to)` emits `offset=<from>` and `limit=<to - from + 1>` query params, and `order()` emits `<column>.<asc|desc>.<nullsfirst|nullslast>` — verified at planning time.)

- [ ] **Step 2: Run tests to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/services/product_service_test.dart`
Expected: the two `orders by name_he ascending` tests FAIL (actual `order` is `name_he.desc.nullslast`); `keeps the server row order...` PASSES (it is a guard, not a red test); the five pre-existing tests PASS. (The planner dry-ran these exact tests against master and against the fix: red then green as described.)

- [ ] **Step 3: Implement the fix in `app/lib/services/product_service.dart`**

In both branches of `searchProducts`, change `.order('name_he')` to `.order('name_he', ascending: true)`. Above the first one add a one-line comment: `// postgrest's order() defaults to descending; results list א→ת (#514).` Change nothing else in the file.

- [ ] **Step 4: Run tests to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/product_service_test.dart`
Expected: all 8 tests PASS.

- [ ] **Step 5: Full verification (one command per call)**

1. `env -C <repo>/app flutter pub get` — expected: "Got dependencies!" (or "Resolving dependencies... Got dependencies!").
2. `env -C <repo>/app flutter analyze lib test` — expected: `No issues found!`
3. `env -C <repo>/app flutter test --exclude-tags golden` — expected: `All tests passed!`

No golden run is needed (no golden fixture's visible order changes, see Global Constraints). If any widget test other than the ones above fails, stop and diagnose with superpowers:systematic-debugging; it should not be possible since every widget test fakes `searchProducts`.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/services/product_service.dart app/test/unit/services/product_service_test.dart
```
```bash
git -C <repo> commit -m "fix(search): list results in ascending name order (#514)

postgrest 2.9.2 order() defaults to ascending: false, so searchProducts
returned both the initial list and typed queries Z to A. Pass
ascending: true in both branches and pin the order param with a
recording-HTTP service test.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: E2E doc note (only if PR #502 has merged)

The issue asks to update the "sorted ... descending" note that PR #502 adds to `docs/testing/e2e-suites.md` (§9). On `origin/master` at planning time that note does not exist (#502 is open). `SearchPage.scrollTo` in #502 says only "Rows are sorted by the backend, so callers never assume an order." — no direction, so it needs no change.

**Files:**
- Modify (conditional): `docs/testing/e2e-suites.md`

- [ ] **Step 1: Check whether #502 landed**

Run: `git -C <repo> fetch origin`
Then: `git -C <repo> grep -n -i "descending" origin/master -- docs/testing app/integration_test`

- [ ] **Step 2a: If Step 1 printed nothing** — skip to A6. Record in the PR body (Task A8) that the #502 doc note is handled by a comment on #502 (A9).

- [ ] **Step 2b: If Step 1 printed matches**
1. `git -C <repo> merge --no-edit origin/master` (a normal merge, never a rebase or force-push).
2. In each matched line, change the direction word only: in `docs/testing/e2e-suites.md`, "sorted by the backend (`name_he`, descending)" becomes "sorted by the backend (`name_he`, ascending)". Leave any order-agnostic wording as is.
3. `git -C <repo> add docs/testing/e2e-suites.md`
4. `git -C <repo> commit -m "docs(e2e): search results are sorted ascending (#514)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`
5. Re-run Task 1 Step 5 commands 2 and 3 (analyze, test) — the merge brought in new code.

This task changes docs only, never an `integration_test/` or `scripts/e2e/` file. State that in the PR body.

---

### A6: Screen index

No `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` change. The fix is in the service layer; no screen's implementation, V-Spec or V-Art status changes (Active Search row #3 stays as is), and no spec prescribes search ordering. No DD is added.

### A7: Drift check

1. `git -C <repo> fetch origin`
2. `git -C <repo> log origin/master..HEAD --oneline`

Expected: only this branch's commits (the plan commit, Task 1's fix, and, if Task 2b ran, the merge commit plus the doc commit). If any other commit appears, stop and return `STOPPED foreign commits on branch`.

### A8: Push and PR

1. `git -C <repo> push -u origin agent/issue-514-search-order-ascending`
2. `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-514-search-order-ascending --title "fix(search): list results in ascending name order (#514)" --body-file <body file in the session scratchpad>`

PR body (fill in the real command results):

```markdown
Closes #514

## Change
- `ProductService.searchProducts` now passes `ascending: true` to `.order('name_he')` in both the initial-list and typed-query branches. `postgrest` 2.9.2's `order()` defaults to descending, so both lists came back ת to א / `12` before `01`.
- New tests in `app/test/unit/services/product_service_test.dart` run the real PostgREST builder against a recording HTTP client and pin `order=name_he.asc.*` for both branches (including page 2), plus a guard that the client keeps the server row order when attaching allergens.
- Cached search lists (`SearchCache`, 30-min TTL) fetched before the upgrade expire on their own.
- E2E: no `integration_test/` or `scripts/e2e/` file changed. <Either: "The #502 doc note was flipped to ascending in docs/testing/e2e-suites.md (docs only, not re-run live)." Or: "#502 is not merged yet; its docs/testing/e2e-suites.md note saying `name_he`, descending is flagged on #502.">
- Goldens: none regenerated; every golden fakes `searchProducts`, so no screen's visible order changes.

## Verification
- `flutter analyze lib test`: <result>
- `flutter test --exclude-tags golden`: <result>

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

### A9: Close the loop

1. `gh issue comment 514 --repo Maortz/allergy-detector --body "Implemented in <PR URL>."`
2. `gh issue edit 514 --repo Maortz/allergy-detector --remove-label agent-in-progress`
3. Only if Task 2 took path 2a: `gh pr comment 502 --repo Maortz/allergy-detector --body "Heads-up from #514 (<PR URL>): search results are now sorted by name_he ascending, so the docs/testing/e2e-suites.md §9 note '(\`name_he\`, descending)' should read ascending. Suite B's assertions are order-agnostic, so no test change is needed."`

---

## Risks / open PR interactions

Changed files of every open PR were listed at planning time; none touches `app/lib/services/product_service.dart` or `app/test/unit/services/product_service_test.dart`, so no textual conflict is expected.

- **#502 (issue 433, E2E Suite B):** adds `docs/testing/e2e-suites.md` text "sorted by the backend (`name_he`, descending)" (Task 2 handles it either way). Its assertions are order-agnostic (`SRC-01` checks `everyElement(startsWith(prefix))`; `SearchPage.scrollTo` scrolls to top then down), so ascending order does not break it. Its screenshot checkpoints (`SRC-01` etc.) will show a different first page after this lands; they are review artifacts, not goldens.
- **#508 (issue 434, Suite C):** also edits `docs/testing/e2e-suites.md`; if Task 2b runs and #508 merges later, #508 may need a trivial rebase on that file. No behavioral interaction.
- **#511 (issue 435, Suite D):** favorites / history / feedback flows; does not depend on search order. No overlap.
- **#516 (issue 512):** edits `app/lib/screens/search_screen.dart` and `app/test/search_screen_test.dart` (stale-response tracker). It calls `searchProducts` unchanged; no conflict, and its tests use a fake service.
- **#517 (513), #493 (489), #396:** runner script / docker / pipeline files only. No overlap.
- `app/test/helpers/mock_supabase.dart` declares `order(String column, {bool ascending = true})`, which is not postgrest's default. It is not used by `ProductService` tests; leave it alone (out of scope).
