# Issue #602: Community Review empty state scrolls instead of overflowing at large text — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `CommunityReviewScreen` throws no overflow at 320 dp width with 1.3x and 2.0x text scale, in both the empty-queue state and the queue state (RTL only), and the 1.0x layout stays as it is.

**Architecture:** One private method changes: `_buildEmptyState()` in `app/lib/screens/community_review_screen.dart`. Its non-scrolling `Center > Padding > Column` becomes `LayoutBuilder > SingleChildScrollView > ConstrainedBox(minHeight: body height) > Center > Padding > Column(mainAxisSize: min)`. When the stack fits, the min-height box keeps it centred exactly as before (pixel-identical, goldens unchanged); when large text makes it taller than the body, it scrolls. The queue state is already a `SingleChildScrollView` and does not overflow; it only gets regression tests. No business logic, state or API changes.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`.

**Spec:** issue #602 (acceptance), `docs/superpowers/specs/2026-05-19-stitch-screens/community-review.md` §7.3 (empty queue state: centred column; this plan adds one sentence that it scrolls when taller than the body), index.md row 12.

**Branch / worktree:** branch `agent/issue-602-community-review-overflow` (based on origin/master 13816f1) is already checked out in the worktree `<repo>/.claude/worktrees/issue-602`. In this plan `<repo>` means that worktree's root. Do not `git checkout` anything in the main checkout. Execution starts at Task 1. The only file present and uncommitted at start is this plan.

## Root cause (established by the planner, with evidence)

`_buildEmptyState()` returns `Center(child: Padding(all: AppSpacing.lg, child: Column(mainAxisAlignment: center, children: [icon 64, heading h3, body bodyMd max-width 280, full-width FilledButton "חזרה לקהילה"])))`. Nothing scrolls, so the column is capped at the Scaffold body height. At 320 x 640 dp (dpr 1) the body is 466 dp tall after the app bar, bottom nav and 24 dp padding; at 2.0x text the column needs more and overflows.

Evidence (planner, worktree at 13816f1):

1. Throwaway repro (since deleted) pumping the screen at 320 x 640, dpr 1, text scales 1.0 / 1.3 / 2.0, empty and queue states: the **only** error is empty + 2.0x, `A RenderFlex overflowed by 78 pixels on the bottom`, creator chain `Column ← Padding ← Center ← KeyedSubtree ← _BodyBuilder ← … _ScaffoldSlot.body`, constraints `0<=w<=272, 0<=h<=466`. Queue state at all scales and empty at 1.0x / 1.3x: no error. (With the default test theme used by `community_review_screen_test.dart` the same case overflows by 117 px; same widget.)
2. With exactly the code in Task 1 applied: all 28 tests in `community_review_screen_test.dart` pass (6 new); `flutter test --tags golden test/goldens/community_review_golden_test.dart` passes **without regenerating** (queue light/dark phone/wide, empty light/dark phone: pixel-identical); `flutter test test/a11y/ux_guidelines_test.dart --plain-name community-review` passes (15 pass, 1 existing contrast skip #453); `flutter analyze lib test` reports no issues. The planner then reverted the code so the executor implements it from this plan.
3. `app/test/a11y/ux_guidelines_test.dart` / `ux_known_issues.dart` have **no** text-scale or overflow skip for `community-review` (its only skip is `uxContrastArtefactLight`, #453, unrelated). The UX suite checks the queue state at 360 dp only. So neither file is edited.

## Global Constraints

- RTL-only app: no LTR test variants, no LTR goldens.
- Hebrew copy is exact and unchanged: `'אין מוצרים לסקירה כרגע'`, `'תודה על תרומתך לקהילה! נשלח לך הודעה כשיהיו מוצרים חדשים לסקירה.'`, `'חזרה לקהילה'`.
- Theme tokens only (`AppSpacing`, `AppTypography`, `colorScheme`); no new hard-coded colours or font sizes. Keep `const` where possible.
- Touch only: `app/lib/screens/community_review_screen.dart` (`_buildEmptyState` only), `app/test/widgets/screens/community_review_screen_test.dart` (append at the end of `main`), `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 12 only), `docs/superpowers/specs/2026-05-19-stitch-screens/community-review.md` (§7.3 only), and this plan. Do not touch the app bar (`build()`), goldens, `ux_guidelines_test.dart` or `ux_known_issues.dart`.
- Do not run `dart format` on whole files (neither file is formatter-clean on master and CI does not enforce it); hand-format only the lines you change, matching the code blocks below.
- One shell command per tool call: no `&&`, `;` or pipes. Flutter is `$HOME/development/flutter/bin/flutter` (3.47.7), run as `env -C <repo>/app $HOME/development/flutter/bin/flutter <args>`.
- Do not touch the local Supabase stack (ports 54321-54327) or the hosted project. No E2E run is needed (pure layout change covered by widget and golden tests); say so in the PR.
- Every commit message ends with exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- No absolute home paths in committed text, PR body or issue comments (`<repo>`, `$HOME/...` instead). No bare `@name` in GitHub text. Never merge, approve, force-push or push to master.

