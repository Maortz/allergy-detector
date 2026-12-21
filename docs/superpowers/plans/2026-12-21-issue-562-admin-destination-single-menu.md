# Admin destination screens: one menu button (#562) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Each Tier-3 admin destination screen (dashboard, reports, system settings, product scans, community management) shows exactly one menu button, and it opens the admin end drawer.

**Architecture:** All five screens render the shared `AdminDestinationScaffold` (`app/lib/screens/admin_destination_screen.dart`). Its `AppBar` sets a custom leading `IconButton(Icons.menu)` and leaves `actions` null, so Flutter's `AppBar` also injects its own `EndDrawerButton` because the `Scaffold` has an `endDrawer`, which gives two hamburgers. The fix moves the single menu `IconButton` into `AppBar.actions` (setting `actions` stops the auto `EndDrawerButton`, the same mechanism `BrandAppBar` uses) and sets `automaticallyImplyLeading: false`, so the pushed route still gets no implied back button (today's behaviour, and the #561 precedent for admin chrome). The per-screen title bar stays as it is (DD-15 right-aligned title). The drawer side does not change: it stays `endDrawer`, because #480 owns that question.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test` widget tests.

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-admin.md` (§1: the drawer opens from the app-bar `menu` icon), `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md#app-bar` (the `menu` hamburger sits on the RTL trailing (left) side, icon colour `onSurfaceVariant`), `_design-decisions.md` DD-15 (right-aligned title). Issue: GitHub #562.

**Repo root:** in this plan `<repo>` means the worktree root `.claude/worktrees/issue-562` of the main checkout. The branch `agent/issue-562-admin-destination-single-menu` already exists there, created from `origin/master` at `331aa05`. Every command takes `<repo>` through `git -C <repo>` or `env -C <repo>/app`. Run **one shell command per Bash call**: no `&&`, `;` or pipes. Flutter binary: `$HOME/development/flutter/bin/flutter`.

**Plan file:** this plan is **not committed yet**. The execution agent commits it with the change in Task 3.

## Global Constraints

