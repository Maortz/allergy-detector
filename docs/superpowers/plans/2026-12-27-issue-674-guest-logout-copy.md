# Honest logout dialog copy for guests (#674) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The D-2 logout dialog tells a guest that logging out deletes the profile and allergens from the device, and keeps telling a signed-in account that the profile stays.

**Architecture:** One pure rule, `logoutKeepsProfile(AccountAuth?)`, lives next to `performLogout` in `account_auth.dart`, and `performLogout` uses it too, so the dialog text and what logout really does cannot drift apart. `showLogoutDialog` takes a required `keepsProfile` flag and picks the body from it. The four call sites (Settings button, `MainContainer._handleLogout` for both drawers, `_onAdminScreenLogout`, `_onAdminBrandsLogout`) pass `logoutKeepsProfile(account)`; the three `MainContainer` sites go through one private helper.

**Tech Stack:** Flutter 3.47.7 / Dart 3.13, `flutter_test`, existing `FakeAccountAuth` test helper.

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md` (D-2), `settings-profile.md` §5.6, issue #674.

The branch `agent/issue-674-guest-logout-copy` already exists and holds this plan (A3 done). Execution starts at Task 1. `<repo>` is the repository root; run every command one at a time, never chained with `&&`.

## Global Constraints

- Title and actions do not change for either variant: title "התנתק מהחשבון?", actions "ביטול" / "התנתק".
- Signed-in body (unchanged, matches the Stitch art): `כל הגדרות הפרופיל ישמרו במכשיר. תוכל להתחבר שוב בכל עת.`
- Guest body (new, exact): `הפרופיל והאלרגנים שלך יימחקו מהמכשיר. כדי לשמור אותם, אפשר להתחבר קודם עם קוד במייל.` It reuses the existing terms "הפרופיל והאלרגנים שלך" and "במכשיר" (sign-in.md note) and "קוד במייל" (settings-profile §4.5 guest subtitle), and is gender-neutral.
- "Keeps the profile" means exactly `account != null && account.isRegistered`, the same rule `performLogout` applies. No account wired (widget tests, golden hosts) counts as a guest.
- No hardcoded colours or font sizes; the dialog layout (`_ConfirmDialog`) is not touched.
- RTL only; no LTR test variants.
- Do not plan or run release-mode `flutter build`; CI builds.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Never write an absolute local path in anything committed or published; write `<repo>`.

## Review Focus

1. **Account state changes between taps.** A guest who signs in on the sign-in screen and comes back to Settings must see the signed-in body on the next logout tap. The flag is read when the button is tapped (inside the `onPressed` closure), never cached in `initState`/`build` fields. Test: Task 3 "guest who signs in then taps logout sees the kept-profile body".
2. **No account wired** (`account == null`, as in the goldens and most widget tests) must show the guest body, because `performLogout` clears the profile in that case. Test: Task 1 `logoutKeepsProfile(null)` is false; Task 3 golden host shows the guest body.
3. **Admin screens** use the same rule as the user drawer. A pushed Tier-3 admin screen's logout pops that screen and then shows the dialog; the body must follow the account. Test: Task 4 "logout from a pushed admin screen shows the guest body".
4. **Longer guest text at large font scales / 320 dp.** The `dialog-d2-logout` a11y screen switches to the guest body, the longer of the two, so the text-scale and overflow checks run on the worst case. Test: Task 2 ux_guidelines change.
5. **E2E SET-05** runs as an anonymous guest and asserts the body text; it must expect the guest body or the nightly E2E goes red. Test: Task 5 `LogoutDialog.guestBody`.

---

## File Structure

| File | Change |
|---|---|
| `app/lib/services/account_auth.dart` | Add `logoutKeepsProfile`; `performLogout` uses it. |
| `app/lib/utils/app_dialogs.dart` | `showLogoutDialog` gains `required bool keepsProfile`; two body constants. |
| `app/lib/screens/settings_screen.dart` | One line in `_buildLogoutButton` (line ~839). |
| `app/lib/screens/main_container.dart` | New private `_showLogoutDialog()`; the three call sites (lines ~547-633) use it. |
| `app/test/unit/services/account_auth_test.dart` | `logoutKeepsProfile` group. |
| `app/test/utils/app_dialogs_test.dart` | Pass the flag; body tests per variant. |
| `app/test/utils/app_dialogs_visual_test.dart` | Two D-2 cases (signed in, guest). |
| `app/test/a11y/ux_guidelines_test.dart` | Line 369 only: pass `keepsProfile: false`. |
| `app/test/widgets/screens/settings_account_test.dart` | Body per account state, incl. sign-in-then-logout. |
| `app/test/widgets/screens/main_container_account_test.dart` | Drawer and pushed admin screen bodies. |
| `app/integration_test/support/pages/main_shell_page.dart` | `LogoutDialog.body` → `guestBody` with the new text. |
| `app/integration_test/suite_a_test.dart` | Line 452: `LogoutDialog.guestBody`. |
| `app/test/goldens/images/dialog_logout__open__{light,dark}__{phone,wide}.png` | Regenerated (4). |
| `docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md` | D-2 body per account. |
| `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md` | §5.6 body line (line 316) only. |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Row `_dialogs` D-2 only. |
| `docs/testing/e2e-suites.md` | SET-05 (drawer) row: "D-2 guest dialog copy". |

## Risks (open PRs, checked 2026-12-27)

- **PR #716** edits `settings_screen.dart` (hunks near lines 117-150, 524 and 715) and `settings-profile.md` (hunk at lines 302-307) and the `index.md` Settings row 15. This plan changes `settings_screen.dart` only at line ~839, `settings-profile.md` only at line 316 and `index.md` only at the D-2 row 69, so git should merge cleanly. Do **not** touch the Settings row 15 in `index.md`. If a conflict appears, keep both sides.
- **PRs #695 and #691** edit `main_container.dart` (around lines 4, 63, 89, 212, 351, 395-413, 577-595, 694-700). This plan edits lines ~544-553 and ~617-646. The #695 hunk at 577-595 sits between the two edited blocks with more than 20 lines of margin on each side, so no textual conflict is expected; if one appears, keep both sides.
- **PR #711** (admin CLI) does not touch admin screens or `app_dialogs.dart`. **PR #719** edits other `index.md` rows and does not touch dialogs. No open PR touches `app_dialogs.dart`, `account_auth.dart`, `ux_guidelines_test.dart`, `suite_a_test.dart`, `main_shell_page.dart`, `_dialogs.md`, the D-2 index row or the `dialog_logout__*` goldens.
- **Goldens:** only the four `dialog_logout__open__*` images change. The golden host pumps `SettingsScreen` with no account, so it now shows the guest body. Name the four images in the PR body. Auto-merge merges golden-changing PRs after the others.

---

### Task 1: The shared "logout keeps the profile" rule

**Files:**
- Modify: `app/lib/services/account_auth.dart:96-118`
- Test: `app/test/unit/services/account_auth_test.dart`

**Interfaces:**
- Produces: `bool logoutKeepsProfile(AccountAuth? account)` (top-level, in `account_auth.dart`). True only for a registered account. `performLogout` keeps its signature and behaviour.

- [ ] **Step 1: Write the failing test.** Add a group after the `performLogout` group:

```dart
  group('logoutKeepsProfile (#674)', () {
    test('no account does not keep the profile', () {
      expect(logoutKeepsProfile(null), isFalse);
    });

    test('a guest does not keep the profile', () {
      expect(logoutKeepsProfile(FakeAccountAuth()), isFalse);
    });

    test('a registered account keeps the profile', () {
      expect(
        logoutKeepsProfile(FakeAccountAuth(registeredEmail: 'dana@example.com')),
        isTrue,
      );
    });
  });