## Review Focus

- The `ConstrainedBox(minHeight: constraints.maxHeight)` is what keeps the stack vertically centred when it fits; removing it would top-align the empty state. A widget test pins the centring at 390 x 844.
- `Column(mainAxisSize: MainAxisSize.min)` replaces `mainAxisAlignment: center`: inside the scroll view the column must size to its content, and `Center` does the centring.
- The 2.0x test taps "חזרה לקהילה" after `ensureVisible`: this proves the content scrolls (a `ClipRect` "fix" would hide the button and fail it).
- Goldens must stay pixel-identical; none are regenerated.

## Risks / overlaps with open PRs

- **PR #598** (`agent/issue-581-appbar-title-sm`, #581) edits `community_review_screen.dart` in the app-bar `title:` (lines ~157-167), far from `_buildEmptyState` (line ~746): git should merge both cleanly. It also rewrites **index.md row 12** (appends `; #581: app-bar title moved …`), the same line Task 2 edits: expect a **textual conflict on that line** if #598 merges first. Resolve by keeping #598's text and appending this PR's `#602` sentence after it.
- PR #598 regenerates `community_review__empty__*` and `community_review__queue__*` goldens for its title style. This PR changes no golden and its layout is pixel-neutral at 1.0x, so no binary conflict and no regeneration either way. If #598 lands first, re-run the community review golden test after rebasing (Task 3) to confirm it still passes against #598's baselines.
- PR #598 adds `app/test/widgets/screens/styled_title_app_bars_test.dart` (new file, no overlap). PR #599 (#585) edits index.md row 2 (search-scan) and PR #603 (#601) the admin-destination rows, not row 12; no line overlap. PR #396 touches no app files.
- No `DD-<n>` numbers are introduced.

---

### Task 1: Failing tests, then make the empty state scrollable

**Files:**
- Modify: `app/test/widgets/screens/community_review_screen_test.dart` (append a group + one test at the end of `main()`, after the `responsive bento layout (CR4, #392)` group)
- Modify: `app/lib/screens/community_review_screen.dart` (`_buildEmptyState()` only)

- [ ] **Step 1: Write the failing tests.** In `app/test/widgets/screens/community_review_screen_test.dart`, replace the end of the file

```dart
      expect(tester.takeException(), isNull);
      expect(find.text('מכיל בוודאות'), findsOneWidget);
    });
  });
}
```

with

