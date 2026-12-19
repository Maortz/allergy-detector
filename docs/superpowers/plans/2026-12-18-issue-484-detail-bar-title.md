# Issue #484 — Tier-3 history screens: detail-bar title style Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The app-bar titles of Scan history ("היסטוריית סריקה"), My reviews ("ביקורות שלי") and Contribution history ("היסטוריית תרומות") render as the glossary detail-bar title: `AppTypography.titleSm` (Public Sans SemiBold 16 pt, the token the specs call `AppTypography.titleMedium`) in `colorScheme.onSurface`, right-aligned, instead of the Material default (large, primary-coloured, centred).

**Architecture:** Three one-widget edits, one per screen's `AppBar`: set `centerTitle: false` and give the title `Text` an explicit `AppTypography.titleSm.copyWith(color: colorScheme.onSurface)` style. This is the same pattern #539 used for `feedback_screen.dart`, so it reuses the existing shared token `titleSm` (added by #539 for exactly this spec name). Do **not** add a new typography token and do **not** add a new shared app-bar widget: extracting one shared detail bar for every screen is #477's job (DD-15 across all app bars). Then regenerate only these three screens' goldens and update the tracker rows.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`, host golden tests (`app/test/goldens/`, tag `golden`).

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md#app-bar` (detail-bar variant + token references), `docs/superpowers/specs/2026-05-19-stitch-screens/_design-decisions.md` DD-15, `nav-drawer-user.md` §3 rows 2 and 4, `settings-profile.md` §4.3. Issue: https://github.com/Maortz/allergy-detector/issues/484

## Global Constraints

