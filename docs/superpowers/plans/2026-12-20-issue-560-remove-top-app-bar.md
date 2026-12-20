# Issue #560: Remove the unused `TopAppBar` widget. Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Delete the dead `TopAppBar` widget (`app/lib/widgets/top_app_bar.dart`) and its only consumer, its own test (`app/test/widgets/top_app_bar_test.dart`), so nobody has to keep it in sync with DD-15 and no future screen picks it up by mistake.

**Architecture:** This is a pure deletion. `TopAppBar` has no callers in `app/lib`, `app/integration_test`, `app/test/goldens`, `scripts/` or anywhere else. A repo-wide `git grep -n -i -e TopAppBar -e top_app_bar` matches only the widget, its test and historical plan files under `docs/superpowers/plans/`. DD-15 (`docs/superpowers/specs/2026-05-19-stitch-screens/_design-decisions.md`) closes the app-bar set at three variants: brand bar (`BrandAppBar`), detail bar (plain `AppBar`) and wizard bar. `TopAppBar` is none of these: it has a menu, an optional title and an avatar, but no brand. No spec, glossary entry or design decision names it. Deletion is therefore the issue's default option, and no maintainer decision is needed.

**Tech Stack:** Flutter/Dart (`flutter_test`). No new dependencies.

**Spec:** GitHub issue #560 (the "delete it" option); `docs/superpowers/specs/2026-05-19-stitch-screens/_design-decisions.md` DD-15 (closed app-bar variant set).

## Global Constraints

- Paths below are relative to `<repo>` (the worktree root). Run `flutter` from `<repo>/app`, using `$HOME/development/flutter/bin/flutter`.
- Run one shell command per tool call. Do not chain with `&&` or `;`.
- The app is RTL-only. Do not add LTR test variants. This plan adds no tests at all.
- Do NOT edit historical plan files under `docs/superpowers/plans/`. They are records. Three of them mention `top_app_bar.dart` / `TopAppBar`: `2026-04-30-stitch-full-impl.md`, `2026-05-01-stitch-tests.md` and `2026-12-19-issue-477-app-bar-titles-right.md`. `2026-12-17-issue-469-brand-bar.md` also mentions it. All four stay as they are.
- Do not edit `docs/superpowers/specs/2026-05-19-stitch-screens/report-success.md:23`. Its phrase "a fixed top app bar" describes the screen's layout in prose and does not refer to the widget.
- `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: no change. No screen row uses `TopAppBar`, so A6 is a no-op.
- Do not touch the local Supabase stack. Do not run the E2E runner. Widget and unit tests only.
- Goldens: no change is expected. If any golden test fails or any `.png` under `app/test/goldens/images/` shows as modified, STOP and investigate. Do NOT run `--update-goldens`.
- Commit trailer, exactly: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- Never merge, approve, force-push or push to `master`. Never write a bare `@name` in GitHub text.

## Review Focus

- Hidden consumer: code could import `package:app/widgets/top_app_bar.dart` through a path the grep missed, such as generated code or a barrel export. The guard is `flutter analyze lib test` reporting 0 issues together with an empty `git grep` over `app` (Task 1, Steps 3 and 6).
- a11y coverage loss: the deleted test guarded the `#80` tooltip and Semantics contract on `TopAppBar`'s menu and avatar. The live menu affordance is now `BrandAppBar`, and `app/test/widgets/widgets/brand_app_bar_test.dart` already asserts `find.byTooltip('תפריט')` there. So no replacement test is needed. The reviewer should confirm that this test file still exists and passes, which the Step 5 full suite run covers.
- Golden drift: none is expected, because no rendered screen uses the widget. The full `flutter test` run (Step 5) includes the golden-tagged tests. Any golden diff means a hidden consumer, so stop.
- Dangling doc links: no live doc, meaning anything outside `docs/superpowers/plans/`, references the file. Step 6 confirms this.

---

### Task 1: Delete `TopAppBar` and its test, then verify

**Files:**
- Delete: `app/lib/widgets/top_app_bar.dart`
- Delete: `app/test/widgets/top_app_bar_test.dart`
- No other file changes.

**Interfaces:**
- Consumes: nothing.
- Produces: nothing. This removes the public class `TopAppBar` (constructor `TopAppBar({Key? key, String? title, VoidCallback? onMenuPressed, VoidCallback? onProfilePressed, List<Widget>? actions})`), which has zero callers.

- [ ] **Step 1: Delete the widget and its test with git**

Run: `git -C <repo> rm app/lib/widgets/top_app_bar.dart`
Expected: `rm 'app/lib/widgets/top_app_bar.dart'`

Run: `git -C <repo> rm app/test/widgets/top_app_bar_test.dart`
Expected: `rm 'app/test/widgets/top_app_bar_test.dart'`

- [ ] **Step 2: Fetch dependencies**

Run (cwd `<repo>/app`): `$HOME/development/flutter/bin/flutter pub get`
Expected: exits 0 (`Got dependencies!` or similar).

- [ ] **Step 3: Analyze**

Run (cwd `<repo>/app`): `$HOME/development/flutter/bin/flutter analyze lib test`
Expected: `No issues found!`. Any `uri_does_not_exist` or `undefined_identifier` pointing at `top_app_bar` / `TopAppBar` means a consumer was missed. In that case STOP and report it. Do not re-create the widget.

