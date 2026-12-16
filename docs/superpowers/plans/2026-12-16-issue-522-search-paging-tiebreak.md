# Search paging `id` tiebreaker (#522) Implementation Plan

> **For agentic workers:** This plan is executed **inline by one agent** (no subagents) with superpowers:executing-plans, task by task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Both branches of `ProductService.searchProducts` sort by `name_he` ascending and then by the unique `id`, so LIMIT/OFFSET paging over products with identical names never repeats or skips a row.

**Architecture:** `searchProducts` pages with `.range()` (PostgREST `offset`/`limit`) and today orders by `name_he` only. `products.name_he` is `text not null` with no unique constraint, while `products.id` is the `uuid primary key` (`supabase/schema.sql:23-25`). Postgres does not keep tied rows in a stable order across separate LIMIT/OFFSET queries, so a total order needs a unique final key. In `postgrest` 2.9.2 a chained `.order()` appends to the existing `order` param (`existing,column.dir.nulls`), so `.order('name_he', ascending: true).order('id', ascending: true)` sends `order=name_he.asc.nullslast,id.asc.nullslast`. The two near-identical query branches are folded into one chain (the typed-query branch only adds the `like` filter), so the sort keys live in one place and cannot drift between branches. The existing #514 recording-HTTP tests are tightened from `startsWith('name_he.asc.')` to the exact two-key value.

**Tech Stack:** Flutter / Dart, `supabase_flutter` (`postgrest` 2.9.2), `package:http`, `flutter_test`.

**Spec:** GitHub issue #522 (`gh issue view 522 --repo Maortz/allergy-detector`), a review spin-off of PR #518 (#514). No screen spec in `docs/superpowers/specs/2026-05-19-stitch-screens/` prescribes search paging or ordering, so no spec doc changes (see A6).

**Branch / worktree:** Already created by the planner: branch `agent/issue-522-search-paging-tiebreak`, worktree based on `origin/master` at `0d79894`, no upstream set. This plan file is already committed on it. In this plan `<repo>` means that worktree's root and `<scratchpad>` means the executing session's scratchpad directory. Execution starts at Task 1; do not run `git checkout master` and do not create another branch or worktree.

## Global Constraints