```

- [ ] **Step 2: Run it and see it fail.**
Run: `env -C <repo>/app flutter test test/unit/services/account_auth_test.dart`
Expected: compile FAIL, `logoutKeepsProfile` is not defined.

- [ ] **Step 3: Implement.** In `account_auth.dart`, above `performLogout`, add `bool logoutKeepsProfile(AccountAuth? account)` returning `account != null && account.isRegistered`, with a doc comment: "Whether [performLogout] keeps the local profile for [account]: only a registered account does (#647). The D-2 dialog text follows it (#674)." Change `performLogout`'s `if` to `if (logoutKeepsProfile(account))`; `account!.signOut()` inside it (the analyzer cannot promote through the call).

- [ ] **Step 4: Run it and see it pass.**
Run: `env -C <repo>/app flutter test test/unit/services/account_auth_test.dart`
Expected: all pass, including the existing `performLogout` group.

- [ ] **Step 5: Commit.**

```bash
git -C <repo> add app/lib/services/account_auth.dart app/test/unit/services/account_auth_test.dart
git -C <repo> commit -m "feat(auth): one rule for whether logout keeps the profile (#674)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: `showLogoutDialog` picks its body from `keepsProfile`

**Files:**
- Modify: `app/lib/utils/app_dialogs.dart:31-52`
- Modify: `app/lib/screens/settings_screen.dart:839` and `app/lib/screens/main_container.dart:547-633` (signature-only follow-up so the app compiles; Task 3/4 add their tests)
- Modify: `app/test/a11y/ux_guidelines_test.dart:369` (one line)
- Test: `app/test/utils/app_dialogs_test.dart`, `app/test/utils/app_dialogs_visual_test.dart`