- Title token: `AppTypography.titleSm` (16 pt, `FontWeight.w600`, height `24 / 16`, Public Sans). The specs' name `AppTypography.titleMedium` maps to `titleSm` (see the doc comment in `app/lib/theme/app_typography.dart`). Do not create `titleMedium`.
- Title colour: `Theme.of(context).colorScheme.onSurface` (spec `#1F2937` in light; adapts in dark). Never `AppColors.*` literals, never `colorScheme.primary`.
- Alignment: right-aligned per DD-15 ("right-aligned screen title … no centred title") → `centerTitle: false` on these three `AppBar`s only. The theme-wide `centerTitle: true` in `app/lib/theme/app_theme.dart` stays as is (#477 owns it).
- Hebrew copy is unchanged: "היסטוריית סריקה", "ביקורות שלי", "היסטוריית תרומות".
- Keep each `AppBar`'s existing `backgroundColor: colorScheme.surfaceContainer`, `surfaceTintColor: Colors.transparent`, `elevation: 0` and the implicit back button. Background, icon colour and the #378 "richer art chrome" are out of scope.
- RTL-only: no LTR test variants.
- Worktree and branch already exist: `<repo>/.claude/worktrees/issue-484` on branch `agent/issue-484-detail-bar-title` (from `origin/master` at `c50cef8`). Execution starts at Task 0 inside that worktree. Never switch branches in `<repo>` itself.
- One shell command per tool call; no `&&` / `;`. Use `git -C <path>` and `env -C <path>` instead of `cd`.
- Flutter SDK: `$HOME/development/flutter/bin/flutter`, always run from the worktree's `app/` dir via `env -C`.
- Do not run the E2E runner and do not touch the local Supabase stack.
- Every commit ends with exactly: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- Never merge, approve, force-push, or push to `master`. Never write a bare `@name` in GitHub text.

## Review Focus

- Dark theme: the title must follow dark `onSurface`, not the app-bar `foregroundColor` (primary). Pinned by the dark-theme test in Task 1.
- Pushed from the drawer/settings (the real entry path), the implicit back arrow occupies the RTL-leading (right) slot and the title must sit right next to it, not centred. Pinned by the "pushed route" test in Task 1.
- Loading / empty / error states share the same app bar; a regression in only one state is caught by the regenerated secondary-state goldens in Task 2 (all 26 images of these screens), not by Task 1's widget tests (which use the empty state).
- Large system text scale: the M3 `AppBar` clamps title text scaling, so no overflow is expected; not separately tested (titles are fixed short copy).
- Golden blast radius: no other screen may change. Task 2 Step 3 checks that only these three screens' PNGs are modified.

## Conflict risks (open PRs, checked 2026-12-18)

- #542, #544, #546 each edit `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`, but only in other rows (add-product / admin-brands / add-product-success). This plan edits only the Tier-3 rows `ScanHistoryScreen`, `MyReviewsScreen`, `ContributionHistoryScreen` → low risk; if a rebase conflicts there, keep both sides' row edits.
- No open PR touches `scan_history_screen.dart`, `my_reviews_screen.dart`, `contribution_history_screen.dart`, their golden tests or PNGs, `docs/testing/goldens.md`, `app/test/a11y/ux_guidelines_test.dart` or `app/test/a11y/ux_known_issues.dart`. #540 / #542 / #544 / #546 regenerate other screens' PNGs only. #396 touches pipeline files only.
- No DD numbers are added or changed.

## File Structure

- Modify: `app/lib/screens/scan_history_screen.dart` (the `AppBar` in `_ScanHistoryScreenState.build`, lines 43-48)
- Modify: `app/lib/screens/my_reviews_screen.dart` (the `AppBar` in `_MyReviewsScreenState.build`, lines 64-69)
- Modify: `app/lib/screens/contribution_history_screen.dart` (the `AppBar` in `_ContributionHistoryScreenState.build`, lines 65-70)
- Create: `app/test/widgets/screens/tier3_detail_bar_title_test.dart` (one table-driven test file covering all three screens)
- Modify: `app/test/goldens/scan_history_golden_test.dart`, `app/test/goldens/my_reviews_golden_test.dart`, `app/test/goldens/contribution_history_golden_test.dart` (drop the `// divergence: #484 …` comment line only)
- Regenerate: the 26 PNGs `app/test/goldens/images/{scan_history,my_reviews,contribution_history}__*.png`
- Modify: `docs/testing/goldens.md` (line 28, drop `#484` from the font-artefact issue list)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (the three Tier-3 rows only)

---

### Task 0: Commit the plan

- [ ] **Step 1: Stage the plan**

Run: `git -C <repo>/.claude/worktrees/issue-484 add docs/superpowers/plans/2026-12-18-issue-484-detail-bar-title.md`

- [ ] **Step 2: Commit**

Run:
```bash
git -C <repo>/.claude/worktrees/issue-484 commit -m "docs(plan): issue #484 detail-bar title on Tier-3 history screens

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

- [ ] **Step 3: Install dependencies**

Run: `env -C <repo>/.claude/worktrees/issue-484/app $HOME/development/flutter/bin/flutter pub get`
Expected: `Got dependencies!` (or "Resolving dependencies… " with exit 0).

---

### Task 1: Detail-bar title on the three screens (TDD)

**Files:**
- Create: `app/test/widgets/screens/tier3_detail_bar_title_test.dart`
- Modify: `app/lib/screens/scan_history_screen.dart:43-48`
- Modify: `app/lib/screens/my_reviews_screen.dart:64-69`
- Modify: `app/lib/screens/contribution_history_screen.dart:65-70`

**Interfaces:**
- Consumes: `AppTypography.titleSm` (`app/lib/theme/app_typography.dart`), `buildAppTheme()` / `buildDarkAppTheme()` (`app/lib/theme/app_theme.dart`), the public constructors `ScanHistoryScreen()`, `MyReviewsScreen({loadReviews})`, `ContributionHistoryScreen({loadContributions})`.
- Produces: no new public API.

- [ ] **Step 1: Write the failing test**

Create `app/test/widgets/screens/tier3_detail_bar_title_test.dart`:

```dart
import 'package:app/screens/contribution_history_screen.dart';
import 'package:app/screens/my_reviews_screen.dart';
import 'package:app/screens/scan_history_screen.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Issue #484: the Tier-3 history screens use the glossary detail-bar title —
/// `AppTypography.titleSm` (the specs' `titleMedium`) in `onSurface`,
/// right-aligned (DD-15).
typedef _Case = ({String title, Widget Function() screen});

final List<_Case> _cases = <_Case>[
  (title: 'היסטוריית סריקה', screen: () => const ScanHistoryScreen()),
  (
    title: 'ביקורות שלי',
    screen: () => MyReviewsScreen(loadReviews: () async => const []),
  ),
  (
    title: 'היסטוריית תרומות',
    screen: () =>
        ContributionHistoryScreen(loadContributions: () async => const []),
  ),
];

Future<void> _pumpDirect(
    WidgetTester tester, Widget screen, ThemeData theme) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  await tester.pumpWidget(MaterialApp(theme: theme, home: screen));
  await tester.pump();
}