- Hebrew, RTL-only app. Do not add LTR test variants.
- Exactly one menu control per admin destination screen. It opens the **endDrawer**. Do not switch to `drawer` (that is #480).
- Keep the per-screen title (`widget.title`, `AppTypography.h3`, `centerTitle: false`). Do not adopt `BrandAppBar` here: it would replace the screen title with the brand text and change the screen's design, which is more than effort:S and not what the issue asks for.
- Menu icon colour: `colorScheme.onSurfaceVariant` (glossary `#app-bar`). Tooltip / screen-reader label: `'תפריט'` (same string as `BrandAppBar.menuTooltip`).
- Tag the menu with `E2ETarget(id: AppKeys.navMenu, …)` so E2E page objects (`app/integration_test/support/pages/admin_page.dart` `openAdminDrawer`) can open the drawer from these screens too.
- Use theme tokens only (`AppSpacing`, `colorScheme`, `AppTypography`): no hard-coded colours or sizes. Prefer `const`. No new state, so there is nothing new to dispose.
- Do NOT touch `app/lib/screens/add_product_screen.dart` (open PRs #568 and #569).
- Do NOT run the E2E runner or touch the local Supabase stack. Run unit, widget and golden tests only.
- Every commit message ends with exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- Never merge, approve, force-push or push to master. Never write a bare `@name` in GitHub text.

## Review Focus

1. **Pushed route, implied back button.** In production the screens are pushed by `MainContainer`, so `Navigator.canPop` is true. If `automaticallyImplyLeading` stays at its default once the custom `leading` is removed, a `BackButton` appears. Expected: no back button, as today. Pinned by Task 1's tests, which push the screen onto a real route and assert `find.byType(BackButton)` finds nothing.
2. **Auto end-drawer button comes back.** If `actions` is null or empty, `AppBar` re-injects `EndDrawerButton`. Pinned: `find.byType(EndDrawerButton)` finds nothing, and `find.byIcon(Icons.menu)` finds exactly one widget.
3. **Menu on the wrong side under RTL.** The glossary puts `menu` on the RTL trailing (left) side. Pinned: the menu's centre x is less than the `AppBar`'s centre x.
4. **Screen-reader label / E2E key.** An icon-only control needs a label, and the E2E key must be present once. Pinned: `find.byTooltip('תפריט')` drives the tap, and `find.byKey(ValueKey<String>(AppKeys.navMenu))` finds one widget. (MainContainer's own `BrandAppBar` also carries `AppKeys.navMenu`, but that route is offstage under the pushed screen and finders skip offstage widgets. Existing E2E flows are unaffected.)
5. **The menu opens the right drawer.** Pinned: after the tap, `AdminNavigationDrawer` is shown and `ScaffoldState.isEndDrawerOpen` is true. Existing tests in `tier3_admin_destinations_test.dart` (cross-navigation, logout) keep covering the drawer callbacks.

## Golden / shared-file check (done at plan time)

- No golden covers these screens: `app/test/goldens/` has no reference to `AdminDestinationScaffold` or any of the five screens (#485 tracks adding one). **No goldens are regenerated.** `flutter test --tags golden` must still pass unchanged.
- `app/test/a11y/ux_guidelines_test.dart` and `ux_known_issues.dart` need **no edits**. The five screens are already in the UX sweep, and the new button carries a tooltip and a 48 pt `IconButton` tap target.
- Open PRs at plan time: #569 and #568 both edit `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`, but only in add-product rows. This plan edits only the five Tier-3 admin rows (§5 table), so the merge-conflict risk is low. #396 touches no shared file.

---

### Task 1: Pin "exactly one menu, opens the end drawer" with a failing widget test

**Files:**
- Create: `app/test/widgets/screens/admin_destination_menu_test.dart`

**Interfaces:**
- Consumes: the public screens in `package:app/screens/admin_destination_screen.dart` (`AdminDashboardScreen`, `ReportsScreen`, `SystemSettingsScreen`, `ProductScansScreen`, `CommunityManagementScreen`; each takes `onDestinationSelected: ValueChanged<AdminDrawerDestination>`, `onLogout: VoidCallback`), `AdminNavigationDrawer` from `package:app/screens/admin_navigation_drawer.dart`, `AppKeys.navMenu` from `package:app/core/app_keys.dart`.
- Produces: nothing used by later tasks.

- [ ] **Step 1: Write the failing test**

```dart
import 'package:app/core/app_keys.dart';
import 'package:app/screens/admin_destination_screen.dart';
import 'package:app/screens/admin_navigation_drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Issue #562: every Tier-3 admin destination screen shows exactly one menu
/// button (RTL trailing side), and it opens the admin end drawer. Screens are
/// pushed onto a real route, as `MainContainer` does, so an implied back
/// button would show up here.
final Map<String, Widget Function()> _screens = {
  'AdminDashboardScreen': () =>
      AdminDashboardScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  'ReportsScreen': () =>
      ReportsScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  'SystemSettingsScreen': () =>
      SystemSettingsScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  'ProductScansScreen': () =>
      ProductScansScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  'CommunityManagementScreen': () =>
      CommunityManagementScreen(onDestinationSelected: (_) {}, onLogout: () {}),
};

Future<void> _pumpPushed(WidgetTester tester, Widget screen) async {
  // The admin drawer is taller than the default 800x600 surface.
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final navigatorKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(MaterialApp(
    navigatorKey: navigatorKey,
    home: const SizedBox.shrink(),
  ));
  navigatorKey.currentState!
      .push(MaterialPageRoute<void>(builder: (_) => screen));
  await tester.pumpAndSettle();
}

void main() {
  for (final entry in _screens.entries) {
    group('${entry.key} app bar (#562)', () {
      testWidgets('shows exactly one menu button and no back button',
          (tester) async {
        await _pumpPushed(tester, entry.value());

        expect(find.byIcon(Icons.menu), findsOneWidget);
        expect(find.byType(EndDrawerButton), findsNothing);
        expect(find.byType(BackButton), findsNothing);
        expect(find.byKey(const ValueKey<String>(AppKeys.navMenu)),
            findsOneWidget);
      });

      testWidgets('menu sits on the RTL trailing (left) side', (tester) async {
        await _pumpPushed(tester, entry.value());

        final bar = tester.getRect(find.byType(AppBar));
        final menu = tester.getCenter(find.byIcon(Icons.menu));
        expect(menu.dx, lessThan(bar.center.dx));
      });

      testWidgets('tapping the menu opens the admin end drawer',
          (tester) async {
        await _pumpPushed(tester, entry.value());
        expect(find.byType(AdminNavigationDrawer), findsNothing);

        await tester.tap(find.byTooltip('תפריט'));
        await tester.pumpAndSettle();

        expect(find.byType(AdminNavigationDrawer), findsOneWidget);
        expect(
          tester.firstState<ScaffoldState>(find.byType(Scaffold))
              .isEndDrawerOpen,
          isTrue,
        );
      });
    });
  }
}
```

(`pumpAndSettle` is safe here: these screens have no perpetual animation. The `SearchScanScreen` laser warning in CLAUDE.md does not apply, because `MainContainer` is not pumped.)

- [ ] **Step 2: Run the test and confirm it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/admin_destination_menu_test.dart`
Expected: FAIL for all five screens on two of the three tests. `shows exactly one menu button…` fails with `Expected: exactly one matching candidate … Found 2 widgets` for `Icons.menu`. `menu sits on the RTL trailing (left) side` fails with a "Too many elements" finder error (two menu icons). `tapping the menu opens the admin end drawer` may already **pass**: the auto `EndDrawerButton` carries the default English localized tooltip, not `תפריט`, so `byTooltip('תפריט')` matches only the existing custom button, and that button already opens the end drawer. It is a regression guard for Task 2, not the red test.

---

### Task 2: Move the single menu into `AppBar.actions`

**Files:**
- Modify: `app/lib/screens/admin_destination_screen.dart` (imports at lines 1-5; `AppBar` at lines 77-93)

**Interfaces:**
- Consumes: `E2ETarget({required String id, required Widget child})` from `app/lib/widgets/e2e_target.dart`; `AppKeys.navMenu` from `app/lib/core/app_keys.dart`.
- Produces: no public API change. The constructor signatures of `AdminDestinationScaffold` and the five screens stay as they are.

- [ ] **Step 1: Add the imports** `import '../core/app_keys.dart';` and `import '../widgets/e2e_target.dart';` (keep the file's import ordering style: relative imports after `package:flutter/material.dart`).

- [ ] **Step 2: Replace the `AppBar`'s `leading:` block with `automaticallyImplyLeading: false` plus an `actions:` list.** The `title`, `backgroundColor`, `surfaceTintColor`, `elevation` and `centerTitle` lines stay unchanged. Target shape:

```dart
        appBar: AppBar(
          // #562: one menu control. Setting `actions` stops AppBar from
          // injecting its own EndDrawerButton beside it (two hamburgers
          // before), and `automaticallyImplyLeading: false` keeps the pushed
          // route free of an implied back button (the drawer is the way out,
          // as on AdminBrandsScreen #561). The menu sits on the RTL trailing
          // (left) side per _components-glossary.md#app-bar; the drawer stays
          // the endDrawer (#480 owns the side question).
          automaticallyImplyLeading: false,
          title: Text(
            widget.title,
            style: AppTypography.h3.copyWith(color: colorScheme.onSurface),
          ),
          backgroundColor: colorScheme.surfaceContainer,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: false, // DD-15 right-aligned title (#477)
          actions: [
            Builder(
              builder: (context) => E2ETarget(
                id: AppKeys.navMenu,
                child: IconButton(
                  icon: Icon(Icons.menu, color: colorScheme.onSurfaceVariant),
                  tooltip: 'תפריט',
                  onPressed: () => Scaffold.of(context).openEndDrawer(),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
        ),
```

The `Builder` is required: the State's own `context` sits above this `Scaffold`, so `Scaffold.of` needs a descendant context. In the class doc comment (lines 7-11), change "the shared app bar (menu → endDrawer)" to "the shared app bar (one trailing menu → endDrawer, #562)".

- [ ] **Step 3: Run the new test and confirm it passes**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/admin_destination_menu_test.dart`
Expected: PASS, all 15 tests (5 screens × 3).

- [ ] **Step 4: Run the existing tests for these screens**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/tier3_admin_destinations_test.dart test/theme/app_bar_title_alignment_test.dart test/a11y/ux_guidelines_test.dart`
Expected: PASS. In particular, `admin destination title is right-aligned, not centred` still holds, because the title remains on the right and is not centred.

---

### Task 3: Docs, full verification, commit, PR, release the claim

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`, §5 Tier-3 table, rows `AdminDashboardScreen`, `ReportsScreen`, `SystemSettingsScreen`, `ProductScansScreen`, `CommunityManagementScreen` (about lines 125-129 at `331aa05`)
- Commit: the files from Tasks 1-2, `index.md`, and this plan file

**Interfaces:**
- Consumes: Tasks 1-2.
- Produces: branch `agent/issue-562-admin-destination-single-menu` pushed, and a PR against `master`.

- [ ] **Step 1 (A6): Update `index.md`, V-Spec column only, for the five affected rows.** Code stays ✓. V-Art stays ⚠: the art is still not built and no golden exists. In each of the five rows, replace the V-Spec cell `✓` with the annotated text below. Use each row's unique art id as the anchor, and edit one row at a time:

  - Old: `| ✓ | ◐ | ✓ | ✓ | ⚠ (V-Art 2026-07-01, #379: the art \`23dd7228\``
    New: `| ✓ | ◐ | ✓ | ✓ (#562: one menu control — a trailing (RTL-left) \`menu\` \`IconButton\` in \`AppBar.actions\`, tagged \`AppKeys.navMenu\`, opens the admin endDrawer; the leading hamburger + auto \`EndDrawerButton\` pair is gone; no implied back button) | ⚠ (V-Art 2026-07-01, #379: the art \`23dd7228\``
  - Make the same replacement with the anchor `` the art `6b5bdbd7` `` (ReportsScreen), `` the art `34221698` `` (SystemSettingsScreen), `` the art `a5a436fc` `` (ProductScansScreen) and `` the art `5643b4e9` `` (CommunityManagementScreen). Each time, the prefix `| ✓ | ◐ | ✓ | ✓ | ⚠ (V-Art 2026-07-01, #379: ` is kept and only the fourth `✓` gains the identical `(#562: …)` note.

  Check: `git -C <repo> grep -c -e "#562: one menu control" -- docs/superpowers/specs/2026-05-19-stitch-screens/index.md` prints `…index.md:5`.

- [ ] **Step 2: Fetch packages.** Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`. Expected: `Got dependencies!` (or `Resolving dependencies… done`), exit 0.

- [ ] **Step 3: Analyze.** Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`. Expected: `No issues found!`.

- [ ] **Step 4: Run the full non-golden suite.** Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: `All tests passed!`. Record the pass count for the PR body.

- [ ] **Step 5: Run the golden suite.** Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden`. Expected: `All tests passed!` with **no** baseline changes (this host is Linux with Flutter 3.47.7). If any golden fails, stop and diagnose (`superpowers:systematic-debugging`). This change touches no golden-covered screen, so do not regenerate.

- [ ] **Step 6: Check no local absolute paths leaked into docs.** Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`. Expected: no output.

- [ ] **Step 7: Stage the files.** Run: `git -C <repo> add app/lib/screens/admin_destination_screen.dart app/test/widgets/screens/admin_destination_menu_test.dart docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/plans/2026-12-21-issue-562-admin-destination-single-menu.md`
  Then run `git -C <repo> status --short` and confirm that only those four paths are staged and nothing else is modified.

- [ ] **Step 8 (A8): Commit.** Run:
  `git -C <repo> commit -m "fix(admin): one menu button on admin destination screens (#562)" -m "AdminDestinationScaffold set a leading menu IconButton and left AppBar.actions null, so AppBar also injected its own EndDrawerButton: two hamburgers. The single menu now lives in AppBar.actions (RTL trailing side, AppKeys.navMenu), which suppresses the auto button, and automaticallyImplyLeading is off so the pushed route gets no back button. The drawer stays the endDrawer (#480)." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

- [ ] **Step 9: Verify the trailer.** Run: `git -C <repo> log -1 --format=%B`. Expected: the last line is exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>` and there is no other `Co-Authored-By` line. If it is wrong, `git -C <repo> commit --amend` (the commit is not pushed yet) and check again.

- [ ] **Step 10 (A7): Check for drift.** Run: `git -C <repo> fetch origin`. Then run: `git -C <repo> log origin/master..HEAD --oneline`.
  Expected: exactly one line, the Step 8 commit. If any other commit appears, STOP: do not push. Report `STOPPED foreign commits on branch` and release the claim (Step 13).

- [ ] **Step 11: Push.** Run: `git -C <repo> push -u origin agent/issue-562-admin-destination-single-menu`. Expected: the new branch is created on origin. Never force-push.

- [ ] **Step 12: Open the PR.** Run one command:
  `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-562-admin-destination-single-menu --title "fix(admin): one menu button on admin destination screens (#562)" --body "<body>"`
  with `<body>` set to the following, filling the counts from Steps 3-5:

  ```
  Closes #562

  ## Change
  - `AdminDestinationScaffold` (backs AdminDashboard / Reports / SystemSettings / ProductScans / CommunityManagement) had a leading `menu` IconButton **and** the AppBar's auto `EndDrawerButton`, so two hamburgers rendered.
  - The single menu now lives in `AppBar.actions` (RTL trailing/left side per `_components-glossary.md#app-bar`, `onSurfaceVariant`, tooltip `תפריט`, E2E key `AppKeys.navMenu`). Setting `actions` suppresses the auto button; `automaticallyImplyLeading: false` keeps the pushed route free of an implied back button (as before, and as on AdminBrandsScreen #561).
  - The drawer stays the `endDrawer`. Which side it opens from is #480, not changed here.
  - The screen title bar is unchanged (DD-15 right-aligned title). `BrandAppBar` was deliberately not adopted for these placeholders.
  - New widget test `app/test/widgets/screens/admin_destination_menu_test.dart`: for each of the 5 screens, pushed on a real route, it checks exactly one `Icons.menu`, no `EndDrawerButton`, no `BackButton`, one `nav.menu` key, the menu on the left half, and that tapping it opens `AdminNavigationDrawer` as the end drawer.
  - `index.md`: V-Spec note on the 5 Tier-3 admin rows.

  ## Verification
  - `flutter analyze lib test`: No issues found
  - `flutter test --exclude-tags golden`: <N> passed, 0 failed
  - `flutter test --tags golden`: <M> passed, 0 failed. **No goldens regenerated** (these screens have no golden yet, #485).

  🤖 Generated with [Claude Code](https://claude.com/claude-code)
  ```

  Write no bare `@name` anywhere in the body.

- [ ] **Step 13 (A9): Link the PR and release the claim.** Run: `gh issue comment 562 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: the admin destination screens now show a single trailing menu button that opens the admin end drawer."`
  Then run: `gh issue edit 562 --repo Maortz/allergy-detector --remove-label agent-in-progress`.
  Do not merge, approve or push to master.
