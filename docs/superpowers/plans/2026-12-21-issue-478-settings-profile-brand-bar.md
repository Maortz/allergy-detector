# Issue #478 — Settings & Profile: brand bar, no gap under the name, spec aligned (ST1/ST8) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Settings & Profile shows the shared DD-8 brand bar (`BrandAppBar`) instead of the #177 "פרופיל" detail bar. The empty line under the name (an empty email `Text`) is gone. `settings-profile.md` and `index.md` record the maintainer decisions on ST1 (keep the 96 pt avatar with the pencil) and ST8 (keep the isAdmin-gated "נהל מותגים" row).

**Architecture:** `SettingsScreen` keeps its own `Scaffold` (the #177 crash guard) and swaps its inline `AppBar` for the existing `BrandAppBar` (`app/lib/widgets/brand_app_bar.dart`, unchanged). Settings is pushed with a bare `MaterialPageRoute` and has no drawer, so `BrandAppBar` shows no `menu` button by itself (the #474 rule). Following the #481 pattern in `admin_brands_screen.dart`, the screen passes `leading: const BackButton()` only when the route can pop. The bar's avatar is decorative (`onProfilePressed: null`, because we are already on the profile) and reads the screen's local `_userProfile`, so an edit shows at once. The email line and its 4 pt gap are rendered only for a non-empty email. `MainContainer` and `BrandAppBar` are NOT edited (open PR #575 changes both).

**Tech Stack:** Flutter 3.47.7 / Dart, Material 3, `flutter_test`, golden tests (`app/test/goldens/`, tag `golden`).

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md` (§3 row 1, §4.1, §4.3, §7.8 ST1/ST2/ST8), `_components-glossary.md#app-bar` (brand-bar variant), `index.md` row 15. Issue #478, maintainer decisions comment of 2026-12-21:
1. App bar: brand bar per §3 (supersedes the #177 detail bar).
2. ST8: keep the isAdmin-gated settings row (#184); update the spec to match.
3. ST1: keep the 96 pt avatar with the edit pencil; update the spec text to match.
4. ST2 follow-up (the empty gap between the name and "ערוך פרופיל") goes in the same PR.

**Branch / environment:** The worktree `<repo>` (on branch `agent/issue-478-settings-profile-brand-bar`, based on `origin/master` 57731ac) already exists. Execution starts at Task 1. `<repo>` = the worktree root. `<scratchpad>` = the session scratchpad directory the orchestrator gives you (under `/tmp`). Run all Flutter commands as `env -C <repo>/app $HOME/development/flutter/bin/flutter ...` and all git commands as `git -C <repo> ...`. Run ONE shell command per tool call: no `&&`, `;` or `|`. Never `git checkout`/switch branches in the main checkout.

## Global Constraints

- Brand bar = the existing `BrandAppBar` widget, used as is. Do not edit `app/lib/widgets/brand_app_bar.dart`, `app/lib/screens/main_container.dart`, `app/test/goldens/support/golden_hosts.dart` or `app/test/goldens/support/golden_fixtures.dart` (PR #575 edits them). Also leave alone `product_details.dart`, `search_screen.dart`, the `product_details__*`, `active_search__*` and `drawer_admin__*` goldens, and `nav_drawers_golden_test.dart` (PRs #572/#575).
- `index.md`: edit ONLY row `| 15 | Settings & Profile |`. PRs #572/#575 edit other rows of the same file.
- Keep: the 96 pt avatar + primary edit-pencil badge (ST1), the isAdmin-gated "נהל מותגים" row between "מרכז עזרה" and "אודות" (ST8), and SettingsScreen's own `Scaffold` (#177 bare-route regression test must stay green).
- No `menu` button on Settings (it has no drawer). There must be exactly zero `Icons.menu` in the screen, never a dead button.
- Back arrow: `const BackButton()` as `BrandAppBar.leading`, only when `Navigator.of(context).canPop()`. On the root route it is `null`.
- Theme tokens only (`colorScheme.*`, `context.colors.*`, `AppTypography`, `AppSpacing`). No literal colours or font sizes. Hebrew/RTL only. Never add LTR test variants.
- Never `pumpAndSettle` in `search_scan_screen_test.dart` (not touched here). Goldens go through `goldenCases`/`pumpGolden` only.
- Commit trailer, exactly: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`. Never force-push, never push to master, never merge or approve.
- E2E is skipped: the shared local Supabase stack must not be touched. Do not run `scripts/e2e/run.sh` or any `just e2e*` target.
- Never write an absolute home-directory path in code, docs, the PR body or comments. Never write a bare `@name` in GitHub text.

## Review Focus

1. **Profile with no email, or an empty-string email** (the golden fixtures, and every user who skipped the field): "ערוך פרופיל" sits exactly `AppSpacing.sm` under the name, with no blank line. Pinned in Task 1.
2. **Settings mounted as the root route** (tests, a future deep link): no back arrow and no menu button, only the brand text and the avatar. Pinned in Task 2.
3. **Settings pushed from the shell** (the production path): the back arrow is on the RTL right, and tapping it pops back. Pinned in Task 2.
4. **Name edited inside Settings**: the brand-bar avatar initial updates at once, because the bar reads `_userProfile` and not `widget.userProfile`, which goes stale on a pushed route. Pinned in Task 2.
5. **Admin profile on Settings**: the "נהל מותגים" row is still shown, and no menu button appears (Settings has no admin drawer, so no doubled or dead hamburger, cf. #562). Pinned in Task 2.

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `app/lib/screens/settings_screen.dart` | Modify | `BrandAppBar` in place of the inline `AppBar`; email line only for a non-empty email |
| `app/test/widgets/screens/settings_screen_test.dart` | Modify | name→edit-button gap tests (Task 1); scope the #260 avatar finders to the body, since the bar now draws a second avatar (Task 2) |
| `app/test/widgets/screens/settings_brand_bar_test.dart` | Create | brand-bar behaviour on Settings (root / pushed / admin / live avatar) |
| `app/test/goldens/settings_golden_test.dart` | Modify | drop the resolved `// divergence: #478` comments |
| `app/test/goldens/images/settings__*.png` (8) | Regenerate | new bar + no gap |
| `app/test/goldens/images/dialog_logout__open__*.png` (4) | Regenerate | the dialog is drawn over SettingsScreen, so its bar changes |
| `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md` | Modify | §2, §3 row 1, §4.1 (avatar ST1, email), §4.3 (admin row ST8), §7.8 ST1/ST8 + status |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Modify | row 15 only |
| `docs/superpowers/plans/2026-12-21-issue-478-settings-profile-brand-bar.md` | Commit | this plan |

No `integration_test` change is needed: the E2E page objects scope to `find.byType(SettingsScreen)` and leave via system back (`MainShellPage.backToShellRoot`). Nothing looks up the old "פרופיל" title.

---

### Task 0: Preflight

- [ ] **Step 1:** `git -C <repo> status --short --branch`. Expected: `## agent/issue-478-settings-profile-brand-bar...origin/master` and an untracked plan file only.
- [ ] **Step 2:** `env -C <repo>/app $HOME/development/flutter/bin/flutter --version`. Expected: `Flutter 3.47.7`. If it differs, do not regenerate goldens; report STOPPED.
- [ ] **Step 3:** `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`. Expected: `Got dependencies!` (or "Resolving dependencies… Got dependencies").

---

### Task 1: No blank line between the name and "ערוך פרופיל" (ST2 follow-up)

**Files:**
- Modify: `app/lib/screens/settings_screen.dart` (`_buildProfileSection`, the name/email/edit-button `Column` children, currently lines 258-279)
- Test: `app/test/widgets/screens/settings_screen_test.dart`

**Interfaces:** none new. `TestFixtures.sampleProfile` has no email and no displayName (it renders "משתמש").

- [ ] **Step 1: Write the failing tests.** Add `import 'package:app/theme/app_spacing.dart';` to `settings_screen_test.dart`. Then add these three tests inside the existing group, after `'displays user email with Hebrew text'`:

```dart
    testWidgets(
      'no email: "ערוך פרופיל" sits AppSpacing.sm under the name (#478)',
      (tester) async {
        // sampleProfile has no email. An empty email Text used to leave a
        // blank 24 pt line (+4 pt gap) where the removed scan chip sat.
        await tester.pumpWidget(createWidgetUnderTest());

        final name = tester.getRect(find.text('משתמש'));
        final edit = tester.getRect(find.byType(TextButton));
        expect(edit.top - name.bottom, moreOrLessEquals(AppSpacing.sm));
      },
    );

    testWidgets('an empty-string email is treated as no email (#478)', (
      tester,
    ) async {
      testProfile = testProfile.copyWith(email: '');
      await tester.pumpWidget(createWidgetUnderTest());

      final name = tester.getRect(find.text('משתמש'));
      final edit = tester.getRect(find.byType(TextButton));
      expect(edit.top - name.bottom, moreOrLessEquals(AppSpacing.sm));
    });

    testWidgets('with an email: name, email, edit button at 4 / 8 pt (#478)', (
      tester,
    ) async {
      testProfile = testProfile.copyWith(email: 'user@example.com');
      await tester.pumpWidget(createWidgetUnderTest());

      final name = tester.getRect(find.text('משתמש'));
      final email = tester.getRect(find.text('user@example.com'));
      final edit = tester.getRect(find.byType(TextButton));
      expect(email.top - name.bottom, moreOrLessEquals(AppSpacing.xs));
      expect(edit.top - email.bottom, moreOrLessEquals(AppSpacing.sm));
    });
```

- [ ] **Step 2: Run and confirm the first two fail.**
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/settings_screen_test.dart --plain-name "#478"`
Expected: the two "no email" / "empty-string" tests FAIL (gap is 36, expected 8). The "with an email" test PASSES (that layout is unchanged).

- [ ] **Step 3: Implement.** In `_buildProfileSection`, read `final email = _userProfile.email;`. Render `const SizedBox(height: AppSpacing.xs)` and the email `Text` (same style as now) only inside `if (email != null && email.isNotEmpty) ...[ ... ]`. Keep the name `Text`, `const SizedBox(height: AppSpacing.sm)` and the `TextButton.icon` as they are. Add a one-line comment: `// No email → no blank line under the name (#478).`

- [ ] **Step 4: Run the file.**
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/settings_screen_test.dart`
Expected: `All tests passed!`

- [ ] **Step 5: Commit.**
`git -C <repo> add app/lib/screens/settings_screen.dart app/test/widgets/screens/settings_screen_test.dart`
then
`git -C <repo> commit -m "fix(settings): no blank line under the name when there is no email (#478)" -m "The profile card rendered an empty email Text (24 pt line + 4 pt gap) when UserProfile.email was null or empty, leaving a gap where the removed weekly-scans chip used to sit. The email line and its gap now render only for a non-empty email, so the edit-profile button sits 8 pt under the name." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 2: Brand bar on Settings & Profile (§3 row 1)

**Files:**
- Modify: `app/lib/screens/settings_screen.dart` (the `appBar:` of `build`, currently lines 114-122, plus imports)
- Create: `app/test/widgets/screens/settings_brand_bar_test.dart`
- Modify: `app/test/widgets/screens/settings_screen_test.dart` (the three #260 avatar tests)

**Interfaces:**
- Consumes: `BrandAppBar({Key? key, UserProfile? profile, VoidCallback? onProfilePressed, Widget? leading})` with statics `BrandAppBar.brandText` (`'בטוח לאכול'`), `BrandAppBar.menuTooltip` (`'תפריט'`) and `BrandAppBar.profileTooltip` (`'פרופיל'`). With `onProfilePressed == null` the avatar is decorative (no tooltip, no button). The menu shows only if the enclosing `Scaffold` has a `drawer` or an `endDrawer`.
- Produces: nothing new. `SettingsScreen`'s constructor is unchanged.

- [ ] **Step 1: Write the failing tests** in the new file `app/test/widgets/screens/settings_brand_bar_test.dart`:

```dart
import 'package:app/models/user_profile.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/widgets/brand_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_fixtures.dart';

const _openKey = Key('open-settings');

Widget _settings(UserProfile profile) => SettingsScreen(
      userProfile: profile,
      allergens: TestFixtures.sampleAllergens,
      onProfileUpdated: (_) {},
      currentNavIndex: 0,
      onNavIndexChanged: (_) {},
      onAdminBrandsTap: () {},
    );

/// Settings pushed by a bare MaterialPageRoute, as MainContainer does.
Widget _pushedHost(UserProfile profile) => MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: _openKey,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => _settings(profile)),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

Finder _inBar(Finder matching) =>
    find.descendant(of: find.byType(BrandAppBar), matching: matching);

Future<void> _phone(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

void main() {
  group('Settings & Profile brand bar (settings-profile §3 row 1, #478)', () {
    testWidgets('shows the brand bar, not the old "פרופיל" detail bar',
        (tester) async {
      await _phone(tester);
      await tester.pumpWidget(
        MaterialApp(home: _settings(TestFixtures.sampleProfile)),
      );

      expect(find.byType(BrandAppBar), findsOneWidget);
      expect(_inBar(find.text(BrandAppBar.brandText)), findsOneWidget);
      expect(find.text('פרופיל'), findsNothing);
    });

    testWidgets('root route: no back arrow and no menu button', (tester) async {
      await _phone(tester);
      await tester.pumpWidget(
        MaterialApp(home: _settings(TestFixtures.sampleProfile)),
      );

      expect(find.byType(BackButton), findsNothing);
      expect(find.byIcon(Icons.menu), findsNothing);
      expect(find.byTooltip(BrandAppBar.menuTooltip), findsNothing);
    });

    testWidgets('the bar avatar is decorative: we are already on the profile',
        (tester) async {
      await _phone(tester);
      await tester.pumpWidget(
        MaterialApp(home: _settings(TestFixtures.sampleProfile)),
      );

      expect(find.byTooltip(BrandAppBar.profileTooltip), findsNothing);
    });

    testWidgets('pushed: back arrow on the RTL right pops back to the host',
        (tester) async {
      await _phone(tester);
      await tester.pumpWidget(_pushedHost(TestFixtures.sampleProfile));
      await tester.tap(find.byKey(_openKey));
      await tester.pumpAndSettle();

      final back = _inBar(find.byType(BackButton));
      expect(back, findsOneWidget);
      expect(
        tester.getCenter(back).dx,
        greaterThan(tester.getCenter(_inBar(find.text(BrandAppBar.brandText))).dx),
      );
      expect(find.byIcon(Icons.menu), findsNothing);

      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byKey(_openKey), findsOneWidget);
    });

    testWidgets('admin: the "נהל מותגים" row stays and no menu appears (ST8)',
        (tester) async {
      await _phone(tester);
      await tester.pumpWidget(_pushedHost(
        TestFixtures.sampleProfile.copyWith(isAdmin: true, displayName: 'נועה'),
      ));
      await tester.tap(find.byKey(_openKey));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.menu), findsNothing);
      await tester.ensureVisible(find.text('נהל מותגים'));
      expect(find.text('נהל מותגים'), findsOneWidget);
    });

    testWidgets('the bar avatar shows the profile initial', (tester) async {
      await _phone(tester);
      await tester.pumpWidget(MaterialApp(
        home: _settings(
          TestFixtures.sampleProfile.copyWith(displayName: 'דניאל'),
        ),
      ));

      expect(_inBar(find.text('ד')), findsOneWidget);
    });

    testWidgets('a name saved in the edit sheet updates the bar avatar at once',
        (tester) async {
      await _phone(tester);
      await tester.pumpWidget(_pushedHost(TestFixtures.sampleProfile));
      await tester.tap(find.byKey(_openKey));
      await tester.pumpAndSettle();
      // No name yet: the bar avatar is the person icon, no initial.
      expect(_inBar(find.byIcon(Icons.person)), findsOneWidget);

      await tester.tap(find.text('ערוך פרופיל'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(TextField),
            )
            .first,
        'מיכל',
      );
      final save = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('שמור'),
      );
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(_inBar(find.text('מ')), findsOneWidget);
    });
  });
}
```

- [ ] **Step 2: Run and confirm they fail.**
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/settings_brand_bar_test.dart`
Expected: FAIL. No `BrandAppBar` is found, `find.text('פרופיל')` finds one, and the pushed case finds no `BackButton` inside a `BrandAppBar`. The admin "no menu" test may already pass; that is fine.

- [ ] **Step 3: Implement.** In `settings_screen.dart`, add `import '../widgets/brand_app_bar.dart';` and replace the whole `appBar: AppBar(...)` with:

```dart
        // settings-profile §3 row 1: the DD-8 brand bar (#478, replaces the
        // #177 "פרופיל" detail bar). Settings is pushed with no drawer, so
        // BrandAppBar shows no menu (#474). The leading back arrow is the exit
        // (§1, as #481). The avatar is decorative (we are on the profile) and
        // reads the local _userProfile, so edits show at once.
        appBar: BrandAppBar(
          profile: _userProfile,
          leading: Navigator.of(context).canPop() ? const BackButton() : null,
        ),
```

Keep `backgroundColor: colorScheme.surfaceContainer` on the `Scaffold`. Keep the `AppTypography` import (still used).

- [ ] **Step 4: Run the new file.**
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/settings_brand_bar_test.dart`
Expected: `All tests passed!`

- [ ] **Step 5: Run the existing settings tests. Three #260 tests now fail** (the bar draws a second avatar: one more `Icons.person`, or one more `Image`).
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/settings_screen_test.dart`
Expected: FAIL in `renders the saved avatar image on the profile view (#260)`, `falls back to the person placeholder when no avatar is set (#260)` and `falls back to the placeholder for corrupted base64 avatar data (#260)` (found 2, expected 1). If anything else fails, stop and investigate. Do not "fix" unrelated assertions.

- [ ] **Step 6: Scope those three tests to the body.** In `settings_screen_test.dart` add `import 'package:app/widgets/brand_app_bar.dart';` and a helper inside the group:

```dart
    // The brand bar (#478) draws its own avatar; the #260 checks are about
    // the profile card in the scrollable body.
    Finder inBody(Finder matching) => find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: matching,
        );
```

Then change the assertions:
- saved avatar: `expect(inBody(find.byType(Image)), findsOneWidget);` and `expect(inBody(find.byIcon(Icons.person)), findsNothing);`. Also add `expect(find.descendant(of: find.byType(BrandAppBar), matching: find.byType(Image)), findsOneWidget);` (the bar shows the same photo).
- placeholder: `expect(inBody(find.byIcon(Icons.person)), findsOneWidget);`
- corrupted: `expect(find.byType(Image), findsNothing);` stays unscoped (neither avatar decodes), and `expect(inBody(find.byIcon(Icons.person)), findsOneWidget);`

- [ ] **Step 7: Run both files.**
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/settings_screen_test.dart test/widgets/screens/settings_brand_bar_test.dart test/widgets/screens/settings_logout_navigation_test.dart test/widgets/screens/main_container_brand_bar_test.dart`
Expected: `All tests passed!`

- [ ] **Step 8: Analyze.**
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 9: Commit.**
`git -C <repo> add app/lib/screens/settings_screen.dart app/test/widgets/screens/settings_screen_test.dart app/test/widgets/screens/settings_brand_bar_test.dart`
then
`git -C <repo> commit -m "feat(settings): brand bar on Settings & Profile (#478)" -m "Per settings-profile.md section 3 row 1 and the maintainer decision on #478, the pushed Settings route shows the shared BrandAppBar (brand text + 36 pt profile avatar) instead of the #177 'פרופיל' detail bar. Settings has no drawer, so there is no menu button (#474); a leading BackButton appears when the route can pop (#481). The avatar is decorative and follows the screen's local profile, so a name or photo edit shows at once. The screen keeps its own Scaffold (#177). The #260 avatar tests now scope to the body, since the bar draws a second avatar." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 3: Goldens (settings + logout dialog only)

**Files:**
- Modify: `app/test/goldens/settings_golden_test.dart`
- Regenerate: `app/test/goldens/images/settings__{populated,admin,loading}__*.png` (8) and `app/test/goldens/images/dialog_logout__open__*.png` (4)

- [ ] **Step 1: Run all goldens BEFORE updating, to see exactly what changed.**
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden`
Expected: FAIL on exactly these 12 tests and nothing else:
`settings populated {light,dark}__{phone,wide}`, `settings admin {light,dark}__phone`, `settings loading {light,dark}__phone`, `dialog_logout open {light,dark}__{phone,wide}`.
The `dialog_logout` cases are expected to fail too: the D-2 dialog is opened over a real `SettingsScreen`, whose app bar changed. **If any other golden fails** (e.g. `home_dashboard`, `drawer_*`, `admin_brands`, `add_product_success`, `review_*`), stop. This change must not touch any shared widget, so find the cause before going on. Do not regenerate them.

- [ ] **Step 2: Inspect the diffs.** List `<repo>/app/test/goldens/failures/`, then use the Read tool on `settings__populated__light__phone_isolatedDiff.png`, `settings__populated__light__phone_testImage.png` and `dialog_logout__open__light__phone_testImage.png` there. Expected: the bar now reads "בטוח לאכול" (blue) on the right with the person-icon avatar on the left, a white bar with a bottom hairline, no "פרופיל" title, and "ערוך פרופיל" right under the name (no blank line). Nothing else moves except the content shifting up under the profile card.

- [ ] **Step 3: Delete the failures directory** (git-ignored).
Run: `rm -r <repo>/app/test/goldens/failures`

- [ ] **Step 4: Update the golden test comments.** In `app/test/goldens/settings_golden_test.dart`:
  - Doc comment: replace `Admin row per §4 (TB entry).` with `Brand bar per §3 row 1 (#478). The isAdmin-gated admin row is kept per §4.3 (#184, #478).`
  - Delete the line `    // divergence: #478 no brand bar, avatar badge, gap under name (ST1).`
  - Replace `    // divergence: #478 admin row "נהל מותגים" belongs in the admin drawer (ST8).` with `    // Admin row "נהל מותגים" kept on Settings (§4.3, #184, #478).`

- [ ] **Step 5: Regenerate the settings goldens.**
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens --tags golden test/goldens/settings_golden_test.dart`
Expected: `All tests passed!` (8 tests).

- [ ] **Step 6: Regenerate only the logout-dialog goldens.**
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens --tags golden test/goldens/dialogs_golden_test.dart --plain-name "dialog_logout"`
Expected: `All tests passed!` (4 tests). `dialog_wizard_exit` and `dialog_brand_delete` are not run.

- [ ] **Step 7: Confirm only those 12 PNGs changed.**
Run: `git -C <repo> status --short`
Expected modified PNGs: exactly the 8 `settings__*` and 4 `dialog_logout__open__*`, plus `settings_golden_test.dart` and the untracked plan file. Anything else: revert it with `git -C <repo> restore <path>` and investigate.

- [ ] **Step 8: Full golden run.**
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden`
Expected: `All tests passed!` Record the pass count for the PR body.

- [ ] **Step 9: Commit.**
`git -C <repo> add app/test/goldens/settings_golden_test.dart app/test/goldens/images`
then
`git -C <repo> commit -m "test(goldens): regenerate settings and logout-dialog goldens for the brand bar (#478)" -m "Only settings__* (8) and dialog_logout__open__* (4) change: Settings now shows the brand bar and no blank line under the name; the logout dialog is drawn over Settings. The resolved #478 divergence comments are dropped. Linux, Flutter 3.47.7." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 4: Spec and tracker (settings-profile.md, index.md row 15)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 15 only)
- Add: this plan file

Make each change below with the Edit tool (exact `old_string` → `new_string`).

- [ ] **Step 1: `settings-profile.md` §2 layout box.** Replace these lines:
```
│  "בטוח לאכול" logo  ·  hamburger + avatar│
```
→
```
│  "בטוח לאכול" brand · avatar (back arrow │
│  when pushed; no menu: no drawer, #478) │
```
and
```
│    Avatar (64 pt circle, verified badge)│
```
→
```
│    Avatar (96 pt circle, edit pencil)   │
```
and
```
│    Scan-count chip: 24 / סריקות השבוע  │
```
→
```
│    Scan-count chip (hidden until §7.3)  │
│    "ערוך פרופיל" text button            │
```

- [ ] **Step 2: §3 row 1.** Replace this line:
```
| 1 | App bar (brand-bar variant, home logo + hamburger + avatar) | see _components-glossary.md#app-bar | No — shared |
```
with:
```
| 1 | App bar (brand-bar variant: "בטוח לאכול" + avatar; Settings is a pushed route with no drawer, so no hamburger and a leading back arrow, #478) | see _components-glossary.md#app-bar | No — shared (`BrandAppBar`) |
```


- [ ] **Step 3: §4.1 Avatar.** Replace the whole `**Avatar**` bullet list (from `- Circular image widget, diameter 64 pt.` through `  indicating the avatar is tappable to update the photo.`) with:
```
- Circular image widget, diameter 96 pt, with a 4 pt `surfaceContainerLowest`
  ring and a soft shadow.
- Displays the saved photo (`UserProfile.avatarData`, base64) or a person-icon
  placeholder on `primaryContainer`.
- An edit-pencil badge (`edit` Material icon 18 pt, `onPrimary`, on a
  `primary` circle) sits at the bottom-left of the circle (RTL trailing).
  Its labelled hit area ("עריכת פרופיל") is 48 × 48 pt. Tapping it opens the
  profile-edit sheet.
- No `verified_user` badge. Maintainer decision 2026-12-21 (#478, ST1): the
  96 pt avatar with the edit pencil, as in the Stitch art, is canonical.
```

- [ ] **Step 4: §4.1 Email.** After the line `- Below name, gap 4 pt.` (unique in the file, the last **Email** bullet), add:
```
- Omitted together with its gap when `UserProfile.email` is null or empty,
  so the edit-profile entry sits 8 pt under the name (#478).
```

- [ ] **Step 5: §4.3 admin row.** Replace `Repeated five times. A single tappable list tile navigating to a sub-screen.` with:
```
Repeated five times, six for admins. A single tappable list tile navigating to a sub-screen.

**Admin row (admins only).** When `UserProfile.isAdmin` is true, a sixth row
"נהל מותגים" (`store` icon, grey `surfaceContainerHighest` tint) sits between
"מרכז עזרה" and "אודות" and opens Admin Brands (#184). Admins also reach it
from the admin drawer. Maintainer decision 2026-12-21 (#478, ST8): keep the
row on Settings too.
```


- [ ] **Step 6: §7.8 table ST1 and ST8.** Replace the ST1 row:
```
| ST1 | Avatar 64 pt + `verified_user` shield badge overlay (§4.1) | 96 pt avatar, edit pencil only, no verified badge |
```
with:
```
| ST1 | Avatar 64 pt + `verified_user` shield badge overlay (§4.1) | ✅ **RESOLVED 2026-12-21 (#478)** — spec changed to match the code: 96 pt avatar + edit pencil, no verified badge (§4.1) |
```
and the ST8 row:
```
| ST8 | 5 menu rows: נהל אלרגיות / העדפות אפליקציה / היסטוריית תרומות / מרכז עזרה / אודות (§4.3) | extra 6th row "נהל מותגים" (admin); spec puts admin in the admin drawer |
```
with:
```
| ST8 | 5 menu rows: נהל אלרגיות / העדפות אפליקציה / היסטוריית תרומות / מרכז עזרה / אודות (§4.3) | ✅ **RESOLVED 2026-12-21 (#478)** — spec changed to match the code: isAdmin-gated 6th row "נהל מותגים" kept (#184, §4.3) |
```

- [ ] **Step 7: §7.8 status.** After the line starting `**Status 2026-06-09:**`, add a blank line and:
```
**Status 2026-12-21 (#478):** app bar is the brand bar (§3 row 1), replacing the #177 "פרופיל" detail bar; ST1 and ST8 resolved by spec update (maintainer decisions); the blank line under the name (empty email, ST2 follow-up) is gone.
```

- [ ] **Step 8: `index.md` row 15, V-Spec cell.** Replace this text (it occurs once, in row 15):
```
the un-skipped E2E SET-05 settings case) | ⚠ (V-Art 2026-07-01, #375
```
with:
```
the un-skipped E2E SET-05 settings case; #478 (2026-12-21, maintainer decisions): the app bar is now the DD-8 brand bar (`BrandAppBar`, §3 row 1), replacing the #177 "פרופיל" detail bar — Settings keeps its own Scaffold; "בטוח לאכול" + a decorative 36 pt profile avatar that follows edits at once, no `menu` (pushed route with no drawer, as #474), a leading `BackButton` when the route can pop (as #481); ST1 resolved by spec update (96 pt avatar + edit pencil kept, §4.1); ST8 resolved by spec update (isAdmin-gated "נהל מותגים" row kept, §4.3); ST2 follow-up: the email line and its gap render only for a non-empty email, so "ערוך פרופיל" sits 8 pt under the name) | ⚠ (V-Art 2026-07-01, #375
```

- [ ] **Step 9: `index.md` row 15, golden note.** Replace this text (once, in row 15):
```
, divergence #478 |
```
with:
```
; #478 resolved (brand bar as in the art, no blank line under the name, ST1/ST8 written into the spec; `settings__*` and `dialog_logout__open__*` goldens regenerated) |
```
Leave the ⚠ marker: the other listed deltas still stand.

- [ ] **Step 10: Check that only row 15 changed in index.md.**
Run: `git -C <repo> diff --stat docs/superpowers/specs/2026-05-19-stitch-screens/index.md`
Expected: `1 file changed, 1 insertion(+), 1 deletion(-)`.

- [ ] **Step 11: No home paths in docs.**
Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 12: Commit.**
`git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/plans/2026-12-21-issue-478-settings-profile-brand-bar.md`
then
`git -C <repo> commit -m "docs(settings-profile): record the #478 decisions (brand bar, ST1, ST8)" -m "settings-profile.md: section 2/3 describe the brand bar on the pushed route (no drawer, so a back arrow instead of a hamburger); section 4.1 makes the 96 pt avatar with the edit pencil canonical (ST1) and drops the empty email line; section 4.3 documents the isAdmin-gated 'נהל מותגים' row (ST8); section 7.8 marks ST1/ST8 resolved. index.md row 15 notes the change. Adds the implementation plan." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 5: Full verification

- [ ] **Step 1:** `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`. Expected: `Got dependencies!`
- [ ] **Step 2:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`. Expected: `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: `All tests passed!` Record the counts. This includes `test/a11y/ux_guidelines_test.dart`: `settings-profile` has no skip in `ux_known_issues.dart`, and the brand bar already passes the checks on `add-product-success`. If a settings a11y check fails, fix the code. Do not add a skip.
- [ ] **Step 4:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden`. Expected: `All tests passed!`
- [ ] **Step 5:** E2E: **skipped** (the shared local Supabase stack must not be touched). Do not run it.

---

### Task 6: Drift check, push, PR, issue hand-off

- [ ] **Step 1:** `git -C <repo> fetch origin`
- [ ] **Step 2:** `git -C <repo> log origin/master..HEAD --oneline`. Expected: exactly the 4 commits from Tasks 1-4. Any other commit (one not made for #478): stop, release the claim (Step 10) and report `STOPPED foreign commits on branch`.
- [ ] **Step 3:** `git -C <repo> log origin/master..HEAD --format=%B`. Expected: every message ends with `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`, and no message has any other Co-Authored-By line. Also run `git -C <repo> log -1 --format=%B` and check its last line is that trailer.
- [ ] **Step 4:** `git -C <repo> push -u origin agent/issue-478-settings-profile-brand-bar` (plain push, never `--force`).
- [ ] **Step 5: Write the PR body** with the Write tool to `<scratchpad>/pr-478-body.md`. Fill in the real counts from Task 5:

```markdown
Closes #478

## Summary
- `settings_screen.dart`: the app bar is the shared DD-8 brand bar (`BrandAppBar`: "בטוח לאכול" + 36 pt profile avatar) per `settings-profile.md` §3 row 1, replacing the #177 "פרופיל" detail bar (maintainer decision 1). Settings keeps its own `Scaffold` (#177). It is a pushed route with no drawer, so there is no menu button (#474). A leading `BackButton` appears when the route can pop (#481). The avatar is decorative and follows the screen's local profile, so an edit shows at once. `MainContainer` and `BrandAppBar` are not changed.
- ST2 follow-up: the email line and its 4 pt gap render only for a non-empty email. The blank line under the name is gone, and "ערוך פרופיל" sits 8 pt under it.
- ST1 / ST8 (maintainer decisions 2 and 3): the code is unchanged. `settings-profile.md` §4.1 now specifies the 96 pt avatar with the edit pencil, and §4.3 the isAdmin-gated "נהל מותגים" row; §7.8 marks both resolved. `index.md` row 15 updated.
- Tests: new `settings_brand_bar_test.dart` (root / pushed back arrow / no menu for admin / decorative avatar / initial / live update after an edit); gap tests in `settings_screen_test.dart`; the #260 avatar finders now scope to the body (the bar draws a second avatar).

## Regenerated goldens (12, Linux, Flutter 3.47.7)
Before/after: GitHub's image diff for each PNG in the Files changed tab.
- `settings__populated__{light,dark}__{phone,wide}.png` (4)
- `settings__admin__{light,dark}__phone.png` (2)
- `settings__loading__{light,dark}__phone.png` (2)
- `dialog_logout__open__{light,dark}__{phone,wide}.png` (4): the logout dialog is drawn over Settings, so its app bar changed.

All other goldens are unchanged. Before the update, the golden run failed on exactly these 12.

## Verification
- `flutter analyze lib test`: No issues found!
- `flutter test --exclude-tags golden`: <N> passed, <M> skipped, All tests passed!
- `flutter test --tags golden`: <G> passed, All tests passed!
- E2E skipped: shared local Supabase stack not touched.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

- [ ] **Step 6:** `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-478-settings-profile-brand-bar --title "fix(settings): brand bar, no gap under the name, ST1/ST8 spec aligned (#478)" --body-file <scratchpad>/pr-478-body.md`. Record the PR URL.
- [ ] **Step 7:** `gh pr view --repo Maortz/allergy-detector agent/issue-478-settings-profile-brand-bar --json body --jq .body`. Check that the body ends with the Claude Code line and has no `<N>`-style placeholders left.
- [ ] **Step 8:** `gh issue comment 478 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: brand bar on Settings & Profile (no menu on the drawer-less pushed route, back arrow when it can pop), no blank line under the name, and settings-profile.md / index.md updated for the ST1 and ST8 decisions. 12 goldens regenerated (settings__*, dialog_logout__open__*). E2E skipped (shared local Supabase stack not touched)."`
- [ ] **Step 9:** Do not merge, approve, or push again.
- [ ] **Step 10:** `gh issue edit 478 --repo Maortz/allergy-detector --remove-label agent-in-progress`