Future<void> _pumpPushed(WidgetTester tester, Widget screen) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => screen)),
        child: const Text('open'),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pump();
  // Finish the route transition without pumpAndSettle (loading spinners).
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  for (final c in _cases) {
    group(c.title, () {
      testWidgets('title is AppTypography.titleSm in onSurface (#484)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildAppTheme());
        final title = tester.widget<Text>(find.text(c.title));
        final scheme =
            Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
        expect(title.style?.fontSize, 16);
        expect(title.style?.fontWeight, FontWeight.w600);
        expect(title.style?.height, 24 / 16);
        expect(title.style?.fontFamily, AppTypography.titleSm.fontFamily);
        expect(title.style?.color, scheme.onSurface);
      });

      testWidgets('title follows the dark-theme onSurface (#484)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildDarkAppTheme());
        final title = tester.widget<Text>(find.text(c.title));
        final scheme =
            Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
        expect(title.style?.color, scheme.onSurface);
        expect(title.style?.color, isNot(scheme.primary));
      });

      testWidgets('title is right-aligned, not centred (DD-15, #484)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildAppTheme());
        expect(tester.widget<AppBar>(find.byType(AppBar)).centerTitle,
            isFalse);
        final bar = tester.getRect(find.byType(AppBar));
        final text = tester.getRect(find.text(c.title));
        expect(
          text.right,
          moreOrLessEquals(bar.right - NavigationToolbar.kMiddleSpacing,
              epsilon: 1),
        );
      });

      testWidgets('pushed: back arrow on the right, title beside it (#484)',
          (tester) async {
        await _pumpPushed(tester, c.screen());
        final bar = tester.getRect(find.byType(AppBar));
        final back = tester.getRect(find.byType(BackButton));
        final text = tester.getRect(find.text(c.title));
        expect(back.center.dx, greaterThan(bar.center.dx));
        expect(
          text.right,
          moreOrLessEquals(
              bar.right - kToolbarHeight - NavigationToolbar.kMiddleSpacing,
              epsilon: 1),
        );
      });
    });
  }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `env -C <repo>/.claude/worktrees/issue-484/app $HOME/development/flutter/bin/flutter test test/widgets/screens/tier3_detail_bar_title_test.dart`
Expected (pre-validated by the planner on `c50cef8`: 12 failures before Step 3, 12 passes after it): FAIL — the style tests fail on `fontSize` (`Expected: <16> Actual: <null>`), the alignment tests fail on `centerTitle` (`Actual: <null>`) / `text.right`, for all three groups. The pushed test's `BackButton` lookup must already pass its `findsOneWidget` implicitly (`getRect` throws otherwise); if `getRect(find.byType(BackButton))` throws, stop and investigate before changing code.

- [ ] **Step 3: Implement the detail-bar title on the three screens**

In each of the three `AppBar`s, add `centerTitle: false` and replace the `const Text('<title>')` with a styled `Text`. The edit for `scan_history_screen.dart` (the other two are identical except for the title string — "ביקורות שלי" in `my_reviews_screen.dart`, "היסטוריית תרומות" in `contribution_history_screen.dart`):

```dart
        appBar: AppBar(
          // Glossary detail bar (#484): `titleSm` (the spec's `titleMedium`)
          // in onSurface, right-aligned per DD-15.
          centerTitle: false,
          title: Text(
            'היסטוריית סריקה',
            style: AppTypography.titleSm.copyWith(color: colorScheme.onSurface),
          ),
          backgroundColor: colorScheme.surfaceContainer,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
```

All three files already import `../theme/app_typography.dart` and have `colorScheme` in scope in `build`. Change nothing else in these files.

- [ ] **Step 4: Run the test to verify it passes**

