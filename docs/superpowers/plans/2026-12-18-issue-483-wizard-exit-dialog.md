# Issue #483: Wizard Exit Uses the Shared D-1 Dialog — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `AddProductWizardState._maybeExitWizard` shows the shared `showWizardExitDialog` (D-1 copy, destructive "צא", shared shape and paddings) instead of its own inline `AlertDialog`.

**Architecture:** One call-site swap in `app/lib/screens/add_product_screen.dart`: the inline `showDialog<bool>(… AlertDialog …)` is replaced by `await showWizardExitDialog(context)` from `app/lib/utils/app_dialogs.dart`. That helper already returns `false` for cancel or scrim dismiss, so the exit/stay decision stays in the wizard and the dialog's look and copy stay in one place. `app_dialogs.dart` itself is **not** changed: its grey background, title typography and action alignment belong to #482.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`, golden harness in `app/test/goldens/support/`.

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md` (D-1 and "Visual conventions (all dialogs)"); issue #483.

**Branch / worktree (already created):** branch `agent/issue-483-wizard-exit-dialog`, worktree `<repo>/.claude/worktrees/issue-483`, based on `origin/master` at `f973c2b`. Do **not** switch branches in the main checkout. Start at Task 1. Every path below is relative to the worktree unless it starts with `<repo>`.

**Command conventions:**
- One shell command per tool call. No `&&`, `;` or `|`.
- Flutter: `env -C <repo>/.claude/worktrees/issue-483/app $HOME/development/flutter/bin/flutter <args>`. Written as `FLUTTER <args>` below.
- Git: `git -C <repo>/.claude/worktrees/issue-483 <args>`. Written as `GIT <args>` below.

## Global Constraints

- D-1 title: `לצאת מהוספת מוצר?`. Body: `הנתונים שהזנת לא יישמרו.` Actions: `המשך עריכה` (cancel → `false`) and `צא` (destructive → `true`).
- The destructive action's colour is whatever `showWizardExitDialog` already uses (`AppColorsExt.avoidText`). Do not hard-code `#DC2626`.
- The dialog is shown only when `_hasUnsavedData` is true. A clean step 1 pops directly (spec D-1: "If wizard state is empty … the dialog is skipped").
- RTL only. Hebrew copy only. Do not add LTR test variants.
- Out of scope, do not touch: `app/lib/utils/app_dialogs.dart` (background, typography, action alignment are #482); the wizard app-bar chrome or close-✕ (#473); step-back behaviour on steps 2–4 (#328 behaviour stays).
- Do not run `scripts/e2e/run.sh` or `just e2e-*` (they wipe the shared local Supabase stack).
- Commit trailer, exactly: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- No absolute local paths in committed files. Use `<repo>` / `$HOME`.

## Review Focus

1. **Scrim tap on the exit dialog** — the user taps outside the dialog; expected: dialog closes, wizard stays open with data intact (`showWizardExitDialog` returns `false`). Pinned by `tapping the scrim keeps the wizard open (#483)` in Task 1.
2. **System / predictive back on a dirty step 1** — must show the same D-1 dialog, not a different one. Pinned by the updated `system-back with only a barcode entered confirms before exiting` test in Task 1.
3. **Confirm "צא" does not re-prompt** — the direct `navigator.pop()` must bypass `PopScope`, so one tap leaves the wizard. Pinned by the updated `back arrow on a dirty step 1 confirms before exiting` test in Task 1.
4. **Widget unmounted while the dialog is open** — keep the `if (!mounted) return;` guard after the `await`. No new test (no realistic driver); reviewer checks the guard is still there.
5. **Destructive colour in the wizard host** — the `צא` button must not render primary blue. Pinned by `dirty-exit confirmation is the shared D-1 dialog (#483)` in Task 1, and visually by the regenerated goldens in Task 2.

---

### Task 1: Route the wizard's dirty exit through `showWizardExitDialog`

**Files:**
- Modify: `app/lib/screens/add_product_screen.dart` (imports at lines 1–23; `_maybeExitWizard` at lines 364–395)
- Test: `app/test/add_product_test.dart` (tests at lines 268–308; add two tests after line 308)
- Also stage: `docs/superpowers/plans/2026-12-18-issue-483-wizard-exit-dialog.md` (this plan, committed with Task 1)

**Interfaces:**
- Consumes: `Future<bool> showWizardExitDialog(BuildContext context)` from `app/lib/utils/app_dialogs.dart` (unchanged; `false` on "המשך עריכה" or scrim, `true` on "צא").
- Produces: nothing new. `_maybeExitWizard()` keeps its signature `Future<void> _maybeExitWizard()`.

- [ ] **Step 1: Update the two existing exit tests to the D-1 copy**

In `app/test/add_product_test.dart`:
- `back arrow on a dirty step 1 confirms before exiting`: line 279 expects `find.text('לצאת מהוספת מוצר?')`; line 287 taps `find.text('צא')`. Everything else stays.
- `system-back with only a barcode entered confirms before exiting`: line 306 expects `find.text('לצאת מהוספת מוצר?')`.

- [ ] **Step 2: Add two new tests directly after the system-back test (after line 308)**

Add the import `import 'package:app/theme/app_colors.dart';` with the other `package:app/...` imports at the top of the file.

```dart
  // Issue #483: the wizard uses the shared D-1 dialog (_dialogs.md), not an
  // inline AlertDialog with its own copy and primary-blue actions.
  testWidgets('dirty-exit confirmation is the shared D-1 dialog (#483)',
      (tester) async {
    await _pushWizard(tester, brands: _brands);
    await tester.enterText(find.byType(TextFormField).last, 'מוצר');
    await tester.pump();

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.text('לצאת מהוספת מוצר?'), findsOneWidget);
    expect(find.text('הנתונים שהזנת לא יישמרו.'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'המשך עריכה'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'צא'), findsOneWidget);
    // The old inline copy is gone.
    expect(find.text('לצאת מהוספת המוצר?'), findsNothing);
    expect(find.text('צא ללא שמירה'), findsNothing);

    // The confirm action is destructive (avoidText), not primary blue.
    final exit = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'צא'),
    );
    expect(
      exit.style?.foregroundColor?.resolve(<WidgetState>{}),
      AppColorsExt.light().avoidText,
    );
  });

  testWidgets('tapping the scrim keeps the wizard open (#483)',
      (tester) async {
    await _pushWizard(tester, brands: _brands);
    await tester.enterText(find.byType(TextFormField).last, 'מוצר');
    await tester.pump();

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('לצאת מהוספת מוצר?'), findsOneWidget);

    // Top-left corner is barrier, outside the centred dialog.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(find.text('לצאת מהוספת מוצר?'), findsNothing);
    expect(find.text('הוספת מוצר חדש'), findsOneWidget);
    expect(find.text('מוצר'), findsOneWidget);
  });
```

`_pushWizard` (line 632) hosts the wizard in a `MaterialApp` with no theme, so `showWizardExitDialog` falls back to `AppColorsExt.light().avoidText`; that is the value the colour assertion expects.

- [ ] **Step 3: Run the file and confirm the new assertions fail**

Run: `FLUTTER test test/add_product_test.dart`
Expected: FAIL. The two updated tests and `dirty-exit confirmation is the shared D-1 dialog (#483)` fail on `find.text('לצאת מהוספת מוצר?')` (found 0). `tapping the scrim keeps the wizard open (#483)` also fails at its first dialog expectation. All other tests pass.

- [ ] **Step 4: Replace the inline dialog in `_maybeExitWizard`**

In `app/lib/screens/add_product_screen.dart`:
- Add `import '../utils/app_dialogs.dart';` next to the other `../utils/` imports (keep the existing alphabetical-by-path grouping: before `../utils/grid_layout.dart`).
- In `_maybeExitWizard` (lines 366–395), delete the whole `showDialog<bool>(… Directionality … AlertDialog …)` block. The new start of the method is:

```dart
  Future<void> _maybeExitWizard() async {
    if (_hasUnsavedData && !await showWizardExitDialog(context)) return;
    if (!mounted) return;
```

  Keep the rest unchanged (the comment about the direct pop bypassing `PopScope`, `Navigator.of(context)`, `if (navigator.canPop()) navigator.pop();`). Update the method's doc comment to say it confirms with the shared D-1 dialog (`showWizardExitDialog`, `_dialogs.md` D-1).

  Do not add `Directionality` around the call: `showWizardExitDialog` already wraps its dialog in RTL.

- [ ] **Step 5: Run the file and confirm it passes**

Run: `FLUTTER test test/add_product_test.dart`
Expected: PASS (all tests).

- [ ] **Step 6: Confirm no other code still uses the old copy**

Run: `GIT grep -n -e "צא ללא שמירה" -e "לצאת מהוספת המוצר" -e "הפרטים שהזנת" -- app`
Expected: the only matches are the two `findsNothing` lines in `app/test/add_product_test.dart`. If anything under `app/lib` or `app/integration_test` matches, switch it to the D-1 copy.

- [ ] **Step 7: Analyze**

Run: `FLUTTER analyze lib test`
Expected: `No issues found!`. If `use_build_context_synchronously` fires, the `context` use after `await` is missing its `mounted` guard: fix the code, do not suppress the lint.

- [ ] **Step 8: Commit**

```
GIT add app/lib/screens/add_product_screen.dart app/test/add_product_test.dart docs/superpowers/plans/2026-12-18-issue-483-wizard-exit-dialog.md
```
```
GIT commit -m "fix(add-product): wizard exit uses the shared D-1 dialog (#483)" -m "AddProductWizardState._maybeExitWizard now calls showWizardExitDialog instead of an inline AlertDialog, so the wizard shows the _dialogs.md D-1 copy (לצאת מהוספת מוצר? / הנתונים שהזנת לא יישמרו. / המשך עריכה / צא), the destructive צא colour and the shared shape and paddings." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Regenerate the `dialog_wizard_exit` goldens

**Files:**
- Modify: `app/test/goldens/dialogs_golden_test.dart:28` (divergence comment)
- Modify (regenerated): `app/test/goldens/images/dialog_wizard_exit__open__light__phone.png`, `dialog_wizard_exit__open__dark__phone.png`, `dialog_wizard_exit__open__light__wide.png`, `dialog_wizard_exit__open__dark__wide.png`

**Interfaces:**
- Consumes: Task 1's wizard change (the golden opens the dialog through the real path: type a name, tap `BackButton`).
- Produces: nothing for later tasks.

- [ ] **Step 1: Check the toolchain**

Run: `FLUTTER --version`
Expected: `Flutter 3.47.7`. If not, STOP: goldens may only be regenerated with 3.47.7 on Linux.

- [ ] **Step 2: Confirm the wizard-exit goldens now differ**

Run: `FLUTTER test --tags golden --plain-name dialog_wizard_exit test/goldens/dialogs_golden_test.dart`
Expected: 4 FAIL (`dialog_wizard_exit open light__phone`, `dark__phone`, `light__wide`, `dark__wide`), each a pixel diff. Open `app/test/goldens/failures/dialog_wizard_exit__open__light__phone_testImage.png` with the Read tool and check it shows title "לצאת מהוספת מוצר?", body "הנתונים שהזנת לא יישמרו.", and a red "צא" next to "המשך עריכה". If any other dialog or screen golden fails here, stop and find out why: only `dialog_wizard_exit` may change.

- [ ] **Step 3: Delete the failure images**

Run: `rm -r <repo>/.claude/worktrees/issue-483/app/test/goldens/failures`
Expected: no output. (The directory is git-ignored; `docs/testing/goldens.md` says delete it after inspecting.)

- [ ] **Step 4: Point the divergence comment at what is left**

In `app/test/goldens/dialogs_golden_test.dart`, replace line 28

```dart
    // divergence: #483 inline dialog bypasses showWizardExitDialog (D-1 copy/styling).
```

with

```dart
    // divergence: #482 title off AppTypography, grey background, left-aligned actions.
```

(Same wording as the D-2 / D-3 cases: after this change the wizard shows `showWizardExitDialog`, whose remaining spec gaps are tracked by #482.)

- [ ] **Step 5: Regenerate only the wizard-exit goldens**

Run: `FLUTTER test --update-goldens --plain-name dialog_wizard_exit test/goldens/dialogs_golden_test.dart`
Expected: `All tests passed!` (4 tests).

- [ ] **Step 6: Check only the four wizard-exit PNGs changed**

Run: `GIT status --porcelain -- app/test/goldens/images`
Expected: exactly four ` M` lines, the four `dialog_wizard_exit__open__*` files listed above. If any other PNG is modified, restore it with `GIT checkout -- <that file>` and find out why it changed.

- [ ] **Step 7: Look at the new phone baseline**

Read `app/test/goldens/images/dialog_wizard_exit__open__light__phone.png` with the Read tool. Expected: D-1 copy, red "צא", 12 px rounded corners. Grey background and left-aligned actions are expected (#482).

- [ ] **Step 8: Commit**

```
GIT add app/test/goldens/dialogs_golden_test.dart app/test/goldens/images/dialog_wizard_exit__open__light__phone.png app/test/goldens/images/dialog_wizard_exit__open__dark__phone.png app/test/goldens/images/dialog_wizard_exit__open__light__wide.png app/test/goldens/images/dialog_wizard_exit__open__dark__wide.png
```
```
GIT commit -m "test(goldens): regenerate dialog_wizard_exit for the shared D-1 dialog (#483)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 3 (A6): Update the spec index

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` — line 67 (D-1 row) and line 177 (Exit Confirmation Modal row). No other rows.

Keep each table row's column count unchanged (add no `|`). `app/tool/e2e_report.dart` and `app/test/tool/e2e_report_tracker_index_test.dart` parse this table.

- [ ] **Step 1: Edit the D-1 row (line 67)**

In the row starting `` | `_dialogs` D-1 wizard-exit | ``, replace

```
· golden (#437): `dialogs_golden_test.dart`, divergence #483 |
```

with

```
· golden (#437): `dialogs_golden_test.dart`, divergence #482 (#483 fixed 2026-12-18: the add-product wizard's dirty step-1 exit now calls `showWizardExitDialog` instead of an inline `AlertDialog`, so it shows the D-1 copy and the destructive "צא") |
```

- [ ] **Step 2: Edit the Stitch table row (line 177)**

Replace

```
| Exit Confirmation Modal · golden (#437): `dialogs_golden_test.dart`, divergence #483 |
```

with

```
| Exit Confirmation Modal · golden (#437): `dialogs_golden_test.dart`, divergence #482 |
```

- [ ] **Step 3: Check nothing else in the index still names #483**

Run: `GIT grep -n "#483" -- docs/superpowers/specs/2026-05-19-stitch-screens/index.md`
Expected: exactly one match, the "#483 fixed 2026-12-18" note on the D-1 row.

- [ ] **Step 4: Run the index parser test**

Run: `FLUTTER test test/tool/e2e_report_tracker_index_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```
GIT add docs/superpowers/specs/2026-05-19-stitch-screens/index.md
```
```
GIT commit -m "docs(index): D-1 wizard exit golden divergence now #482 (#483)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Full verification

Run each command separately, in this order. All must meet the expectation before Task 5.

- [ ] **Step 1:** `FLUTTER pub get` → exits 0.
- [ ] **Step 2:** `FLUTTER analyze lib test` → `No issues found!`
- [ ] **Step 3:** `FLUTTER test --exclude-tags golden` → `All tests passed!` (includes `test/a11y/ux_guidelines_test.dart`, which opens `showWizardExitDialog` directly and must be unaffected).
- [ ] **Step 4:** `FLUTTER test --tags golden` → `All tests passed!` (the whole golden suite, not just dialogs). If a golden other than `dialog_wizard_exit__*` fails, do not regenerate it: find out why.
- [ ] **Step 5:** `GIT grep -n --untracked -e "/hom[e]/" -- docs` → prints nothing.
- [ ] **Step 6:** `GIT status --porcelain` → empty (everything committed; `app/test/goldens/failures/` must not exist or must be ignored).

Record the pass counts from Steps 3 and 4 for the PR body.

---

### Task 5 (A7): Drift check

- [ ] **Step 1:** `GIT fetch origin`
- [ ] **Step 2:** `GIT log origin/master..HEAD --oneline`

Expected: exactly the three commits from Tasks 1–3 (fix, goldens, docs). If any other commit is listed, STOP and report `STOPPED foreign commits on branch` without pushing.

If `origin/master` moved and touches `app/lib/screens/add_product_screen.dart`, `app/test/add_product_test.dart`, `app/test/goldens/dialogs_golden_test.dart`, the `dialog_wizard_exit__*` PNGs or `index.md` lines 67/177, rebase onto `origin/master` (`GIT rebase origin/master`) and repeat Task 4 before pushing. Never force-push a branch that is already on the remote.

---

### Task 6 (A8): Push and open the PR

- [ ] **Step 1:** `GIT push -u origin agent/issue-483-wizard-exit-dialog`

- [ ] **Step 2: Write the PR body** with the Write tool to `<scratchpad>/pr-483-body.md` (the session scratch directory, not the repo). Contents (fill in the counts from Task 4):

```markdown
Closes #483

## Change
- `AddProductWizardState._maybeExitWizard` (`app/lib/screens/add_product_screen.dart`) now calls the shared `showWizardExitDialog` (`app/lib/utils/app_dialogs.dart`) instead of building its own `AlertDialog`. The wizard's dirty step-1 exit (app-bar back and system/predictive back) now shows the `_dialogs.md` D-1 copy: "לצאת מהוספת מוצר?" / "הנתונים שהזנת לא יישמרו." / "המשך עריכה" + destructive "צא", with the shared 12 px shape and paddings.
- Clean step 1 still pops with no dialog; steps 2–4 still step back one page (#328 behaviour unchanged).
- `app_dialogs.dart` is unchanged. The dialog's remaining gaps (grey background, title typography, left-aligned actions) are #482, and the golden's divergence marker now points there.
- Spec index: D-1 row and Exit Confirmation Modal row now list divergence #482, with a #483-fixed note.

## Tests
- `app/test/add_product_test.dart`: the two exit-confirmation tests now expect the D-1 copy; new `dirty-exit confirmation is the shared D-1 dialog (#483)` (copy, old copy gone, destructive colour) and `tapping the scrim keeps the wizard open (#483)`.

## Verification
- `flutter analyze lib test`: No issues found
- `flutter test --exclude-tags golden`: <N> passed
- `flutter test --tags golden`: <M> passed

## Regenerated goldens (only these four)
| Golden | Before | After |
|---|---|---|
| `dialog_wizard_exit__open__light__phone.png` | [master](https://github.com/Maortz/allergy-detector/blob/master/app/test/goldens/images/dialog_wizard_exit__open__light__phone.png) | [branch](https://github.com/Maortz/allergy-detector/blob/agent/issue-483-wizard-exit-dialog/app/test/goldens/images/dialog_wizard_exit__open__light__phone.png) |
| `dialog_wizard_exit__open__dark__phone.png` | [master](https://github.com/Maortz/allergy-detector/blob/master/app/test/goldens/images/dialog_wizard_exit__open__dark__phone.png) | [branch](https://github.com/Maortz/allergy-detector/blob/agent/issue-483-wizard-exit-dialog/app/test/goldens/images/dialog_wizard_exit__open__dark__phone.png) |
| `dialog_wizard_exit__open__light__wide.png` | [master](https://github.com/Maortz/allergy-detector/blob/master/app/test/goldens/images/dialog_wizard_exit__open__light__wide.png) | [branch](https://github.com/Maortz/allergy-detector/blob/agent/issue-483-wizard-exit-dialog/app/test/goldens/images/dialog_wizard_exit__open__light__wide.png) |
| `dialog_wizard_exit__open__dark__wide.png` | [master](https://github.com/Maortz/allergy-detector/blob/master/app/test/goldens/images/dialog_wizard_exit__open__dark__wide.png) | [branch](https://github.com/Maortz/allergy-detector/blob/agent/issue-483-wizard-exit-dialog/app/test/goldens/images/dialog_wizard_exit__open__dark__wide.png) |

GitHub's image diff for each PNG is also in the Files changed tab.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

- [ ] **Step 3:** `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-483-wizard-exit-dialog --title "fix(add-product): wizard exit uses the shared D-1 dialog (#483)" --body-file <scratchpad>/pr-483-body.md`

Expected: prints the PR URL. Record it. Do not merge, approve or add review labels.

---

### Task 7 (A9): Link the PR and release the claim

- [ ] **Step 1:** `gh issue comment 483 --repo Maortz/allergy-detector --body "PR <PR URL>: the wizard's dirty step-1 exit now uses showWizardExitDialog (D-1 copy, destructive צא). Background/typography/alignment of the shared dialogs stays with #482."`
- [ ] **Step 2:** `gh issue edit 483 --repo Maortz/allergy-detector --remove-label agent-in-progress`

---

## Risks (open PRs touching shared files, checked 2026-12-18)

- **`index.md`** is also edited by #534, #537, #538 and #539, each on other rows (none on line 67 or 177). A textual merge conflict is possible only if a neighbouring line shifts; resolve by keeping both edits.
- **`app/lib/screens/add_product_screen.dart`** is also edited by #538, only a doc comment near line 51. No overlap with `_maybeExitWizard` (lines 364–395).
- **Golden PNGs**: #534, #538, #539 and #540 regenerate other goldens; none touch `dialog_*`. No `dialog_wizard_exit__*` overlap.
- **#482** (not yet a PR) will restyle `showWizardExitDialog` and regenerate these same four PNGs again. That is expected and sequenced after this change.
- **`_dialogs.md`** is edited by #537 (D-2 text). This plan does not edit `_dialogs.md`.
- `app/test/a11y/ux_guidelines_test.dart` / `ux_known_issues.dart` (edited by #538): this plan does not touch them.
