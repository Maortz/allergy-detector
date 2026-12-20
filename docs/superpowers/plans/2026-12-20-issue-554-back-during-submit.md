# Issue #554 — add-product wizard: ignore system back during the step-4 submit Implementation Plan

> **For agentic workers:** follow this plan task by task, in order. Steps use checkbox (`- [ ]`) syntax. Run ONE shell command per tool call (no `&&` / `;` chaining). `flutter` means `$HOME/development/flutter/bin/flutter`, run from `<repo>/app` (e.g. `env -C <repo>/app $HOME/development/flutter/bin/flutter test ...`). `<repo>` is the root of the worktree at `.claude/worktrees/issue-554` under the main checkout, on branch `agent/issue-554-back-during-submit` (already created from `origin/master` `3f2fb1a`; this plan is its first commit).

**Goal:** While the step-4 "סיום ושליחה" submit is in flight, the system / predictive back gesture does nothing, so the wizard stays on step 4 with the spinner, and a failed submit's error banner (built only on step 4) is shown to the user.

**Root cause:** `AddProductWizardState.build` wraps the wizard in a `PopScope` whose `onPopInvokedWithResult` always calls `_onBackPressed()`. On steps 2-4, `_onBackPressed()` calls `_prevStep()`. The footer "חזרה" (`onPressed: _isSubmitting ? null : _prevStep`), the submit button and the app-bar ✕ (`onPressed: _isSubmitting ? null : _maybeExitWizard`, #473) are all disabled while `_isSubmitting`, but the system-back path is not. So a back gesture during `addProduct` moves to step 3. On failure `_submit` clears `_isSubmitting` and sets `_submitError`, but `_buildSubmitError` is only rendered by the step-4 builder, so the user never sees the error.

**Verified (planning agent, throwaway edits, reverted):** the two new #554 tests below fail on master `3f2fb1a` with `Found 0 widgets with text "שלב 4 מתוך 4"` (the wizard had stepped back to step 3). With the one-line guard below, the whole `add_product_submit_test.dart` file passes (11 tests).

**Architecture:** Put the guard at the top of `_onBackPressed()`, the single handler for system back: `if (_isSubmitting) return;`. That keeps the `PopScope` callback trivial and keeps the rule in the method that owns back behaviour, next to its doc comment. `canPop` does not need to change: on step 4 it is already `false` (`_currentStep == 1` is false), so a back gesture always reaches `onPopInvokedWithResult`, and `_submit` only runs from step 4. The guard lifts as soon as the submit settles (`_isSubmitting = false` in the `catch`), so back works again after a failure. On success the route is `pushReplacement`-ed, so no guard reset is needed.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`.

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-4-may-contain.md` §5 (submit loading / error states; "Back tapped" → step 3, which the disabled-while-submitting footer already narrows). No product decision needed: the issue's suggested fix makes system back consistent with the already-disabled footer "חזרה" and ✕. Issue: https://github.com/Maortz/allergy-detector/issues/554 (spun off from PR #553 review).

## Global Constraints

- RTL-only app: no LTR test variants.
- Only `app/lib/screens/add_product_screen.dart`, `app/test/widgets/screens/add_product_submit_test.dart` and the `index.md` row 104 change, plus this plan file.
- No rendered screen changes, so **no golden changes**. Do not run `--update-goldens`. The `add_product_golden_test.dart` `step4_submitting` / `step4_submit_error` goldens pump states directly and never send a back gesture.
- Never `pumpAndSettle` while the submit spinner (`CircularProgressIndicator`) is showing: it animates forever and `pumpAndSettle` times out. Use `pump()` until the gate is completed, as the existing in-flight tests do.
- Do not run `dart format` on whole files. Match the surrounding style by hand.
- Widget tests only. Do not touch the local Supabase stack, and do not run the E2E runner.
- Staff-level standards: the rule lives in the state method that owns back behaviour (not in the widget tree), idiomatic Dart, no new state, no theme changes (Hebrew strings in tests are the existing UI copy).

## File Structure

| File | Change |
|---|---|
| `app/lib/screens/add_product_screen.dart` | `_onBackPressed()`: early return while `_isSubmitting` + doc-comment paragraph |
| `app/test/widgets/screens/add_product_submit_test.dart` | 3 new tests after the `the app-bar ✕ is disabled while a submit is in flight (#473)` test |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Row "add-product step-4 — submit loading + error": append a #554 note to the Code cell |
| `docs/superpowers/plans/2026-12-20-issue-554-back-during-submit.md` | This plan (already committed) |

## Conflict risks (open PRs, checked 2026-12-20)

- #567 (`brand_app_bar.dart`, `review_all_clear_screen.dart`, brand-bar goldens for home / search_scan / favorites / nav drawers / add_product_success / review_next / review_all_clear / admin_brands / dialog_brand_delete, `_components-glossary.md`, `index.md` rows 1, 2, 10, 11, 13, 14, 20, 21): no overlap with our files. Our `index.md` edit is row 104 ("add-product step-4 — submit loading + error"), which #567 does not touch, so git should merge it cleanly. No goldens are regenerated here, so this PR never conflicts with #567's images.
- #566 (`top_app_bar.dart` + its test): no overlap.
- #396 (pipeline/docker/CI/`CLAUDE.md`): no overlap.
- No open PR touches `add_product_screen.dart` or its tests.

## Tasks

### Task 1 — Failing tests first

**File:** `app/test/widgets/screens/add_product_submit_test.dart`

- [ ] **Step 1: Add the tests.** The existing test `'the app-bar ✕ is disabled while a submit is in flight (#473)'` ends with:

```dart
    expect(close.onPressed, isNull);

    gate.complete();
    await tester.pumpAndSettle();
  });
```

Insert the following directly after that closing `});` (before the `'success screen avatar shows the wizard profile initial (#550)'` test), with one blank line before it:

```dart
  // #554: system / predictive back is ignored while the step-4 submit is in
  // flight, like the disabled footer "חזרה" and app-bar ✕. Stepping back to
  // step 3 mid-submit would hide a failure's error banner (built on step 4).
  testWidgets('system back is ignored while a submit is in flight (#554)',
      (tester) async {
    final gate = Completer<void>();
    final service = _FakeProductService(gate: gate);
    await tester.pumpWidget(host(service));
    await goToStep4(tester, name: 'מוצר');

    await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'סיום ושליחה'));
    await tester.tap(find.widgetWithText(ElevatedButton, 'סיום ושליחה'));
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump();

    // Still on step 4 with the submit spinner: back did not step to step 3.
    expect(find.text('שלב 4 מתוך 4'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(service.calls, 1);
    expect(find.text('המוצר נוסף בהצלחה!'), findsOneWidget);
  });

  testWidgets(
      'a submit that fails after an ignored system back shows its error on step 4 (#554)',
      (tester) async {
    final gate = Completer<void>();
    final service = _FakeProductService(error: true, gate: gate);
    await tester.pumpWidget(host(service));
    await goToStep4(tester, name: 'מוצר');

    await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'סיום ושליחה'));
    await tester.tap(find.widgetWithText(ElevatedButton, 'סיום ושליחה'));
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump();

    gate.complete();
    await tester.pump();
    await tester.pump();

    expect(find.text('שלב 4 מתוך 4'), findsOneWidget);
    expect(find.text('אירעה שגיאה בשמירת המוצר. נסה שוב.'), findsOneWidget);
    expect(find.widgetWithText(ElevatedButton, 'סיום ושליחה'), findsOneWidget);
  });

  testWidgets('system back still steps back from step 4 after a failed submit',
      (tester) async {
    final service = _FakeProductService(error: true);
    await tester.pumpWidget(host(service));
    await goToStep4(tester, name: 'מוצר');

    await tester.ensureVisible(find.widgetWithText(ElevatedButton, 'סיום ושליחה'));
    await tester.tap(find.widgetWithText(ElevatedButton, 'סיום ושליחה'));
    await tester.pump();
    await tester.pump();
    expect(find.text('אירעה שגיאה בשמירת המוצר. נסה שוב.'), findsOneWidget);

    // The guard lifts once the submit settles: back works again.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('שלב 3 מתוך 4'), findsOneWidget);
  });
```

No new imports are needed (`dart:async` for `Completer`, `material.dart`, `flutter_test.dart` are already imported; `_FakeProductService` already takes `error` and `gate`; `host` and `goToStep4` already exist in `main()`).

- [ ] **Step 2: Run the file and confirm the right tests fail.**

```bash
env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/add_product_submit_test.dart
```

Expected: `+9 -2: Some tests failed.` Exactly these 2 fail, both on the `find.text('שלב 4 מתוך 4')` line with `Found 0 widgets with text "שלב 4 מתוך 4"`:
- `system back is ignored while a submit is in flight (#554)`
- `a submit that fails after an ignored system back shows its error on step 4 (#554)`

`system back still steps back from step 4 after a failed submit` passes already (it pins that the fix does not over-block back). The `addProduct failed: Exception: write failed` stack traces in the output are the expected `debugPrint` from `_submit`'s `catch`, not failures. If a failure differs from this list, stop and investigate. Do not change the fix to fit it.

### Task 2 — Fix: ignore system back while submitting

**File:** `app/lib/screens/add_product_screen.dart`

- [ ] **Step 1: Guard `_onBackPressed()`.** Replace:

```dart
  /// wizard, prompting for confirmation first if data would be lost.
  Future<void> _onBackPressed() async {
    if (_currentStep > 1) {
```

with:

```dart
  /// wizard, prompting for confirmation first if data would be lost.
  ///
  /// Ignored while a step-4 submit is in flight (#554), like the disabled
  /// footer "חזרה" and app-bar ✕: stepping back can't cancel the write, and
  /// a failure's error banner is only built on step 4.
  Future<void> _onBackPressed() async {
    if (_isSubmitting) return;
    if (_currentStep > 1) {
```

Leave `PopScope.canPop` and the `onPopInvokedWithResult` callback unchanged (see Architecture).

- [ ] **Step 2: Re-run the file. Everything is green.**

```bash
env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/add_product_submit_test.dart
```

Expected: `+11: All tests passed!`

- [ ] **Step 3: Re-run the other system-back tests (regression check).**

```bash
env -C <repo>/app $HOME/development/flutter/bin/flutter test test/add_product_test.dart
```

Expected: `All tests passed!` (includes `system back returns to the previous step, not step 1`, `system back preserves data entered on step 1`, `system-back with only a barcode entered confirms before exiting`).

### Task 3 — Verify

Run each as a separate tool call:

- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`
- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`. Expected: `No issues found!` (0 issues, warnings and infos included).
- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter test`. Expected: all green, goldens included. No rendered screen changes, so the goldens must pass unchanged. If a golden fails, do **not** regenerate it: it means something unintended changed (or the host is not Linux / Flutter 3.47.7), so investigate and report it.

Goldens: none affected (see Global Constraints). No `ux_guidelines_test.dart` / `ux_known_issues.dart` change.

### Task 4 — Tracker (A6)

**File:** `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`. Change only the "add-product step-4 — submit loading + error" row (the sub-state table, `add-product-step-4-may-contain.md §5`). Code stays ✓; V-Spec / V-Art cells stay `—` (no visual change).

- [ ] **Step 1:** Replace the (unique) text:

```
#142 added the error→retry→success coverage to `add_product_submit_test` and flipped this row ◑→✓)
```

with:

```
#142 added the error→retry→success coverage to `add_product_submit_test` and flipped this row ◑→✓; #554: system back is ignored while the submit is in flight (like the disabled "חזרה" / ✕), so the wizard stays on step 4 and a failed submit's error banner is shown)
```

Do not touch rows 6-10 or any other row.

### Task 5 — Drift check (A7)

- [ ] `git -C <repo> fetch origin`
- [ ] `git -C <repo> log origin/master..HEAD --oneline`. Before the Task 6 commit this must print only the plan commit (`docs(plan): issue #554 ...`). Any other foreign commit → stop and return `STOPPED`.
- [ ] `git -C <repo> status --short`. Only these three paths may be listed: `app/lib/screens/add_product_screen.dart`, `app/test/widgets/screens/add_product_submit_test.dart`, `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`.
- [ ] `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` must print nothing.

If `origin/master` has moved on since `3f2fb1a` (for example #567 merged), that is fine: do not rebase or force-push. GitHub merges the row-104 edit cleanly because no open PR touches that row.

### Task 6 — Commit, push, PR (A8)

- [ ] `git -C <repo> add app/lib/screens/add_product_screen.dart app/test/widgets/screens/add_product_submit_test.dart docs/superpowers/specs/2026-05-19-stitch-screens/index.md`
- [ ] Commit (one command, message via repeated `-m`):

```bash
git -C <repo> commit -m "fix(add-product): ignore system back during the step-4 submit (#554)" -m "The wizard's PopScope always routed system / predictive back to _onBackPressed, which steps back on steps 2-4. The footer back, submit and app-bar close are disabled while _isSubmitting, but system back was not, so a back gesture mid-submit moved to step 3 and a failed submit's error banner (built only on step 4) was never seen. _onBackPressed now returns early while submitting. Tests: back mid-submit keeps step 4 + spinner, a failure after an ignored back shows the error on step 4, and back works again once the submit has failed." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

- [ ] `git -C <repo> log origin/master..HEAD --oneline`. Exactly two lines: the plan commit and our fix commit.
- [ ] `git -C <repo> push -u origin agent/issue-554-back-during-submit`
- [ ] Write the PR body to a scratch file with the Write tool (outside `<repo>`), then create the PR:

```bash
gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-554-back-during-submit --title "fix(add-product): ignore system back during the step-4 submit (#554)" --body-file <scratch>/pr-554.md
```

PR body (fill in the real counts from Task 3):

```markdown
Closes #554

## Summary
- System / predictive back during an in-flight step-4 submit no longer steps the Add Product wizard back to step 3. `_onBackPressed()` returns early while `_isSubmitting`, matching the footer "חזרה", submit button and app-bar ✕, which are already disabled then.
- So a failed submit's error banner (built only on step 4) is now always visible, and a successful submit still replaces the wizard with the success screen.
- Back works again as soon as the submit settles (after a failure it steps to step 3 as before). `PopScope.canPop` is unchanged: it is already `false` on step 4.

## Tests (`add_product_submit_test.dart`)
- `system back is ignored while a submit is in flight (#554)`: `handlePopRoute()` mid-submit keeps "שלב 4 מתוך 4" and the spinner; completing the write lands on the success screen.
- `a submit that fails after an ignored system back shows its error on step 4 (#554)`.
- `system back still steps back from step 4 after a failed submit` (guard does not over-block).
- The two #554 tests failed on master before the fix (wizard was on step 3).

## Verification
- `flutter analyze lib test`: No issues found
- `flutter test`: <N> passed, 0 failed (goldens unchanged)
- No golden changes. `index.md`: only the "add-product step-4 — submit loading + error" row's Code note.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Never merge, approve, or force-push. Never push to master.

### Task 7 — Close-out (A9)

- [ ] `gh issue comment 554 --repo Maortz/allergy-detector --body "Fix is up for review in <PR URL>: system back is now ignored while the step-4 submit is in flight, so the wizard stays on step 4 and a failed submit's error banner is shown. New widget tests cover back mid-submit (success and failure) and back after a failed submit."`
- [ ] `gh issue edit 554 --repo Maortz/allergy-detector --remove-label agent-in-progress`

## Risks

- **None on goldens.** No pixels change; no golden of any screen in #567's set (or any other) is regenerated.
- **Edge: back while the step-1 exit dialog is up** is unaffected (submit only runs on step 4).
- **Edge: success path.** `pushReplacement` removes the wizard route, so `_isSubmitting` never needs resetting on success.
