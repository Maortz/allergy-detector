# Issue #705: an email address in the profile sheet can be removed — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Execute inline, task by task, in this session; do NOT spawn sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking. Run every shell command as its own tool call (never `&&`/`;` chaining). `<repo>` is the repository root: substitute your checkout path when running a command, but keep writing `<repo>` in anything you commit or publish. The branch `agent/issue-705-clear-profile-email` already exists and holds this plan (A3 done); start at Task 1.

**Goal:** Saving the profile sheet with an empty email removes the address from Settings and from the device (and it stays removed after a restart); saving with the email unchanged keeps it.

**Architecture:** The fix is in the model only. `UserProfile.copyWith` gets a "not passed" sentinel for `email`, so omitting `email` keeps it and passing `email: null` clears it. The sheet already passes `null` for an empty field, and `AppShell._onProfileUpdated` already removes the `email` pref key when the email is null, so neither `profile_edit_sheet.dart`, `settings_screen.dart` nor `main.dart` changes. This also works unchanged under open PR #716, whose Settings merge calls `current.copyWith(email: result.email, ...)` (checked during planning by running the new app test against #716's `settings_screen.dart`).

**Tech Stack:** Flutter / Dart, `flutter_test` unit + widget tests, `shared_preferences` mock, `E2EAppServices`.

**Spec:** issue #705 (acceptance criteria); `docs/superpowers/specs/2026-05-19-stitch-screens/profile-edit.md` §4.2 (email optional).

## Global Constraints