Run: `env -C <repo>/.claude/worktrees/issue-484/app $HOME/development/flutter/bin/flutter test test/widgets/screens/tier3_detail_bar_title_test.dart`
Expected: PASS — `All tests passed!` (12 tests).

- [ ] **Step 5: Analyze**

Run: `env -C <repo>/.claude/worktrees/issue-484/app $HOME/development/flutter/bin/flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 6: Run the non-golden suite**

Run: `env -C <repo>/.claude/worktrees/issue-484/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`
Expected: `All tests passed!`. The existing title-text assertions in `tier3_user_destinations_test.dart`, `my_reviews_screen_test.dart`, `contribution_history_screen_test.dart`, `clock_driven_ui_test.dart` and the `ux_guidelines_test.dart` scan-history / my-reviews / contribution-history entries must stay green unchanged (copy did not change; contrast improves from primary to onSurface).

- [ ] **Step 7: Stage**

Run: `git -C <repo>/.claude/worktrees/issue-484 add app/lib/screens/scan_history_screen.dart app/lib/screens/my_reviews_screen.dart app/lib/screens/contribution_history_screen.dart app/test/widgets/screens/tier3_detail_bar_title_test.dart`

- [ ] **Step 8: Commit**

Run:
```bash
git -C <repo>/.claude/worktrees/issue-484 commit -m "fix(tier3): history screens use the detail-bar title style (#484)

Scan history, my reviews and contribution history now render their app-bar
title in AppTypography.titleSm (the spec's titleMedium, Public Sans SemiBold
16 pt) in onSurface, right-aligned (DD-15), instead of the Material default.

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Regenerate the three screens' goldens

**Files:**
- Modify: `app/test/goldens/scan_history_golden_test.dart:19`, `app/test/goldens/my_reviews_golden_test.dart:21`, `app/test/goldens/contribution_history_golden_test.dart:21`
- Regenerate: `app/test/goldens/images/{scan_history,my_reviews,contribution_history}__*.png` (26 files)
- Modify: `docs/testing/goldens.md:28`

**Interfaces:**
- Consumes: Task 1's screen changes.
- Produces: nothing for later tasks except the list of changed PNG names (for the PR body).

- [ ] **Step 1: Drop the resolved divergence comments**

Delete exactly the line `    // divergence: #484 app-bar title not AppTypography.titleMedium.` from each of the three golden test files. In `scan_history_golden_test.dart` keep the `// divergence: #378 richer art chrome (V-Art ⚠ in tracker).` line.

- [ ] **Step 2: Regenerate only these three golden files**

Run: `env -C <repo>/.claude/worktrees/issue-484/app $HOME/development/flutter/bin/flutter test --update-goldens --tags golden test/goldens/scan_history_golden_test.dart test/goldens/my_reviews_golden_test.dart test/goldens/contribution_history_golden_test.dart`
Expected: `All tests passed!` (26 tests). Host must be Linux with Flutter 3.47.7 (`docs/testing/goldens.md`).

- [ ] **Step 3: Check the golden blast radius**

Run: `git -C <repo>/.claude/worktrees/issue-484 status --porcelain -- app/test/goldens/images`
Expected: only ` M` lines whose file names start with `scan_history__`, `my_reviews__` or `contribution_history__` (up to 26). For any other path: restore it with `git -C <repo>/.claude/worktrees/issue-484 checkout -- <that path>` (one call per path) and investigate why it changed before continuing; do not commit it.

- [ ] **Step 4: Visually inspect two regenerated images**

Read `app/test/goldens/images/scan_history__populated__light__phone.png` and `app/test/goldens/images/contribution_history__populated__light__wide.png` with the Read tool. Expected: the title sits at the right edge of the app bar, dark grey (not blue), Public Sans/Noto Hebrew 16 pt with normal word spacing (no wide gaps). List rows, pills and states otherwise unchanged.

- [ ] **Step 5: Run the full golden suite**

Run: `env -C <repo>/.claude/worktrees/issue-484/app $HOME/development/flutter/bin/flutter test --tags golden`
Expected: `All tests passed!`

- [ ] **Step 6: Update the goldens doc**

In `docs/testing/goldens.md` line 28 replace `the affected screens have divergence issues (#473, #482, #484).` with `the affected screens have divergence issues (#473, #482).`

