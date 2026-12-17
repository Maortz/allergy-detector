# Issue #530: SET-01 taps a stale search row (E2E test race) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** SET-01, and the two `ProductFlowPage` search helpers with the same pattern, wait for the typed query's results before tapping a row. The test then never taps a row of the list that was shown before typing.

**Architecture:** This is a test race, not an app regression. The fix is in `app/integration_test` only. SET-01 and `ProductFlowPage` move to the `SearchPage` page object (Suite B, #433). `SearchPage.search()` already does the right thing: after `enterText` it pumps a frame, so the controller listener's `setState` (skeleton) is built, and then it waits until the skeleton is gone and rows are shown. A new host widget test pins that wait, so a later edit cannot drop the pump.

**Tech Stack:** Flutter 3.47.7, `flutter_test`, `integration_test` / `flutter drive` on web (headless Chrome), the local Supabase E2E stack.

**Spec:** GitHub issue #530 (acceptance criteria quoted in Global Constraints). The evidence below is the investigation that decided the approach.

## Evidence (copy into the PR body)

**Cause: a test race, exposed by #516.** SET-01 (`app/integration_test/suite_a_test.dart`, at the old line 336-347) does `enterText`, then `pumpUntilFound(row)` and `tap(row)`. `WidgetTester.enterText` ends with `idle()`, which does not pump a frame. The search field's listener has already called `setState(_isLoading = true)`, but the tree is still the one from before typing. `pumpUntilFound` checks its finder before it pumps, so it matches the target row in the **initial (empty-query) list**, and the test taps that stale row's centre.

- Before #516 (`7eed976`), focusing the field also reloaded the list. `enterText` → `showKeyboard` → `pump()` built that reload's skeleton, so the stale row was gone and the test waited for the real results.
- #516 (`bdfb536`, "focusing the field no longer reloads the list") correctly removed that reload. From then on the stale initial list is still in the tree when `pumpUntilFound` runs.
- Until #518 (ascending order), the initial list was sorted descending, and `E2eProducts.noAllergens` ("פריכיות אורז טבעיות") was its 4th row, partly below the viewport. Locally (412×715 viewport) the row's rect was `16,693,396,829`, centre y = 761, so the tap missed (off screen) every time. In the CI run, the screenshot viewport was 412×772. Estimated from the `SET-01-search-dark` screenshot, the centre is about y = 768, just inside. There the tap can hit the stale row's `InkWell`. Whether it navigates then depends on whether a frame rebuilds the list into the skeleton between pointer down and up. So in CI the outcome is timing-dependent rather than certain. Only one CI nightly ran on an affected commit, and it failed.
- On current master (`0d79894`) the list is ascending (#518), and `noAllergens` is not on the initial page (20 rows). So SET-01 currently passes **by luck**. The stale-tree window is still there: `skeletonRightAfterEnterText = false` on master too. `ProductFlowPage.searchAndOpen` and `searchAndOpenSettled` (Suite D FAV-01, HIS-01 (search)) have the same gap: `searchAndOpenSettled` calls `pumpUntilGone(skeleton)` right after `enterText` with no pump, which is trivially true on the stale tree. HIS-01 (search) targets `containsPeanut` ("חטיף תירס בוטנים"), which **is** on master's initial page.

**Runs** (web, headless Chrome, `scripts/e2e/run.sh web --keep`, an isolated scratch Supabase stack reset and seeded per run):

| Commit | Suite A (full) | SET-01 result | Probe: 12 iterations of SET-01's search steps |
|---|---|---|---|
| `4b04e0b` (red nightly) | 3 runs: **3 FAIL** (only SET-01 failed each time) | `Timed out after 0:00:45.000000 waiting for Found 0 widgets with type "ProductDetailsScreen"` (same as CI) | 12/12: the stale row was found 1-2 ms after `enterText`, no skeleton, row centre y = 761 > viewport 715, details never opened |
| `7eed976` (green nightly) | 3 runs: 3 PASS | passes | 12/12: skeleton already shown after `enterText`; the row was found about 145 ms later in the typed results; details opened |
| `0d79894` (master) | 3 runs: 3 PASS | passes | 12/12: row not on the initial page; found about 145 ms later in the typed results; details opened; no skeleton right after `enterText` (stale tree) |

**Fix validated on the failing commit:** a second throwaway probe ran SET-01's search through master's `SearchPage` (`open()` → `search(noAllergens.nameHe)` → `expect(row.hitTestable(), findsOneWidget)` → `openRow()`), with `search_page.dart` copied into a `4b04e0b` checkout. The target row was on the initial list in 12/12 iterations, and still: `search()` left exactly 1 result row, and details opened **12/12**.

The first probe was a throwaway `integration_test` file (not committed) that ran SET-01's exact search steps and recorded, right after `enterText`: whether the row and the skeleton were in the tree, the row's rect, and whether `ProductDetailsScreen` opened within 8 s.

**Ruled out:** an app regression (the app shows a skeleton and then the typed results; a user cannot tap a row that is no longer on screen; #516's change is intended), backend or infra flake (the failure is deterministic locally at `4b04e0b` with a clean stack). Android passing on the same commit was not investigated. A different viewport height or frame timing would explain it, because whether the stale tap lands and completes depends on both.

## Global Constraints

- Issue #530 AC: "If it is a test race, the test waits on the right condition; no assertion is removed and no timeout is just raised". Do not change `kE2eTimeout` or any `timeout:` argument. Every existing `expect` in SET-01, FAV-01 and HIS-01 (search) stays.
- Issue #530 AC: "Suite A passes on web in repeated runs".
- RTL only. Never add LTR variants.
- No app code (`app/lib/`) changes.
- Host rules for running anything: one shell command per tool call, no `&&`/`;` chaining. `flutter`/`dart` run from `<repo>/app`. `scripts/e2e/run.sh` runs from the worktree root.
- **Shared Supabase stack:** a stack on ports 54321-54327 (`supabase_*_allergy-detector`) may belong to someone else. Never reset, seed, stop or write to it. Never run `scripts/e2e/run.sh` / `just e2e-*` without `SUPABASE_WORKDIR` pointing at a scratch copy. Never run `supabase stop --all`.
- Never write an absolute local path in committed or published text: use `<repo>`, or say "a scratch directory".
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

- **A typed query answered before the pump.** If the search response lands before `SearchPage.search()`'s pump, that frame shows the typed results directly. The wait must still pass. This is covered: the condition is "no skeleton and cards present" on a tree built after the text changed.
- **The persona's filter hides the target.** `SearchPage._waitForLoad` also accepts a `StateView`. If a filter hid the target, `openRow` would fail on a missing row rather than time out on details. SET-01 asserts `findsOneWidget` on the hit-testable row first, so the failure names the row.
- **The host guard test still passes with the pump removed.** Task 1 Step 2 proves it fails without the pump. Do not skip that mutation check.
- **Suite D tear-off.** `_resolveInOrder(app, flow.searchAndOpen)` must keep the `Future<void> Function(FixtureProduct)` shape.
- **The stale `SearchPage.open()` comment.** It says focusing starts a second load, which has been false since #516. Update the comment only. The wait stays as a harmless guard.

---

### Task 1: Host guard test for `SearchPage.search`

**Files:**
- Create: `app/test/e2e_fixtures/search_page_wait_test.dart`
- Modify: `app/integration_test/support/pages/search_page.dart` (comments only, see Step 4)

**Interfaces:**
- Consumes: `SearchPage(WidgetTester)`, `.search(String)`, `.builtNames` (`List<String>`), all existing in `app/integration_test/support/pages/search_page.dart`. Also `E2eProducts.noAllergens` / `.noImage` (`FixtureProduct`, with `.id` and `.nameHe`) and `SearchLoadingSkeleton` (`app/lib/screens/search_screen.dart`).
- Produces: nothing new for later tasks.

- [ ] **Step 1: Write the test.**

  Use the harness from `app/test/search_screen_test.dart`'s `host()` (`AppServicesScope(services: E2EAppServices(clock: ManualClock(E2EAppServices.defaultNow)), child: MaterialApp(locale he, Global*Localizations delegates, home: SearchScreenContent(userProfile: const UserProfile(), allergens: const [], onProfileUpdated: (_) {}, productService: service)))`). Set `SharedPreferences.setMockInitialValues({})` in `setUp`. Import the support files relatively: `'../../integration_test/support/fixtures/e2e_fixtures.dart'` and `'../../integration_test/support/pages/search_page.dart'`.

  The fake is `_DelayedProductService extends ProductService`. Pass `super(SupabaseClient('http://localhost', 'anon-key', authOptions: const AuthClientOptions(autoRefreshToken: false)))`. Give it a `List<String> answered`. `searchProducts('')` answers at once with `[Product(id: noImage.id, nameHe: noImage.nameHe), Product(id: noAllergens.id, nameHe: noAllergens.nameHe)]` and records `''`. Any other query waits `Future<void>.delayed(const Duration(milliseconds: 500))`, then records the query and answers `[noAllergens]`.

  The test is `'SearchPage.search returns the typed query\'s rows, not the rows listed before typing'`:

  ```dart
  // after pumpWidget: three tester.pump() for the post-frame initial load
  expect(search.builtNames, [_other.nameHe, _target.nameHe]);
  await search.search(_target.nameHe);
  expect(service.answered, ['', _target.nameHe]);
  expect(search.builtNames, [_target.nameHe]);
  expect(find.byType(SearchLoadingSkeleton), findsNothing);
  ```
  Here `_target = E2eProducts.noAllergens` and `_other = E2eProducts.noImage`. Do not use `pumpAndSettle`, because the focused field's cursor blinks.

- [ ] **Step 2: Mutation check: the test must fail without `search()`'s pump.**

  Temporarily delete the line `await tester.pump();` that follows `await tester.enterText(field, query);` in `SearchPage.search`. Then run, from `<repo>/app`:
  `flutter test test/e2e_fixtures/search_page_wait_test.dart`
  Expected: FAIL with `Expected: ['', 'פריכיות אורז טבעיות'] Actual: ['']`. This was verified during planning: `search()` returned on the pre-typing rows. Restore the line with `git checkout -- integration_test/support/pages/search_page.dart`.

- [ ] **Step 3: Run the test with the pump restored.**

  Run `flutter test test/e2e_fixtures/search_page_wait_test.dart`. Expected: `All tests passed!`

- [ ] **Step 4: Fix the comments in `SearchPage`.**

  - In `open()`, replace the comment above `showKeyboard` (which says the first focus "starts a second initial load") with: since #516, focusing the field starts no load, so the wait below normally returns at once; it stays as a guard.
  - Above `search()`, add a doc comment: the `pump()` after `enterText` builds the listener's `setState` (the skeleton) before waiting. Without it, the wait would see the list from before typing (#530; pinned by `test/e2e_fixtures/search_page_wait_test.dart`).

- [ ] **Step 5: Commit.**

  ```bash
  git -C <repo> add app/test/e2e_fixtures/search_page_wait_test.dart app/integration_test/support/pages/search_page.dart
  git -C <repo> commit -m "test(e2e): pin SearchPage.search's wait for the typed results (#530)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
  ```

### Task 2: SET-01 searches through `SearchPage`

**Files:**
- Modify: `app/integration_test/suite_a_test.dart`. Change only the SET-01 body, from `await shell.selectTab(1);` through `await takeShot(tester, SuiteAShots.set01DetailsDark);`. Fix the imports.

**Interfaces:**
- Consumes: `SearchPage(tester)`: `.open()`, `.screen` (`Finder`), `.search(String)`, `.row(FixtureProduct)` (`Finder`), `.openRow(FixtureProduct)`.

- [ ] **Step 1: Replace the inline search steps.** The new body is, in order:
  1. `final search = SearchPage(tester);` and `await search.open();`. This replaces `selectTab(1)`, the `scanSearchEntry` tap, `pumpUntilFound(SearchScreenContent)` and `settle`. `open()` does all of these and waits for the initial load.
  2. `_expectBrightness(tester, search.screen, Brightness.dark);`, then `await takeShot(tester, SuiteAShots.set01SearchDark);`. Both are unchanged in meaning.
  3. `const product = E2eProducts.noAllergens;`, then `await search.search(product.nameHe);`.
  4. New assertion: `expect(search.row(product).hitTestable(), findsOneWidget);`.
  5. `await search.openRow(product);`. It taps, pumps, waits for `ProductDetailsScreen` and settles.
  6. Keep the existing lines unchanged: `_expectBrightness(... ProductDetailsScreen ...)`, `takeShot(set01DetailsDark)`, `backToShellRoot`, `settings.open()`, `_expectBrightness(SettingsScreen)`, `takeShot(set01SettingsDark)`.

  Add `import 'support/pages/search_page.dart';`. Remove any import that is now unused. `flutter analyze` names them; likely candidates are `package:app/core/app_keys.dart` (check that it has no other users in the file first) and `package:app/screens/search_screen.dart`.

- [ ] **Step 2: Analyze.** From `<repo>/app`: `flutter analyze lib test integration_test`. Expected: `No issues found!`

- [ ] **Step 3: Commit.**

  ```bash
  git -C <repo> add app/integration_test/suite_a_test.dart
  git -C <repo> commit -m "fix(e2e): SET-01 waits for the typed search results before tapping (#530)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
  ```

### Task 3: One search-and-open helper in `ProductFlowPage`

**Files:**
- Modify: `app/integration_test/support/pages/product_flow_page.dart`
- Modify: `app/integration_test/suite_d_test.dart` (lines 156 and 255 on master)
- Modify: `docs/testing/e2e-suite-d.md` (the line-29 table row and the line-63 bullet on master)

**Interfaces:**
- Consumes: `SearchPage` (as in Task 2).
- Produces: `Future<void> ProductFlowPage.searchAndOpen(FixtureProduct p)`, which has the same signature as today. `searchAndOpenSettled` is removed.

- [ ] **Step 1: `searchAndOpen` delegates to `SearchPage`.** The body becomes `final search = SearchPage(_tester); await search.open(); await search.search(p.nameHe); await search.openRow(p);`. Its doc comment: the target row is tapped only after the typed query's results are on screen (#530). Delete `searchAndOpenSettled` and its section comment. Remove the imports that are now unused (`app_keys.dart` is still used by `status`/`favoriteButton`; check each one).

- [ ] **Step 2: Suite D uses `searchAndOpen`.** In `suite_d_test.dart`, change `flow.searchAndOpenSettled(product)` to `flow.searchAndOpen(product)` (FAV-01), and `_resolveInOrder(app, flow.searchAndOpenSettled)` to `_resolveInOrder(app, flow.searchAndOpen)` (HIS-01 (search)).

- [ ] **Step 3: Docs.** In `docs/testing/e2e-suite-d.md`:
  - The table row for `product_flow_page.dart`: change `Added: \`searchAndOpenSettled\`, favorite toggle, report entry` to `Added: favorite toggle, report entry. \`searchAndOpen\` now goes through \`SearchPage\` (#530)`.
  - Rewrite the "Search without the empty-query load race (app bug #512)" bullet in this file's style. Since #516, focusing the field starts no load. The remaining race is in the test: `enterText` does not pump, so a finder checked right after it sees the list from before typing (#530). FAV-01 and HIS-01 (search) use `ProductFlowPage.searchAndOpen`, which goes through `SearchPage.open()`/`search()`/`openRow()`: pump after typing, wait for the skeleton to go, then tap. Drop the "whichever of the two merges second" sentence.

- [ ] **Step 4: Analyze and the host tests.** From `<repo>/app`:
  - `flutter analyze lib test integration_test`. Expected: `No issues found!`
  - `flutter test test/e2e_fixtures`. Expected: all pass, including `suite_d_manifest_test.dart` and `integration_test_layout_test.dart`. If a manifest test lists `searchAndOpenSettled`, update it to `searchAndOpen` and record that in the commit message.

- [ ] **Step 5: Commit.**

  ```bash
  git -C <repo> add app/integration_test/support/pages/product_flow_page.dart app/integration_test/suite_d_test.dart docs/testing/e2e-suite-d.md
  git -C <repo> commit -m "fix(e2e): ProductFlowPage.searchAndOpen waits for the typed results; drop searchAndOpenSettled (#530)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
  ```

### Task 4: Verify, open the PR, and close the loop

- [ ] **Step 1: Full host checks**, one command each, from `<repo>/app`:
  1. `flutter pub get`
  2. `flutter analyze lib test`. Expected: `No issues found!` (0 issues).
  3. `flutter test`. Expected: everything passes **except the 3 known #528 failures** in `test/tool/e2e_runner_script_test.dart` (fixed in the unmerged PR #531, not ours). Any other failure blocks the PR.

- [ ] **Step 2: Isolated scratch stack** (never the shared 54321 stack). Recreate the scratch copy as in `docs/testing/local-supabase-e2e.md` § "Isolated stack": copy `<repo>/supabase` to `<scratch>/supabase`, delete `<scratch>/supabase/.temp/start-secrets` if it was copied, then run the doc's `sed` (project id `allergy-detector-scratch`, ports 54xxx → 55xxx). Check `grep -n -E "project_id|^port" <scratch>/supabase/config.toml` shows `allergy-detector-scratch` and `55321`.

- [ ] **Step 3: Repeated web runs on the fix branch**, from the worktree root, one call each, in the background, **5 times** for Suite A:
  `env SUPABASE_WORKDIR=<scratch> E2E_ENV_FILE=<scratch>/e2e.env.json E2E_CHROMEDRIVER_PORT=4466 scripts/e2e/run.sh web --keep suite_a_test.dart`
  Before every run after the first, check that `<scratch>/e2e.env.json` contains `127.0.0.1:55321`. Expected: `PASS web suite_a_test` all 5 times, and `SET-01-details-dark.png` and `SET-01-settings-dark.png` written. Then run Suite D once (`... --keep suite_d_test.dart`) and expect `PASS web suite_d_test`. If time allows, run Suite B once, since `SearchPage` is shared and its file changed only in comments. Record each result (PASS/FAIL and the failure message) for the PR body.

- [ ] **Step 4: Teardown: stop only what you started.** `supabase --workdir <scratch> stop --no-backup`. Kill any `chromedriver` or `flutter` process you started, by PID (the runner stops its own chromedriver). Never use `supabase stop --all`.

- [ ] **Step 5: A6 spec index.** No screen's behaviour changes (test-only), so leave the spec index alone.

- [ ] **Step 6: A7 drift check.** `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's commits (the plan plus Tasks 1-3). If master moved and touched any file here, rebase (no force-push to a shared branch; this branch is not pushed yet) and re-run Step 1.

- [ ] **Step 7: Path hygiene.** Run `git -C <repo> grep -n --untracked -e "/hom[e]/" -e "/tm[p]/claude" -- docs/superpowers/plans/2026-12-16-issue-530-set01-search-race.md docs/testing/e2e-suite-d.md app/integration_test app/test/e2e_fixtures`. It must print nothing. Older plans under `docs/superpowers/plans/` already contain scratch paths on master; leave them alone.

- [ ] **Step 8: A8 push and PR.** `git -C <repo> push -u origin agent/issue-530-set01-search-race` (never force). Then `gh pr create --repo Maortz/allergy-detector --base master --title "fix(e2e): SET-01 waits for the typed search results before tapping (#530)" --body-file <file>`. The body contains: `Closes #530`; the Evidence section above (table included); a change summary (Tasks 1-3); analyze/test results (noting the 3 #528 failures); and the Step 3 E2E results. It ends with:

  🤖 Generated with [Claude Code](https://claude.com/claude-code)

- [ ] **Step 9: A9.** `gh issue comment 530 --repo Maortz/allergy-detector --body "<one paragraph: test race exposed by #516, the evidence summary, PR link>"`, then `gh issue edit 530 --repo Maortz/allergy-detector --remove-label agent-in-progress`.

## Risks

- **Open-PR overlap (checked 2026-12-16):** #527 (search paging id tiebreak) changes `app/lib/services/product_service.dart` and its unit test. No file overlaps this plan. Behaviourally it changes only the tiebreak order of equal names, which `SearchPage` does not depend on. #531 changes `app/integration_test/support/harness/e2e_db.dart`, the runner script and E2E docs (`e2e-runner.md`, `e2e-suite-c.md`). No overlap; it is the fix for the 3 known `flutter test` failures. #532 (nightly failure issue: workflow, `e2e-ci.md`, a script) and #396 (pipeline, docker, CI): no overlap.
- **Suite B shares `SearchPage`.** Task 1 changes only comments in `search_page.dart`, so Suite B behaviour is unchanged.
- **Hidden callers of `searchAndOpenSettled`.** Before deleting it, `git grep -n searchAndOpenSettled` must show only `suite_d_test.dart`, `product_flow_page.dart` and docs or old plans. Leave old plan files under `docs/superpowers/plans/` unchanged; they are history.
- **CI viewport differs from local** (412×772 vs 412×715). The fix does not depend on the viewport: after `search()` the target is the only result row, at the top.
