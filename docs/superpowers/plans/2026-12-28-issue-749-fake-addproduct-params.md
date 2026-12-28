# Issue #749: master CI red (Analyze), stale test fake `addProduct`: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make master's `Analyze, Test & Build (web)` job green again by bringing the `_FakeProductService.addProduct` override in the removed-barcode widget test in line with `ProductService.addProduct`'s current signature.

**Architecture:** Test-only change. #737 added `app/test/widgets/screens/add_product_removed_barcode_test.dart` with a fake `addProduct` override. #741 then added two optional named parameters (`String? requestId`, `void Function()? onSaveSent`) to `ProductService.addProduct` (`app/lib/services/product_service.dart:125-137`). The two PRs merged one after the other, so the override no longer matches and the analyzer reports `invalid_override`. Fix: add the two parameters to the fake, in the same order and with the same text as PR #740's hunk for this file, so #740 merges cleanly later.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`.

**Spec:** Issue #749 (`gh issue view 749 --repo Maortz/allergy-detector`). No screen spec applies.

## Global Constraints

- Change only what master needs: one hunk in one test file. Do not port the rest of #740's changes to this file (the `app_keys.dart` import and the summary-step test body belong to #687's feature and do not compile without it).
- The added lines must match #740's hunk exactly (4-space indent inside the parameter list, `requestId` first, then `onSaveSent`).
- One shell command per tool call. No `&&` chaining.
- Every path and command in this plan uses `<repo>` for the repository root. Never write an absolute local path in the plan, commits, PR body or issue comments.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` (the attribution line your session's system reminder gives; use that one if it differs). PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.

## Diagnosis (already done during planning)

- CI log of run 52368229939, job `Analyze, Test & Build (web)` (job id 161977491761): the failing step is **`Analyze (errors + warnings fatal)`** (`flutter analyze --no-fatal-infos`). It printed exactly one issue:

  ```
  error • '_FakeProductService.addProduct' (...) isn't a valid override of 'ProductService.addProduct' (... void Function()? onSaveSent, String? requestId}) • test/widgets/screens/add_product_removed_barcode_test.dart:33:19 • invalid_override
  1 issue found.
  ```
- Reproduced locally on master `0ac3678`: `flutter analyze lib test` reports the same single error.
- The other `addProduct` overrides (`add_product_save_resilience_test.dart`, `add_product_photo_upload_test.dart`, `add_product_submit_test.dart`, `add_product_barcode_validation_test.dart`, `test/goldens/support/golden_fakes.dart`) already match. The analyzer reports nothing for them, so they stay untouched.
- The Test step never ran in CI (Analyze failed first). Task 1 Step 5 is the first full test run since #741.

## Review Focus

- **Other test fakes with signature drift:** the analyzer is the oracle. If Step 4 shows any further `invalid_override`, fix it the same way (add only the missing parameters) and list it in the PR body.
- **Tests that never ran in CI after #741:** the full `--exclude-tags golden` run in Step 5 must be green. A failure there that is not caused by this file is out of scope: stop and report it, do not fix it here.
- **#740 overlap:** after this merges, #740's hunk `@@ -40,6 +41,8 @@` for this file is already applied. Its other hunks for the file still apply on top. Byte-identical added lines keep git's merge clean.
- **Golden fakes:** `golden_fakes.dart` is analysed as part of `test/`. Step 4 covers it even though goldens are excluded from Step 5.

---

### Task 1: Add `requestId` and `onSaveSent` to the removed-barcode test fake

The branch `agent/issue-749-fake-addproduct-params` already exists off `origin/master` (`0ac3678`). Start here.

**Files:**
- Modify: `<repo>/app/test/widgets/screens/add_product_removed_barcode_test.dart:33-43`

**Interfaces:**
- Consumes: `ProductService.addProduct({required String nameHe, String? brandName, String? barcode, String? ingredients, bool isKosher = false, List<String> containAllergenIds = const [], List<String> mayContainAllergenIds = const [], String? imageUrl, String? labelPhotoPath, String? requestId, void Function()? onSaveSent})` from `app/lib/services/product_service.dart`.
- Produces: nothing new. The fake ignores both new parameters.

- [ ] **Step 1: Confirm the red step**

Run: `env -C <repo>/app flutter pub get`
Expected: `Got dependencies!`

Run: `env -C <repo>/app flutter analyze lib test`
Expected: FAIL, exit 1, exactly `1 issue found.`, the `invalid_override` error at `test/widgets/screens/add_product_removed_barcode_test.dart:33:19`.

- [ ] **Step 2: Add the two parameters to the fake's parameter list**

In `_FakeProductService.addProduct`, insert after `    String? labelPhotoPath,` (line 42) and before `  }) async {`. The result must be exactly #740's hunk:

```dart
    String? imageUrl,
    String? labelPhotoPath,
    String? requestId,
    void Function()? onSaveSent,
  }) async {
    addCalls++;
    return const Product(id: 'new-id', nameHe: 'x');
```

Change nothing else in the file.

- [ ] **Step 3: Confirm the diff is exactly two added lines**

Run: `git -C <repo> diff --stat`
Expected: `1 file changed, 2 insertions(+)` for `app/test/widgets/screens/add_product_removed_barcode_test.dart`.

- [ ] **Step 4: Analyze (green)**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!`

Run: `env -C <repo>/app flutter analyze --no-fatal-infos`
Expected: exit 0 with no errors or warnings. This is the exact CI command. It also covers `integration_test/`. Infos, if any, do not fail it.

- [ ] **Step 5: Tests (green)**

Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_removed_barcode_test.dart`
Expected: `All tests passed!`

Run: `env -C <repo>/app flutter test --exclude-tags golden`
Expected: `All tests passed!` If something fails outside this file, stop and report it (see Review Focus).

### A6: Spec / index update: not applicable

No screen, widget or user-visible behaviour changes. `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is not touched.

### A7: Drift check

- [ ] Run: `git -C <repo> fetch origin`
- [ ] Run: `git -C <repo> log origin/master..HEAD --oneline`
  Expected: empty before the commit. After the A8 commit, only that commit. Any other commit means a foreign commit landed on the branch: return `STOPPED foreign commits on branch`.
- [ ] Run: `gh pr view 740 --repo Maortz/allergy-detector --json state --jq .state`
  If `MERGED`: the fix is already on master. Comment on #749 saying so, release the claim (A9's `gh issue edit`), and return `STOPPED #740 merged; fix already on master`.

### A8: Commit and PR

- [ ] Run: `git -C <repo> add app/test/widgets/screens/add_product_removed_barcode_test.dart docs/superpowers/plans/2026-12-28-issue-749-fake-addproduct-params.md`
- [ ] Commit (one command):

```
git -C <repo> commit -m "fix(test): match the removed-barcode fake to addProduct's new parameters (#749)

#741 added requestId and onSaveSent to ProductService.addProduct after
#737 added a fake override without them, so master's analyze step failed
with invalid_override. The added lines match PR #740's hunk for this file.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

- [ ] Run: `git -C <repo> push -u origin agent/issue-749-fake-addproduct-params`
- [ ] Create the PR with `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-749-fake-addproduct-params --title "fix(test): match the removed-barcode fake to addProduct's new parameters (#749)" --body-file <scratch file>`. Body:

```markdown
Closes #749

## Cause
Run 52368229939, job `Analyze, Test & Build (web)`, failed at step **Analyze (errors + warnings fatal)** (`flutter analyze --no-fatal-infos`) with one issue:
`invalid_override` at `test/widgets/screens/add_product_removed_barcode_test.dart:33:19`. The fake `addProduct` from #737 lacks `requestId` and `onSaveSent`, which #741 added to `ProductService.addProduct`.

## Change
Adds `String? requestId` and `void Function()? onSaveSent` to `_FakeProductService.addProduct`. The change is test-only and touches nothing else.

## Verification
- `flutter analyze lib test`: No issues found
- `flutter analyze --no-fatal-infos`: <result>
- `flutter test --exclude-tags golden`: <result, e.g. "All N tests passed">

## Overlap
PR #740 changes the same file. This PR's two added lines are identical to #740's `@@ -40,6 +41,8 @@` hunk, so #740 still merges cleanly.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Fill `<result>` with the real output from Steps 4 and 5. Write the body file in the session scratchpad, not in the repo.

### A9: Close the loop on the issue

- [ ] Run: `gh issue comment 749 --repo Maortz/allergy-detector --body "Fix in #<PR number>: the failing step was Analyze (invalid_override in add_product_removed_barcode_test.dart). Analyze and tests are green locally."`
- [ ] Run: `gh issue edit 749 --repo Maortz/allergy-detector --remove-label agent-in-progress`

## Risks

- **#740 (`agent/issue-687-allergen-summary`)** is the only open PR that touches `app/test/widgets/screens/add_product_removed_barcode_test.dart` (checked #748, #742, #740, #689 and #396). Its parameter hunk is identical to this one, and git handles an identical change on both sides cleanly. If #740 merges first, A7's check stops this plan.
- The third acceptance criterion (next master CI run green) can only be confirmed after merge. The PR's own CI run of the same job is the proxy.
