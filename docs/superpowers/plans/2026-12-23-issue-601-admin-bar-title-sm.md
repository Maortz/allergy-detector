# Issue #601 — Admin destination app-bar title uses `titleSm` Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The shared app bar of the five admin placeholder screens (`AdminDestinationScaffold`) renders its title in the glossary detail-bar token `AppTypography.titleSm` (Public Sans SemiBold 16 pt) in `onSurface`, not `h3` (20 pt).

**Architecture:** One-line style change in `AdminDestinationScaffold.build` (the `AppBar.title`), guarded by a new parametrised widget test over the five concrete screens (light, dark, right-aligned, pushed). The centred placeholder heading in the body keeps `h3` — it is not an app bar. No golden captures these screens, so no golden is regenerated.

**Tech Stack:** Flutter 3.47.7 / Dart 3.13, `flutter_test`.

**Spec:** `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md` line 171 (`#app-bar`: "Title: `AppTypography.titleMedium` (Public Sans SemiBold 16 pt, `#1F2937`) for wizard/detail") — code token `AppTypography.titleSm`; `nav-drawer-admin.md §3` rows 1, 3–6; issue #601.

## Conventions for this plan

- `<repo>` is the repository root. `<wt>` is the worktree this branch lives in: `<repo>/.claude/worktrees/issue-601`. The planning agent already created it from `origin/master` on branch `agent/issue-601-admin-bar-title-sm`. **Work only inside `<wt>`. Never `git checkout` / switch branches in the main checkout `<repo>`.**
- One shell command per tool call: no `&&`, `;` or pipes. Run Flutter with `env -C <wt>/app flutter ...` (Flutter on PATH must be 3.47.7: `$HOME/development/flutter/bin/flutter`).
- The branch was created with upstream `origin/master`. **Never run a bare `git push`.** Push only with `git -C <wt> push -u origin agent/issue-601-admin-bar-title-sm`.
- Never merge, approve, force-push or push to `master`. Do not touch the local Supabase stack (port 54321) or the hosted Supabase project. Do not commit `.claude/jobs/`.
- RTL-only app: no LTR test variants. Theme tokens only (`AppTypography`, `AppColors`/`colorScheme`, `AppSpacing`).
- Never write a bare `@name` in commit messages, PR body or issue comments.

## Global Constraints

