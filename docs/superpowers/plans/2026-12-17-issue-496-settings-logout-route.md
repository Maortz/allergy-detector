# Issue #496: Settings Logout Leaves No Stale Route — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Confirming logout from Settings ("התנתק מהחשבון" → D-2 → "התנתק") ends with onboarding as the only screen, with no Settings route left on top. Drawer logout already works this way.

**Architecture:** `SettingsScreen` is pushed as a bare `MaterialPageRoute` above the `MaterialApp` home route. That home route is `AppShell` (`app/lib/main.dart`), and `AppShell` swaps its child from `MainContainer` to `OnboardingScreen` when the profile's `hasCompletedOnboarding` turns false. Today `SettingsScreen._logout` only calls `widget.onProfileUpdated(const UserProfile())`. Onboarding is then built *under* the Settings route and the user never sees it. The fix: `_logout` first pops every route above the root (`Navigator.of(context).popUntil((route) => route.isFirst)`) and then clears the profile. The root route then shows `AppShell`'s `OnboardingScreen`, with nothing above it.

**Why not literally `pushAndRemoveUntil` (the wording in spec D-2):** pushing a new `OnboardingScreen` and removing every route below it would also remove the root route that holds `AppShell`. The new onboarding would then report to an `AppShell` that is no longer mounted. When onboarding finished, nothing would swap the app to `MainContainer`, and the profile state would split between the two. Popping to the root route gives the result the spec intends (exactly one onboarding screen, no stale routes) and keeps `AppShell` in charge of `home`. The code already does this in `MainContainer.switchToTab`. Spec D-2's wording is updated to describe this (Task 2).

The fix goes in `SettingsScreen`, not `MainContainer`. That way it covers every route that pushes Settings, including the brand-bar avatar → Settings route that open PR #534 adds.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test` widget tests, `integration_test` (E2E suite A, analyze only).

**Spec:** `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md` (D-2), `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md` §5.6 ("Confirming "התנתק" clears local profile data and navigates to onboarding."), issue #496.

**Branch:** `agent/issue-496-settings-logout-route` already exists and holds this plan as its first commit. Execution starts at Task 1. Do not create or switch branches.

## Global Constraints

- Run ONE shell command per Bash call: no `&&`, `;` or `|`. Use `git -C <repo>` and `env -C <repo>/app` instead of `cd`.
- Flutter binary: `$HOME/development/flutter/bin/flutter` (3.47.7, Linux). Run it from `<repo>/app`: `env -C <repo>/app $HOME/development/flutter/bin/flutter …`.
- Do NOT run `scripts/e2e/run.sh`, `just e2e-*` or `supabase db reset`, because a shared local stack may be running. Integration suites get `flutter analyze integration_test` only. The PR must say they were not run locally.
- RTL-only app: never add LTR test variants. All UI copy is hard-coded Hebrew. The exact strings used here are `'התנתק מהחשבון'` (Settings button), `'התנתק מהחשבון?'` (D-2 title), `'התנתק'` (D-2 confirm) and `'ביטול'` (D-2 cancel).
- No rendering change, so no golden regeneration.
- Never write a bare `@name` in GitHub text. Never merge, approve, force-push or push to master. Leave the untracked `.claude/jobs/` alone.
- Write `<repo>` for the repo root in every committed doc. No absolute local paths.
- Commit footer (second `-m`): `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Logout when Settings is the root route** (widget tests and goldens mount `SettingsScreen` as `home`): `popUntil(isFirst)` must do nothing and the profile must still clear. The Task 1 test `logout from a root-mounted Settings still clears the profile` covers this.
2. **Cancel ("ביטול")**: Settings stays and the profile is not cleared (D-2 "Dismiss; drawer/Settings stays"). The Task 1 test `cancelling the logout dialog keeps Settings and the profile` covers this.
3. **The dialog route is still popping when `_logout` runs** (`showLogoutDialog` calls `Navigator.pop(ctx)` and then `onConfirmed()` synchronously): `popUntil` must skip the popping dialog entry and pop only Settings. Flutter's `pop()` flushes the history synchronously, so the dialog entry is no longer "present". The Task 1 main test asserts `canPop()` is false afterwards.
4. **Order of pop and profile update**: `widget.onProfileUpdated` must still run after the pop. The State stays mounted until the route's exit animation ends, so a synchronous call right after `popUntil` is safe. No `await` may come between them. The Task 1 main test asserts the emitted profile.
5. **E2E timing**: the Settings route animates out for about 300 ms after the confirm tap, so `find.byType(SettingsScreen)` can still match for a few frames. The un-skipped SET-05 must wait with `pumpUntilGone` before it asserts `findsNothing` (Task 2).

---

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `app/lib/screens/settings_screen.dart` | Modify `_logout` (lines 96-98) | Pop to the root route, then clear the profile |
| `app/test/widgets/screens/settings_logout_navigation_test.dart` | Create | Regression tests with a fake `AppShell` host that swaps `home` like `main.dart` |
| `app/integration_test/suite_a_test.dart` | Modify lines 482-496 | Un-skip SET-05 (settings path) |
| `docs/testing/e2e-suites.md` | Modify line 168 | SET-05 (settings) status `skipped → #496` → `run` |
| `docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md` | Modify line 68 | D-2: describe pop-to-root instead of `pushAndRemoveUntil` |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Modify row 15 (line 39), V-Spec cell | Record the #496 fix |