- [ ] **Step 4: Guard: no code reference left under `app/`**

Run: `git -C <repo> grep -n -i -e TopAppBar -e top_app_bar -- app`
Expected: no output (exit code 1).

- [ ] **Step 5: Full test suite**

Run (cwd `<repo>/app`): `$HOME/development/flutter/bin/flutter test`
Expected: `All tests passed!`. The total is exactly 3 fewer than on master, because the 3 deleted tests are gone. If a golden test fails, STOP and investigate. Do not regenerate goldens.

- [ ] **Step 6: Guard: no live doc reference, no golden drift**

Run: `git -C <repo> grep -n -i -e TopAppBar -e top_app_bar -- . ":(exclude)docs/superpowers/plans"`
Expected: no output.

Run: `git -C <repo> status --porcelain`
Expected: exactly the two `D ` deletions above, plus the untracked plan file `?? docs/superpowers/plans/2026-12-20-issue-560-remove-top-app-bar.md`. There must be no modified `.png`.

- [ ] **Step 7: Commit**

Run: `git -C <repo> add docs/superpowers/plans/2026-12-20-issue-560-remove-top-app-bar.md`

Run:
```bash
git -C <repo> commit -m "chore(widgets): remove unused TopAppBar widget (#560)

TopAppBar had no callers in app/lib; only its own test referenced it.
DD-15 closes the app-bar set at brand / detail / wizard variants
(BrandAppBar, plain AppBar, wizard bar), none of which it implements,
so delete the widget and its test instead of maintaining dead code.

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```
Expected: one commit with 2 files deleted and 1 file added (this plan).

---

### Task 2: A6 / A7 / A8 / A9: index, drift check, PR, issue hand-off

- [ ] **Step 1 (A6): Spec index.** No edit. `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` has no row that uses `TopAppBar`, so no screen row changes. State this in the PR body.

- [ ] **Step 2 (A7): Drift check**

Run: `git -C <repo> fetch origin`

Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: only the Task 1 commit. If foreign commits appear, STOP and report. If `origin/master` has moved, rebase onto it (`git -C <repo> rebase origin/master`, never force-push a shared branch), then re-run Task 1 Steps 3 to 5.

- [ ] **Step 3 (A8): Push**

Run: `git -C <repo> push -u origin agent/issue-560-remove-top-app-bar`

- [ ] **Step 4 (A8): Open PR**

Run (cwd `<repo>`):
```bash
gh pr create --base master --repo Maortz/allergy-detector --head agent/issue-560-remove-top-app-bar --title "chore(widgets): remove unused TopAppBar widget (#560)" --body "Closes #560

## Summary
- Deleted \`app/lib/widgets/top_app_bar.dart\` (\`TopAppBar\`): it had no callers anywhere in the repo besides its own test.
- Deleted \`app/test/widgets/top_app_bar_test.dart\`: its 3 a11y tests (#80) covered only this dead widget. The live menu tooltip contract is still guarded in \`app/test/widgets/widgets/brand_app_bar_test.dart\`.
- Why delete rather than adopt: DD-15 closes the app-bar set at brand / detail / wizard (\`BrandAppBar\`, plain detail \`AppBar\`, wizard bar). \`TopAppBar\` (menu + title + avatar, no brand) matches none of them, and no spec, glossary entry or DD prescribes it.
- Docs: no live doc references the widget. Historical plan files under \`docs/superpowers/plans/\` are left as records. \`index.md\` is unchanged, since no screen row uses the widget.
- Adds the implementation plan \`docs/superpowers/plans/2026-12-20-issue-560-remove-top-app-bar.md\`.

## Verification
- \`flutter analyze lib test\`: No issues found
- \`flutter test\`: All tests passed (<N> tests; 3 fewer than master, which are the deleted ones)
- \`git grep -n -i -e TopAppBar -e top_app_bar -- app\`: no matches
- No golden images changed

🤖 Generated with [Claude Code](https://claude.com/claude-code)"
```
Replace `<N>` with the actual count from Task 1 Step 5 before running.

- [ ] **Step 5 (A9): Comment on the issue with the PR link**

Run: `gh issue comment 560 --repo Maortz/allergy-detector --body "Opened <PR URL>: deletes the unused \`TopAppBar\` widget and its test. No callers, and it is not one of the three DD-15 app-bar variants."`
Replace `<PR URL>` with the URL that `gh pr create` printed.

- [ ] **Step 6 (A9): Release the claim**

Run: `gh issue edit 560 --repo Maortz/allergy-detector --remove-label agent-in-progress`

## Risks / overlaps

- Open PRs checked with `gh pr diff <n> --name-only`:
  - #553 touches `add_product_screen.dart`, the wizard goldens and `index.md`.
  - #561 touches `admin_brands_screen.dart`, `main_container.dart`, `brand_app_bar.dart`, the admin_brands goldens and `index.md`.
  - #565 touches `community_screen.dart` and its test.
  - #396 touches pipeline files and `CLAUDE.md`.
  - None of them touches `top_app_bar.dart` or its test. This PR touches no file they touch, so no merge conflict is expected.
- If a later PR adds a `TopAppBar` caller before this merges, CI analyze fails with `uri_does_not_exist`. That is the correct signal: such a caller should use `BrandAppBar` or a detail `AppBar` per DD-15.