- Title token: `AppTypography.titleSm.copyWith(color: colorScheme.onSurface)` — fontSize 16, fontWeight w600, height 24/16, Public Sans.
- Keep `centerTitle: false` (DD-15), `automaticallyImplyLeading: false`, the single trailing menu action (#562) and the `drawer` slot (#480) exactly as they are.
- Body placeholder heading (`admin_destination_screen.dart` ~line 126–130) stays `AppTypography.h3` — out of scope.
- Goldens: regenerate only images of screens this change alters. Planning verified that no golden test (`app/test/goldens/`) and no `integration_test` references any admin destination screen, so **zero goldens are regenerated**.
- Commit trailer, exactly: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

## Review Focus

- Dark theme: the title must follow the dark `colorScheme.onSurface`, never `primary` — covered by the dark-theme test in Task 1.
- Pushed route (how `MainContainer` opens these screens): no back button appears and the title still sits at the RTL right edge — covered by the pushed test in Task 1.
- Body heading duplicates the title text: the finder must be scoped to the `AppBar`, or the test would read the body `h3` — handled by `_barTitle` in Task 1.
- All five screens share the scaffold; a per-screen test proves none overrides it — the case list in Task 1 covers all five.
- None further: no user input, no data loading on this screen.

---

### Task 1: Admin destination bar title is `titleSm` in `onSurface`

**Files:**
- Create: `<wt>/app/test/widgets/screens/admin_destination_title_test.dart`
- Modify: `<wt>/app/lib/screens/admin_destination_screen.dart:89-92`

Why a new file: open PR #598 (branch `agent/issue-581-appbar-title-sm`) **creates** `app/test/widgets/screens/styled_title_app_bars_test.dart`, which is not on master. Creating or extending that path here would collide. `admin_destination_menu_test.dart` covers the #562 menu control; a separate title file keeps the responsibilities apart and mirrors `tier3_detail_bar_title_test.dart` / `default_title_app_bars_test.dart`.

**Interfaces:**
- Consumes: `AdminDashboardScreen`, `ReportsScreen`, `SystemSettingsScreen`, `ProductScansScreen`, `CommunityManagementScreen` — each `({required ValueChanged<AdminDrawerDestination> onDestinationSelected, required VoidCallback onLogout, String? adminName})` from `package:app/screens/admin_destination_screen.dart`; `buildAppTheme()` / `buildDarkAppTheme()` from `package:app/theme/app_theme.dart`; `AppTypography.titleSm`.
- Produces: nothing used by later tasks.

- [ ] **Step 1: Install dependencies in the fresh worktree**

Run: `env -C <wt>/app flutter pub get`
Expected: `Got dependencies!` (or `Resolving dependencies... Got dependencies!`), exit 0.

- [ ] **Step 2: Write the failing test**

Create `<wt>/app/test/widgets/screens/admin_destination_title_test.dart`:

```dart
import 'package:app/screens/admin_destination_screen.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Issue #601: the shared app bar of the five admin destination screens
/// (`AdminDestinationScaffold`) styled its title with `h3` (20 pt). It now uses
/// the glossary detail-bar title — `AppTypography.titleSm` (the specs'
/// `titleMedium`, Public Sans SemiBold 16 pt) in `onSurface` — like #484,
/// #559, #573 and #581.
typedef _Case = ({String title, Widget Function() screen});

final List<_Case> _cases = <_Case>[
  (
    title: 'לוח בקרה',
    screen: () =>
        AdminDashboardScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  (
    title: 'דיווחים',
    screen: () =>
        ReportsScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  (
    title: 'הגדרות מערכת',
    screen: () =>
        SystemSettingsScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  (
    title: 'סריקות מוצרים',
    screen: () =>
        ProductScansScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  (
    title: 'ניהול קהילה',
    screen: () => CommunityManagementScreen(
        onDestinationSelected: (_) {}, onLogout: () {}),
  ),
];

/// The app-bar title only: the placeholder body repeats the title as an
/// `h3` heading.
Finder _barTitle(String title) => find.descendant(
      of: find.byType(AppBar),
      matching: find.text(title),
    );

Future<void> _pumpDirect(
    WidgetTester tester, Widget screen, ThemeData theme) async {
  await tester.pumpWidget(MaterialApp(theme: theme, home: screen));
  await tester.pump();
}

/// `MainContainer` pushes these screens onto a route.
Future<void> _pumpPushed(WidgetTester tester, Widget screen) async {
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
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  for (final c in _cases) {
    group('${c.title} app bar', () {
      testWidgets('title is AppTypography.titleSm in onSurface (#601)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildAppTheme());
        final title = tester.widget<Text>(_barTitle(c.title));
        final scheme =
            Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
        expect(title.style?.fontSize, 16);
        expect(title.style?.fontWeight, FontWeight.w600);
        expect(title.style?.height, 24 / 16);
        expect(title.style?.fontFamily, AppTypography.titleSm.fontFamily);
        expect(title.style?.color, scheme.onSurface);
      });

      testWidgets('title follows the dark-theme onSurface (#601)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildDarkAppTheme());
        final title = tester.widget<Text>(_barTitle(c.title));
        final scheme =
            Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
        expect(title.style?.color, scheme.onSurface);
        expect(title.style?.color, isNot(scheme.primary));
        expect(title.style?.fontSize, 16);
      });

      testWidgets('title is right-aligned, not centred (DD-15, #601)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildAppTheme());
        expect(tester.widget<AppBar>(find.byType(AppBar)).centerTitle,
            isFalse);
        final bar = tester.getRect(find.byType(AppBar));
        final text = tester.getRect(_barTitle(c.title));
        expect(
          text.right,
          moreOrLessEquals(bar.right - NavigationToolbar.kMiddleSpacing,
              epsilon: 1),
        );
      });

      testWidgets('pushed: no back button, title stays at the right edge (#601)',
          (tester) async {
        await _pumpPushed(tester, c.screen());
        expect(find.byType(BackButton), findsNothing);
        final bar = tester.getRect(find.byType(AppBar));
        final text = tester.getRect(_barTitle(c.title));
        expect(
          text.right,
          moreOrLessEquals(bar.right - NavigationToolbar.kMiddleSpacing,
              epsilon: 1),
        );
      });
    });
  }
}
```

Do not use `pumpAndSettle` (not needed; keeps the test independent of drawer/animation state).

- [ ] **Step 3: Run the test to verify it fails**

Run: `env -C <wt>/app flutter test test/widgets/screens/admin_destination_title_test.dart`
Expected: FAIL, `+10 -10`. The five `title is AppTypography.titleSm in onSurface (#601)` tests and the five dark-theme tests fail with `Expected: <16> Actual: <20.0>` (the h3 size). The five alignment and five pushed tests already pass. (The planning agent dry-ran this exact file on master and got this result; it also passed `flutter analyze` with no issues.) If a test fails for any other reason (finder found 0 or 2 widgets, exception), fix the test before continuing.

- [ ] **Step 4: Switch the title style**

In `<wt>/app/lib/screens/admin_destination_screen.dart`, the `AppBar.title` (lines 89–92) becomes:

```dart
          title: Text(
            widget.title,
            // Glossary detail-bar title (`_components-glossary.md#app-bar`,
            // the specs' `titleMedium`), as #484 / #573 / #581 (#601).
            style: AppTypography.titleSm.copyWith(color: colorScheme.onSurface),
          ),