**Conflicts with open PRs (checked 2026-12-17):**
- PR #535 (#495) edits `suite_a_test.dart` at about lines 214-268 (PRF-01/02) and `e2e-suites.md` at lines 157-164. Our hunks are at 482-496 and 168, so they do not overlap and should merge cleanly.
- PR #534 (#469) edits `main_container.dart`, `user_profile.dart`, goldens and `index.md` rows 1-2 (lines 25-26). PR #536 (#510) edits `index.md` row 17 (line 41). Our row 15 is line 39, and line 40 stays unchanged between us and #536. If a rebase still conflicts on `index.md`, keep both edits.
- This plan does not touch `main_container.dart`, goldens, a11y files or DD numbers.

---

### Task 1: Settings logout pops to the root route (TDD)

**Files:**
- Create: `app/test/widgets/screens/settings_logout_navigation_test.dart`
- Modify: `app/lib/screens/settings_screen.dart:96-98`

**Interfaces:**
- Consumes: `SettingsScreen` constructor (required `userProfile`, `allergens`, `onProfileUpdated`, `currentNavIndex`, `onNavIndexChanged`). `TestFixtures.sampleProfile` (`hasCompletedOnboarding: true`, allergens `{'1','2'}`) and `TestFixtures.sampleAllergens` from `app/test/helpers/test_fixtures.dart`. `showLogoutDialog` (`app/lib/utils/app_dialogs.dart`) stays as is.
- Produces: `_SettingsScreenState._logout()` (private, `void`). It pops to the first route, then calls `widget.onProfileUpdated(const UserProfile())`. No public API changes.

- [ ] **Step 1: Write the failing test file**

