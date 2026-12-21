# Issue #494: User Drawer Remembers the Last-Visited Row Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The reopened user drawer highlights the last-visited drawer destination (the issue #432 SET-04 expectation). Today `MainContainer` clears the highlight when the pushed destination is popped. This plan stops that, writes the rule into `nav-drawer-user.md` §5.3, and un-skips the SET-04 highlight E2E case.

**Maintainer decision (2026-12-21, last comment on #494):** "the reopened user drawer should remember and highlight the last-visited row … Update nav-drawer-user.md section 5.3 to say so (the active row is the last-visited destination until another tab/destination replaces it; define when it clears, e.g. app restart), change MainContainer so _resetActiveUserDestination no longer clears the highlight on pop, and un-skip the SET-04 highlight assertion in app/integration_test/suite_a_test.dart."

**The rule this plan implements (§5.3, new text):**

| Event | Active row afterwards |
|---|---|
| Fresh `MainContainer` (app start, or the shell after onboarding / logout) | none |
| A drawer row is tapped, or the brand-bar avatar opens Settings & Profile (DD-11) | that destination (avatar → פרופיל) |
| The pushed destination is popped back to the tab | unchanged |
| Another drawer destination is visited | the new destination |
| The user re-selects the tab they are on | unchanged |
| The user switches to a different bottom-nav tab (including `MainContainer.switchToTab` to another tab) | none |
| App restart, or logout (D-2) | none (in-memory state, never persisted) |

**Architecture:** `MainContainerState` already owns `_activeUserDestination` and passes it to `DrawerUserScreen.activeDestination`. Three changes, all in `app/lib/screens/main_container.dart`: (1) `_pushUserDestination` no longer chains `.then(_resetActiveUserDestination)` on the push; (2) `_resetActiveUserDestination` is deleted; (3) `_onNavIndexChanged` clears `_activeUserDestination` when the index changes to a different tab, inside the same `setState`. `DrawerUserScreen` does not change. The admin drawer (`_activeAdminDestination`, nav-drawer-admin §5.4) does not change. It still resets to dashboard on pop, because its pushed screens have their own drawers.

The rule is two lines of state transition. It lives in the State that already owns the navigation state. A separate controller class would be over-engineering here.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`, `gh` CLI.

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-user.md` §5.3 (and the §6 "Active destination" data-source row). Issue: `gh issue view 494 --repo Maortz/allergy-detector --comments`.

`<repo>` below means the root of the git worktree for branch `agent/issue-494-drawer-remember-row`. The planner created it at `.claude/worktrees/issue-494` of the main checkout from `origin/master` at `b5e3a4d`, and `flutter pub get` has already run there. Never `cd`; never work in the main checkout.

**Pre-validated by the planner:** the Task 1 test file was run against unchanged `master` code: 3 of 5 tests failed, each on `Actual: <null>` after the pop. With the Task 2 change applied, all 5 passed, and `main_container_brand_bar_test.dart` failed only on its old `isNull` line 65, which Task 1 updates. Those temporary edits were reverted, so the worktree is clean.

## Global Constraints

- ONE shell command per Bash call: no `&&`, no `;`, no pipes. Use `git -C <repo> ...` and `env -C <repo>/app ...`.
- Flutter binary: `$HOME/development/flutter/bin/flutter`. It must report Flutter 3.47.7 before any golden run.
- RTL only: never add LTR test variants.
- Theme tokens only. This change adds no UI styling. Do not touch `drawer_user_screen.dart`.
- Scope fence in `lib/`: only `app/lib/screens/main_container.dart`. Do not change `_activeAdminDestination` / `_resetActiveAdminDestination` or any admin flow.
- E2E is skipped. Do NOT run `scripts/e2e/run.sh` or any `just e2e*` recipe, and do not touch the local or hosted Supabase stack. The `suite_a_test.dart` change is verified only by `flutter analyze` and by the Task 1 widget test, which asserts the same behavior: visit About/Scan history → back → reopen → the row's `ListTile.selected` is true. The PR body must say E2E was not run.
- Every commit message ends with exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>` (not an Opus trailer). After each commit, verify with `git -C <repo> log -1 --format=%B`.
- The branch was created tracking `origin/master`. NEVER run a bare `git push`. Always run `git -C <repo> push -u origin agent/issue-494-drawer-remember-row`.
- Never merge, approve, force-push, or push to `master`. Never write a bare `@name` in GitHub text (wrap it in backticks).
- In this plan and in any doc you edit, write `<repo>` for the repository root and never an absolute local path.

## Review Focus

- The highlight must survive the pop. This is pinned by `the reopened drawer highlights the visited row after back`, which reads both `DrawerUserScreen.activeDestination` and the rendered `ListTile.selected` (the same probe as the E2E `MainShellPage.isDrawerRowHighlighted`).
- Exactly one row is highlighted after a second visit. Pinned by `the next visited destination replaces the highlighted row`.
- Tab semantics: re-tapping the current tab keeps the row, and a different tab clears it. Pinned by `re-selecting the current tab keeps the row; another tab clears it`. The `index != _currentIndex` comparison must run before `_currentIndex` is reassigned.
- The avatar path (`_openProfile`) shares `_pushUserDestination`, so the profile row now also stays highlighted after the pop. Pinned by the updated `main_container_brand_bar_test.dart`.
- No `.then` remains on the user-destination push. `git -C <repo> grep -n _resetActiveUserDestination` must print nothing.
- Goldens: `nav_drawers_golden_test.dart` opens the drawer on a fresh shell (no visit), so `drawer_user__open__*` must stay byte-identical. Task 3 Step 4 checks this.

## File Structure

- Modify: `app/lib/screens/main_container.dart`: the `_activeUserDestination` doc comment, `_onNavIndexChanged`, the `_pushUserDestination` doc comment and push, deletion of `_resetActiveUserDestination`, and the drawer `activeDestination` comment.
- Rewrite: `app/test/widgets/screens/main_container_active_user_destination_test.dart`. Its two tests encode the old reset-on-pop rule and are replaced by five tests.
- Modify: `app/test/widgets/screens/main_container_brand_bar_test.dart`: the avatar test's after-pop expectation (line 65) and its name.
- Modify: `app/integration_test/suite_a_test.dart`: un-skip `SET-04 reopened drawer highlights the visited row`.
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-user.md`: §5.3 rewrite and the §6 "Active destination" row.
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: row 20 (`nav-drawer-user`) only.
- Modify: `docs/testing/e2e-suites.md`: the `SET-04 (highlight)` row status, `skipped → #494` → `run`.
- Add: this plan file, committed with the docs change in Task 4.

## Shared hotspots (open PRs at planning time)

| PR | Overlap | Note |
|---|---|---|
| #577 (issue #478, settings brand bar) | `index.md` (row 15 `settings-profile`) | Different row. If a textual conflict happens, keep both edits. It does not touch `main_container.dart` or the drawer. |
| #578 (issue #573, default-title app bars) | `index.md` (Tier-3 About / HelpCenter rows), `about_screen.dart`, `help_center_screen.dart` | Different rows. This plan does not touch those screens. Task 1 deliberately pushes ScanHistory/Settings, not About/HelpCenter, so #578 cannot change these tests. |
| #579 (issue #468, onboarding hero) | `index.md` (row 16) | Different row. |
| #580 (issue #509, feedback reports) | `index.md`, `search_screen.dart`, `product_details.dart`, `suite_d_test.dart` | Different rows and files. No overlap with `suite_a_test.dart`. |
| #396 (pipeline hardening) | CI, docker, skills, `CLAUDE.md` | None. |

No open PR touches `main_container.dart`, `drawer_user_screen.dart`, either MainContainer test file, `suite_a_test.dart`, `nav-drawer-user.md` or `docs/testing/e2e-suites.md`.

---

### Task 0: Environment

- [ ] **Step 1: Check the Flutter version**

Run: `$HOME/development/flutter/bin/flutter --version`
Expected: `Flutter 3.47.7`.

- [ ] **Step 2: Install dependencies**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`
Expected: `Got dependencies!`, or no changes.

- [ ] **Step 3: Confirm a clean branch at the right base**

Run: `git -C <repo> status --short`
Expected: only this plan file listed as untracked (`?? docs/superpowers/plans/2026-12-21-issue-494-drawer-remember-row.md`).

Run: `git -C <repo> log -1 --oneline`
Expected: `b5e3a4d fix(admin-drawer): open the admin drawer from the RTL right edge (#480) (#575)`, or a later master commit.

### Task 1: Failing tests (TDD red)

**Files:**
- Rewrite: `app/test/widgets/screens/main_container_active_user_destination_test.dart`
- Modify: `app/test/widgets/screens/main_container_brand_bar_test.dart`

**Interfaces:**
- Consumes: `MainContainerState.activeUserDestination` and `currentIndex` (public getters, already exist); `AppKeys.navMenu`, `AppKeys.navHome`, `AppKeys.navFavorites`, `AppKeys.userDrawerRow(String)` from `package:app/core/app_keys.dart` (always attached via `E2ETarget`'s `KeyedSubtree`, also outside E2E mode); `DrawerUserScreen.activeDestination`.
- Produces: nothing for later tasks.

- [ ] **Step 1: Replace the whole content of `app/test/widgets/screens/main_container_active_user_destination_test.dart` with:**

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app/core/app_keys.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/scan_history_screen.dart';
import 'package:app/screens/settings_screen.dart';

// nav-drawer-user.md §5.3 / DU6 (#221, #244, #494): the user drawer highlights
// the last-visited destination. It is set when a destination is pushed, kept
// after that route is popped, replaced by the next destination visited, and
// cleared by a switch to another bottom-nav tab.

Widget _buildHost(GlobalKey<MainContainerState> key) {
  return MaterialApp(
    home: MainContainer(
      key: key,
      userProfile: const UserProfile(
        hasCompletedOnboarding: true,
        isAdmin: false,
      ),
      allergens: const [],
      onProfileUpdated: (_) {},
    ),
  );
}

// Never pumpAndSettle here: the Scan tab's laser animation repeats forever.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _useTallSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Finder _row(DrawerDestination d) =>
    find.byKey(ValueKey<String>(AppKeys.userDrawerRow(d.name)));

Future<void> _openDrawer(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>(AppKeys.navMenu)));
  await _settle(tester);
  expect(find.byType(DrawerUserScreen), findsOneWidget);
}

Future<void> _selectTab(WidgetTester tester, String tabKey) async {
  await tester.tap(find.byKey(ValueKey<String>(tabKey)));
  await _settle(tester);
}

/// Opens the drawer, taps [d]'s row, checks [screen] is pushed, then pops it
/// back to the shell tab the user was on.
Future<void> _visitAndReturn(
  WidgetTester tester,
  GlobalKey<MainContainerState> key,
  DrawerDestination d,
  Type screen,
) async {
  await _openDrawer(tester);
  await tester.tap(_row(d));
  await _settle(tester);
  expect(find.byType(screen), findsOneWidget, reason: d.name);
  Navigator.of(key.currentContext!).pop();
  await _settle(tester);
  expect(find.byType(screen), findsNothing, reason: d.name);
}

bool _isHighlighted(WidgetTester tester, DrawerDestination d) => tester
    .widget<ListTile>(
      find.descendant(of: _row(d), matching: find.byType(ListTile)),
    )
    .selected;

void _expectHighlightedOnly(WidgetTester tester, DrawerDestination? active) {
  expect(
    tester.widget<DrawerUserScreen>(find.byType(DrawerUserScreen))
        .activeDestination,
    active,
  );
  for (final d in DrawerDestination.values) {
    expect(_isHighlighted(tester, d), d == active, reason: d.name);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('MainContainer user drawer active row (nav-drawer-user §5.3, #494)',
      () {
    testWidgets('no row is active on a fresh shell', (tester) async {
      await _useTallSurface(tester);
      final key = GlobalKey<MainContainerState>();
      await tester.pumpWidget(_buildHost(key));

      expect(key.currentState!.activeUserDestination, isNull);
      await _openDrawer(tester);
      _expectHighlightedOnly(tester, null);
    });

    testWidgets('tracks the pushed destination while it is shown',
        (tester) async {
      await _useTallSurface(tester);
      final key = GlobalKey<MainContainerState>();
      await tester.pumpWidget(_buildHost(key));

      await _openDrawer(tester);
      await tester.tap(_row(DrawerDestination.scanHistory));
      await _settle(tester);

      expect(find.byType(ScanHistoryScreen), findsOneWidget);
      expect(
        key.currentState!.activeUserDestination,
        DrawerDestination.scanHistory,
      );
    });

    testWidgets('the reopened drawer highlights the visited row after back',
        (tester) async {
      await _useTallSurface(tester);
      final key = GlobalKey<MainContainerState>();
      await tester.pumpWidget(_buildHost(key));

      await _visitAndReturn(
        tester,
        key,
        DrawerDestination.scanHistory,
        ScanHistoryScreen,
      );

      expect(
        key.currentState!.activeUserDestination,
        DrawerDestination.scanHistory,
      );
      await _openDrawer(tester);
      _expectHighlightedOnly(tester, DrawerDestination.scanHistory);
    });

    testWidgets('the next visited destination replaces the highlighted row',
        (tester) async {
      await _useTallSurface(tester);
      final key = GlobalKey<MainContainerState>();
      await tester.pumpWidget(_buildHost(key));

      await _visitAndReturn(
        tester,
        key,
        DrawerDestination.scanHistory,
        ScanHistoryScreen,
      );
      await _visitAndReturn(
        tester,
        key,
        DrawerDestination.profile,
        SettingsScreen,
      );

      await _openDrawer(tester);
      _expectHighlightedOnly(tester, DrawerDestination.profile);
    });

    testWidgets(
        're-selecting the current tab keeps the row; another tab clears it',
        (tester) async {
      await _useTallSurface(tester);
      final key = GlobalKey<MainContainerState>();
      await tester.pumpWidget(_buildHost(key));

      await _visitAndReturn(
        tester,
        key,
        DrawerDestination.scanHistory,
        ScanHistoryScreen,
      );

      // Home is the current tab: tapping it again is not a new visit.
      await _selectTab(tester, AppKeys.navHome);
      expect(key.currentState!.currentIndex, 0);
      expect(
        key.currentState!.activeUserDestination,
        DrawerDestination.scanHistory,
      );

      // Another tab replaces the last-visited drawer destination.
      await _selectTab(tester, AppKeys.navFavorites);
      expect(key.currentState!.currentIndex, 3);
      expect(key.currentState!.activeUserDestination, isNull);

      await _openDrawer(tester);
      _expectHighlightedOnly(tester, null);
    });
  });
}
```

- [ ] **Step 2: Update the avatar test in `app/test/widgets/screens/main_container_brand_bar_test.dart`**

Edit 1. Replace:
```dart
        'avatar tap pushes Settings & Profile and marks the profile destination (DD-11)',
```
with:
```dart
        'avatar tap pushes Settings & Profile and marks the profile destination, '
        'kept after back (DD-11, #494)',
```

Edit 2. Replace:
```dart
      expect(find.byType(SettingsScreen), findsNothing);
      expect(key.currentState!.activeUserDestination, isNull);
```
with:
```dart
      expect(find.byType(SettingsScreen), findsNothing);
      // nav-drawer-user §5.3 (#494): the last-visited row survives the pop.
      expect(key.currentState!.activeUserDestination, DrawerDestination.profile);
```

- [ ] **Step 3: Run the tests and watch them fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/main_container_active_user_destination_test.dart test/widgets/screens/main_container_brand_bar_test.dart`
Expected: FAIL with exactly 4 failing tests:
- `the reopened drawer highlights the visited row after back`: `Expected: DrawerDestination:<DrawerDestination.scanHistory>  Actual: <null>`
- `the next visited destination replaces the highlighted row`: `Expected: DrawerDestination:<DrawerDestination.profile>  Actual: <null>`
- `re-selecting the current tab keeps the row; another tab clears it`: `Expected: DrawerDestination:<DrawerDestination.scanHistory>  Actual: <null>`
- the avatar test: `Expected: DrawerDestination:<DrawerDestination.profile>  Actual: <null>`

`no row is active on a fresh shell`, `tracks the pushed destination while it is shown` and the brand-text test pass. Any other failure, such as a finder not found, means the harness is wrong: fix it before going on.

### Task 2: Keep the highlight after the pop; clear it on a tab switch (TDD green)

**Files:**
- Modify: `app/lib/screens/main_container.dart`

- [ ] **Step 1: Rewrite the `_activeUserDestination` doc comment**

Replace:
```dart
  /// The user drawer row to render with the active style (nav-drawer-user.md
  /// §5.3 / DU6 — "the row matching the user's current screen"). Null while the
  /// user is on a bottom-nav tab (no drawer destination is active); set when a
  /// Tier-3 user destination is pushed and reset to null once it is popped, so
  /// reopening the drawer over a pushed destination highlights its row.
  DrawerDestination? _activeUserDestination;
```
with:
```dart
  /// The user drawer row to render with the active style (nav-drawer-user.md
  /// §5.3 / DU6): the last-visited drawer destination (#494). Null until the
  /// user opens a Tier-3 user destination (a drawer row, or the brand-bar
  /// avatar → Settings & Profile). Kept after that route is popped, so the
  /// reopened drawer highlights it; replaced by the next destination visited;
  /// cleared when the user switches to another bottom-nav tab. In memory only:
  /// an app restart or a logout starts with no active row.
  DrawerDestination? _activeUserDestination;
```

- [ ] **Step 2: Clear it on a switch to another tab**

Replace:
```dart
  void _onNavIndexChanged(int index) {
    setState(() {
      _currentIndex = index;
    });
```
with:
```dart
  void _onNavIndexChanged(int index) {
    setState(() {
      // nav-drawer-user.md §5.3 (#494): another tab replaces the last-visited
      // drawer destination, so no drawer row stays active. Re-selecting the
      // current tab keeps it. Compare before reassigning _currentIndex.
      if (index != _currentIndex) _activeUserDestination = null;
      _currentIndex = index;
    });
```

- [ ] **Step 3: Stop clearing it on pop**

Replace:
```dart
  /// Pushes a Tier-3 user [destination] and tracks it as the active drawer row
  /// until it is popped. Shared by the user drawer rows and the app-bar avatar.
  void _pushUserDestination(DrawerDestination destination) {
    // DU6 — record the pushed destination as active so reopening the drawer over
    // it highlights its row; reset to null once the route is popped.
    setState(() => _activeUserDestination = destination);
```
with:
```dart
  /// Pushes a Tier-3 user [destination] and records it as the last-visited
  /// drawer destination (nav-drawer-user.md §5.3, #494). Shared by the user
  /// drawer rows and the app-bar avatar. The record outlives the route:
  /// popping it back to the tab keeps the drawer row highlighted.
  void _pushUserDestination(DrawerDestination destination) {
    setState(() => _activeUserDestination = destination);
```

Then replace:
```dart
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen))
        .then((_) => _resetActiveUserDestination());
  }

  /// Clears the user drawer's active row once a pushed Tier-3 destination is
  /// popped back to the bottom-nav scaffold (nav-drawer-user.md §5.3 — no row is
  /// pre-selected from a bottom-nav tab).
  void _resetActiveUserDestination() {
    if (!mounted || _activeUserDestination == null) return;
    setState(() => _activeUserDestination = null);
  }
```
with:
```dart
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }
```

- [ ] **Step 4: Update the drawer wiring comment in `build`**

Replace:
```dart
                  // DU6 — highlight the row matching the pushed destination the
                  // drawer is reopened over; null while on a bottom-nav tab
                  // (no row pre-selected per §5.3).
                  activeDestination: _activeUserDestination,
```
with:
```dart
                  // DU6 / §5.3 (#494) — highlight the last-visited drawer
                  // destination; null on a fresh shell and after a switch to
                  // another bottom-nav tab.
                  activeDestination: _activeUserDestination,
```

- [ ] **Step 5: Confirm the reset helper is gone**

Run: `git -C <repo> grep -n _resetActiveUserDestination`
Expected: no output (exit code 1).

- [ ] **Step 6: Run the Task 1 tests and watch them pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/main_container_active_user_destination_test.dart test/widgets/screens/main_container_brand_bar_test.dart`
Expected: `All tests passed!` (7 tests).

### Task 3: Un-skip the E2E SET-04 highlight case, then verify everything

**Files:**
- Modify: `app/integration_test/suite_a_test.dart`

- [ ] **Step 1: Un-skip the case**

Replace:
```dart
    // Skipped: spec ambiguity, see #494.
    testWidgets('SET-04 reopened drawer highlights the visited row',
        skip: true, (tester) async {
```
with:
```dart
    // nav-drawer-user §5.3 (#494): the drawer remembers the last-visited row.
    testWidgets('SET-04 reopened drawer highlights the visited row',
        (tester) async {
```
Leave the body unchanged. It already does: `openDrawerDestination(about)` → `pressSystemBack` → `openDrawer` → `isDrawerRowHighlighted(about)` is true. E2E is not run (Global Constraints). The Task 1 test `the reopened drawer highlights the visited row after back` covers the same transition through the same `ListTile.selected` probe.

- [ ] **Step 2: Analyze (0 issues)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test integration_test`
Expected: `No issues found!`. Fix any issue this change caused before going on.

- [ ] **Step 3: Full non-golden test suite**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`
Expected: `All tests passed!`. Record the final `+N` count for the PR body. If an unrelated test fails, re-run that one file alone. If it still fails, check whether it also fails on `origin/master` before blaming this change, and name it in the PR body.

- [ ] **Step 4: The only golden that renders the user drawer (confirmation, no regeneration)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/nav_drawers_golden_test.dart`
Expected: `All tests passed!`. This golden opens the drawer on a fresh shell, so no row is active before or after the change. If it fails, do NOT run `--update-goldens`: investigate, because this change must not alter any fresh-shell pixels. No other golden pushes a user drawer destination and returns, so the full golden suite is not needed.

Run: `git -C <repo> status --short`
Expected: exactly these entries, and no `.png`:
```
 M app/integration_test/suite_a_test.dart
 M app/lib/screens/main_container.dart
 M app/test/widgets/screens/main_container_active_user_destination_test.dart
 M app/test/widgets/screens/main_container_brand_bar_test.dart
?? docs/superpowers/plans/2026-12-21-issue-494-drawer-remember-row.md
```

- [ ] **Step 5: Commit the code change**

Stage:
`git -C <repo> add app/lib/screens/main_container.dart app/test/widgets/screens/main_container_active_user_destination_test.dart app/test/widgets/screens/main_container_brand_bar_test.dart app/integration_test/suite_a_test.dart`

Write this message with the Write tool to a file outside the repo (the session scratchpad), then run `git -C <repo> commit -F <that file>`:
```
fix(drawer): remember the last-visited user drawer row (#494)

The reopened user drawer now highlights the last-visited destination
(nav-drawer-user §5.3, maintainer decision on #494). MainContainer keeps
_activeUserDestination after the pushed route is popped (the
reset-on-pop helper is removed), the next destination visited replaces
it, and switching to another bottom-nav tab clears it. Re-selecting the
current tab keeps it; the state is in memory only.

Un-skips the E2E SET-04 highlight case in suite_a_test.dart.

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>
```

Run: `git -C <repo> log -1 --format=%B`
Expected: the message above, whose last line is exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

### Task 4: Docs (A6): spec §5.3, tracker row 20, E2E case table

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-user.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`
- Modify: `docs/testing/e2e-suites.md`

- [ ] **Step 1: Rewrite §5.3 in `nav-drawer-user.md`**

Replace:
```markdown
### 5.3 Active / selected state

The row matching the current logical destination is rendered with the active
style (§4.2 active). On first open from Home, "פרופיל" appears pre-selected in
the screenshot. The active row should reflect the user's current destination
(caller passes `currentRoute` or similar to the drawer widget).
```
with:
```markdown
### 5.3 Active / selected state

The active row (§4.2 active style) is the **last-visited drawer destination**.
Maintainer decision 2026-12-21 (#494): the reopened drawer remembers the row the
user last opened, as E2E SET-04 (#432) expects. The user drawer opens only from
the root shell's app bar, so the highlight is always seen over a bottom-nav tab,
never over the pushed destination itself.

| Event | Active row afterwards |
|---|---|
| Fresh shell (app start, or the shell after onboarding / logout) | none |
| A drawer row is tapped, or the brand-bar avatar opens Settings & Profile (DD-11) | that destination (avatar → פרופיל) |
| The pushed destination is popped back to the tab | unchanged |
| Another drawer destination is visited | the new destination |
| The user re-selects the tab they are on | unchanged |
| The user switches to a different bottom-nav tab | none |
| App restart, or logout (D-2) | none (in-memory state, never persisted) |

The Stitch screenshot shows "פרופיל" pre-selected; that is a static art state,
not a default. A fresh shell has no active row. `MainContainer` owns the state
(`_activeUserDestination`) and passes it to the drawer's `activeDestination`.
Earlier wording ("the active row should reflect the user's current destination")
is superseded.
```

- [ ] **Step 2: Update the §6 data-source row in `nav-drawer-user.md`**

Replace:
```markdown
| Active destination | Passed in from `AppShell` / `MainContainer` based on current route |
```
with:
```markdown
| Active destination | Passed in from `MainContainer`: the last-visited drawer destination (§5.3) |
```

- [ ] **Step 3: Update row 20 (`nav-drawer-user`) in `index.md`. Only this row.**

Edit 1 (V-Spec cell). Replace:
```
#221 added `activeDestination`/`appVersion` params + split rows into `_mainRows`/`_utilityRows` groups)
```
with:
```
#221 added `activeDestination`/`appVersion` params + split rows into `_mainRows`/`_utilityRows` groups; #494 (maintainer decision 2026-12-21): §5.3 now makes the active row the last-visited drawer destination — `MainContainer` keeps `_activeUserDestination` after the pushed destination is popped, the next destination visited replaces it, a switch to another bottom-nav tab clears it, re-selecting the current tab keeps it, and it is in memory only (app restart / logout start with none); guarded by `main_container_active_user_destination_test.dart` + `main_container_brand_bar_test.dart`, E2E SET-04 highlight case un-skipped)
```

Edit 2 (V-Art cell). Replace:
```
set when a Tier-3 user destination is pushed and reset to null on pop (mirrors `_activeAdminDestination`), so the reopened drawer highlights the live destination instead of always-null;
```
with:
```
set when a Tier-3 user destination is pushed (reset to null on pop until #494, which keeps it as the last-visited row — see V-Spec), so the reopened drawer highlights it instead of always-null;
```

Both `old` strings occur exactly once in `index.md` (the planner checked). Leave the Stitch/Spec/Code/V-Spec/V-Art status glyphs unchanged (✓ / ✓).

- [ ] **Step 4: Update the E2E case table in `docs/testing/e2e-suites.md`**

Replace:
```
| SET-04 (highlight) | `peanutMilk` | Reopened drawer highlights the visited row | skipped → #494 |
```
with:
```
| SET-04 (highlight) | `peanutMilk` | Reopened drawer highlights the visited row (nav-drawer-user §5.3, #494) | run |
```

- [ ] **Step 5: No local paths in docs**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output (exit code 1).

- [ ] **Step 6: Commit docs + this plan**

Stage:
`git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-user.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/testing/e2e-suites.md docs/superpowers/plans/2026-12-21-issue-494-drawer-remember-row.md`

Message (Write tool to the scratchpad, then `git -C <repo> commit -F <that file>`):
```
docs(nav-drawer-user): §5.3 last-visited row stays active (#494)

Records the maintainer decision: the active drawer row is the
last-visited destination, kept after back, replaced by the next
destination, cleared by a switch to another tab, never persisted.
Updates tracker row 20, the SET-04 (highlight) E2E row, and adds the
implementation plan.

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>
```

Run: `git -C <repo> log -1 --format=%B`
Expected: ends with exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

### Task 5: Drift check (A7)

- [ ] **Step 1:** Run: `git -C <repo> fetch origin`
- [ ] **Step 2:** Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: exactly the two commits from Task 3 Step 5 and Task 4 Step 6. If any other commit appears, STOP and return `STOPPED foreign commits on branch` without pushing.
- [ ] **Step 3:** Run: `git -C <repo> log HEAD..origin/master --oneline -- app/lib/screens/main_container.dart app/test/widgets/screens app/integration_test/suite_a_test.dart docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-user.md`
If this prints commits, master changed these files after the branch point. Run `git -C <repo> rebase origin/master` (allowed: the branch is not pushed yet), resolve conflicts while keeping both sides' intent, then re-run Task 3 Steps 2-3 before pushing. If it prints nothing, go on. A master change elsewhere, such as other `index.md` rows, does not need a rebase. GitHub reports any conflict.

### Task 6: Push and open the PR (A8)

- [ ] **Step 1: Push.** This must not be a bare `git push`, because the branch tracks `origin/master`.

Run: `git -C <repo> push -u origin agent/issue-494-drawer-remember-row`

- [ ] **Step 2: PR body.** Write it with the Write tool to the scratchpad. Fill `<N>` from the Task 3 Step 3 output:

```markdown
Closes #494

## Summary
Maintainer decision on #494: the reopened user drawer remembers and highlights the **last-visited** row, as E2E SET-04 (#432) expects.

- `MainContainer` no longer clears `_activeUserDestination` when the pushed drawer destination is popped (`_resetActiveUserDestination` removed).
- The next destination visited (drawer row, or the brand-bar avatar → Settings & Profile) replaces it.
- A switch to a **different** bottom-nav tab clears it; re-selecting the current tab keeps it. In memory only, so an app restart or logout starts with no active row.
- `nav-drawer-user.md` §5.3 rewritten with that event table (and the §6 data-source row); `index.md` row 20 updated; `docs/testing/e2e-suites.md` SET-04 (highlight) → run.
- `app/integration_test/suite_a_test.dart`: `SET-04 reopened drawer highlights the visited row` un-skipped.
- Admin drawer behaviour (nav-drawer-admin §5.4, reset to dashboard on pop) is unchanged.

## Tests
- `main_container_active_user_destination_test.dart` rewritten (5 tests): fresh shell has no active row; tracks the pushed destination; **highlight survives back** (checks `ListTile.selected`, the same probe as E2E `isDrawerRowHighlighted`); the next destination replaces it; same-tab re-select keeps it, another tab clears it. Three of them failed on `master` (`Actual: <null>`) before the change.
- `main_container_brand_bar_test.dart`: the avatar → profile destination is now kept after back.

## Verification
- `flutter analyze lib test integration_test`: No issues found!
- `flutter test --exclude-tags golden`: All tests passed (+<N>)
- `flutter test --tags golden test/goldens/nav_drawers_golden_test.dart`: passed, no golden changed (the golden opens the drawer on a fresh shell)
- **E2E not run** (shared local stack off-limits). The un-skipped SET-04 case is verified only by `flutter analyze` and by the widget test above, which covers the same behaviour.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

- [ ] **Step 3: Create the PR**

Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-494-drawer-remember-row --title "fix(drawer): remember the last-visited user drawer row (#494)" --body-file <that file>`
Record the PR URL.

### Task 7: Report on the issue and release the claim (A9)

- [ ] **Step 1:** Run: `gh issue comment 494 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: the user drawer now keeps the last-visited row highlighted after back (cleared by a switch to another bottom-nav tab, not persisted), nav-drawer-user §5.3 documents it, and the SET-04 highlight E2E case is un-skipped (E2E not run in this PR)."`
- [ ] **Step 2:** Run: `gh issue edit 494 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **Step 3:** Never merge or approve the PR.