- No UI change: no new text, colors, layout or goldens. Existing Hebrew copy stays as is.
- Hebrew RTL only; no LTR variants in tests.
- Only `email` changes semantics in `copyWith`. `displayName`, `avatarData` and every other parameter keep "null means keep" (callers such as onboarding and Settings rely on it).
- Out of scope (issue): the sign-in address and the account card.
- Do not edit `app/lib/screens/settings_screen.dart`, `app/lib/main.dart`, `app/lib/widgets/profile_edit_sheet.dart`, `settings-profile.md`, or row 15 (`settings-profile`) of `index.md` (edited by open PRs #716, #721, #695, #715).
- Never `pumpAndSettle` while `MainContainer` is mounted (the Scan tab's laser animation repeats forever): pump frames in a loop. `pumpAndSettle` is fine in `profile_edit_sheet_test.dart` (no `MainContainer`), as the existing tests there do.
- `flutter` commands run from `<repo>/app` (use `env -C <repo>/app ...`), one command per tool call. No release-mode `flutter build`, no local Supabase stack.

## Review Focus

1. Whitespace-only email (`'   '`) then save: treated as empty, so the address is removed (sheet test `whitespace-only email clears it`).
2. Name changed and email cleared in the same save: both apply (sheet test `name change and email clear in one save`).
3. Email field cleared, then the sheet closed with ✕ instead of שמור: nothing changes, the address stays (sheet test `clearing the field then closing keeps the profile`).
4. Any other profile change (filter level, allergens, onboarding flag) that does not pass `email`: the address is kept (unit test `copyWith without email keeps it`).
5. Clearing the email must not touch the photo, name, allergens, filter or admin flag (unit test `copyWith(email: null) keeps every other field`).

---

### Task 1: `copyWith(email: null)` clears the email

**Files:**
- Modify: `app/lib/models/user_profile.dart` (`copyWith`, lines 75-94; add one private top-level const above `class UserProfile`)
- Modify: `app/test/unit/models/user_profile_test.dart` (inside `group('UserProfile', ...)`, right after the test `copyWith returns new instance`, line 67, and **before** `group('displayInitial ...')`; do not add anything at the end of the file — PR #711 inserts a group after line 82)
- Modify: `app/test/widgets/profile_edit_sheet_test.dart` (append tests inside `main()`)
- Create: `app/test/widgets/screens/settings_clear_email_test.dart`

**Interfaces:**
- Consumes: `MyApp({AppServices? services, bool isWeb})`, `E2EAppServices()` (`package:app/e2e/e2e_app_services.dart`), `PrefsKeys.hasCompletedOnboarding` / `.displayName` / `.email` (`package:app/core/prefs_keys.dart`), `showProfileEditSheet(BuildContext, UserProfile) -> Future<UserProfile?>`, `SettingsScreen`.
- Produces: `UserProfile copyWith({Set<String>? selectedAllergenIds, bool? hasCompletedOnboarding, String? displayName, Object? email = _unset, String? avatarData, ProductFilterLevel? productFilterLevel, bool? isAdmin})` — `email` omitted keeps the current value; `email: null` clears it; `email: '<String>'` replaces it.

- [ ] **Step 1: Write the failing unit tests** in `user_profile_test.dart` (position above):

```dart
group('copyWith email (#705)', () {
  const withEmail = UserProfile(
    selectedAllergenIds: {'1'},
    hasCompletedOnboarding: true,
    displayName: 'דנה',
    email: 'dana@example.com',
    avatarData: 'abc',
    productFilterLevel: ProductFilterLevel.safeOnly,
    isAdmin: true,
  );

  test('copyWith(email: null) clears the email', () {
    expect(withEmail.copyWith(email: null).email, isNull);
  });

  test('copyWith without email keeps it', () {
    expect(withEmail.copyWith(hasCompletedOnboarding: false).email,
        'dana@example.com');
    expect(withEmail.copyWith(selectedAllergenIds: {'2'}).email,
        'dana@example.com');
  });

  test('copyWith(email: value) replaces it', () {
    expect(withEmail.copyWith(email: 'noa@example.com').email,
        'noa@example.com');
  });

  test('copyWith(email: null) keeps every other field', () {
    final cleared = withEmail.copyWith(email: null);
    expect(cleared.selectedAllergenIds, {'1'});
    expect(cleared.hasCompletedOnboarding, isTrue);
    expect(cleared.displayName, 'דנה');
    expect(cleared.avatarData, 'abc');
    expect(cleared.productFilterLevel, ProductFilterLevel.safeOnly);
    expect(cleared.isAdmin, isTrue);
  });

  test('displayName and avatarData still treat null as keep', () {
    final kept = withEmail.copyWith(displayName: null, avatarData: null);
    expect(kept.displayName, 'דנה');
    expect(kept.avatarData, 'abc');
  });
});
```

- [ ] **Step 2: Write the failing sheet tests** — append to `main()` in `profile_edit_sheet_test.dart`. Add a local helper next to `openSheet` that pumps the host and returns a getter for the result, following the existing tests' pattern (host `ElevatedButton('open')` calling `showProfileEditSheet(context, current)`, tap, `pumpAndSettle`). Use `const saved = UserProfile(displayName: 'דנה', email: 'dana@example.com');` and the existing `emailField()` / `saveButton()` finders. The name field is `find.byType(TextField).first` (the email field is the only `TextFormField`).

  - `clearing a saved email returns a profile without it (#705)`: `enterText(emailField(), '')`, pump, tap save, `pumpAndSettle` → `returned!.email` isNull, `returned!.displayName == 'דנה'`.
  - `an unchanged saved email is kept (#705)`: tap save without editing → `returned!.email == 'dana@example.com'`.
  - `whitespace-only email clears it (#705)`: `enterText(emailField(), '   ')`, save → no `'נא להזין כתובת דוא״ל תקינה'`, sheet closed, `returned!.email` isNull.
  - `name change and email clear in one save (#705)`: `enterText(find.byType(TextField).first, 'נועה')`, `enterText(emailField(), '')`, save → `returned!.displayName == 'נועה'`, `returned!.email` isNull.
  - `clearing the field then closing keeps the profile (#705)`: `enterText(emailField(), '')`, tap `find.byTooltip('סגור')`, `pumpAndSettle` → sheet closed (`find.byType(TextFormField)` findsNothing) and the returned value isNull (the caller keeps its profile).

- [ ] **Step 3: Write the failing app-level widget test** — create `app/test/widgets/screens/settings_clear_email_test.dart`. It boots the real `MyApp` (the way the issue was measured), so it covers Settings, the device store and a restart. Doc comment at the top: issue #705, the email saved in the profile sheet must be removable; the app boots without Supabase, so the catalog load fails and AppShell shows `MainContainer` for an onboarded profile (the `brand names load failed` prints are expected).

```dart
const _email = 'dana@example.com';

// Never pumpAndSettle: the Scan tab's laser animation repeats forever.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _startApp(WidgetTester tester) async {
  await tester.pumpWidget(MyApp(services: E2EAppServices(), isWeb: false));
  await _frames(tester);
}

/// Simulates an app restart: unmounts the app, then boots it again from the
/// same (mock) SharedPreferences store.
Future<void> _restartApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _startApp(tester);
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('פרופיל'));
  await _frames(tester);
}

Finder _inSettings(String text) => find.descendant(
      of: find.byType(SettingsScreen),
      matching: find.text(text),
    );

/// Opens "ערוך פרופיל", types [email] into the email field and taps שמור.
Future<void> _saveSheetWithEmail(WidgetTester tester, String email) async {
  final edit = _inSettings('ערוך פרופיל');
  await tester.ensureVisible(edit);
  await tester.tap(edit);
  await _frames(tester);
  await tester.enterText(
    find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(TextFormField),
    ),
    email,
  );
  await tester.tap(find.text('שמור'));
  await _frames(tester);
}
```

`setUp`: `SharedPreferences.setMockInitialValues({PrefsKeys.hasCompletedOnboarding: true, PrefsKeys.displayName: 'דנה', PrefsKeys.email: _email})`. Each test first sets `tester.binding.setSurfaceSize(const Size(440, 950))` with a teardown reset.

`group('profile sheet email (#705)', ...)`:

```dart
testWidgets('saving an empty email removes it from Settings and the device, '
    'also after a restart', (tester) async {
  // surface size, _startApp, _openSettings
  expect(_inSettings(_email), findsOneWidget);
  await _saveSheetWithEmail(tester, '');
  expect(_inSettings(_email), findsNothing);
  final prefs = await SharedPreferences.getInstance();
  expect(prefs.getString(PrefsKeys.email), isNull);
  await _restartApp(tester);
  await _openSettings(tester);
  expect(_inSettings('דנה'), findsOneWidget);
  expect(_inSettings(_email), findsNothing);
});

testWidgets('saving with the email unchanged keeps it, also after a restart',
    (tester) async {
  // surface size, _startApp, _openSettings
  await _saveSheetWithEmail(tester, _email);
  expect(_inSettings(_email), findsOneWidget);
  final prefs = await SharedPreferences.getInstance();
  expect(prefs.getString(PrefsKeys.email), _email);
  await _restartApp(tester);
  await _openSettings(tester);
  expect(_inSettings(_email), findsOneWidget);
});
```

Write the commented setup lines out in full.

- [ ] **Step 4: Run the new tests to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/models/user_profile_test.dart`
Expected: FAIL only `copyWith(email: null) clears the email` and `copyWith(email: null) keeps every other field` (actual `dana@example.com`).

Run: `env -C <repo>/app flutter test test/widgets/profile_edit_sheet_test.dart`
Expected: FAIL `clearing a saved email…`, `whitespace-only email clears it` and `name change and email clear in one save` on the `email` expectation (actual `dana@example.com`); the other new tests pass.

Run: `env -C <repo>/app flutter test test/widgets/screens/settings_clear_email_test.dart`
Expected: FAIL the first test at `expect(_inSettings(_email), findsNothing)` (one widget found); the second passes. (Verified during planning on master `a5d7cf2`.) A failure for any other reason (finder not found, layout overflow) means the test helper is wrong: fix the test, not the app.

- [ ] **Step 5: Implement the sentinel in `app/lib/models/user_profile.dart`**

- Above `class UserProfile`, add `const Object _unset = Object();` with a one-line comment: marks a `copyWith` argument that was not passed.
- `copyWith`: change only the `email` parameter to `Object? email = _unset` and its field to `email: identical(email, _unset) ? this.email : email as String?`.
- Doc comment on `copyWith`: a parameter left out keeps the current value. `email` is the one field that can be cleared: pass `email: null` to remove the address (the profile sheet does this for an empty field, #705). For the other parameters `null` still means "keep".

- [ ] **Step 6: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/models/user_profile_test.dart`
Run: `env -C <repo>/app flutter test test/widgets/profile_edit_sheet_test.dart`
Run: `env -C <repo>/app flutter test test/widgets/screens/settings_clear_email_test.dart`
Expected: all PASS (each its own tool call).

- [ ] **Step 7: Run the neighbouring Settings tests**

Run: `env -C <repo>/app flutter test test/widgets/screens/settings_screen_test.dart test/widgets/screens/settings_logout_navigation_test.dart test/widgets/max_content_width_test.dart`
Expected: all PASS.

- [ ] **Step 8: Commit** (one command per tool call; message ends with the Co-Authored-By trailer from your session's attribution instructions — the skill's default is `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`)

```bash
git -C <repo> add app/lib/models/user_profile.dart app/test/unit/models/user_profile_test.dart app/test/widgets/profile_edit_sheet_test.dart app/test/widgets/screens/settings_clear_email_test.dart
git -C <repo> commit -m "fix(settings): an email saved in the profile sheet can be removed (#705)"
```

---

### Task 2: Spec and index (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/profile-edit.md` §4.2
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` — the `profile-edit` row only (line 66)

- [ ] **Step 1: profile-edit.md §4.2** — after the "Labels: …" line add a paragraph: "Clearing the email field (empty or only spaces) and tapping "שמור" removes the address: the profile keeps no email and it is removed from the device, also after a restart. Saving with the field unchanged keeps it (#705)."

- [ ] **Step 2: index.md `profile-edit` row** — in the V-Spec cell, before its closing `)`, append: `; #705: clearing the email and saving removes it from Settings and the device (\`UserProfile.copyWith(email: null)\` now clears it), covered through the real \`MyApp\` by \`settings_clear_email_test.dart\``. Code / V-Art columns unchanged (no visual change). Do not touch any other row (row 15 `settings-profile` is edited by PR #716).

- [ ] **Step 3: Path check** — Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` — Expected: no output.

- [ ] **Step 4: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/profile-edit.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(profile-edit): clearing the email removes it (#705)"
```

---

### Task 3: Full verification

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get` — Expected: exits 0.
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] **Step 3:** Run: `env -C <repo>/app flutter test --exclude-tags golden` — Expected: all tests pass.
- [ ] **Step 4:** Run: `env -C <repo>/app flutter test --tags golden test/goldens/settings_golden_test.dart` — Expected: PASS with no golden changes (no visual change). If the host is not Linux + Flutter 3.47.7, note it in the PR body and skip instead of regenerating.

---

### Task 4: Drift check, PR, issue (A7–A9)

- [ ] **A7 drift check:** Run `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's commits (plan commit + Task 1 + Task 2). Any foreign commit → release the claim (A9's `gh issue edit`) and return `STOPPED foreign commits on branch`.
- [ ] **A8 push and PR:** `git -C <repo> push -u origin agent/issue-705-clear-profile-email`, then `gh pr create --repo Maortz/allergy-detector --base master --title "fix(settings): an email saved in the profile sheet can be removed (#705)" --body-file <tmp file>`. Body: `Closes #705`; summary (`UserProfile.copyWith` gets a not-passed sentinel for `email`, so `email: null` clears and an omitted `email` keeps; the sheet and `AppShell` already pass/persist null, so no screen code changed; works the same with #716's Settings merge); the tests (unit, sheet, app-level restart test) and the Review Focus cases; analyze/test/golden results; no goldens changed. End the body with the PR attribution line from your session instructions.
- [ ] **A9:** `gh issue comment 705 --repo Maortz/allergy-detector --body "PR: <url>"`, then `gh issue edit 705 --repo Maortz/allergy-detector --remove-label agent-in-progress`.

---

## Risks and overlaps

- **PR #716 (#704)** rewrites `_openProfileEdit` in `settings_screen.dart` to merge the sheet's result with `current.copyWith(displayName: result.displayName, email: result.email, avatarData: result.avatarData)`, and its plan says the email behaviour stays unchanged for this issue. This plan does not edit `settings_screen.dart`, `settings-profile.md` or row 15 of `index.md`, so no textual conflict is expected in either merge order. Behaviourally, with this change `email: result.email` where `result.email == null` clears the address, so the fix holds after #716 merges too: during planning the new app-level test passed with the fix applied on top of #716's `settings_screen.dart`. #716's plan sentence about email becoming stale is harmless.
- **PR #711 (#656)** edits `user_profile.dart` (`verdictFor`, lines ~128-146) and `user_profile_test.dart` (a new group after the `UserProfile` group, line ~84). This plan edits `copyWith` (lines 75-94) and adds its group before `displayInitial` (line ~68), so the hunks are separate. If git still reports a conflict, keep both sides.
- **PR #695 (#692) and PR #715 (#702)** change `AppShell` startup in `main.dart`. The new app-level test boots the real `MyApp` and relies on: an onboarded profile in SharedPreferences reaches `MainContainer` even when the catalog cannot load, and the app bar's `פרופיל` tooltip opens Settings. If, after those merge, the test no longer reaches Settings, adapt the test's boot helper to the new startup; do not edit `main.dart` in this PR.
- **Semantics:** `copyWith(email: x)` with a nullable `x` that is null now clears instead of keeping. Audited on master: the only non-test caller passing `email` is the profile sheet. `Object?` loses the static type check for `email`; a wrong type fails at runtime in the `as String?` cast. Only `email` changes; `displayName`/`avatarData` keep "null means keep" (pinned by a unit test).
- **PR #721 (#674)** edits `settings_screen.dart` (logout dialog) and the D-2 row of `index.md`; no overlap with this plan. No open PR edits the `profile-edit` row of `index.md` or `profile-edit.md`.