```

Change nothing else in the file (the body heading at ~line 129 stays `AppTypography.h3`).

- [ ] **Step 5: Run the test to verify it passes**

Run: `env -C <wt>/app flutter test test/widgets/screens/admin_destination_title_test.dart`
Expected: `All tests passed!` (20 tests).

- [ ] **Step 6: Run the neighbouring admin tests**

Run, one command each:
- `env -C <wt>/app flutter test test/widgets/screens/admin_destination_menu_test.dart`
- `env -C <wt>/app flutter test test/widgets/screens/tier3_admin_destinations_test.dart`
- `env -C <wt>/app flutter test test/theme/app_bar_title_alignment_test.dart`

Expected: `All tests passed!` for each.

- [ ] **Step 7: Commit**

```
git -C <wt> add app/lib/screens/admin_destination_screen.dart app/test/widgets/screens/admin_destination_title_test.dart
```
```
git -C <wt> commit -m "fix(admin): destination app-bar title uses detail-bar titleSm (#601)" -m "The shared AdminDestinationScaffold bar (dashboard, reports, system settings, product scans, community management) styled its title with h3 (20 pt). It now uses AppTypography.titleSm (Public Sans SemiBold 16 pt) in onSurface, the glossary detail-bar title, like #484 / #559 / #573 / #581. The body placeholder heading keeps h3. No golden captures these screens." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Status table (A6), full verification, plan file

**Files:**
- Modify: `<wt>/docs/superpowers/specs/2026-05-19-stitch-screens/index.md` — the five rows `AdminDashboardScreen`, `ReportsScreen`, `SystemSettingsScreen`, `ProductScansScreen`, `CommunityManagementScreen` (lines ~125–129 on master), V-Spec column only. Touch no other row.
- Add: `<wt>/docs/superpowers/plans/2026-12-23-issue-601-admin-bar-title-sm.md` (this plan, already in the worktree, untracked).

**Interfaces:**
- Consumes: Task 1's commit.
- Produces: nothing.

- [ ] **Step 1: Update the five index.md rows**

Each row's V-Spec cell currently ends with `no implied back button)` followed by ` | ⚠ (V-Art 2026-07-01, #379: the art \`<id>\``. Make five Edit-tool replacements; each `old_string` is unique thanks to the art id:

| Row | `old_string` |
|---|---|
| AdminDashboardScreen | ``no implied back button) | ⚠ (V-Art 2026-07-01, #379: the art `23dd7228` `` |
| ReportsScreen | ``no implied back button) | ⚠ (V-Art 2026-07-01, #379: the art `6b5bdbd7` `` |
| SystemSettingsScreen | ``no implied back button) | ⚠ (V-Art 2026-07-01, #379: the art `34221698` `` |
| ProductScansScreen | ``no implied back button) | ⚠ (V-Art 2026-07-01, #379: the art `a5a436fc` `` |
| CommunityManagementScreen | ``no implied back button) | ⚠ (V-Art 2026-07-01, #379: the art `5643b4e9` `` |

In each, replace the leading `no implied back button)` with:

```
no implied back button; #601: app-bar title is the glossary detail-bar title — `AppTypography.titleSm` (the glossary's `titleMedium`, Public Sans SemiBold 16 pt) in `onSurface`, was `h3` (20 pt); no golden captures this bar)
```

and keep the rest of the `old_string` (from ` | ⚠ (V-Art` on) unchanged. Stitch / Spec / Code columns stay as they are (`✓ | ◐ | ✓`); V-Art stays `⚠` (the placeholder body still differs from the art).

Check: `git -C <wt> diff --stat` shows `index.md | 10 +++++-----` (5 lines changed).

- [ ] **Step 2: Analyze**

Run: `env -C <wt>/app flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 3: Full test suite (includes goldens locally)**

Run: `env -C <wt>/app flutter test`
Expected: `All tests passed!`. Plain `flutter test` includes the `golden` tag locally (`docs/testing/goldens.md`). No golden should change: no golden test pumps an admin destination screen. **Do not run `--update-goldens`.** If a golden fails, open the failure image under `app/test/goldens/failures/` and check whether the diff is in an admin destination bar. It cannot be one (verified at planning); treat it as unrelated, do not regenerate it, record the test name in the PR body under "Unrelated failures", and continue. Any non-golden failure: fix it if it is caused by this change, else return FAILED per the execution brief.

- [ ] **Step 4: Confirm no golden image changed**

Run: `git -C <wt> status --porcelain -- app/test/goldens`
Expected: empty output. (If `app/test/goldens/failures/` appears, it is git-ignored/untracked test output — do not add it.)

- [ ] **Step 5: Path hygiene**

Run: `git -C <wt> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 6: Commit**

```
git -C <wt> add docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/plans/2026-12-23-issue-601-admin-bar-title-sm.md
```
```
git -C <wt> commit -m "docs(index): admin destination rows record the titleSm app-bar title (#601)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Drift check (A7), PR (A8), issue comment and claim release (A9)

- [ ] **Step 1: Fetch**

Run: `git -C <wt> fetch origin`

- [ ] **Step 2: Drift check**

Run: `git -C <wt> log origin/master..HEAD --oneline`
Expected: exactly the two commits from Tasks 1 and 2. Any other commit → release the claim (`gh issue edit 601 --repo Maortz/allergy-detector --remove-label agent-in-progress`) and return `STOPPED foreign commits on branch`.

- [ ] **Step 3: Push**

Run: `git -C <wt> push -u origin agent/issue-601-admin-bar-title-sm`
(Never a bare `git push`: the branch's initial upstream is `origin/master`.)

- [ ] **Step 4: Open the PR**

Write the body to a scratch file first (not inside the repo), then run one command:
`gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-601-admin-bar-title-sm --title "fix(admin): destination app-bar title uses detail-bar titleSm (#601)" --body-file <scratch>/pr-601.md`

Body (fill the bracketed results from Task 2; write `<repo>` for any path, never an absolute local path, never a bare `@name`):

```markdown
Closes #601

## Change
- `app/lib/screens/admin_destination_screen.dart`: the shared `AdminDestinationScaffold` app-bar title (לוח בקרה, דיווחים, הגדרות מערכת, סריקות מוצרים, ניהול קהילה) now uses `AppTypography.titleSm.copyWith(color: colorScheme.onSurface)` — the glossary detail-bar title (`_components-glossary.md#app-bar`, Public Sans SemiBold 16 pt) — instead of `h3` (20 pt). `centerTitle: false`, the single trailing menu (#562) and the right-edge drawer (#480) are unchanged. The centred body heading keeps `h3` (not an app bar).
- New `app/test/widgets/screens/admin_destination_title_test.dart`: for all five screens, title is `titleSm` in `onSurface` (light), follows dark `onSurface`, right-aligned (DD-15), and stays at the right edge with no back button when pushed. A separate file because open PR #598 creates `styled_title_app_bars_test.dart`; it can be folded in after #598 merges.
- `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: V-Spec notes on the five admin destination rows only.

## Goldens
None regenerated. No golden test captures the admin destination screens, and `git status` shows no change under `app/test/goldens`.

## Verification
- `flutter analyze lib test`: [No issues found!]
- `flutter test` (goldens included, Flutter 3.47.7, Linux): [All tests passed! / N tests]
- E2E: not run. No E2E suite covers these placeholder screens and the change is style-only.

## Notes
- Issue acceptance ("no app bar under `app/lib/screens` renders its title in `h3` or Inter `labelBold`") is fully met once #598 lands too: after this PR, the four remaining such bars (allergen management, report success, contact, community review) are the ones #598 fixes.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

- [ ] **Step 5: Comment on the issue**

Run: `gh issue comment 601 --repo Maortz/allergy-detector --body "PR opened: <PR url>. Admin destination app-bar title now uses titleSm in onSurface; no goldens changed."`

- [ ] **Step 6: Release the claim**

Run: `gh issue edit 601 --repo Maortz/allergy-detector --remove-label agent-in-progress`

Return `PR_OPENED <PR url>`.

---

## Risks

- **PR #598 overlap.** #598 creates `app/test/widgets/screens/styled_title_app_bars_test.dart`; this plan does not touch that path (new `admin_destination_title_test.dart` instead), so no add/add conflict. #598 also changes `index.md` rows 12, 17, 19 and `allergen-management` (lines ~36–43 and ~64); PR #599 changes one `index.md` line (search-scan). This plan edits only the five admin destination rows (~125–129) — separate hunks, no conflict expected. If a rebase still conflicts in `index.md`, keep both sides' row text.
- **#598 goldens.** #598 regenerates 24 goldens for its four screens; this PR regenerates none, so no binary conflicts.
- **Acceptance depends on #598.** The issue's repo-wide acceptance sentence holds only once #598 merges; stated in the PR body.
- **Title layout.** A smaller title cannot overflow where `h3` did not; the `ux_guidelines_test.dart` admin entries (`admin-dashboard` … `admin-community-management`) need no skip changes. Do not edit `ux_guidelines_test.dart` or `ux_known_issues.dart`.
