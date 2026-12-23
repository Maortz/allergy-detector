# Issue #564: E2E ADM-03 (avatar) covers the MainContainer profile hand-off to the admin brands avatar — Implementation Plan

> **For agentic workers:** execute this plan task-by-task inline (no sub-agents). Steps use checkbox (`- [ ]`) syntax for tracking. The branch `agent/issue-564-adm03-avatar-wiring` already exists (A3 done); execution starts at Task 1.

**Goal:** A test that goes through the production route `MainContainer._navigateToAdminBrands` fails when `profile: widget.userProfile` is dropped from the `AdminBrandsScreen(...)` it pushes, and passes with it (issue #564; the wiring landed in #561).

**Architecture:** The issue's preferred route, E2E. A new small Suite C case, **`ADM-03 (avatar)`**, in `app/integration_test/suite_c_test.dart`: it stores a display name in SharedPreferences (`PrefsKeys.displayName`) *after* `E2eApp.launch` (which clears the store) and *before* `app.relaunch()` (which re-reads it), promotes the uid, opens admin brands from the drawer (`AdminPage.openBrandsFromDrawer()`, the production path through `MainContainer._navigateToAdminBrands`), and asserts that the `ProfileAvatar` inside the `BrandAppBar` of `AdminBrandsScreen` shows the name's initial and no `Icons.person`. A new page-object finder `AdminPage.brandsBarAvatar` scopes the avatar to the brands screen. A host-side widget test in `app/test/e2e_fixtures/` pins what that finder sees: the initial when the profile is handed over, the person icon when it is not (the regression), and never the avatar of a brand bar on the route below.

**Why not the constructor seam:** the issue allows a `MainContainer` seam "only if the E2E route does not work out". The E2E route works: `E2ePersona.peanutMilk` is untouched, the name lives only in this case's prefs, and `AppShell` reads `PrefsKeys.displayName` at cold start (`app/lib/main.dart`, `_loadProfileAndAllergens`). No `app/lib/**` change is needed.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`, `integration_test`, `shared_preferences`.

**Spec / references:** issue #564; PR #561 (the wiring under test, merged 2026-12-20); `docs/testing/e2e-suite-c.md` (cases and seams tables); `docs/superpowers/specs/2026-05-19-stitch-screens/admin-trusted-brands.md` (TB2, DD-8 brand bar + avatar; behaviour unchanged).

## Planner evidence

The planner applied exactly the code of Tasks 1 and 2 on this branch, ran the checks below, then reverted it, so the executor implements it from this plan:

1. `flutter test test/e2e_fixtures/admin_page_brands_avatar_test.dart test/e2e_fixtures/suite_c_manifest_test.dart`: all passed (3 new + 7 manifest).
2. `flutter analyze lib test integration_test`: no issues.
3. `flutter test --exclude-tags golden`: 2563 passed, 14 skipped. `flutter test --tags golden`: 205 passed (no golden touched).
4. The E2E case itself was **not** run: this agent environment has no Docker daemon and no Supabase CLI, so `scripts/e2e/run.sh` cannot start the local stack. The E2E check is left to CI (see Task 6 and the PR body).

Why the E2E case fails without the wiring: `AdminBrandsScreen` passes `widget.profile` to its `BrandAppBar`, which renders `ProfileAvatar(initial: profile?.displayInitial)`. With `profile:` dropped, `profile` is null, so `ProfileAvatar._fallback` renders `Icon(Icons.person)` and no text; the case's `find.text(SuiteCData.adminDisplayInitial)` expectation then finds nothing and the `Icons.person` expectation finds one. The host-side test's second case pins exactly that rendering.

## Global Constraints

- **Paths:** `<repo>` is the repository root (your checkout). Flutter is at `$HOME/sdk/flutter/bin`; every shell command that runs flutter/dart starts with `export PATH=$HOME/sdk/flutter/bin:$PATH` and runs from `<repo>/app` (e.g. `cd <repo>/app` then the command, in the same call). Never write an absolute local path into committed or published text.
- One verification command per tool call; no `&&` chaining of verify steps.
- `gh` works only through `gh api` (REST). R = `Maortz/allergy-detector`.
- Do not change `app/lib/**`, `supabase/**`, any golden image, `E2ePersona` (`app/integration_test/support/fixtures/e2e_fixtures.dart`) or any other Suite C case. ADM-03 (the search/add/toggle case) keeps its body and its three screenshots.
- `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: no row changes (no screen is altered, see Task 5).
- Staff-level test code: idiomatic Dart, `const` where possible, finders scoped to the screen under test, Hebrew RTL (`Directionality(textDirection: TextDirection.rtl)`), no business logic added anywhere.
- Every commit message ends with exactly `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Never merge, approve, force-push or push to master. Touch no issue but #564.

## Risks

- **Nightly per-test key.** The nightly filer keys tests by case id, so `ADM-03 (avatar)` shares the key `ADM-03` with the main ADM-03 case, exactly as `ADM-01 (pushed screen)` shares `ADM-01`. A failure of either files or comments on the same `ADM-03` issue. This is the existing convention; no filer change.
- **Prefs write before relaunch.** `SharedPreferences.setString` is awaited (web: localStorage; Android: the prefs file), and `E2eApp.relaunch()` calls `SharedPreferences.reload()` before mounting a fresh `MyApp`, the same store path `E2ePersona.applyTo` uses. `AppShell` only writes prefs on a profile update, which this case never triggers before the relaunch.
- **No leak to other cases.** Every case starts with `E2eApp.launch`, whose `persona.applyTo` calls `store.clear()`. ADM-02's `שלום, מנהל` greeting (no name) is unaffected.
- **Not run locally.** The E2E assertion is verified only in CI (`run-e2e` label on the PR, or the nightly after merge). Nightly E2E on master was green on 2026-12-23.
- **Open PRs:** none of the open PRs (#396, #604, #606, #608, #611) touches `suite_c_test.dart`, `admin_page.dart`, `suite_c_data.dart`, `suite_c_shots.dart`, `e2e-suite-c.md` or `test/e2e_fixtures/`. No conflict expected. No DD number, no golden, no a11y skip list involved.

---

### Task 1: `AdminPage.brandsBarAvatar`, the admin display name, and the host-side check (TDD)

**Files:**
- Create: `app/test/e2e_fixtures/admin_page_brands_avatar_test.dart`
- Modify: `app/integration_test/support/pages/admin_page.dart` (imports; new getter after `openBrandsFromDrawer`)
- Modify: `app/integration_test/support/suite_c/suite_c_data.dart` (two constants before `rejectionReason`)

- [ ] **Step 1: Write the failing test.** Create `app/test/e2e_fixtures/admin_page_brands_avatar_test.dart` with exactly:

```dart
import 'package:app/models/brand.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/admin_brands_screen.dart';
import 'package:app/services/brand_service.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/widgets/brand_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../integration_test/support/pages/admin_page.dart';
import '../../integration_test/support/suite_c/suite_c_data.dart';

/// #564: E2E ADM-03 (avatar) asserts the brands screen's brand-bar avatar
/// through [AdminPage.brandsBarAvatar]. These host-side checks pin what that
/// assertion sees: the admin's initial when the route hands the profile over,
/// the person icon when it does not (the regression it guards), and never the
/// avatar of the shell's brand bar on the route below.
void main() {
  /// Mirrors the E2E route: a shell with its own brand bar (another name),
  /// then the brands screen pushed above it.
  Future<void> pushBrandsOverShell(
    WidgetTester tester, {
    UserProfile? profile,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            appBar: BrandAppBar(profile: UserProfile(displayName: 'דנה')),
            body: SizedBox.shrink(),
          ),
        ),
      ),
    );
    final shell = tester.element(find.byType(Scaffold));
    Navigator.of(shell).push(
      MaterialPageRoute<void>(
        builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: AdminBrandsScreen.testable(
            brandService: _FakeBrandService(),
            profile: profile,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inAvatar(AdminPage a, Finder matching) =>
      find.descendant(of: a.brandsBarAvatar, matching: matching);

  testWidgets('with the profile handed over, the avatar shows the initial', (
    tester,
  ) async {
    await pushBrandsOverShell(
      tester,
      profile: const UserProfile(
        displayName: SuiteCData.adminDisplayName,
        isAdmin: true,
      ),
    );
    final a = AdminPage(tester);
    expect(a.brandsBarAvatar, findsOneWidget);
    expect(
      inAvatar(a, find.text(SuiteCData.adminDisplayInitial)),
      findsOneWidget,
    );
    expect(inAvatar(a, find.byIcon(Icons.person)), findsNothing);
  });

  testWidgets(
    'without the profile, the avatar falls back to the person icon, so '
    'ADM-03 (avatar) fails',
    (tester) async {
      await pushBrandsOverShell(tester);
      final a = AdminPage(tester);
      expect(a.brandsBarAvatar, findsOneWidget);
      expect(
        inAvatar(a, find.text(SuiteCData.adminDisplayInitial)),
        findsNothing,
      );
      expect(inAvatar(a, find.byIcon(Icons.person)), findsOneWidget);
    },
  );

  test('the expected initial is the display name initial', () {
    expect(
      const UserProfile(
        displayName: SuiteCData.adminDisplayName,
      ).displayInitial,
      SuiteCData.adminDisplayInitial,
    );
  });
}

class _FakeBrandService extends BrandService {
  _FakeBrandService() : super(_FakeSupabaseClient());

  @override
  Future<List<Brand>> fetchBrands() async => const [
    Brand(id: 'b1', name: 'תנובה'),
  ];
}

class _FakeSupabaseClient extends Fake implements SupabaseClient {}
```

- [ ] **Step 2: Run it and see it fail.**

Run (from `<repo>/app`, with the PATH export): `flutter test test/e2e_fixtures/admin_page_brands_avatar_test.dart`
Expected: FAIL at compile time — `brandsBarAvatar` is not defined for `AdminPage`, and `adminDisplayName` / `adminDisplayInitial` are not defined for `SuiteCData`.

- [ ] **Step 3: Add the Suite C constants.** In `app/integration_test/support/suite_c/suite_c_data.dart`, insert directly before `  static const String rejectionReason = ...`:

```dart
  /// The display name ADM-03 (avatar) stores before its relaunch (#564). No
  /// persona stores a name, and `E2eApp.launch` clears the prefs store, so no
  /// other case sees it.
  static const String adminDisplayName = 'רונית';

  /// The initial the brand-bar avatar shows for [adminDisplayName].
  static const String adminDisplayInitial = 'ר';

```

- [ ] **Step 4: Add the finder.** In `app/integration_test/support/pages/admin_page.dart`:

  1. After the import line `import 'package:app/screens/settings_screen.dart';` add:

```dart
import 'package:app/widgets/brand_app_bar.dart';
import 'package:app/widgets/profile_avatar.dart';
```

  2. Directly after the `openBrandsFromDrawer()` method (before the `/// Types [name] into the open add/edit brand sheet ...` doc comment) add:

```dart
  /// The DD-8 brand-bar avatar of the open admin brands screen (#564).
  ///
  /// Scoped to [AdminBrandsScreen], so the shell's own brand bar on the route
  /// below never matches.
  Finder get brandsBarAvatar => find.descendant(
        of: find.descendant(
          of: find.byType(AdminBrandsScreen),
          matching: find.byType(BrandAppBar),
        ),
        matching: find.byType(ProfileAvatar),
      );

```

- [ ] **Step 5: Run the test and see it pass.**

Run: `flutter test test/e2e_fixtures/admin_page_brands_avatar_test.dart`
Expected: `All tests passed!` (3 tests).

- [ ] **Step 6: Analyze.**

Run: `flutter analyze lib test integration_test`
Expected: `No issues found!`

- [ ] **Step 7: Commit (adds this plan file too).**

```bash
git -C <repo> add app/test/e2e_fixtures/admin_page_brands_avatar_test.dart app/integration_test/support/pages/admin_page.dart app/integration_test/support/suite_c/suite_c_data.dart docs/superpowers/plans/2026-12-23-issue-564-adm03-avatar-wiring.md
```

```bash
git -C <repo> commit -m "test(e2e): AdminPage.brandsBarAvatar finder and its host-side check (#564)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: E2E case `ADM-03 (avatar)` and its screenshot

**Files:**
- Modify: `app/integration_test/support/suite_c/suite_c_shots.dart` (new shot after `adm03Toggled`; add it to `all`)
- Modify: `app/integration_test/suite_c_test.dart` (two imports; new case between ADM-03 and ADM-04 in the `Admin` group)

- [ ] **Step 1: Add the shot.** In `suite_c_shots.dart`, insert directly before `  static const adm04EditRejected = E2eShot(`:

```dart
  static const adm03Avatar = E2eShot(
    id: 'ADM-03-avatar',
    screen: 'admin-trusted-brands',
    description: 'Admin brands opened from the drawer: brand-bar avatar shows '
        "the admin's initial (#564)",
  );
```

and in `static const List<E2eShot> all`, replace

```dart
    adm03Toggled,
    adm04EditRejected,
```

with

```dart
    adm03Toggled,
    adm03Avatar,
    adm04EditRejected,
```

- [ ] **Step 2: Manifest check.**

Run: `flutter test test/e2e_fixtures/suite_c_manifest_test.dart`
Expected: `All tests passed!` (the id matches the #439 pattern, is unique, its case id `ADM-03` is in the expected set, and `admin-trusted-brands` is in the spec index).

- [ ] **Step 3: Add the imports.** In `app/integration_test/suite_c_test.dart`:
  - after `import 'package:app/core/app_keys.dart';` add `import 'package:app/core/prefs_keys.dart';`
  - after `import 'package:integration_test/integration_test.dart';` add `import 'package:shared_preferences/shared_preferences.dart';`

- [ ] **Step 4: Add the case.** In the `group('Admin', ...)`, insert directly before `    testWidgets('ADM-04 brands RLS: writes follow is_admin(), including a mid-session demotion', ...`:

```dart
    // #564: the production route (MainContainer._navigateToAdminBrands) must
    // hand the signed-in profile to the brands screen's brand-bar avatar.
    // Without it the avatar falls back to the person icon.
    testWidgets('ADM-03 (avatar) the brands brand bar shows the signed-in admin initial', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      // Stored after launch (which clears the store) and read by the relaunch.
      await (await SharedPreferences.getInstance())
          .setString(PrefsKeys.displayName, SuiteCData.adminDisplayName);
      await db.setAdmin(await E2eDb.appUid(), isAdmin: true);
      await app.relaunch();
      final a = AdminPage(tester);
      await a.openBrandsFromDrawer();
      await pumpUntilFound(tester, find.text(E2eBrands.trusted.nameHe));
      expect(a.brandsBarAvatar, findsOneWidget);
      expect(find.descendant(of: a.brandsBarAvatar, matching: find.text(SuiteCData.adminDisplayInitial)),
          findsOneWidget);
      expect(find.descendant(of: a.brandsBarAvatar, matching: find.byIcon(Icons.person)), findsNothing);
      await takeShot(tester, SuiteCShots.adm03Avatar);
    });

```

(`E2eApp`, `E2ePersona`, `E2eDb`, `E2eBrands`, `AdminPage`, `pumpUntilFound`, `takeShot`, `SuiteCData`, `SuiteCShots`, `Icons` are already imported by this file.)

- [ ] **Step 5: Analyze (the E2E file compiles only through the analyzer here).**

Run: `flutter analyze lib test integration_test`
Expected: `No issues found!`

- [ ] **Step 6: Commit.**

```bash
git -C <repo> add app/integration_test/suite_c_test.dart app/integration_test/support/suite_c/suite_c_shots.dart
```

```bash
git -C <repo> commit -m "test(e2e): ADM-03 (avatar) asserts the MainContainer profile hand-off to the brands avatar (#564)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Document the case and the seam in `docs/testing/e2e-suite-c.md`

**Files:**
- Modify: `docs/testing/e2e-suite-c.md` (§4 Seams table, §5 Cases table)

- [ ] **Step 1: Seams table.** In the `## 4. Seams` table, add this row directly after the `` `E2eDb.setAdmin(uid, isAdmin:)` `` row, and in that row change `| ADM-02, ADM-03, ADM-04 |` to `| ADM-02, ADM-03, ADM-03 (avatar), ADM-04 |`:

```markdown
| `PrefsKeys.displayName` written between `E2eApp.launch` and `app.relaunch()` | ADM-03 (avatar) | Gives the admin a display name for this case only (#564): `launch` clears the store for every case and no persona stores a name, so other cases and their screenshots keep the person-icon avatar and `שלום, מנהל`. The relaunch re-reads the store, as an app restart would. |
```

- [ ] **Step 2: Cases table.** In the `## 5. Cases` table, add this row directly after the `| ADM-03 | ...` row:

```markdown
| ADM-03 (avatar) | Admin brands opened from the drawer through `MainContainer._navigateToAdminBrands`: the `BrandAppBar` avatar of `AdminBrandsScreen` shows the stored name's initial (`ר`), no person icon, so dropping the route's `profile:` hand-off fails it (#564) | runs |
```

- [ ] **Step 3: Path check.**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 4: Commit.**

```bash
git -C <repo> add docs/testing/e2e-suite-c.md
```

```bash
git -C <repo> commit -m "docs(e2e): Suite C lists ADM-03 (avatar) and its display-name seam (#564)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Full verification

Run each from `<repo>/app` with `export PATH=$HOME/sdk/flutter/bin:$PATH`, one per tool call:

- [ ] **Step 1:** `flutter pub get` — Expected: `Got dependencies!` (no changes to `pubspec.lock`).
- [ ] **Step 2:** `flutter analyze lib test integration_test` — Expected: `No issues found!`
- [ ] **Step 3:** `flutter test` — Expected: `All tests passed!` Record the passed / skipped counts for the PR body (planner baseline before this change: 2563 passed + 14 skipped non-golden, 205 golden; this change adds 3 tests).
- [ ] **Step 4:** `git -C <repo> status --short` — Expected: clean (no regenerated goldens, no stray files).

If a test fails, fix it within the files of Tasks 1–3 only; do not touch `app/lib/**`.

---

### Task 5: A6 — spec tracker

- [ ] **Step 1:** This change adds tests only and alters no screen, so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` keeps every row (Code / V-Spec / V-Art unchanged for `admin-trusted-brands`). Confirm:

Run: `git -C <repo> diff --stat origin/master -- docs/superpowers/specs`
Expected: no output.

---

### Task 6: A7 drift check, A8 push + PR

- [ ] **Step 1 (A7):** `git -C <repo> fetch origin`
- [ ] **Step 2 (A7):** `git -C <repo> log origin/master..HEAD --oneline` — Expected: exactly the three commits of Tasks 1–3. Any other (foreign) commit → stop, release the claim (Task 7, Step 2) and return `STOPPED foreign commits on the branch`.
- [ ] **Step 3:** Check every commit's footer: `git -C <repo> log origin/master..HEAD --format=%B` — each message ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- [ ] **Step 4 (A8):** `git -C <repo> push -u origin agent/issue-564-adm03-avatar-wiring`
- [ ] **Step 5 (A8):** Open the PR (fill the test counts from Task 4, Step 3; one command):

```bash
gh api -X POST repos/Maortz/allergy-detector/pulls -f title="test(e2e): ADM-03 (avatar) covers the MainContainer profile hand-off to the brands avatar (#564)" -f head=agent/issue-564-adm03-avatar-wiring -f base=master -f body="$(cat <<'EOF'
Closes #564

## Summary

- New Suite C case **ADM-03 (avatar)** (`app/integration_test/suite_c_test.dart`): stores a display name (`PrefsKeys.displayName`) after `E2eApp.launch` and before `app.relaunch()`, promotes the uid, opens admin brands from the drawer (the production `MainContainer._navigateToAdminBrands` route) and asserts the `ProfileAvatar` in the `BrandAppBar` of `AdminBrandsScreen` shows the name's initial and no `Icons.person`. Dropping `profile: widget.userProfile` from the route makes the avatar fall back to the person icon, so the case fails.
- New page-object finder `AdminPage.brandsBarAvatar` (scoped to the brands screen) and Suite C constants `SuiteCData.adminDisplayName` / `adminDisplayInitial`; new screenshot `ADM-03-avatar`.
- Host-side check `app/test/e2e_fixtures/admin_page_brands_avatar_test.dart`: with the profile the finder sees the initial; without it the person icon (the regression the E2E case guards); the shell's brand bar below never matches.
- `docs/testing/e2e-suite-c.md`: case row and the display-name seam.
- E2E route taken, as the issue prefers; no `MainContainer` seam, no `app/lib` change. `E2ePersona.peanutMilk` is unchanged; `launch` clears the prefs store for every other case, so other cases, suites and screenshots are unchanged. No golden changed.

## Verification

- `flutter analyze lib test integration_test`: No issues found.
- `flutter test`: <passed> passed, <skipped> skipped (includes goldens; no golden changed).
- New host-side tests: 3 passed; Suite C manifest test passed.
- **E2E not run locally:** this agent environment has no Docker daemon or Supabase CLI, so `scripts/e2e/run.sh` could not start the local stack. The E2E check is left to CI: adding the `run-e2e` label to this PR runs `scripts/e2e/run.sh web` / `android` in the E2E workflow, and the nightly covers it after merge. The fail-without-the-wiring half of the acceptance criterion is shown locally by the host-side test's person-icon case.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
EOF
)" --jq .html_url
```

Before running it, replace `<passed>` and `<skipped>` in the body with the numbers from Task 4, Step 3. Expected output: the PR URL.

---

### Task 7: A9 — comment on the issue and release the claim

- [ ] **Step 1:** Comment (replace `<PR URL>` with the URL from Task 6, Step 5):

```bash
gh api -X POST repos/Maortz/allergy-detector/issues/564/comments -f body="PR opened: <PR URL> — new Suite C case ADM-03 (avatar) asserts the brands brand-bar avatar through the production MainContainer route. The E2E run is left to CI (run-e2e label or the nightly); no local Supabase stack in the agent environment."
```

- [ ] **Step 2:** Release the claim:

```bash
gh api -X DELETE repos/Maortz/allergy-detector/issues/564/labels/agent-in-progress
```

- [ ] **Step 3:** Return `PR_OPENED <PR URL>`.