- Host rules: ONE shell command per Bash call (no `&&`, `;` or pipes), absolute paths, `git -C <repo>` instead of `cd`. Flutter commands run from `app/`: `env -C <repo>/app $HOME/development/flutter/bin/flutter ...` (written below as `flutter`).
- Never merge a PR, never force-push, never resolve review threads. Do not touch the main checkout.
- App is Hebrew RTL-only; this change adds no UI and no LTR anything.
- CI gates: `flutter analyze lib test` must report `No issues found!`; `flutter test --exclude-tags golden` must pass. iOS build is a blocking CI check: do not touch CI config.
- Services take a `SupabaseClient` in their constructor; keep it that way (no singletons, no logic moved into widgets).
- `searchProducts(String query, {int page = 0, int limit = 20})` keeps its signature and its return shape; only the request's `order` param changes.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Never `git add -A`; add files by path. Never commit `.claude/jobs/`.
- No `index.md` / DD / `app/test/a11y/ux_guidelines_test.dart` / `app/test/a11y/ux_known_issues.dart` / golden image changes. (Open PRs checked at planning time: only #396, which touches pipeline/docker/CI files, so it does not overlap.)
- No golden regeneration: every golden and widget test injects a fake `ProductService` whose `searchProducts` override returns a canned list (`app/test/goldens/support/golden_fakes.dart`, `app/test/a11y/ux_fixtures.dart`, `app/test/widgets/e2e_keys_test.dart`, `app/test/search_screen_test.dart`), so no request is built and no rendered order changes. No `integration_test` suite asserts a search order (`app/integration_test/support/pages/search_page.dart` says callers never assume an order; `suite_b_test.dart` only fixes the first rows' kind), so no E2E change either.

## Review Focus

1. **One branch keeps the old single key** — the empty-query (initial list) and typed-query branches are both paged. Covered: Task 1 pins the exact `order` value in a test per branch, and the fold into one chain removes the second copy.
2. **Pages after the first (`page > 0`)** — the tiebreaker only matters across pages, so the second page must carry the same two keys and the right window. Covered: the typed-query test calls `page: 1` and asserts `order`, `offset=20` and `limit=20`.
3. **Folding the branches changes the filters** — the empty query must still send no `name_he` filter, the typed query must keep `like.%<query>%` with the untrimmed query, and both must keep `is_archived=eq.false`. Covered: Task 1 tests assert `is_archived` in both branches, `name_he` absent for the empty query, and `like.%חלב%` for the typed one.
4. **Whitespace-only query** — `'   '` must still be treated as the empty query (no `like` filter). Covered: Task 1 test `a whitespace-only query is treated as empty`.
5. **Client reorders the server rows** — attaching allergens must keep the server's row order, now including id-ordered ties. Already covered by the existing `keeps the server row order when attaching allergens` test; Task 1 leaves the mapping code unchanged.

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `app/lib/services/product_service.dart` | Modify lines 9-28 | One `products` query chain; sort `name_he` asc then `id` asc |
| `app/test/unit/services/product_service_test.dart` | Modify the `searchProducts ordering` group (lines 146-167) | Pins the exact two-key `order` param and the filters per branch |
| `docs/superpowers/plans/2026-12-16-issue-522-search-paging-tiebreak.md` | Already committed | This plan |

---

### Task 1: Add the unique `id` tiebreaker to search paging

**Files:**
- Modify: `app/lib/services/product_service.dart:9-28`
- Test: `app/test/unit/services/product_service_test.dart:146-167`

**Interfaces:**
- Consumes: `ProductService(SupabaseClient client)`; `Future<List<Product>> searchProducts(String query, {int page = 0, int limit = 20})` (unchanged); the file's existing `_RecordingHttpClient` and `_serviceWith` test helpers.
- Produces: nothing new for later tasks.

- [ ] **Step 1: Write the failing tests**

In `app/test/unit/services/product_service_test.dart`, rename the group and replace its first two tests (the third test, `keeps the server row order when attaching allergens`, stays as is). Add this constant above `void main()`:

```dart
/// Paging needs a total order: `name_he` has ties, `id` is the primary key (#522).
const _searchOrder = 'name_he.asc.nullslast,id.asc.nullslast';
```

The group becomes:

```dart
  group('ProductService.searchProducts ordering (#514, #522)', () {
    test('an empty query orders by name_he ascending, then id', () async {
      final httpClient = _RecordingHttpClient((_) => '[]');

      await _serviceWith(httpClient).searchProducts('');

      final uri = httpClient.requests.single.url;
      expect(uri.path, endsWith('/rest/v1/products'));
      expect(uri.queryParameters['order'], _searchOrder);
      expect(uri.queryParameters['is_archived'], 'eq.false');
      expect(uri.queryParameters.containsKey('name_he'), isFalse);
    });

    test('a whitespace-only query is treated as empty', () async {
      final httpClient = _RecordingHttpClient((_) => '[]');

      await _serviceWith(httpClient).searchProducts('   ');

      final uri = httpClient.requests.single.url;
      expect(uri.queryParameters['order'], _searchOrder);
      expect(uri.queryParameters.containsKey('name_he'), isFalse);
    });

    test('a typed query orders by name_he ascending, then id, on every page',
        () async {
      final httpClient = _RecordingHttpClient((_) => '[]');

      await _serviceWith(httpClient).searchProducts('חלב', page: 1);

      final uri = httpClient.requests.single.url;
      expect(uri.queryParameters['order'], _searchOrder);
      expect(uri.queryParameters['is_archived'], 'eq.false');
      expect(uri.queryParameters['name_he'], 'like.%חלב%');
      expect(uri.queryParameters['offset'], '20');
      expect(uri.queryParameters['limit'], '20');
    });

    // keep the existing 'keeps the server row order when attaching allergens' test here unchanged
  });
```

(The comment line above marks where the existing third test stays; do not write that comment into the file.)

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/services/product_service_test.dart`
Expected: FAIL. The two `_searchOrder` tests for the empty and typed query report `Expected: 'name_he.asc.nullslast,id.asc.nullslast'  Actual: 'name_he.asc.nullslast'` (the whitespace test fails the same way). The allergen-order test still passes.

- [ ] **Step 3: Implement the tiebreaker in `ProductService.searchProducts`**

In `app/lib/services/product_service.dart`, replace the `PostgrestList productResponse;` declaration and the `if/else` (lines 10-28) with one chain: build the `products` select with `.eq('is_archived', false)`, add `.like('name_he', '%$query%')` only when `query.trim().isNotEmpty` (both calls return `PostgrestFilterBuilder<PostgrestList>`, so a local `var` reassignment type-checks), then await `.range(page * limit, (page + 1) * limit - 1).order('name_he', ascending: true).order('id', ascending: true)` into `final productResponse`. Keep the `like` pattern built from the untrimmed `query`, exactly as today. Replace the old #514 comment with one comment above the two `order` calls:

```dart
        // postgrest's order() defaults to descending; results list א→ת (#514).
        // name_he has ties, so the primary key keeps LIMIT/OFFSET pages
        // from repeating or skipping same-named products (#522).
```

Leave everything from `if (productResponse.isEmpty) return [];` down unchanged.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/product_service_test.dart`
Expected: PASS, `All tests passed!` (9 tests in the file).

- [ ] **Step 5: Check the diff scope**

Do not run `dart format` on these files: CI has no format gate, and the formatter would rewrite unrelated pre-existing lines (trailing whitespace in the model tests), bloating the diff. Hand-format the edited code in the style of the surrounding lines (2-space indent, 80 columns).
Run: `git -C <repo> diff --stat`
Expected: only `app/lib/services/product_service.dart` and `app/test/unit/services/product_service_test.dart` listed.

- [ ] **Step 6: Commit**

Write the message to `<scratchpad>/commit-522.txt`:

```
fix(search): add id tiebreaker so paging never repeats or skips (#522)

searchProducts pages with LIMIT/OFFSET but ordered by name_he only, which
is not unique, so same-named products on a page boundary could appear twice
or not at all. Both branches now sort name_he asc, then id asc (the primary
key), and the two near-identical query branches share one chain.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
```

Run, one command each:
- `git -C <repo> add app/lib/services/product_service.dart`
- `git -C <repo> add app/test/unit/services/product_service_test.dart`
- `git -C <repo> commit -F <scratchpad>/commit-522.txt`

Expected: one commit, 2 files changed.

---

### Task 2: Verify (whole app)

- [ ] **Step 1:** Run `env -C <repo>/app flutter pub get` — expected: `Got dependencies!` (no lockfile change; `git -C <repo> status --short` must not list `app/pubspec.lock`).
- [ ] **Step 2:** Run `env -C <repo>/app flutter analyze lib test` — expected: `No issues found!`.
- [ ] **Step 3:** Run `env -C <repo>/app flutter test --exclude-tags golden` — expected: `All tests passed!`. Record the pass count for the PR body.
- [ ] **Step 4: Goldens:** not affected and not run. Every golden goes through `pumpGolden` with a fake `ProductService` that overrides `searchProducts` (`app/test/goldens/support/golden_fakes.dart`), so no PostgREST request is built and no pixel can change. Do not run `--update-goldens`.

If any step fails, fix the cause in Task 1's files only, rerun the failing step, and amend nothing: add a new commit with the same footer.

---

### A6: Spec index

No screen row is affected: the change is a service-level request param with no rendered difference, and #514/#518 likewise changed no `index.md` row. Skip; do not edit `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`.

---

### A7: Drift check

- [ ] **Step 1:** Run `git -C <repo> fetch origin`.
- [ ] **Step 2:** Run `git -C <repo> log origin/master..HEAD --oneline`.
  Expected: exactly two commits, the plan commit (`docs(plan): ...#522...`) and Task 1's `fix(search): add id tiebreaker ...` (plus any Task 2 fix-up commit made by this work). Any other commit is foreign: stop, comment on #522 explaining, release the claim (`gh issue edit 522 --repo Maortz/allergy-detector --remove-label agent-in-progress`) and return `STOPPED foreign commits on branch`.
- [ ] **Step 3:** If `origin/master` moved past `0d79894`, run `git -C <repo> log HEAD..origin/master --oneline -- app/lib/services/product_service.dart app/test/unit/services/product_service_test.dart`. If it prints anything, rebase is required: run `git -C <repo> rebase origin/master`, resolve, then repeat Task 2 Steps 2-3 before pushing (the branch is unpushed, so this is not a force-push).

---

### A8: Push and open the PR

- [ ] **Step 1:** Run `git -C <repo> push -u origin agent/issue-522-search-paging-tiebreak`.
- [ ] **Step 2:** Write the PR body to `<scratchpad>/pr-522.md`:

```markdown
Closes #522

## Summary
- `ProductService.searchProducts` pages with LIMIT/OFFSET but sorted by `name_he` only. `name_he` is not unique, and Postgres does not keep tied rows in a stable order across separate LIMIT/OFFSET queries, so same-named products on a page boundary could be listed twice or skipped while scrolling.
- Both branches now send `order=name_he.asc.nullslast,id.asc.nullslast`; `id` is the `products` primary key, so the order is total and paging is stable.
- The empty-query and typed-query branches were the same chain apart from the `like` filter; they now share one chain so the sort keys cannot drift apart. Filters are unchanged (`is_archived=eq.false`, `like.%<query>%` only for a non-blank query).
- Tests in `app/test/unit/services/product_service_test.dart` pin the exact two-key `order` param for both branches (page 1 included) plus the filters, and a whitespace-only query.

## Verification
- `flutter analyze lib test`: No issues found!
- `flutter test --exclude-tags golden`: <pass count from Task 2 Step 3> tests passed
- Goldens: not affected (all goldens use a fake `ProductService`), not regenerated.
- No UI, spec index, DD or golden changes.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Fill the pass count with the real number from Task 2 Step 3 before creating the PR.

- [ ] **Step 3:** Run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-522-search-paging-tiebreak --title "fix(search): add id tiebreaker so paging never repeats or skips (#522)" --body-file <scratchpad>/pr-522.md`. Record the PR URL.

---

### A9: Report on the issue and release the claim

- [ ] **Step 1:** Run `gh issue comment 522 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: both searchProducts branches now sort name_he asc, then id asc, so paging is stable for same-named products."` with the real PR URL.
- [ ] **Step 2:** Run `gh issue edit 522 --repo Maortz/allergy-detector --remove-label agent-in-progress`.