- [ ] **Step 7: Stage**

Run: `git -C <repo>/.claude/worktrees/issue-484 add app/test/goldens/scan_history_golden_test.dart app/test/goldens/my_reviews_golden_test.dart app/test/goldens/contribution_history_golden_test.dart app/test/goldens/images docs/testing/goldens.md`

Then run `git -C <repo>/.claude/worktrees/issue-484 diff --cached --stat` and confirm the staged PNGs are only the three screens' images.

- [ ] **Step 8: Commit**

Run:
```bash
git -C <repo>/.claude/worktrees/issue-484 commit -m "test(goldens): regenerate scan_history/my_reviews/contribution_history for #484

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 3 (A6): Tracker rows in index.md

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` — rows `ScanHistoryScreen`, `MyReviewsScreen`, `ContributionHistoryScreen` in "## 5. Tier 3" only. Columns there: Item | Spec ref | Stitch | Spec | Code | V-Spec | V-Art | Screen ID. Code stays `✓`; V-Spec gets the #484 note; V-Art stays `⚠` (the #378 richer-art chrome is still open) with its `divergence #484` marker turned into a resolution note.

- [ ] **Step 1: ScanHistoryScreen — V-Spec cell**

Replace (exact, unique):
`| ScanHistoryScreen | `nav-drawer-user.md §3` row 2 | ✓ | ◐ | ✓ | ✓ | ⚠ (V-Art`
with:
`| ScanHistoryScreen | `nav-drawer-user.md §3` row 2 | ✓ | ◐ | ✓ | ✓ (#484: detail-bar title — `AppTypography.titleSm` (the glossary's `titleMedium`, Public Sans SemiBold 16 pt) in `onSurface`, right-aligned via `centerTitle: false` per DD-15) | ⚠ (V-Art`

- [ ] **Step 2: ScanHistoryScreen — V-Art cell**

Replace `· golden (#437): `scan_history_golden_test.dart`, divergence #484 |` with `· golden (#437): `scan_history_golden_test.dart`; #484 resolved (detail-bar title; goldens regenerated) |`

- [ ] **Step 3: MyReviewsScreen — V-Spec cell**

Replace `the list, review cards, empty + error states adapt to dark mode — light unchanged via M3 value parity) | ⚠` with `the list, review cards, empty + error states adapt to dark mode — light unchanged via M3 value parity; #484: detail-bar title — `AppTypography.titleSm` (the glossary's `titleMedium`, Public Sans SemiBold 16 pt) in `onSurface`, right-aligned via `centerTitle: false` per DD-15) | ⚠`

- [ ] **Step 4: MyReviewsScreen — V-Art cell**

Replace `· golden (#437): `my_reviews_golden_test.dart`, divergence #484 |` with `· golden (#437): `my_reviews_golden_test.dart`; #484 resolved (detail-bar title; goldens regenerated) |`

- [ ] **Step 5: ContributionHistoryScreen — V-Spec cell**

Replace `the list, contribution cards, empty + error states adapt to dark mode — light unchanged via M3 value parity) | ⚠` with `the list, contribution cards, empty + error states adapt to dark mode — light unchanged via M3 value parity; #484: detail-bar title — `AppTypography.titleSm` (the glossary's `titleMedium`, Public Sans SemiBold 16 pt) in `onSurface`, right-aligned via `centerTitle: false` per DD-15) | ⚠`

- [ ] **Step 6: ContributionHistoryScreen — V-Art cell**

Replace `· golden (#437): `contribution_history_golden_test.dart`, divergence #484 |` with `· golden (#437): `contribution_history_golden_test.dart`; #484 resolved (detail-bar title; goldens regenerated) |`

- [ ] **Step 7: Verify only three lines changed**

Run: `git -C <repo>/.claude/worktrees/issue-484 diff --stat -- docs/superpowers/specs/2026-05-19-stitch-screens/index.md`
Expected: `1 file changed, 3 insertions(+), 3 deletions(-)`.

- [ ] **Step 8: Stage**

Run: `git -C <repo>/.claude/worktrees/issue-484 add docs/superpowers/specs/2026-05-19-stitch-screens/index.md`

- [ ] **Step 9: Commit**