```dart
      expect(tester.takeException(), isNull);
      expect(find.text('מכיל בוודאות'), findsOneWidget);
    });
  });

  group('large text on a 320 dp phone (#602)', () {
    void setSmallPhone(WidgetTester tester, double textScale) {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }

    for (final textScale in const [1.3, 2.0]) {
      testWidgets('empty state at ${textScale}x text: no overflow',
          (tester) async {
        setSmallPhone(tester, textScale);
        await tester.pumpWidget(
          host(const CommunityReviewScreen(queue: <PendingReview>[])),
        );

        expect(tester.takeException(), isNull);
        expect(find.text('אין מוצרים לסקירה כרגע'), findsOneWidget);
      });

      testWidgets('queue state at ${textScale}x text: no overflow',
          (tester) async {
        setSmallPhone(tester, textScale);
        await tester.pumpWidget(host(CommunityReviewScreen(
          queue: [review('a', 'משקה שיבולת שועל')],
        )));

        expect(tester.takeException(), isNull);
        expect(find.text('משקה שיבולת שועל'), findsOneWidget);
      });
    }

    testWidgets('empty state at 2.0x scrolls the return button into reach',
        (tester) async {
      setSmallPhone(tester, 2.0);
      var returned = 0;
      await tester.pumpWidget(host(CommunityReviewScreen(
        queue: const <PendingReview>[],
        onReturnToCommunity: () => returned++,
      )));

      await tester.ensureVisible(find.text('חזרה לקהילה'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('חזרה לקהילה'));
      await tester.pump();

      expect(returned, 1);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('empty state stays vertically centred when it fits (#602)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      host(const CommunityReviewScreen(queue: <PendingReview>[])),
    );

    final body = tester.getRect(find.byType(SingleChildScrollView));
    final top = tester.getRect(find.byIcon(Icons.task_alt)).top;
    final bottom =
        tester.getRect(find.widgetWithText(FilledButton, 'חזרה לקהילה')).bottom;
    expect(top - body.top, moreOrLessEquals(body.bottom - bottom, epsilon: 1));
  });
}
```

(`pumpAndSettle` is safe here: this screen has no perpetual animation; the existing tests in this file already use it. `host`, `review`, `PendingReview` are already in scope.)

