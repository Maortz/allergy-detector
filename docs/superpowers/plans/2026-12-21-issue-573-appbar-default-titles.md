# Issue #573: Detail-Bar Title on the 8 Remaining Default-Title App Bars (Implementation Plan)

> **For agentic workers:** execute this plan inline, task by task, with superpowers:executing-plans. Do NOT spawn sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking. Run ONE shell command per tool call: no `&&`, no `;`, no `cd`. Use `git -C <repo>` and `env -C <repo>/app ...`. `<repo>` is the worktree root (the `.claude/worktrees/issue-573` worktree inside the main checkout); substitute the real path only when you run a command, never in committed or published text. Flutter is `$HOME/development/flutter/bin/flutter` (3.47.7, Linux).

**Goal:** Style the app-bar titles of 8 pushed screens as the glossary detail-bar title (`AppTypography.titleSm` in `colorScheme.onSurface`, right-aligned per DD-15) instead of the Material default (`titleLarge` in `primary`).

**Architecture:** Use the local per-screen pattern from #484 / #559 (PR #572, commit `7c08014`): each screen passes `style: AppTypography.titleSm.copyWith(color: colorScheme.onSurface)` to its own `AppBar` title `Text`. `appBarTheme` in `app/lib/theme/app_theme.dart` is **not** touched. A `titleTextStyle` there would shift the settings and admin-drawer goldens that open PRs #577 and #575 are changing. One parameterized widget test file covers all 8 screens in light and dark.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`, `shared_preferences` and `package_info_plus` test mocks.

**Spec:** GitHub issue #573. Glossary `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md` `#app-bar`, "Token references": "Title: `AppTypography.titleMedium` (Public Sans SemiBold 16 pt, `#1F2937`) for wizard/detail". `AppTypography.titleSm` is that token (fontSize 16, w600, height 24/16). DD-15: right-aligned title, never centred, already set by `appBarTheme.centerTitle: false`.

## Global Constraints