**Interfaces:**
- Consumes: `logoutKeepsProfile` (Task 1).
- Produces: `Future<void> showLogoutDialog(BuildContext context, {required bool keepsProfile, required VoidCallback onConfirmed})`. Public constants in `app_dialogs.dart`, for tests: `const logoutBodyKeepsProfile = 'כל הגדרות הפרופיל ישמרו במכשיר. תוכל להתחבר שוב בכל עת.';` and `const logoutBodyClearsProfile = 'הפרופיל והאלרגנים שלך יימחקו מהמכשיר. כדי לשמור אותם, אפשר להתחבר קודם עם קוד במייל.';`. In `MainContainerState`: `void _showLogoutDialog()` (private).

- [ ] **Step 1: Write the failing tests** in `app_dialogs_test.dart`, group `showLogoutDialog`. Pass `keepsProfile: true` in the three existing tests (behaviour unchanged). Add:

```dart
    testWidgets('keepsProfile: true says the profile stays', (tester) async {
      await tester.pumpWidget(buildHost((ctx) => TextButton(
        onPressed: () =>
            showLogoutDialog(ctx, keepsProfile: true, onConfirmed: () {}),
        child: const Text('open'),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text(logoutBodyKeepsProfile), findsOneWidget);
      expect(find.text(logoutBodyClearsProfile), findsNothing);
    });

    testWidgets('keepsProfile: false warns that the profile is deleted',
        (tester) async {
      await tester.pumpWidget(buildHost((ctx) => TextButton(
        onPressed: () =>
            showLogoutDialog(ctx, keepsProfile: false, onConfirmed: () {}),
        child: const Text('open'),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'הפרופיל והאלרגנים שלך יימחקו מהמכשיר. '
          'כדי לשמור אותם, אפשר להתחבר קודם עם קוד במייל.',
        ),
        findsOneWidget,
      );
      expect(find.text(logoutBodyKeepsProfile), findsNothing);
      expect(find.text('התנתק מהחשבון?'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'התנתק'), findsOneWidget);
    });

    testWidgets('guest "התנתק" still calls onConfirmed', (tester) async {
      var called = false;
      await tester.pumpWidget(buildHost((ctx) => TextButton(
        onPressed: () => showLogoutDialog(
          ctx,
          keepsProfile: false,
          onConfirmed: () => called = true,
        ),
        child: const Text('open'),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('התנתק'));
      await tester.pumpAndSettle();
      expect(called, isTrue);
    });
```

In `app_dialogs_visual_test.dart` replace the single D-2 case with two:

```dart
  (
    name: 'D-2 logout (signed in)',
    open: (c) => showLogoutDialog(c, keepsProfile: true, onConfirmed: () {}),
    title: 'התנתק מהחשבון?',
    body: 'כל הגדרות הפרופיל ישמרו במכשיר. תוכל להתחבר שוב בכל עת.',
    cancel: 'ביטול',
    confirm: 'התנתק',
  ),
  (
    name: 'D-2 logout (guest)',
    open: (c) => showLogoutDialog(c, keepsProfile: false, onConfirmed: () {}),
    title: 'התנתק מהחשבון?',
    body: 'הפרופיל והאלרגנים שלך יימחקו מהמכשיר. '
        'כדי לשמור אותם, אפשר להתחבר קודם עם קוד במייל.',
    cancel: 'ביטול',
    confirm: 'התנתק',
  ),
```

In `ux_guidelines_test.dart` change only line 369 to
`arrange: _open((c) => showLogoutDialog(c, keepsProfile: false, onConfirmed: () {})),`
(the longer guest text is the stricter large-text case; do not touch any `skips:` list).