- [ ] **Step 2: Run the file, expect exactly 3 failures**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/community_review_screen_test.dart`

Expected (planner observed this): `+25 -3: Some tests failed.` The failures are
- `large text on a 320 dp phone (#602) empty state at 2.0x text: no overflow` (`Actual: FlutterError:<A RenderFlex overflowed by 117 pixels on the bottom.>`),
- `… empty state at 2.0x scrolls the return button into reach` (`Expected: <1> Actual: <0>`, tap misses the off-screen button),
- `empty state stays vertically centred when it fits (#602)` (`Found 0 widgets with type "SingleChildScrollView"`).

The queue-state tests and the 1.3x empty test pass already (regression guards).

- [ ] **Step 3: Make the empty state scrollable.** In `app/lib/screens/community_review_screen.dart`, replace the whole `_buildEmptyState()` method (from `  Widget _buildEmptyState() {` through its closing `  }`, just before `  Widget _card({required Widget child}) {`) with:

```dart
  /// Spec §7.3 empty queue: centred in the body when it fits, scrollable when
  /// large text makes it taller than the body (#602: at 2.0x text on a 320 dp
  /// phone the old non-scrolling `Column` overflowed). The `minHeight` box is
  /// what keeps the stack centred, so the 1.0x layout is unchanged.
  Widget _buildEmptyState() {
    final colorScheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.task_alt, size: 64, color: colorScheme.outline),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'אין מוצרים לסקירה כרגע',
                    textAlign: TextAlign.center,
                    style:
                        AppTypography.h3.copyWith(color: colorScheme.onSurface),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 280),
                    child: Text(
                      'תודה על תרומתך לקהילה! נשלח לך הודעה כשיהיו מוצרים חדשים לסקירה.',
                      textAlign: TextAlign.center,
                      style: AppTypography.bodyMd
                          .copyWith(color: colorScheme.outline),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: widget.onReturnToCommunity ??
                          () => Navigator.of(context).maybePop(),
                      style: FilledButton.styleFrom(
                        backgroundColor: colorScheme.primary,
                        foregroundColor: colorScheme.onPrimary,
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.md,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('חזרה לקהילה'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
```

Children, copy, tokens and the button callback are unchanged from master; only the wrapper changes (`LayoutBuilder` / `SingleChildScrollView` / `ConstrainedBox(minHeight)` added, `mainAxisAlignment: MainAxisAlignment.center` replaced by `mainAxisSize: MainAxisSize.min`). No new imports are needed.

- [ ] **Step 4: Run the file, expect all green**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/community_review_screen_test.dart`
Expected: `+28: All tests passed!`

- [ ] **Step 5: Goldens must be unchanged (do NOT pass `--update-goldens`)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/community_review_golden_test.dart`
Expected: `+6: All tests passed!` (queue light/dark phone/wide, empty light/dark phone). If any fails, the implementation deviates from Step 3: diff it against the block above and fix it. Do not regenerate goldens for this issue.

- [ ] **Step 6: UX guideline suite for this screen**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/a11y/ux_guidelines_test.dart --plain-name community-review`
Expected: `+15 ~1: All tests passed!` (the `~1` is the existing #453 contrast skip; no skip is added or removed).

### Task 2: Spec tracker (A6) and §7.3 note

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row `| 12 | Community Review |` only)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/community-review.md` (§7.3 only)

- [ ] **Step 1: index.md row 12, V-Spec column.** The V-Spec cell currently ends with
`#410 moved the threshold to the shared `AppBreakpoints.twoColumn` token (no behavior change))`
Replace that ending with
`#410 moved the threshold to the shared `AppBreakpoints.twoColumn` token (no behavior change); #602: the §7.3 empty state scrolls when large text makes it taller than the body — no overflow at 320 dp with 1.3x/2.0x text, still centred at 1.0x, goldens unchanged)`
Code (✓) and V-Art (✓) stay as they are. Change no other row. (Use the Edit tool with enough of that cell as `old_string` to be unique; the string `(no behavior change))` appears only in row 12, but verify.)

- [ ] **Step 2: community-review.md §7.3.** After the line `App-bar and bottom-nav remain unchanged in this state.` add a blank line and:

```
The column scrolls vertically when it is taller than the body (large text on a
small phone, #602); when it fits it stays centred.
```

- [ ] **Step 3:** `git -C <repo> diff --stat` lists exactly `app/lib/screens/community_review_screen.dart`, `app/test/widgets/screens/community_review_screen_test.dart`, `docs/superpowers/specs/2026-05-19-stitch-screens/community-review.md`, `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (the plan is untracked).

### Task 3: Full verification

One command per call, each from the worktree:

- [ ] **Step 1:** `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get` — expect `Got dependencies!` (or `Changed N dependencies!`).
- [ ] **Step 2:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test` — expect `No issues found!`.
- [ ] **Step 3:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden` — expect `All tests passed!` (this is CI's blocking Test step).
- [ ] **Step 4:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/community_review_golden_test.dart` — expect `+6: All tests passed!` (re-run after any rebase).

If Step 3 shows failures in files this plan did not touch, re-run that one file; if it still fails on a clean origin/master too, note it in the PR as pre-existing and continue; otherwise fix it.

### Task 4: Commit

- [ ] **Step 1:** `git -C <repo> add app/lib/screens/community_review_screen.dart app/test/widgets/screens/community_review_screen_test.dart docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/specs/2026-05-19-stitch-screens/community-review.md docs/superpowers/plans/2026-12-23-issue-602-community-review-overflow.md`
- [ ] **Step 2:** `git -C <repo> status --short` — only those five paths are staged; nothing under `.claude/jobs/` or any golden image.
- [ ] **Step 3:**

```
git -C <repo> commit -m "fix(community-review): empty state scrolls instead of overflowing at large text (#602)" -m "At 2.0x text on a 320 dp phone the non-scrolling empty-state Column overflowed by 78 px. It now sits in a SingleChildScrollView with a min-height box, so it scrolls when taller than the body and stays centred (pixel-identical, goldens unchanged) when it fits. Widget tests cover the empty and queue states at 320 dp with 1.3x and 2.0x text, reaching the return button at 2.0x, and the 1.0x centring." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

- [ ] **Step 4:** `git -C <repo> log -1 --format=%B` — must end with exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`. If not, `git -C <repo> commit --amend` (not pushed yet) and re-check.

### Task 5: Drift check (A7)

- [ ] **Step 1:** `git -C <repo> fetch origin`
- [ ] **Step 2:** `git -C <repo> log HEAD..origin/master --oneline -- app/lib/screens/community_review_screen.dart app/test/widgets/screens/community_review_screen_test.dart docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/specs/2026-05-19-stitch-screens/community-review.md app/test/goldens/images` — if it prints commits (likely #598), `git -C <repo> rebase origin/master`. On an index.md row 12 conflict keep master's row (including any `#581: …` text) and re-apply the Task 2 Step 1 `#602` sentence at the end of the V-Spec cell; then re-run Task 3 Steps 2-4. (A rebase of an unpushed branch is fine; never force-push a pushed branch.)
- [ ] **Step 3:** `git -C <repo> log origin/master..HEAD --oneline` — must list only this branch's single commit. Any foreign commit → stop and return `STOPPED foreign commits on branch`.
- [ ] **Step 4:** `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs app` — must print nothing.

### Task 6: Push and open the PR (A8)

- [ ] **Step 1:** `git -C <repo> log origin/master..HEAD --format=%B` — every commit ends with the Sonnet trailer.
- [ ] **Step 2:** `git -C <repo> push -u origin agent/issue-602-community-review-overflow`
- [ ] **Step 3:** Write the PR body to a scratch file (outside the repo, no absolute home paths inside it), then `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-602-community-review-overflow --title "fix(community-review): empty state scrolls instead of overflowing at large text (#602)" --body-file <scratch file>`. The body:

```
Closes #602

## What changed
- `CommunityReviewScreen._buildEmptyState()`: the non-scrolling `Center > Column` (it overflowed by 78 px at 2.0x text on a 320 x 640 dp phone) is now `LayoutBuilder > SingleChildScrollView > ConstrainedBox(minHeight: body height) > Center > Column(mainAxisSize: min)`. It scrolls when large text makes it taller than the body and stays centred when it fits. Copy, tokens and the return-button callback are unchanged.
- The queue state was already scrollable and does not overflow; it gets regression tests only.
- New widget tests (`community_review_screen_test.dart`): empty and queue states at 320 dp with 1.3x and 2.0x text assert no exception (RTL only); at 2.0x the "חזרה לקהילה" button is scrolled into reach and tapped; at 390 x 844 the empty state is still vertically centred.
- Spec: index.md row 12 (V-Spec note) and community-review.md §7.3 (one sentence: scrolls when taller than the body).
- No skip in `ux_guidelines_test.dart` / `ux_known_issues.dart` covered this (the UX suite checks only the queue state at 360 dp), so neither file changed.

## Goldens
None regenerated. `flutter test --tags golden test/goldens/community_review_golden_test.dart` passes against the existing baselines (the 1.0x layout is pixel-identical).

## Verification
- `flutter analyze lib test`: No issues found!
- `flutter test --exclude-tags golden`: <paste the final "+N ~M: All tests passed!" line>
- `flutter test --tags golden test/goldens/community_review_golden_test.dart`: +6, all passed
- `flutter test test/a11y/ux_guidelines_test.dart --plain-name community-review`: all passed (one existing #453 contrast skip)
- E2E not run: a layout-only change to one widget subtree, fully covered by widget and golden tests; no backend, routing or seed change.

## Overlap
PR #598 (#581) also edits this screen (app-bar title only) and index.md row 12; whichever merges second resolves a one-line conflict in that row.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Fill in the real test-count line; keep the last line exactly as shown.

### Task 7: Report on the issue and release the claim (A9)

- [ ] **Step 1:** `gh issue comment 602 --repo Maortz/allergy-detector --body "<PR URL>: the empty-state Column now scrolls (min-height box keeps it centred when it fits). Widget tests at 320 dp with 1.3x/2.0x text for the empty and queue states; goldens unchanged."` (no bare `@name`).
- [ ] **Step 2:** `gh issue edit 602 --repo Maortz/allergy-detector --remove-label agent-in-progress`