- Branch `agent/issue-573-appbar-default-titles` already exists in the worktree and is checked out. Its first commit is this plan. Do not switch branches in the main checkout.
- Do NOT edit `app/lib/theme/app_theme.dart`, `settings_screen.dart`, `main_container.dart`, `admin_brands_screen.dart`, `admin_destination_screen.dart`, `admin_navigation_drawer.dart`, `brand_app_bar.dart`, `app/test/goldens/support/golden_fixtures.dart`, `app/test/goldens/support/golden_hosts.dart`, or any `settings__*` / `dialog_logout__*` / `drawer_admin__*` golden image.
- RTL only: no LTR test variants.
- Theme tokens only (`AppTypography`, `colorScheme`). No hard-coded colours or font sizes.
- None of the 8 screens has a golden (`grep` over `app/test/goldens` finds none, and the planning dry run passed all 205 golden tests with the fix applied). **Do not run `--update-goldens`.** If a golden fails in Task 2, stop and investigate. Do not regenerate.
- No E2E: do not run `scripts/e2e/run.sh` or `just e2e*`, and do not touch any Supabase stack. Say so in the PR body.
- Every commit message ends with exactly this one trailer line, and has no other `Co-Authored-By` line: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`
- Never merge, approve, force-push or push to master. Never write a bare `@name` in GitHub text.
- Committed and published text uses `<repo>` and `$HOME/...`, never an absolute home path.

## Review Focus

1. **Duplicate title text in the body.** "דיון פעיל" and "טיפ השבוע" also render as a body badge. Only the app-bar `Text` may change. The test finds the title with `find.descendant(of: find.byType(AppBar), ...)`, and the existing `tier3_user_destinations_test.dart` `findsNWidgets(2)` assertions must stay green.
2. **Dark theme.** The title must follow the dark `onSurface`, not stay primary blue. The dark test case covers this for all 8 screens.
3. **Async first build.** About reads `PackageInfo.fromPlatform()` and AppPreferences reads SharedPreferences. The test mocks both, and without the mocks the About test throws `MissingPluginException`.
4. **Pushed route.** These screens are always pushed, so the back arrow sits on the right and the title sits right beside it. The "pushed" case covers this.
5. **No golden or a11y drift.** Explicitly styled bars (BrandAppBar, the #484/#559 screens) must render unchanged. The full golden suite and `flutter test` must pass unchanged, with no `.png` in `git status`.

---

### Task 1: Detail-bar title on the 8 screens (TDD)

**Files:**
- Create: `app/test/widgets/screens/default_title_app_bars_test.dart`
- Modify (only the `title:` line inside `appBar: AppBar(`):
  - `app/lib/screens/scan_instructions_screen.dart:39` (`'הוראות סריקה'`)
  - `app/lib/screens/help_tips_screen.dart:43` (`'טיפים לבטיחות'`)
  - `app/lib/screens/about_screen.dart:41` (`'אודות'`)
  - `app/lib/screens/help_center_screen.dart:49` (`'מרכז עזרה'`)
  - `app/lib/screens/app_preferences_screen.dart:53` (`'העדפות אפליקציה'`)
  - `app/lib/screens/active_discussion_screen.dart:23` (`'דיון פעיל'`)
  - `app/lib/screens/weekly_tip_screen.dart:29` (`'טיפ השבוע'`)
  - `app/lib/screens/ai_feedback_screen.dart:223` (`'עוזר משוב חכם'`)

**Interfaces:**
- Consumes: `AppTypography.titleSm` (`app/lib/theme/app_typography.dart`), `buildAppTheme()` / `buildDarkAppTheme()` (`app/lib/theme/app_theme.dart`). Each of the 8 `build` methods already declares `final colorScheme = Theme.of(context).colorScheme;` and already imports `../theme/app_typography.dart`.
- Produces: nothing used by later tasks.

- [ ] **Step 1: Write the failing test** `app/test/widgets/screens/default_title_app_bars_test.dart`. Mirror `detail_bar_title_test.dart` (#559) with these exact pieces:

```dart
import 'package:app/screens/about_screen.dart';
import 'package:app/screens/active_discussion_screen.dart';
import 'package:app/screens/ai_feedback_screen.dart';
import 'package:app/screens/app_preferences_screen.dart';
import 'package:app/screens/help_center_screen.dart';
import 'package:app/screens/help_tips_screen.dart';
import 'package:app/screens/scan_instructions_screen.dart';
import 'package:app/screens/weekly_tip_screen.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Issue #573: the remaining pushed app bars that rendered the Material default
/// title (`titleLarge` in `primary`) now use the glossary detail-bar title —
/// `AppTypography.titleSm` (the specs' `titleMedium`) in `onSurface`,
/// right-aligned (DD-15) — like #484 (`tier3_detail_bar_title_test.dart`) and
/// #559 (`detail_bar_title_test.dart`).
typedef _Case = ({String title, Widget Function() screen});

final List<_Case> _cases = <_Case>[
  (title: 'הוראות סריקה', screen: () => const ScanInstructionsScreen()),
  (title: 'טיפים לבטיחות', screen: () => const HelpTipsScreen()),
  (title: 'אודות', screen: () => const AboutScreen()),
  (title: 'מרכז עזרה', screen: () => const HelpCenterScreen()),
  (title: 'העדפות אפליקציה', screen: () => const AppPreferencesScreen()),
  (title: 'דיון פעיל', screen: () => const ActiveDiscussionScreen()),
  (title: 'טיפ השבוע', screen: () => const WeeklyTipScreen()),
  (title: 'עוזר משוב חכם', screen: () => const AiFeedbackScreen()),
];

/// The app-bar title only: "דיון פעיל" and "טיפ השבוע" also appear as a
/// badge in the body.
Finder _barTitle(String title) => find.descendant(
      of: find.byType(AppBar),
      matching: find.text(title),
    );

/// SharedPreferences (AppPreferences) and PackageInfo (About) are read on
/// first build; mock both so every screen pumps without platform channels.
void _mockPlatform() {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  PackageInfo.setMockInitialValues(
    appName: 'app',
    packageName: 'com.example.app',
    version: '1.0.0',
    buildNumber: '1',
    buildSignature: '',
  );
}
```

  - `_pumpDirect(tester, screen, theme)`: `_mockPlatform()`, then `pumpWidget(MaterialApp(theme: theme, home: screen))`, then `tester.pump()` twice. Do not use `pumpAndSettle`.
  - `_pumpPushed(tester, screen)`: `_mockPlatform()`. Pump a `buildAppTheme()` `MaterialApp` whose home is a `TextButton('open')` that pushes `MaterialPageRoute(builder: (_) => screen)`. Tap it, then `pump()` and `pump(const Duration(seconds: 1))`. This is the same as `detail_bar_title_test.dart` `_pumpPushed`, without `_flush`.
  - `main()`: `for (final c in _cases) group(c.title, ...)` with these four `testWidgets`. Every finder for the title is `_barTitle(c.title)`.
    - `'title is AppTypography.titleSm in onSurface (#573)'`: light theme. Expect `fontSize` 16, `fontWeight` `FontWeight.w600`, `height` `24 / 16`, `fontFamily == AppTypography.titleSm.fontFamily`, and `color == scheme.onSurface`, where `scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme`.
    - `'title follows the dark-theme onSurface (#573)'`: `buildDarkAppTheme()`. Expect `color == scheme.onSurface` and `isNot(scheme.primary)`.
    - `'title is right-aligned, not centred (DD-15, #573)'`: light theme. Expect `text.right` `moreOrLessEquals(bar.right - NavigationToolbar.kMiddleSpacing, epsilon: 1)`.
    - `'pushed: back arrow on the right, title beside it (#573)'`: expect `back.center.dx > bar.center.dx`, and `text.right` `moreOrLessEquals(bar.right - kToolbarHeight - NavigationToolbar.kMiddleSpacing, epsilon: 1)`.

- [ ] **Step 2: Run the test and verify it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/default_title_app_bars_test.dart`
Expected: exit 1 with `+16 -16`. The 16 style tests fail (`Expected: <16> Actual: <null>`, dark `Actual: <null>`), and the 16 alignment and pushed tests already pass. The planning dry run confirmed this.

- [ ] **Step 3: Implement the fix in each of the 8 screens.** Replace `title: const Text('<title>'),` with:

```dart
          // Glossary detail bar (#573, as #484/#559): `titleSm` (the spec's
          // `titleMedium`) in onSurface; right-aligned by the theme (DD-15).
          title: Text(
            '<title>',
            style: AppTypography.titleSm.copyWith(color: colorScheme.onSurface),
          ),
```

Change nothing else in those files. Leave the `backgroundColor`, `surfaceTintColor` and `elevation` lines as they are, and leave the body badges in ActiveDiscussion and WeeklyTip untouched.

- [ ] **Step 4: Run the test and verify it passes**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/default_title_app_bars_test.dart`
Expected: `+32: All tests passed!`

- [ ] **Step 5: Run the existing tests for these screens**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/tier3_user_destinations_test.dart`
Expected: All tests passed.

- [ ] **Step 6: Commit**

`git -C <repo> add app/test/widgets/screens/default_title_app_bars_test.dart app/lib/screens/scan_instructions_screen.dart app/lib/screens/help_tips_screen.dart app/lib/screens/about_screen.dart app/lib/screens/help_center_screen.dart app/lib/screens/app_preferences_screen.dart app/lib/screens/active_discussion_screen.dart app/lib/screens/weekly_tip_screen.dart app/lib/screens/ai_feedback_screen.dart`

`git -C <repo> commit -m "fix(app-bar): detail-bar title on the 8 default-title app bars (#573)" -m "Scan instructions, help tips, about, help center, app preferences, active discussion, weekly tip and AI feedback now style their app-bar title as the glossary detail-bar title, AppTypography.titleSm (the spec's titleMedium) in onSurface, instead of Material titleLarge in primary. This is the local #484/#559 pattern. appBarTheme is unchanged, so explicitly styled bars and their goldens keep their rendering." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

Verify: `git -C <repo> log -1 --format=%B`. The last line must be exactly the Sonnet 5.5 trailer, with no other `Co-Authored-By` line. If it is wrong, fix it with `git -C <repo> commit --amend` (allowed only because the commit is not pushed yet).

---

### Task 2: Full verification and index.md rows

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`. Change only the 8 rows named below.

**Interfaces:** consumes Task 1's commit. Produces nothing.

- [ ] **Step 1:** `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`. Expected: exit 0.
- [ ] **Step 2:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`. Expected: `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: `All tests passed!`
- [ ] **Step 4:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/`. Expected: `+205: All tests passed!` (205 at planning time; any count is fine as long as all pass). Do NOT use `--update-goldens`. None of the 8 screens has a golden, so no image may change.
- [ ] **Step 5:** `git -C <repo> status --short`. Expected: no `.png` and no file outside this plan's list.
- [ ] **Step 6: Update the index.md rows.** Use this note text, called NOTE below:

`#573: detail-bar title — \`AppTypography.titleSm\` (the glossary's \`titleMedium\`, Public Sans SemiBold 16 pt) in \`onSurface\`, right-aligned via \`centerTitle: false\` per DD-15; was Material \`titleLarge\` in primary`

Edit the cells as follows. Each anchor is unique: include enough of it in the Edit `old_string`.
- **Section 5 Tier 3 rows**, columns `Item | Spec ref | Stitch | Spec | Code | V-Spec | V-Art | Screen ID`. Edit the **V-Spec** cell (the 6th):
  - `| HelpCenterScreen |` row: V-Spec `✓` becomes `✓ (NOTE)`. Anchor: `| ✓ | ◐ | ✓ | ✓ | ⚠ (V-Art 2026-07-01, #378: app-bar "מרכז עזרה"`.
  - `| AboutScreen |` row: the V-Spec cell ends `test drives it via \`PackageInfo.setMockInitialValues\`)`. Insert `; NOTE` before that closing `)`.
  - `| AppPreferencesScreen |` row: V-Spec `✓` becomes `✓ (NOTE)`. Anchor: `| ✓ | ◐ | ✓ | ✓ | ⚠ (V-Art 2026-07-01, #378: app-bar "העדפות אפליקציה"`.
  - `| HelpTipsScreen |` row: the V-Spec cell ends `widget test asserts all four tip headings + RTL)`. Insert `; NOTE` before the closing `)`.
  - `| ScanInstructionsScreen |` row: the V-Spec cell ends `widget test asserts intro + four step headings + RTL)`. Insert `; NOTE` before the closing `)`.
  - `| ActiveDiscussionScreen |` row: V-Spec `✓` becomes `✓ (NOTE)`. Anchor: `| ✓ | ◐ | ✓ | ✓ | ⚠ (V-Art 2026-07-01, #379: the impl is a §7.2 editorial-only MVP stub — "דיון פעיל"`.
  - `| WeeklyTipScreen |` row: V-Spec `✓` becomes `✓ (NOTE)`. Anchor: `| ✓ | ◐ | ✓ | ✓ | ⚠ (V-Art 2026-07-01, #379: the impl is a §7.2 editorial-only stub — "טיפ השבוע"`.
- **Section 3 row** `| AI Feedback Assistant (Gemini) |`: V-Spec is `—` and stays `—`. Append `; NOTE` to the last (notes) cell, right after `+ widget tests (chat turn, final-markdown → create → success, unconfigured)`.

Do not touch any other row.
- [ ] **Step 7:** `git -C <repo> diff --stat`. Expected: only `index.md`, 8 lines changed (8 insertions, 8 deletions).
- [ ] **Step 8: Commit.** `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/index.md`, then `git -C <repo> commit -m "docs(index): note the #573 detail-bar title on the 8 screens" -m "Only the HelpCenter, About, AppPreferences, HelpTips, ScanInstructions, ActiveDiscussion, WeeklyTip and AI Feedback rows change. None of these screens has a golden, so no goldens are regenerated." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`. Then verify with `git -C <repo> log -1 --format=%B` as in Task 1 Step 6.

---

### Task 3: Drift check, push, PR, issue comment

- [ ] **Step 1 (A7):** `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: exactly 3 commits, the plan, the fix and the docs commit. Any other commit is foreign: release the claim (Step 6 command) and return `STOPPED foreign commits on branch`. If `origin/master` moved and the PR later shows a conflict, expect it in `index.md` only (see Risks).
- [ ] **Step 2: Path hygiene.** `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs app`. Expected: no output.
- [ ] **Step 3: Trailers.** `git -C <repo> log origin/master..HEAD --format=%B`. Every message must end with `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>` and contain no other `Co-Authored-By` line.
- [ ] **Step 4: Push** with an explicit refspec. The branch was created tracking `origin/master`, so never use a bare `git push`. Run: `git -C <repo> push -u origin agent/issue-573-appbar-default-titles:agent/issue-573-appbar-default-titles`
- [ ] **Step 5: Open the PR.** Write the body to a file in your scratchpad, then run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-573-appbar-default-titles --title "fix(app-bar): detail-bar title on the 8 default-title app bars (#573)" --body-file <that file>`. Body:
  - `Closes #573`
  - Summary: the 8 screens and their titles now use `AppTypography.titleSm` in `onSurface`, right-aligned per DD-15. This is the local #484/#559 pattern. `appBarTheme` is intentionally unchanged: a theme `titleTextStyle` would shift the settings and admin-drawer goldens that PRs #577 and #575 are changing.
  - Tests: new `app/test/widgets/screens/default_title_app_bars_test.dart` (8 screens × light style / dark colour / right-aligned / pushed = 32 cases).
  - Goldens: **none regenerated.** None of the 8 screens has a golden test, and the full golden suite (`flutter test --tags golden`) passes unchanged (give the count).
  - Results: `flutter analyze lib test` (0 issues), `flutter test --exclude-tags golden` (pass count), golden suite (pass count).
  - E2E: skipped by instruction (no local Supabase stack used).
  - index.md: only the 8 affected rows.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
  - No bare `@name` anywhere.
- [ ] **Step 6 (A9):** `gh issue comment 573 --repo Maortz/allergy-detector --body "PR: <url>"`, then `gh issue edit 573 --repo Maortz/allergy-detector --remove-label agent-in-progress`.
- [ ] **Step 7:** Return `PR_OPENED <url>`.

## Risks

- **index.md conflict with PR #575.** #575 edits the Tier-3 admin rows directly above the `HelpTipsScreen` row, so a line-adjacent merge conflict on that row is possible. Resolve it by keeping both edits. #577 edits only row 15 (Settings), so no conflict is expected from it.
- **No goldens cover these 8 screens**, so this PR can merge in any order with the golden-changing PRs.
- **`tier3_user_destinations_test.dart` finds "דיון פעיל" and "טיפ השבוע" with `findsNWidgets(2)`.** It stays green because only the style changes, not the text.