Create `<repo>/app/test/widgets/screens/settings_logout_navigation_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/settings_screen.dart';
import '../../helpers/test_fixtures.dart';

const _onboardingKey = Key('fake-onboarding');
const _openSettingsKey = Key('open-settings');

/// Stands in for `AppShell` (main.dart): the home route swaps between
/// onboarding and the main shell on `hasCompletedOnboarding`, and Settings is
/// pushed above it as a bare MaterialPageRoute, like MainContainer's drawer
/// "פרופיל" row does.
class _FakeAppShell extends StatefulWidget {
  const _FakeAppShell({required this.onProfileUpdated});

  final ValueChanged<UserProfile> onProfileUpdated;

  @override
  State<_FakeAppShell> createState() => _FakeAppShellState();
}

class _FakeAppShellState extends State<_FakeAppShell> {
  UserProfile _profile = TestFixtures.sampleProfile;

  void _update(UserProfile profile) {
    setState(() => _profile = profile);
    widget.onProfileUpdated(profile);
  }

  @override
  Widget build(BuildContext context) {
    if (!_profile.hasCompletedOnboarding) {
      return const Scaffold(key: _onboardingKey, body: SizedBox.expand());
    }
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          key: _openSettingsKey,
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SettingsScreen(
                userProfile: _profile,
                allergens: TestFixtures.sampleAllergens,
                onProfileUpdated: _update,
                currentNavIndex: 0,
                onNavIndexChanged: (_) {},
              ),
            ),
          ),
          child: const Text('פרופיל'),
        ),
      ),
    );
  }
}

Future<void> _usePhoneSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

/// Taps "התנתק מהחשבון" and waits for the D-2 dialog.
Future<void> _openLogoutDialog(WidgetTester tester) async {
  await tester.ensureVisible(find.text('התנתק מהחשבון'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('התנתק מהחשבון'));
  await tester.pumpAndSettle();
  expect(find.text('התנתק מהחשבון?'), findsOneWidget);
}

void main() {
  group('Settings logout navigation (D-2, settings-profile §5.6, #496)', () {
    testWidgets(
        'confirming logout pops Settings and leaves onboarding as the only '
        'route (#496)', (tester) async {
      await _usePhoneSurface(tester);
      UserProfile? emitted;
      await tester.pumpWidget(
        MaterialApp(home: _FakeAppShell(onProfileUpdated: (p) => emitted = p)),
      );
      await tester.tap(find.byKey(_openSettingsKey));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      await _openLogoutDialog(tester);
      await tester.tap(find.widgetWithText(TextButton, 'התנתק'));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byKey(_onboardingKey).hitTestable(), findsOneWidget);
      expect(
        tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
        isFalse,
      );
      expect(emitted, isNotNull);
      expect(emitted!.hasCompletedOnboarding, isFalse);
      expect(emitted!.selectedAllergenIds, isEmpty);
      expect(emitted!.displayName, isNull);
    });

    testWidgets('cancelling the logout dialog keeps Settings and the profile',
        (tester) async {
      await _usePhoneSurface(tester);
      UserProfile? emitted;
      await tester.pumpWidget(
        MaterialApp(home: _FakeAppShell(onProfileUpdated: (p) => emitted = p)),
      );
      await tester.tap(find.byKey(_openSettingsKey));
      await tester.pumpAndSettle();

      await _openLogoutDialog(tester);
      await tester.tap(find.widgetWithText(TextButton, 'ביטול'));
      await tester.pumpAndSettle();

      expect(find.text('התנתק מהחשבון?'), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byKey(_onboardingKey), findsNothing);
      expect(emitted, isNull);
    });

    testWidgets('logout from a root-mounted Settings still clears the profile',
        (tester) async {
      await _usePhoneSurface(tester);
      UserProfile? emitted;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(
            userProfile: TestFixtures.sampleProfile,
            allergens: TestFixtures.sampleAllergens,
            onProfileUpdated: (p) => emitted = p,
            currentNavIndex: 0,
            onNavIndexChanged: (_) {},
          ),
        ),
      );

      await _openLogoutDialog(tester);
      await tester.tap(find.widgetWithText(TextButton, 'התנתק'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      // Nothing to pop: Settings is the root route.
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(emitted, isNotNull);
      expect(emitted!.hasCompletedOnboarding, isFalse);
    });
  });
}
```

This file was dry-run at planning time against `master`. Without the fix, test 1 fails at the `SettingsScreen` `findsNothing` line and tests 2-3 pass. With the Step 3 fix, all 3 pass. `pumpAndSettle` is safe here because Settings has no repeating animation. The "never `pumpAndSettle`" rule applies only to `search_scan_screen_test.dart` and `MainContainer` hosts.

