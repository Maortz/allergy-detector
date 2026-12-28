# Refresh the Admin Flag When the Signed-In Account Changes (#673) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

> **Pipeline execution agent:** execute inline, task by task, in order; do not spawn sub-agents. `<repo>` stands for the repository root (your checkout). Substitute your real path when you run a command, but never write it into anything committed or published (code, docs, commit messages, PR body, issue comments). Run ONE shell command per tool call: no `&&`, `;` or `|` chaining. Flutter/Dart commands run as `env -C <repo>/app flutter ...` (never `cd app`). The branch `agent/issue-673-admin-flag-refresh` already exists and holds this plan as its first commit (A3 done); execution starts at Task 1. Commit footer for every commit: `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`.

**Goal:** When the user signs in to or out of an account while the app runs, `AppShell` re-runs the server admin check and the admin UI (drawer, Settings' "נהל מותגים" row) follows at once, without a restart.

**Architecture:** A pure stream helper `accountSwitches(AccountAuth)` turns the noisy `AccountAuth.accountChanges` (every auth event, token refreshes, gotrue's replay of the current state, refresh errors) into one event per change of the registered account (`registeredEmail` compared with the value at listen time). `AppShell` takes an injectable `AccountAuth? account` (default `AuthService(Supabase.instance.client)`, guarded like `MainContainer._defaultAccount`), hands it to `MainContainer`, and on each switch closes the admin gate at once, bumps the existing `_adminCheckGeneration` (so an answer for the previous account is dropped) and re-runs `_checkAdmin()`. `MainContainer` republishes `userProfile.isAdmin` in a `ValueNotifier<bool>` (same pattern as `_liveAllergens`, #692) so the already-pushed Settings route gets the live flag through a new `SettingsScreen.isAdmin` override.

**Tech Stack:** Flutter 3.47.7 / Dart 3.13, `supabase_flutter` (gotrue `onAuthStateChange`), `flutter_test`, existing `FakeAccountAuth` test helper.

**Spec:** GitHub issue #673 (`gh issue view 673 --repo Maortz/allergy-detector --json title,body`), `docs/superpowers/specs/2026-05-19-stitch-screens/sign-in.md` §6 and §8, `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md` §4.3.

## Global Constraints

- The server stays the only authority for admin: the flag comes only from `ProfileService.fetchIsAdmin` through `ProfileService.resolveAdminGate` (any failure → not admin, #504). Never read or write it from SharedPreferences (#47).
- The gate defaults closed: on every account switch it closes first, then opens only if the new check answers `true`.
- A check answer for an earlier account must never apply after a later switch (reuse `_adminCheckGeneration`).
- Token refreshes and gotrue's replay of the current state on listen must not re-run the check (same `registeredEmail` → no switch).
- Errors on `accountChanges` (a failed token refresh) are not switches and must not surface as uncaught errors.
- Stream subscriptions are cancelled in `dispose`; `ValueNotifier`s are disposed.
- No new UI text, no colour/size literals, no layout change: goldens must stay byte-identical.
- Hebrew RTL-first app; tests never `pumpAndSettle` anything that mounts `MainContainer` (the Scan laser repeats forever) — use the `_frames` helper.
- Do NOT add members to the `AccountAuth` interface and do NOT write any new class that `implements AccountAuth`: open PR #728 adds `deleteAccount()` to it, and any extra implementer would stop compiling once #728 merges. Use `FakeAccountAuth` only.

## Review Focus

1. **Quick sign-in then sign-out** (check for the admin still in flight when the sign-out lands): the late `true` must be dropped → covered by Task 3 test "an answer for the previous account is dropped after a quick sign-out".
2. **Signed-out admin while the check is slow or offline**: the admin UI must disappear immediately, not when the network answers → Task 3 test "signing out of an admin account closes the gate at once".
3. **Hourly token refresh / replayed current state**: must not spam `profiles` reads or flicker the admin drawer → Task 1 test "a token refresh with the same account emits nothing" + Task 3 test "a token refresh does not re-run the check".
4. **A failed token refresh puts an error on the auth stream**: must not crash or count as a sign-out → Task 1 test "an error is dropped and later switches still arrive" + Task 3 test "an auth stream error is not a switch".
5. **Settings open during the sign-in/sign-out** (Settings is a route pushed once, its `userProfile` is frozen): the "נהל מותגים" row must follow → Task 4 test "Settings' admin row follows a sign-in and a sign-out made there".

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `app/lib/services/account_switches.dart` | Create | `accountSwitches(AccountAuth)`: one event per change of the registered account |
| `app/test/unit/services/account_switches_test.dart` | Create | Unit tests for the helper |
| `app/test/helpers/fake_account_auth.dart` | Modify (append at the end of the class only) | `emitRefresh()`, `emitError()`, `hasListeners` |
| `app/lib/main.dart` | Modify | `AppShell.account`, switch subscription, gate close + re-check, hand account to `MainContainer` |
| `app/test/widgets/screens/app_shell_admin_refresh_test.dart` | Create | AppShell + MainContainer + Settings widget tests |
| `app/lib/screens/settings_screen.dart` | Modify | `bool? isAdmin` override for the admin row |
| `app/test/widgets/screens/settings_screen_test.dart` | Modify | Override tests |
| `app/lib/screens/main_container.dart` | Modify | `_liveIsAdmin` notifier feeding the pushed Settings route |
| `docs/superpowers/specs/2026-05-19-stitch-screens/sign-in.md` | Modify | §6 admin-flag bullet, drop the §8 "restart" open question |
| `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md` | Modify | §4.3 one sentence (there is no "restart" note to drop in this file; the issue's mention of one is stale) |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Modify | Rows 15, 21, 24 only |

---

### Task 1: `accountSwitches` stream helper (+ fake hooks)

**Files:**
- Create: `app/lib/services/account_switches.dart`
- Modify: `app/test/helpers/fake_account_auth.dart` (insert after the closing `}` of `signInAs`, before the class's closing `}`)
- Test: `app/test/unit/services/account_switches_test.dart`

**Interfaces:**
- Consumes: `AccountAuth.registeredEmail`, `AccountAuth.accountChanges` (`app/lib/services/account_auth.dart`).
- Produces: `Stream<void> accountSwitches(AccountAuth account)` in `package:app/services/account_switches.dart`. `FakeAccountAuth.emitRefresh()`, `FakeAccountAuth.emitError(Object error)`, `bool get FakeAccountAuth.hasListeners`.

- [ ] **Step 1: Add the fake hooks.** Append to `FakeAccountAuth`, after `signInAs` (keep it at the very end of the class: PR #728 inserts `deleteAccount` between `signOut` and `signInAs`, so this placement merges cleanly):

```dart
  /// Notifies listeners without changing the account, as a token refresh
  /// does (#673).
  void emitRefresh() => _changes.add(null);

  /// Puts [error] on [accountChanges], as a failed token refresh does (#673).
  void emitError(Object error) => _changes.addError(error);

  /// Whether anything still listens to [accountChanges] (#673).
  bool get hasListeners => _changes.hasListener;
```

- [ ] **Step 2: Write the failing tests** in `app/test/unit/services/account_switches_test.dart`:

```dart
import 'dart:async';

import 'package:app/services/account_switches.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_account_auth.dart';

void main() {
  group('accountSwitches (#673)', () {
    late FakeAccountAuth account;
    late int switches;
    late StreamSubscription<void> subscription;

    void listen() {
      switches = 0;
      subscription = accountSwitches(account).listen((_) => switches++);
      addTearDown(subscription.cancel);
    }

    setUp(() => account = FakeAccountAuth());

    test('a sign-in and a sign-out each emit once', () async {
      listen();
      account.signInAs('dana@example.com');
      await pumpEventQueue();
      expect(switches, 1);
      await account.signOut();
      await pumpEventQueue();
      expect(switches, 2);
    });

    test('a token refresh with the same account emits nothing', () async {
      account = FakeAccountAuth(registeredEmail: 'dana@example.com');
      listen();
      account.emitRefresh();
      account.signInAs('dana@example.com');
      await pumpEventQueue();
      expect(switches, 0);
    });

    test('the account at listen time is the baseline', () async {
      final stream = accountSwitches(account);
      account.signInAs('dana@example.com');
      await pumpEventQueue();
      switches = 0;
      subscription = stream.listen((_) => switches++);
      addTearDown(subscription.cancel);
      account.emitRefresh();
      await pumpEventQueue();
      expect(switches, 0);
    });

    test('an error is dropped and later switches still arrive', () async {
      final errors = <Object>[];
      switches = 0;
      subscription = accountSwitches(account)
          .listen((_) => switches++, onError: errors.add);
      addTearDown(subscription.cancel);
      account.emitError(Exception('refresh failed'));
      account.signInAs('dana@example.com');
      await pumpEventQueue();
      expect(errors, isEmpty);
      expect(switches, 1);
    });

    test('cancelling stops listening to the account', () async {
      listen();
      expect(account.hasListeners, isTrue);
      await subscription.cancel();
      expect(account.hasListeners, isFalse);
    });
  });
}
```

- [ ] **Step 3: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/services/account_switches_test.dart`
Expected: FAIL — compile error, `account_switches.dart` does not exist.

- [ ] **Step 4: Implement `Stream<void> accountSwitches(AccountAuth account)`** in `app/lib/services/account_switches.dart`. Use `Stream<void>.multi` so every listener gets its own baseline read at listen time and cancelling it cancels the source synchronously (do not use `async*`: its cancellation while suspended in `await for` is not synchronous, and Task 3's dispose test checks `hasListeners` right after dispose):

```dart
import 'dart:async';

import 'account_auth.dart';

/// One event per change of the signed-in account (#673): a sign-in, a
/// sign-out or an account deletion.
///
/// [AccountAuth.accountChanges] fires on every auth event, including token
/// refreshes and (for gotrue) a replay of the current state to each new
/// listener. Those keep the same [AccountAuth.registeredEmail] and are
/// dropped. Errors on it (a failed token refresh) are not switches and are
/// dropped too. Each listener compares against the account at the time it
/// started listening.
Stream<void> accountSwitches(AccountAuth account) =>
    Stream<void>.multi((controller) {
      var last = account.registeredEmail;
      final subscription = account.accountChanges.listen(
        (_) {
          final current = account.registeredEmail;
          if (current == last) return;
          last = current;
          controller.add(null);
        },
        onError: (Object _) {},
        onDone: controller.close,
      );
      controller.onCancel = subscription.cancel;
    });
```

- [ ] **Step 5: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/account_switches_test.dart`
Expected: PASS (5 tests).

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/services/account_switches.dart app/test/unit/services/account_switches_test.dart app/test/helpers/fake_account_auth.dart
git -C <repo> commit -m "feat(auth): a stream of signed-in account switches (#673)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: `SettingsScreen.isAdmin` override

**Files:**
- Modify: `app/lib/screens/settings_screen.dart` (field + constructor next to `account`; the `if (widget.userProfile.isAdmin) ...[` line in `_buildNavMenu`)
- Test: `app/test/widgets/screens/settings_screen_test.dart`

**Interfaces:**
- Produces: `SettingsScreen({..., bool? isAdmin})`, field `final bool? isAdmin;`. Null → `userProfile.isAdmin` (all existing callers and goldens unchanged).

- [ ] **Step 1: Write the failing tests.** In `settings_screen_test.dart`, add a `bool? isAdmin,` parameter to `createWidgetUnderTest` and pass `isAdmin: isAdmin,` to `SettingsScreen`. Add after the test `'shows the admin "נהל מותגים" row for admin users (ST8)'`:

```dart
    testWidgets('isAdmin true shows the row for a profile opened as non-admin (#673)', (
      tester,
    ) async {
      testProfile = testProfile.copyWith(isAdmin: false);
      await tester.pumpWidget(createWidgetUnderTest(isAdmin: true));

      expect(find.text('נהל מותגים'), findsOneWidget);
    });

    testWidgets('isAdmin false hides the row for a profile opened as admin (#673)', (
      tester,
    ) async {
      testProfile = testProfile.copyWith(isAdmin: true);
      await tester.pumpWidget(createWidgetUnderTest(isAdmin: false));

      expect(find.text('נהל מותגים'), findsNothing);
    });
```

- [ ] **Step 2: Run to verify they fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/settings_screen_test.dart`
Expected: FAIL — compile error, no named parameter `isAdmin`.

- [ ] **Step 3: Implement.** Add after the `account` field:

```dart
  /// The live admin flag (#673). Settings is a route pushed once, so
  /// [userProfile] holds the flag from when it opened; `MainContainer` passes
  /// the current one so the "נהל מותגים" row follows a sign-in or sign-out
  /// made while Settings is open. Null → [UserProfile.isAdmin].
  final bool? isAdmin;
```

Add `this.isAdmin,` after `this.account,` in the constructor. In `_buildNavMenu` replace `if (widget.userProfile.isAdmin) ...[` with `if (widget.isAdmin ?? widget.userProfile.isAdmin) ...[`. Touch nothing else in this file (PR #728 edits other parts of it).

- [ ] **Step 4: Run to verify they pass**

Run: `env -C <repo>/app flutter test test/widgets/screens/settings_screen_test.dart`
Expected: PASS (all tests in the file).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/screens/settings_screen.dart app/test/widgets/screens/settings_screen_test.dart
git -C <repo> commit -m "feat(settings): the admin row can follow a live admin flag (#673)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 3: AppShell re-checks the admin flag on each account switch

**Files:**
- Modify: `app/lib/main.dart` (`AppShell` widget + `_AppShellState`)
- Test: `app/test/widgets/screens/app_shell_admin_refresh_test.dart` (create)

**Interfaces:**
- Consumes: `accountSwitches` (Task 1), `FakeAccountAuth.emitRefresh/emitError/hasListeners` (Task 1).
- Produces: `AppShell({..., AccountAuth? account})`, field `final AccountAuth? account;`. `AppShell` passes its resolved account to `MainContainer(account: ...)`.

- [ ] **Step 1: Write the failing tests** in `app/test/widgets/screens/app_shell_admin_refresh_test.dart`:

```dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/prefs_keys.dart';
import 'package:app/main.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/admin_navigation_drawer.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/main_container.dart';
import '../../helpers/fake_account_auth.dart';
import '../../helpers/test_fixtures.dart';

const _adminEmail = 'admin@example.com';

// Never pumpAndSettle: MainContainer's Scan tab laser repeats forever.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The server side of the admin check: only [_adminEmail] is an admin. The
/// account is read when the check starts, as `fetchIsAdmin` reads the
/// current user before its request.
class _AdminServer {
  _AdminServer(this.account);

  final FakeAccountAuth account;
  int calls = 0;

  /// When set, checks wait for it before answering.
  Completer<void>? gate;

  Future<bool> check() async {
    calls++;
    final email = account.registeredEmail;
    final pending = gate;
    if (pending != null) await pending.future;
    return email == _adminEmail;
  }
}

Future<void> _pumpShell(
    WidgetTester tester, FakeAccountAuth account, _AdminServer server) async {
  SharedPreferences.setMockInitialValues({
    PrefsKeys.selectedAllergenIds: ['1', '2'],
    PrefsKeys.hasCompletedOnboarding: true,
    PrefsKeys.allergenCatalog: jsonEncode(
        TestFixtures.sampleAllergens.map((a) => a.toJson()).toList()),
  });
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    home: AppShell(
      onThemeModeChanged: (_) {},
      fetchAllergens: () => Completer<List<Allergen>>().future,
      fetchIsAdmin: server.check,
      account: account,
    ),
  ));
  await _frames(tester);
}

UserProfile _shellProfile(WidgetTester tester) =>
    tester.widget<MainContainer>(find.byType(MainContainer)).userProfile;

Future<void> _openDrawer(WidgetTester tester) async {
  tester.firstState<ScaffoldState>(find.byType(Scaffold)).openDrawer();
  await _frames(tester);
}

void main() {
  group('admin flag follows the account (#673)', () {
    testWidgets('signing in to an admin account opens the admin UI without a restart',
        (tester) async {
      final account = FakeAccountAuth();
      final server = _AdminServer(account);
      await _pumpShell(tester, account, server);
      expect(_shellProfile(tester).isAdmin, isFalse);
      expect(server.calls, 1);

      account.signInAs(_adminEmail);
      await _frames(tester);

      expect(server.calls, 2);
      expect(_shellProfile(tester).isAdmin, isTrue);
      await _openDrawer(tester);
      expect(find.byType(AdminNavigationDrawer), findsOneWidget);
    });

    testWidgets('signing out of an admin account closes the gate at once',
        (tester) async {
      final account = FakeAccountAuth(registeredEmail: _adminEmail);
      final server = _AdminServer(account);
      await _pumpShell(tester, account, server);
      expect(_shellProfile(tester).isAdmin, isTrue);

      final gate = server.gate = Completer<void>();
      await account.signOut();
      await _frames(tester);

      // The new check has not answered, yet the admin UI is already gone.
      expect(server.calls, 2);
      expect(_shellProfile(tester).isAdmin, isFalse);
      await _openDrawer(tester);
      expect(find.byType(DrawerUserScreen), findsOneWidget);
      expect(find.byType(AdminNavigationDrawer), findsNothing);

      gate.complete();
      await _frames(tester);
      expect(_shellProfile(tester).isAdmin, isFalse);
    });

    testWidgets('an answer for the previous account is dropped after a quick sign-out',
        (tester) async {
      final account = FakeAccountAuth();
      final server = _AdminServer(account);
      await _pumpShell(tester, account, server);

      final gate = server.gate = Completer<void>();
      account.signInAs(_adminEmail);
      await _frames(tester);
      await account.signOut();
      await _frames(tester);
      gate.complete();
      await _frames(tester);

      expect(server.calls, 3);
      expect(_shellProfile(tester).isAdmin, isFalse);
    });

    testWidgets('a token refresh does not re-run the check', (tester) async {
      final account = FakeAccountAuth(registeredEmail: _adminEmail);
      final server = _AdminServer(account);
      await _pumpShell(tester, account, server);

      account.emitRefresh();
      account.signInAs(_adminEmail);
      await _frames(tester);

      expect(server.calls, 1);
      expect(_shellProfile(tester).isAdmin, isTrue);
    });

    testWidgets('an auth stream error is not a switch', (tester) async {
      final account = FakeAccountAuth(registeredEmail: _adminEmail);
      final server = _AdminServer(account);
      await _pumpShell(tester, account, server);

      account.emitError(Exception('refresh failed'));
      await _frames(tester);

      expect(tester.takeException(), isNull);
      expect(server.calls, 1);
      expect(_shellProfile(tester).isAdmin, isTrue);
    });

    testWidgets('the shell hands its account to MainContainer', (tester) async {
      final account = FakeAccountAuth();
      await _pumpShell(tester, account, _AdminServer(account));
      expect(
        tester.widget<MainContainer>(find.byType(MainContainer)).account,
        same(account),
      );
    });

    testWidgets('disposing the shell stops listening to the account',
        (tester) async {
      final account = FakeAccountAuth();
      final server = _AdminServer(account);
      await _pumpShell(tester, account, server);
      expect(account.hasListeners, isTrue);

      await tester.pumpWidget(const SizedBox());
      expect(account.hasListeners, isFalse);

      account.signInAs(_adminEmail);
      await tester.pump();
      expect(server.calls, 1);
    });
  });
}
```

Note for `hasListeners`: `MainContainer` itself does not subscribe to `accountChanges` (only `SettingsScreen` does, and it is not open in these tests), so after Task 3 the only listener is the shell.

- [ ] **Step 2: Run to verify they fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/app_shell_admin_refresh_test.dart`
Expected: FAIL — compile error, `AppShell` has no named parameter `account`.

- [ ] **Step 3: Implement in `app/lib/main.dart`.**

Imports: add `import 'services/account_auth.dart';` and `import 'services/account_switches.dart';` (`auth_service.dart` is already imported).

`AppShell`: add after `fetchIsAdmin`:

```dart
  /// The account whose sign-ins and sign-outs re-run the admin check (#673);
  /// also handed to [MainContainer] for Settings and every logout. Injected
  /// for tests; null uses [AuthService] on the Supabase client, or none when
  /// Supabase is not initialised (widget tests).
  final AccountAuth? account;
```

and `this.account,` in the constructor.

`_AppShellState`:
- `late final AccountAuth? _account = widget.account ?? _defaultAccount();` plus `static AccountAuth? _defaultAccount()` wrapping `AuthService(Supabase.instance.client)` in `try { ... } catch (_) { return null; }` (same as `MainContainerState._defaultAccount`; `Supabase.instance` asserts when uninitialised).
- `StreamSubscription<void>? _accountSwitches;` with a doc comment ("Re-runs the admin check on each account switch (#673).").
- In `_start()`, right after the `setState` that ends `_isReadingProfile` and before `unawaited(_catalog.refresh());`, call `_listenForAccountSwitches();`. (Subscribing here, not in `initState`, means a switch before the first screen is already covered by the startup `_checkAdmin()` that follows, and a shell disposed during `_start` never subscribes.)
- `dispose()`: add `unawaited(_accountSwitches?.cancel());` first.
- New methods:

```dart
  /// Re-checks the admin flag each time the signed-in account changes
  /// (#673): a sign-in, a sign-out or an account deletion.
  void _listenForAccountSwitches() {
    final account = _account;
    if (account == null) return;
    _accountSwitches =
        accountSwitches(account).listen((_) => _onAccountSwitched());
  }

  /// Closes the gate at once, so a signed-out admin never keeps the admin
  /// UI while the new check runs, drops any answer still in flight for the
  /// previous account, then asks the server again.
  void _onAccountSwitched() {
    if (!mounted) return;
    _adminCheckGeneration++;
    setState(() {
      _isAdmin = false;
      _profile = _profile.copyWith(isAdmin: false);
    });
    unawaited(_checkAdmin());
  }
```

- Update the `_adminCheckGeneration` doc to: "Bumped on every logout and every account switch (#673) so an admin answer that was in flight for the previous profile or account is dropped (#695)."
- `build()`: pass `account: _account,` to `MainContainer(...)`.

`_checkAdmin()` and `_onProfileUpdated()` stay as they are.

- [ ] **Step 4: Run to verify they pass**

Run: `env -C <repo>/app flutter test test/widgets/screens/app_shell_admin_refresh_test.dart`
Expected: PASS (7 tests).

- [ ] **Step 5: Run the existing shell tests (regression)**

Run: `env -C <repo>/app flutter test test/widgets/screens/app_shell_catalog_test.dart`
Expected: PASS (no account injected → `_defaultAccount()` returns null without Supabase → no subscription; behaviour unchanged).

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/main.dart app/test/widgets/screens/app_shell_admin_refresh_test.dart
git -C <repo> commit -m "fix(auth): re-check the admin flag when the signed-in account changes (#673)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 4: The open Settings route follows the live admin flag

**Files:**
- Modify: `app/lib/screens/main_container.dart` (`initState`, `didUpdateWidget`, `dispose`, the `DrawerDestination.profile` case of `_pushUserDestination`)
- Test: `app/test/widgets/screens/app_shell_admin_refresh_test.dart` (add to the group)

**Interfaces:**
- Consumes: `SettingsScreen.isAdmin` (Task 2), `AppShell.account` (Task 3).
- Produces: nothing public.

- [ ] **Step 1: Write the failing test.** Add imports `import 'package:app/screens/settings_screen.dart';` and `import 'package:app/widgets/brand_app_bar.dart';`, and this test inside the group:

```dart
    testWidgets("Settings' admin row follows a sign-in and a sign-out made there",
        (tester) async {
      final account = FakeAccountAuth();
      final server = _AdminServer(account);
      await _pumpShell(tester, account, server);
      await tester.tap(find.byTooltip(BrandAppBar.profileTooltip));
      await _frames(tester);
      final adminRow = find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.text('נהל מותגים'),
      );
      expect(adminRow, findsNothing);

      account.signInAs(_adminEmail);
      await _frames(tester);
      expect(adminRow, findsOneWidget);

      await account.signOut();
      await _frames(tester);
      expect(adminRow, findsNothing);
    });
```

- [ ] **Step 2: Run to verify it fails**

Run: `env -C <repo>/app flutter test test/widgets/screens/app_shell_admin_refresh_test.dart`
Expected: FAIL — the new test finds no "נהל מותגים" after the sign-in (the pushed Settings still has the profile it opened with).

- [ ] **Step 3: Implement in `MainContainerState`.**
- Field next to `_liveAllergens`:

```dart
  /// [MainContainer.userProfile]'s admin flag, republished for the pushed
  /// Settings route (#673), like [_liveAllergens]: a sign-in or sign-out made
  /// there shows or hides its "נהל מותגים" row without reopening it.
  late final ValueNotifier<bool> _liveIsAdmin;
```

- `initState`: `_liveIsAdmin = ValueNotifier<bool>(widget.userProfile.isAdmin);` right after `_liveAllergens` is created.
- `didUpdateWidget`: after the existing allergens block, add the same post-frame publish for the flag (pushed routes are not below `MainContainer`, so marking them dirty during its build would assert):

```dart
    if (oldWidget.userProfile.isAdmin != widget.userProfile.isAdmin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _liveIsAdmin.value = widget.userProfile.isAdmin;
      });
    }
```

- `dispose`: `_liveIsAdmin.dispose();` next to `_liveAllergens.dispose();`.
- `DrawerDestination.profile` case: replace the `ValueListenableBuilder<List<Allergen>>` with a `ListenableBuilder` on `Listenable.merge([_liveAllergens, _liveIsAdmin])`, whose `builder: (_, _) => SettingsScreen(...)` passes `allergens: _liveAllergens.value` and the new `isAdmin: _liveIsAdmin.value`; every other argument stays exactly as it is (still read at push time). Update the comment above it to: "Every argument but the catalog and the admin flag is read now, so a rebuild of the route keeps the values it was opened with; those two follow [_liveAllergens] (#692) and [_liveIsAdmin] (#673)."

- [ ] **Step 4: Run to verify it passes**

Run: `env -C <repo>/app flutter test test/widgets/screens/app_shell_admin_refresh_test.dart`
Expected: PASS (8 tests).

- [ ] **Step 5: Run the MainContainer/Settings regression tests**

Run: `env -C <repo>/app flutter test test/widgets/screens/main_container_account_test.dart test/widgets/screens/settings_same_visit_edits_test.dart test/widgets/screens/settings_account_test.dart`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/screens/main_container.dart app/test/widgets/screens/app_shell_admin_refresh_test.dart
git -C <repo> commit -m "fix(settings): the admin row follows a sign-in or sign-out made in Settings (#673)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 5: Specs and the status table (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/sign-in.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (rows 15, 21, 24 only)

- [ ] **Step 1: sign-in.md.** In §6, after the "**Sign-out:**" bullet (ends "...(settings-profile.md §5.6)."), add:

```markdown
- **Admin flag:** `AppShell` re-runs `ProfileService.fetchIsAdmin` each time
  the signed-in account changes (`accountSwitches`, #673): a sign-in, a
  sign-out or an account deletion. The admin UI (drawer, Settings' "נהל
  מותגים" row) closes at once and opens again only when the check answers
  admin; an answer for an earlier account is dropped. Token refreshes do not
  re-run it. Server checks are unchanged (#504).
```

In §8, delete the three-line bullet starting "- The admin flag is read at startup only" (through "#504)."). §8 keeps only the Hebrew-copy bullet.

- [ ] **Step 2: settings-profile.md §4.3.** Change the end of the **Admin row** paragraph from "Maintainer decision 2026-12-21 (#478, ST8): keep the\nrow on Settings too." to:

```markdown
Maintainer decision 2026-12-21 (#478, ST8): keep the
row on Settings too. The row follows the signed-in account while Settings is
open: a sign-in or sign-out made here shows or hides it without a restart
(#673).
```

- [ ] **Step 3: index.md** — append a note to the V-Spec cell of three rows; change nothing else.
  - Row 15 (Settings & Profile): replace `covered through the real MainContainer by \`settings_same_visit_edits_test.dart\`) |` with `covered through the real MainContainer by \`settings_same_visit_edits_test.dart\`; #673: the "נהל מותגים" row follows a sign-in or sign-out made while Settings is open (\`SettingsScreen.isAdmin\`, fed live by \`MainContainer\`), covered by \`app_shell_admin_refresh_test.dart\`) |`
  - Row 21 (Admin Navigation Drawer): replace `(§1/§5.1 wording fixed, §7.9)) |` with `(§1/§5.1 wording fixed, §7.9); #673: the gate follows the signed-in account — a sign-in or sign-out re-runs the check (closing the gate at once), no restart needed; covered by \`app_shell_admin_refresh_test.dart\`) |`
  - Row 24 (Sign in): replace ``reached from the Settings account card and from `requireSignIn`) |`` with ``reached from the Settings account card and from `requireSignIn`; #673: a sign-in or sign-out re-runs the admin check, so the admin UI follows the account without a restart (sign-in.md §6)) |``

Each old string occurs exactly once in the file.

- [ ] **Step 4: Check no absolute local path is in docs**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/sign-in.md docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(auth): the admin flag follows the signed-in account (#673)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 6: Full verification

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get` — Expected: "Got dependencies!" (no pubspec change).
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test` — Expected: "No issues found!". Fix any issue (e.g. an unused import) and re-run before moving on.
- [ ] **Step 3:** Run: `env -C <repo>/app flutter test` — Expected: "All tests passed!" (CI's blocking step; goldens are tagged and run separately below). On failure, fix the cause and amend nothing: add a follow-up commit `fix: ... (#673)` with the footer.
- [ ] **Step 4:** Run: `env -C <repo>/app flutter test --tags golden` — Expected: all pass with no image change (no layout/copy changed; `SettingsScreen.isAdmin` is null in every golden). Do NOT run `--update-goldens`; a golden diff means a visual change slipped in: find and revert it.
- [ ] **Step 5:** Run: `git -C <repo> status --short` — Expected: no modified tracked files (an untracked `.claude/jobs/` is not ours; leave it).

---

### Task 7: Drift check, PR, issue (A7–A9)

- [ ] **Step 1 (A7):** Run: `git -C <repo> fetch origin`
- [ ] **Step 2 (A7):** Run: `git -C <repo> log origin/master..HEAD --oneline` — Expected: only this branch's commits (the plan commit plus Tasks 1–5, each subject ending in `(#673)`). Any other commit → comment on issue 673 with the list, release the claim (`gh issue edit 673 --repo Maortz/allergy-detector --remove-label agent-in-progress`), return `STOPPED foreign commits on branch`.
- [ ] **Step 3 (A8):** Run: `git -C <repo> push -u origin agent/issue-673-admin-flag-refresh`
- [ ] **Step 4 (A8):** Write the PR body to a scratch file outside the repo (never committed) with this content, filling the analyze/test lines with the real results from Task 6:

```markdown
Closes #673

## What changed
- `accountSwitches(AccountAuth)` (`app/lib/services/account_switches.dart`): one event per change of the signed-in account; token refreshes, the replayed current state and auth-stream errors are dropped.
- `AppShell` takes an injectable `account` (default `AuthService`), hands it to `MainContainer`, and on every account switch closes the admin gate at once, drops an answer still in flight for the previous account (`_adminCheckGeneration`) and re-runs `ProfileService.fetchIsAdmin`. The startup check is unchanged.
- `MainContainer` republishes the admin flag (`_liveIsAdmin`) to the pushed Settings route; `SettingsScreen.isAdmin` (null → `userProfile.isAdmin`) lets the "נהל מותגים" row follow a sign-in or sign-out made there.
- Docs: sign-in.md §6 admin-flag bullet, §8 "restart" open question removed; settings-profile.md §4.3; index.md rows 15, 21, 24.

Server checks are unchanged (admin screens still re-run `fetchIsAdmin`; RLS `is_admin()`).

## Tests
- `test/unit/services/account_switches_test.dart` (5), `test/widgets/screens/app_shell_admin_refresh_test.dart` (8), 2 new cases in `settings_screen_test.dart`.
- `flutter analyze lib test`: <result>
- `flutter test`: <result>
- `flutter test --tags golden`: <result> (no golden changed)

## Merge notes
- PR #728 (#654) also edits `settings_screen.dart`, `fake_account_auth.dart`, `settings-profile.md` and index.md row 15. The code hunks do not overlap; index.md row 15 will conflict textually (both append to the same V-Spec cell): keep both notes.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

- [ ] **Step 5 (A8):** Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-673-admin-flag-refresh --title "fix(auth): refresh the admin flag when the signed-in account changes (#673)" --body-file <scratch-body-file>` — Expected: the PR URL.
- [ ] **Step 6 (A9):** Run: `gh issue comment 673 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: AppShell re-runs the admin check on every sign-in and sign-out (closing the gate at once), and the open Settings screen's admin row follows it."`
- [ ] **Step 7 (A9):** Run: `gh issue edit 673 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **Step 8:** Return `PR_OPENED <PR URL>`.

---

## Risks

- **PR #728 (delete account, #654)** edits `app/lib/screens/settings_screen.dart` (constants above the class, `_deletingAccount` field, `_deleteAccount`, the delete button after the logout button), `app/test/helpers/fake_account_auth.dart` (fields block and `deleteAccount` between `signOut` and `signInAs`), `app/lib/services/account_auth.dart`, `docs/.../settings-profile.md` (§4.6, ~line 272 and ~371) and **index.md row 15**. This plan's code edits sit elsewhere in those files (field after `account`, the admin-row condition, fake hooks after `signInAs`, §4.3), so they should merge cleanly; **index.md row 15 will conflict** (both PRs append to the same V-Spec cell) — resolve by keeping both notes. After #728 merges, `deleteAccount()` → `signOut()` emits an account change, so this PR's listener also closes the admin gate after an account deletion (no extra code needed).
- `AccountAuth` gains no member here and no new class implements it, so #728's new interface member cannot break this PR's tests.
- `AuthService.accountChanges` is gotrue's `BehaviorSubject`: the replay on listen carries the same `registeredEmail`, so it never triggers a re-check (Task 1 baseline test). The startup `_checkAdmin()` still runs once as before.
- No other open PR touches `main.dart`, `main_container.dart`, `account_switches.dart` or `sign-in.md` (checked 2026-12-27: #735, #734, #733, #731, #727, #726, #719, #689, #396). #726 and #719 change other index.md rows only.