Run:
```bash
git -C <repo>/.claude/worktrees/issue-484 commit -m "docs: mark #484 resolved in Tier-3 history rows of index.md

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Final verification (fresh, after all commits)

- [ ] **Step 1:** Run `env -C <repo>/.claude/worktrees/issue-484/app $HOME/development/flutter/bin/flutter analyze lib test` → `No issues found!`
- [ ] **Step 2:** Run `env -C <repo>/.claude/worktrees/issue-484/app $HOME/development/flutter/bin/flutter test --exclude-tags golden` → `All tests passed!` (record the test count for the PR body).
- [ ] **Step 3:** Run `env -C <repo>/.claude/worktrees/issue-484/app $HOME/development/flutter/bin/flutter test --tags golden` → `All tests passed!`
- [ ] **Step 4:** Run `git -C <repo>/.claude/worktrees/issue-484 status --porcelain` → empty (everything committed).

---

### Task 5 (A7): Drift check

- [ ] **Step 1:** Run `git -C <repo>/.claude/worktrees/issue-484 fetch origin`
- [ ] **Step 2:** Run `git -C <repo>/.claude/worktrees/issue-484 log origin/master..HEAD --oneline`
Expected: exactly the 4 commits of this branch (plan, fix, goldens, index). If any other commit appears, STOP and report `STOPPED foreign commits on branch` without pushing.
- [ ] **Step 3:** If `origin/master` moved past `c50cef8`, run `git -C <repo>/.claude/worktrees/issue-484 rebase origin/master`. On an `index.md` conflict keep both sides' row edits; on a golden PNG conflict re-run Task 2 Steps 2–5 instead of picking a side. Re-run Task 4 after any rebase.

---

### Task 6 (A8): Push and open the PR

- [ ] **Step 1:** Run `git -C <repo>/.claude/worktrees/issue-484 push -u origin agent/issue-484-detail-bar-title`
- [ ] **Step 2:** Run `git -C <repo>/.claude/worktrees/issue-484 diff --name-only origin/master...HEAD -- app/test/goldens/images` and paste the resulting names into the PR body below.
- [ ] **Step 3:** Create the PR:

```bash
gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-484-detail-bar-title --title "fix(tier3): detail-bar title on scan history / my reviews / contribution history (#484)" --body "Closes #484

## Summary
- Scan history, My reviews and Contribution history now render their app-bar title as the glossary detail-bar title: \`AppTypography.titleSm\` (the spec's \`AppTypography.titleMedium\`, Public Sans SemiBold 16 pt, added by #539) in \`colorScheme.onSurface\`, right-aligned (\`centerTitle: false\`, DD-15). Previously the Material default (large, primary, centred, unbundled font).
- No new typography token, no new shared widget; same pattern as \`feedback_screen.dart\` (#479).
- New \`app/test/widgets/screens/tier3_detail_bar_title_test.dart\`: style (light + dark), right alignment, and the pushed-route back arrow layout for all three screens.
- \`index.md\` Tier-3 rows and \`docs/testing/goldens.md\` updated. V-Art stays ⚠ for the #378 richer-art chrome.
- #477 (DD-15 title alignment across all other app bars, theme-wide \`centerTitle: true\`) remains open; this PR only touches these three screens.

## Golden images changed
<paste the list from Task 6 Step 2>

## Verification
- \`flutter analyze lib test\`: No issues found
- \`flutter test --exclude-tags golden\`: all passed (<count> tests)
- \`flutter test --tags golden\`: all passed (Linux, Flutter 3.47.7)
- E2E runner was not run.

🤖 Generated with [Claude Code](https://claude.com/claude-code)"
```

Replace the two `<…>` markers with the real list and count before running. The body must end with the `🤖 Generated with …` line.

---

### Task 7 (A9): Link the PR and release the claim

- [ ] **Step 1:** Run `gh issue comment 484 --repo Maortz/allergy-detector --body "Implemented in <PR URL from Task 6>: detail-bar title (AppTypography.titleSm in onSurface, right-aligned) on scan history, my reviews and contribution history; goldens for those three screens regenerated. #477 still covers the other app bars."`
- [ ] **Step 2:** Run `gh issue edit 484 --repo Maortz/allergy-detector --remove-label agent-in-progress`