- [ ] **Step 2: Run the new test and confirm it fails for the right reason**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/settings_logout_navigation_test.dart`
Expected: the first test FAILS at `expect(find.byType(SettingsScreen), findsNothing)` with "Found 1 widget". This is the stale route from the bug. The other two tests PASS.

- [ ] **Step 3: Fix `_logout` in `app/lib/screens/settings_screen.dart` (lines 96-98)**

Replace the method with:

```dart
  /// D-2 confirm (settings-profile §5.6). Settings is a route pushed above the
  /// root route, whose `AppShell` home swaps to `OnboardingScreen` once the
  /// cleared profile lands. Pop back to that root first so onboarding is the
  /// only screen left (#496). Pushing a new onboarding with
  /// `pushAndRemoveUntil` would also remove `AppShell` and orphan its profile
  /// callback. A no-op when Settings is itself the root route.
  void _logout() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    widget.onProfileUpdated(const UserProfile());
  }
```

No `await` between the two calls (see Review Focus 3 and 4). No new imports are needed.

- [ ] **Step 4: Run the new test and confirm all three pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/settings_logout_navigation_test.dart`
Expected: `All tests passed!` (3 tests).

- [ ] **Step 5: Run the neighbouring Settings and dialog tests**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/settings_screen_test.dart test/utils/app_dialogs_test.dart`
Expected: `All tests passed!`

- [ ] **Step 6: Commit**

`git -C <repo> add app/lib/screens/settings_screen.dart app/test/widgets/screens/settings_logout_navigation_test.dart`

`git -C <repo> commit -m "fix(settings): logout pops to the root route so onboarding is the only screen (#496)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 2: Un-skip E2E SET-05 (settings) and align the docs

**Files:**
- Modify: `app/integration_test/suite_a_test.dart:482-496`
- Modify: `docs/testing/e2e-suites.md:168`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md:68`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md:39` (row 15, V-Spec cell)

**Interfaces:**
- Consumes: the Task 1 behaviour. Existing E2E helpers already imported in `suite_a_test.dart`: `pumpUntilFound`, `pumpUntilGone` (`support/harness/e2e_waits.dart`), `OnboardingPage(tester).title`, `SettingsPage`, `LogoutDialog.confirm`, `SuiteAShots.set05SettingsOnboarding`.
- Produces: nothing other tasks use.

- [ ] **Step 1: Un-skip the SET-05 settings case**

In `<repo>/app/integration_test/suite_a_test.dart`, change the block at lines 482-496:
- Delete the comment line `    // Skipped: spec divergence, see #496.`
- In the `testWidgets(` call, delete `skip: true,` so the line reads `        'SET-05 settings logout confirms, then returns to onboarding (D-2)',` followed by `(tester) async {` (keep `dart format` style; the closure may go on the title line).
- Replace the comment `// D-2: confirm navigates to onboarding with pushAndRemoveUntil.` and the `expect` below it with:

```dart
      // D-2: no Settings route is left above onboarding (#496). Wait out the
      // route's exit transition before asserting it is gone.
      await pumpUntilGone(tester, find.byType(SettingsScreen));
      expect(find.byType(SettingsScreen), findsNothing);
```

Keep the `pumpUntilFound(... OnboardingPage(tester).title.hitTestable())` line before it and the `takeShot(...)` line after it.