- [ ] **Step 2: Run them and see them fail.**
Run: `env -C <repo>/app flutter test test/utils/app_dialogs_test.dart`
Expected: compile FAIL, no named parameter `keepsProfile` / undefined `logoutBodyKeepsProfile`.

- [ ] **Step 3: Implement.** In `app_dialogs.dart`: add the two constants (doc comment: D-2 body for an account whose logout keeps / clears the local profile, #674); add `required bool keepsProfile` to `showLogoutDialog` and pass `body: keepsProfile ? logoutBodyKeepsProfile : logoutBodyClearsProfile`; update the doc comment: "[keepsProfile] picks the body: pass `logoutKeepsProfile(account)` so the text matches what `performLogout` does." Then fix the callers so the app compiles:
  - `settings_screen.dart:839`: `onPressed: () => showLogoutDialog(context, keepsProfile: logoutKeepsProfile(widget.account), onConfirmed: _logout),` (read at tap time, inside the closure). `account_auth.dart` is already imported there (it uses `performLogout`).
  - `main_container.dart`: add, right above `_onLogoutConfirmed`,
    `/// D-2 for every MainContainer logout entry point (user and admin drawers, pushed admin screens, admin brands); the body follows [_account] (#674).`
    `void _showLogoutDialog() => showLogoutDialog(context, keepsProfile: logoutKeepsProfile(_account), onConfirmed: _onLogoutConfirmed);`
    and replace the `showLogoutDialog(context, onConfirmed: _onLogoutConfirmed);` call in `_onAdminScreenLogout`, `_onAdminBrandsLogout` and `_handleLogout` with `_showLogoutDialog();` (keep each method's `Navigator.pop(context)` and comments).

- [ ] **Step 4: Run them and see them pass.**
Run: `env -C <repo>/app flutter test test/utils/app_dialogs_test.dart`
Expected: all pass.
Run: `env -C <repo>/app flutter test test/utils/app_dialogs_visual_test.dart`
Expected: all pass (both D-2 cases).
Run: `env -C <repo>/app flutter test test/a11y/ux_guidelines_test.dart`
Expected: all pass, `dialog-d2-logout` included. If the guest text fails a check, fix the dialog, never add a skip.

- [ ] **Step 5: Commit.**

```bash
git -C <repo> add app/lib/utils/app_dialogs.dart app/lib/screens/settings_screen.dart app/lib/screens/main_container.dart app/test/utils/app_dialogs_test.dart app/test/utils/app_dialogs_visual_test.dart app/test/a11y/ux_guidelines_test.dart
git -C <repo> commit -m "fix(dialogs): the logout dialog tells a guest the profile will be deleted (#674)" -m "showLogoutDialog takes keepsProfile; every caller passes logoutKeepsProfile(account), the rule performLogout applies." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Settings shows the body for the current account

**Files:**
- Test: `app/test/widgets/screens/settings_account_test.dart`

**Interfaces:**
- Consumes: `logoutBodyKeepsProfile`, `logoutBodyClearsProfile` (Task 2), `FakeAccountAuth`, the file's `_pumpSettings`.

The code is already in place from Task 2; this task pins it at the screen level. Write the tests, run them, and if one fails fix `settings_screen.dart` (the flag must be read inside `onPressed`).

- [ ] **Step 1: Write the tests.** Add `import 'package:app/utils/app_dialogs.dart';` and a helper next to `_confirmLogout`:

```dart
Future<void> _openLogoutDialog(WidgetTester tester) async {
  await tester.ensureVisible(find.text('התנתק מהחשבון'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('התנתק מהחשבון'));
  await tester.pumpAndSettle();
}
```

Tests in the `Settings account (#647)` group:

```dart
    testWidgets('guest logout dialog says the profile will be deleted (#674)',
        (tester) async {
      await _pumpSettings(tester, account: FakeAccountAuth(), emitted: []);
      await _openLogoutDialog(tester);
      expect(find.text(logoutBodyClearsProfile), findsOneWidget);
      expect(find.text(logoutBodyKeepsProfile), findsNothing);
    });

    testWidgets('no account: the dialog says the profile will be deleted',
        (tester) async {
      await _pumpSettings(tester, account: null, emitted: []);
      await _openLogoutDialog(tester);
      expect(find.text(logoutBodyClearsProfile), findsOneWidget);
    });

    testWidgets('registered logout dialog says the profile stays (#674)',
        (tester) async {
      await _pumpSettings(
        tester,
        account: FakeAccountAuth(registeredEmail: 'dana@example.com'),
        emitted: [],
      );
      await _openLogoutDialog(tester);
      expect(find.text(logoutBodyKeepsProfile), findsOneWidget);
      expect(find.text(logoutBodyClearsProfile), findsNothing);
    });

    testWidgets('guest who signs in then taps logout sees the kept-profile body',
        (tester) async {
      final account = FakeAccountAuth();
      await _pumpSettings(tester, account: account, emitted: []);
      account.signInAs('dana@example.com');
      await tester.pumpAndSettle();
      await _openLogoutDialog(tester);
      expect(find.text(logoutBodyKeepsProfile), findsOneWidget);
    });
```

- [ ] **Step 2: Run them.**
Run: `env -C <repo>/app flutter test test/widgets/screens/settings_account_test.dart`
Expected: all pass. If one fails, fix `_buildLogoutButton` (Task 2 Step 3) and run again.

- [ ] **Step 3: Commit.**

```bash
git -C <repo> add app/test/widgets/screens/settings_account_test.dart
git -C <repo> commit -m "test(settings): logout dialog body follows the account (#674)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Drawer and admin logouts show the body for the account

**Files:**
- Test: `app/test/widgets/screens/main_container_account_test.dart`

**Interfaces:**
- Consumes: `_showLogoutDialog` in `MainContainerState` (Task 2), `logoutBodyKeepsProfile` / `logoutBodyClearsProfile`, `FakeAccountAuth`, `ReportsScreen` (`package:app/screens/admin_destination_screen.dart`).

Never `pumpAndSettle` in this file (the Scan tab's laser animation repeats forever); use the file's `_frames`.

- [ ] **Step 1: Write the tests.** Add imports for `package:app/utils/app_dialogs.dart` and `package:app/screens/admin_destination_screen.dart`. Give `_pumpHost` an optional `{bool isAdmin = false}` passed into `UserProfile(hasCompletedOnboarding: true, isAdmin: isAdmin)`. Add a helper that opens the dialog without confirming:

```dart
Future<void> _openDrawerLogoutDialog(WidgetTester tester) async {
  await _openDrawer(tester);
  await tester.tap(find.text('התנתקות'));
  await _frames(tester);
}
```

Tests in the group:

```dart
    testWidgets('drawer logout dialog of a guest says the profile will be deleted',
        (tester) async {
      await _pumpHost(tester, FakeAccountAuth(), <UserProfile>[]);
      await _openDrawerLogoutDialog(tester);
      expect(find.text(logoutBodyClearsProfile), findsOneWidget);
      expect(find.text(logoutBodyKeepsProfile), findsNothing);
    });

    testWidgets('drawer logout dialog of a registered account says it stays',
        (tester) async {
      await _pumpHost(
        tester,
        FakeAccountAuth(registeredEmail: 'dana@example.com'),
        <UserProfile>[],
      );
      await _openDrawerLogoutDialog(tester);
      expect(find.text(logoutBodyKeepsProfile), findsOneWidget);
    });

    testWidgets('admin drawer logout dialog follows the account',
        (tester) async {
      await _pumpHost(
        tester,
        FakeAccountAuth(registeredEmail: 'admin@example.com'),
        <UserProfile>[],
        isAdmin: true,
      );
      await _openDrawerLogoutDialog(tester);
      expect(find.text(logoutBodyKeepsProfile), findsOneWidget);
    });

    testWidgets('logout from a pushed admin screen shows the guest body',
        (tester) async {
      await _pumpHost(tester, FakeAccountAuth(), <UserProfile>[], isAdmin: true);
      await _openDrawer(tester);
      await tester.tap(find.text('דיווחים'));
      await _frames(tester);
      expect(find.byType(ReportsScreen), findsOneWidget);

      tester
          .firstState<ScaffoldState>(
            find.descendant(
              of: find.byType(ReportsScreen),
              matching: find.byType(Scaffold),
            ),
          )
          .openDrawer();
      await _frames(tester);
      await tester.tap(find.text('התנתקות').last);
      await _frames(tester);

      expect(find.byType(ReportsScreen), findsNothing);
      expect(find.text(logoutBodyClearsProfile), findsOneWidget);
    });
```

(`_onAdminBrandsLogout` builds `AdminBrandsScreen` with `Supabase.instance.client`, which tests cannot pump; it shares `_showLogoutDialog` with the sites above, so it needs no test of its own.)

- [ ] **Step 2: Run them.**
Run: `env -C <repo>/app flutter test test/widgets/screens/main_container_account_test.dart`
Expected: all pass, the three existing tests included. If a finder is ambiguous (for example two "התנתקות" on screen), make it specific; do not change app code unless a body is wrong.

- [ ] **Step 3: Commit.**

```bash
git -C <repo> add app/test/widgets/screens/main_container_account_test.dart
git -C <repo> commit -m "test(shell): drawer and admin logout dialogs follow the account (#674)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 5: E2E page object and goldens

**Files:**
- Modify: `app/integration_test/support/pages/main_shell_page.dart:24-30`
- Modify: `app/integration_test/suite_a_test.dart:452`
- Modify: `docs/testing/e2e-suites.md:167` (SET-05 drawer row)
- Regenerate: `app/test/goldens/images/dialog_logout__open__light__phone.png`, `dialog_logout__open__light__wide.png`, `dialog_logout__open__dark__phone.png`, `dialog_logout__open__dark__wide.png`

- [ ] **Step 1: Update the E2E copy.** In `LogoutDialog`, replace `body` with
`/// The E2E app runs as an anonymous guest, so logout clears the profile (#674).`
`static const guestBody = 'הפרופיל והאלרגנים שלך יימחקו מהמכשיר. כדי לשמור אותם, אפשר להתחבר קודם עם קוד במייל.';`
In `suite_a_test.dart` line 452 use `LogoutDialog.guestBody`. In `e2e-suites.md` the SET-05 (drawer) row's "D-2 dialog copy" becomes "D-2 guest dialog copy (#674)".

- [ ] **Step 2: Analyze the integration tests.**
Run: `env -C <repo>/app flutter analyze integration_test`
Expected: `No issues found!`

- [ ] **Step 3: Confirm the golden fails before regenerating.**
Run: `env -C <repo>/app flutter test test/goldens/dialogs_golden_test.dart`
Expected: the four `dialog_logout__open__*` cases FAIL (pixel diff: the body changed); `dialog_wizard_exit` and `dialog_brand_delete` pass. Any other failure is unexpected: stop and investigate.

- [ ] **Step 4: Regenerate only this file's goldens** (Linux, Flutter 3.47.7; `flutter --version` must say 3.47.7).
Run: `env -C <repo>/app flutter test --update-goldens test/goldens/dialogs_golden_test.dart`
Then: `git -C <repo> status --short app/test/goldens/images`
Expected: exactly the four `dialog_logout__open__*` images modified. If `dialog_wizard_exit__*` or `dialog_brand_delete__*` changed, restore them with `git -C <repo> checkout -- <file>`.
Open one regenerated light phone image with the Read tool and check it shows the guest body on two lines, right-aligned, no overflow.

- [ ] **Step 5: Run the goldens again.**
Run: `env -C <repo>/app flutter test --tags golden test/goldens/dialogs_golden_test.dart`
Expected: all pass.

- [ ] **Step 6: Optional local E2E.** Only if the local Supabase stack is up (`just e2e-up` + `just e2e-seed` already done on the host): from `<repo>`, `scripts/e2e/run.sh web --external-backend` (or `just e2e-web`). Otherwise skip and say in the PR body that SET-05 was not run locally.

- [ ] **Step 7: Commit.**

```bash
git -C <repo> add app/integration_test/support/pages/main_shell_page.dart app/integration_test/suite_a_test.dart docs/testing/e2e-suites.md app/test/goldens/images/dialog_logout__open__light__phone.png app/test/goldens/images/dialog_logout__open__light__wide.png app/test/goldens/images/dialog_logout__open__dark__phone.png app/test/goldens/images/dialog_logout__open__dark__wide.png
git -C <repo> commit -m "test(e2e,goldens): SET-05 and dialog_logout show the guest copy (#674)" -m "dialog_logout__open__* (4) regenerated: the golden Settings has no account, so it is a guest." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 6: Specs and tracker (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md:60-71`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md:316` (this line only; PR #716 edits lines 302-307)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md:69` (the `_dialogs` D-2 row only)

- [ ] **Step 1: `_dialogs.md` D-2.** Replace the single **Body** bullet with:

```markdown
- **Body** (#674) follows the account, by the rule `performLogout` applies (`logoutKeepsProfile(account)`: a registered account keeps the profile; a guest or no account clears it):
  - Signed in: "כל הגדרות הפרופיל ישמרו במכשיר. תוכל להתחבר שוב בכל עת." (the Stitch art's text)
  - Guest: "הפרופיל והאלרגנים שלך יימחקו מהמכשיר. כדי לשמור אותם, אפשר להתחבר קודם עם קוד במייל." No Stitch art; same layout.
  - Every caller passes `keepsProfile: logoutKeepsProfile(account)` to `showLogoutDialog`, read when the logout is tapped. Title and actions are the same for both.
```

- [ ] **Step 2: `settings-profile.md` §5.6 line 316.** Replace the body line with:
`  - Body: follows the account, see `_dialogs.md` D-2 (#674). Signed in: "כל הגדרות הפרופיל ישמרו במכשיר. תוכל להתחבר שוב בכל עת."; guest: "הפרופיל והאלרגנים שלך יימחקו מהמכשיר. כדי לשמור אותם, אפשר להתחבר קודם עם קוד במייל." (Inter Regular 14 pt, `#374151`).`

- [ ] **Step 3: `index.md` D-2 row.** V-Spec cell: `✓` → `✓ (#674: the body follows the account — signed in "כל הגדרות הפרופיל ישמרו במכשיר…", guest "הפרופיל והאלרגנים שלך יימחקו מהמכשיר…", from `logoutKeepsProfile`, the rule `performLogout` applies; Settings, both drawers and the admin screens)`. V-Art cell: append `; #674: the art shows the signed-in body; the guest body has no art (same layout); `dialog_logout__open__*` (4) regenerated — the golden Settings has no account, so it shows the guest body` before the closing `)`. Change no other row.

- [ ] **Step 4: Path check.**
Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 5: Commit.**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(spec): D-2 logout body for guests and signed-in accounts (#674)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 7: Verify, drift check, PR, release (A7-A9)

- [ ] **Step 1:** `env -C <repo>/app flutter pub get` — Expected: `Got dependencies!`
- [ ] **Step 2:** `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app flutter analyze integration_test` — Expected: `No issues found!`
- [ ] **Step 4:** `env -C <repo>/app flutter test --exclude-tags golden` — Expected: `All tests passed!`
- [ ] **Step 5:** `env -C <repo>/app flutter test --tags golden` — Expected: `All tests passed!` (only `dialog_logout__*` changed in this branch).
- [ ] **Step 6 (A7 drift check):** `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's commits (plan + Tasks 1-6). A foreign commit → release the claim (Step 10) and return `STOPPED foreign commits on branch`.
- [ ] **Step 7:** `git -C <repo> push -u origin agent/issue-674-guest-logout-copy`
- [ ] **Step 8 (A8):** `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-674-guest-logout-copy --title "fix(dialogs): the logout dialog tells a guest the profile will be deleted (#674)" --body-file <file>` where the body file (written in the session scratchpad, never committed) contains: `Closes #674`; a summary (`logoutKeepsProfile` shared with `performLogout`; `showLogoutDialog(keepsProfile:)`; Settings, user/admin drawer, pushed admin screens and admin brands pass it; guest copy and spec/tracker updates); goldens changed: `dialog_logout__open__light__phone.png`, `dialog_logout__open__light__wide.png`, `dialog_logout__open__dark__phone.png`, `dialog_logout__open__dark__wide.png`; the analyze/test/golden results from Steps 2-5; whether E2E SET-05 ran locally; expected merge notes (PR #716 `settings_screen.dart`/`settings-profile.md`/`index.md`, PRs #695/#691 `main_container.dart`, different lines); release-mode builds left to CI; ending with the line `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Use `<repo>` for any path in the body.
- [ ] **Step 9 (A9):** `gh issue comment 674 --repo Maortz/allergy-detector --body "PR: <url>"`
- [ ] **Step 10:** `gh issue edit 674 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **Step 11:** `git -C <repo> checkout master` so the shared working copy is left on master. Return `PR_OPENED <url>`.

Standards throughout: the account rule stays in `account_auth.dart`, not in widgets; `const` where possible; idiomatic Dart; no new colours or sizes; Hebrew RTL only.