- [ ] **Step 2: Analyze the integration suites (they are NOT run locally)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze integration_test`
Expected: `No issues found!`

- [ ] **Step 3: Update the suite table**

In `<repo>/docs/testing/e2e-suites.md` line 168, replace the row with:

```
| SET-05 (settings) | `peanutMilk` | Confirm from Settings lands on onboarding with no Settings route left (D-2) | run |
```

- [ ] **Step 4: Update spec D-2's navigation wording**

In `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md` line 68, replace the ending `and navigates to `OnboardingScreen` via `Navigator.pushAndRemoveUntil`.` with:

```
and leaves `OnboardingScreen` as the only screen, with no drawer or Settings route left in the stack. `OnboardingScreen` is `AppShell`'s `home` once the profile is cleared, so a caller on a pushed route (Settings) pops back to the root route (`popUntil(route.isFirst)`) instead of pushing a second onboarding with `pushAndRemoveUntil`, which would also remove `AppShell` (#496).
```

- [ ] **Step 5: Record the fix in the tracker**

In `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/index.md` row 15 (`settings-profile`), the V-Spec cell ends with `guarded by a new dark-theme render test)` right before ` | ⚠ (V-Art 2026-07-01, #375`. That string is unique in the file. Insert this text before that closing `)`:

```
; #496 the §5.6 / D-2 logout confirm now pops Settings back to the root route before clearing the profile, so onboarding is the only screen left (Settings is pushed above `AppShell`); guarded by `settings_logout_navigation_test.dart` and the un-skipped E2E SET-05 settings case
```

Do not touch any other row (rows 1-2 and 17 belong to open PRs #534 and #536).

- [ ] **Step 6: Commit**

`git -C <repo> add app/integration_test/suite_a_test.dart docs/testing/e2e-suites.md docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md`

`git -C <repo> commit -m "test(e2e): un-skip SET-05 settings logout; D-2 spec describes pop-to-root (#496)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 3: Full verification, drift check, PR, hand-off

**Files:** none changed (verification and GitHub only).

- [ ] **Step 1: Install dependencies**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`
Expected: exit 0.

- [ ] **Step 2: Analyze lib and test**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`
Expected: `No issues found!` (0 issues; CI fails on warnings).

- [ ] **Step 3: Analyze integration_test**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze integration_test`
Expected: `No issues found!`

- [ ] **Step 4: Full non-golden test run**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`
Expected: `All tests passed!` Record the pass count for the PR body. Goldens are not run: nothing renders differently.

- [ ] **Step 5: No absolute local paths in docs**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 6: Drift check**

Run: `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`.
Expected: exactly three commits, all ours (plan, Task 1 fix, Task 2 E2E/docs). If any other commit appears → STOP and report `STOPPED foreign commits on branch`. Do not push.

- [ ] **Step 7: Push**

Run: `git -C <repo> push -u origin agent/issue-496-settings-logout-route`

- [ ] **Step 8: Open the PR**

Write the body to a temp file outside the repo (for example the session scratchpad), then run:
`gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-496-settings-logout-route --title "[fix] Settings logout leaves no Settings route above onboarding (#496)" --body-file <tmp>/pr-496.md`

The body must contain:
- `Closes #496`
- **Change:** `SettingsScreen._logout` now calls `Navigator.of(context).popUntil((route) => route.isFirst)` and then clears the profile. Settings was a pushed route left on top of `AppShell`'s new `OnboardingScreen`. Explain why this is used instead of a literal `pushAndRemoveUntil` (that would remove `AppShell` itself) and that the fix in `SettingsScreen` also covers the avatar → Settings entry from PR #534.
- **Tests:** new `app/test/widgets/screens/settings_logout_navigation_test.dart` (confirm pops to a single onboarding route, cancel keeps Settings, root-mounted Settings still clears). E2E SET-05 (settings) is un-skipped in `suite_a_test.dart`.
- **Docs:** `_dialogs.md` D-2 wording, `index.md` row 15, `docs/testing/e2e-suites.md` SET-05 row.
- **Verification:** `flutter analyze lib test`: 0 issues. `flutter analyze integration_test`: 0 issues. `flutter test --exclude-tags golden`: all passed (N tests). Integration suites were **not run locally** (shared local Supabase stack). CI and the nightly E2E run will cover SET-05. Goldens not affected.
- Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- No bare `@name` anywhere.

- [ ] **Step 9: Comment on the issue and release the claim**

Run: `gh issue comment 496 --repo Maortz/allergy-detector --body "Fix opened in <PR URL>: Settings logout now pops to the root route before clearing the profile, so onboarding is the only screen left; E2E SET-05 (settings) un-skipped."`

Run: `gh issue edit 496 --repo Maortz/allergy-detector --remove-label agent-in-progress`

- [ ] **Step 10: Leave the repo on master**

Run: `git -C <repo> checkout master`
Expected: clean apart from the untracked `.claude/jobs/`.
