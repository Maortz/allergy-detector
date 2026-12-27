# Issue #704: Settings keeps an allergy added in the same visit — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Execute inline, task by task, in this session; do NOT spawn sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking. Run every shell command as its own tool call (never `&&`/`;` chaining). `<repo>` is the repository root: substitute your checkout path when running a command, but keep writing `<repo>` in anything you commit or publish. The branch `agent/issue-704-settings-keeps-allergy-edits` already exists and is checked out (A3 done); start at Task 1.

**Goal:** Every profile change made during one visit to Settings (allergy screen, filter level, profile sheet) is applied to the newest profile, so no change ever writes back an older value of another part.

**Architecture:** The fix stays inside `app/lib/screens/settings_screen.dart`. `_SettingsScreenState._userProfile` becomes the single, always-current profile for the visit: every writer goes through one method that applies a change to `_userProfile`, stores the result and forwards it to `widget.onProfileUpdated`. The allergy screen is opened with `_userProfile` (not the stale `widget.userProfile`) and its callback is routed through that method, merging only the allergen set. `main_container.dart` and `allergen_management_screen.dart` are not changed, so the fix does not overlap PR #695 in code.

**Tech Stack:** Flutter / Dart, `flutter_test` widget tests, `shared_preferences` mock.

**Spec:** issue #704 (acceptance criteria), `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md` §5.3, §5.4, §6.5.

## Global Constraints

- No UI change: no new text, colors, layout or goldens. Existing Hebrew copy stays as is.
- Hebrew RTL only; no LTR variants in tests.
- Business logic stays out of widgets beyond the small state funnel described here; no new packages.
- Never `pumpAndSettle` while `MainContainer` is mounted (the Scan tab's laser animation repeats forever): pump frames in a loop, as `app/test/widgets/screens/main_container_account_test.dart` does.
- `flutter` commands run from `<repo>/app` (use `env -C <repo>/app ...`), one command per tool call.
- Out of scope (issue): the offline allergen catalog (#692, PR #695) and clearing the email in the profile sheet. Do not change the sheet's email behavior.
- Do not edit `app/lib/screens/main_container.dart`, `app/lib/screens/allergen_management_screen.dart`, `app/lib/main.dart` or the `allergen-management` row of `index.md` (all edited by open PRs #695 / #715).

## Review Focus

1. An allergen removed in the allergy screen, then a filter change in the same visit: the allergen must stay removed (test `removed allergen stays removed after a filter change`).
2. Filter level chosen first, then an allergen added: the filter level must be kept (test `filter chosen first is kept when an allergen is added`).
3. Name changed first, then an allergen added: the name must be kept (test `name changed first is kept when an allergen is added`).
4. Allergy screen opened twice in one visit: second opening shows the current counter and selection (test `case B`).
5. The same allergen toggled on and off in one visit, then a filter change: that allergen must not come back (folded into test `removed allergen stays removed after a filter change`, which toggles ביצים on and off before removing חלב).

---

### Task 1: Settings applies every change to the current profile

**Files:**
- Create: `app/test/widgets/screens/settings_same_visit_edits_test.dart`
- Modify: `app/lib/screens/settings_screen.dart` (`_openProfileEdit` ~lines 120-127, `_onFilterSelected` ~lines 525-530, the "נהל אלרגיות" tile ~lines 708-723; add one private method near `_openProfileEdit`)

**Interfaces:**
- Consumes: `MainContainer({userProfile, allergens, onProfileUpdated, ...})` (unchanged), `AllergenManagementScreen({allergens, userProfile, onProfileUpdated})` (unchanged), `ScanHistoryService.record(Product, UserProfile)`, `HomeScreen.recentActivity`, `AllergenCard.isSelected`, `AppKeys.userDrawerRow(DrawerDestination.profile.name)`.
- Produces (private to `_SettingsScreenState`):
  - `void _updateProfile(UserProfile Function(UserProfile current) change)` — computes `change(_userProfile)`, stores it in `_userProfile` (inside `setState` when `mounted`, plain assignment otherwise), then calls `widget.onProfileUpdated(updated)` exactly once.
  - `void _onAllergensChanged(UserProfile edited)` — `_updateProfile((current) => current.copyWith(selectedAllergenIds: edited.selectedAllergenIds))`.

- [ ] **Step 1: Write the failing widget test**

Create `app/test/widgets/screens/settings_same_visit_edits_test.dart`. It mounts the real `MainContainer` under a parent that keeps the profile (like `AppShell`), opens Settings from the drawer and drives the allergy screen. Fixtures and helpers:

```dart
const _gluten = Allergen(id: 'gluten', nameHe: 'גלוטן');
const _milk = Allergen(id: 'milk', nameHe: 'חלב');
const _eggs = Allergen(id: 'eggs', nameHe: 'ביצים');
const _catalog = [_gluten, _milk, _eggs];

final _milkDrink = Product(
  id: 'p-milk',
  nameHe: 'משקה חלב',
  verified: true,
  allergens: [
    ProductAllergen(allergenId: 'milk', allergenNameHe: 'חלב', severity: 'contains'),
  ],
);

const _start = UserProfile(
  hasCompletedOnboarding: true,
  displayName: 'דנה',
  selectedAllergenIds: {'gluten'},
);

/// Keeps the profile like AppShell: every update replaces it and rebuilds
/// MainContainer. [saved] records every update in order.
class _Host extends StatefulWidget {
  const _Host({required this.initial, required this.saved});
  final UserProfile initial;
  final List<UserProfile> saved;
  @override
  State<_Host> createState() => _HostState();
}
// _HostState: `late UserProfile _profile = widget.initial;` build() returns
// MainContainer(userProfile: _profile, allergens: _catalog,
//   onProfileUpdated: (p) { widget.saved.add(p); setState(() => _profile = p); }).
```

Helpers (frames only, never `pumpAndSettle`):
- `_frames(tester)`: 20 × `tester.pump(const Duration(milliseconds: 50))`.
- `_pump(tester, saved, {UserProfile initial = _start})`: `setSurfaceSize(const Size(440, 950))` with teardown reset, then `pumpWidget(MaterialApp(home: _Host(initial: initial, saved: saved)))`, `_frames`.
- `_openSettings(tester)`: `tester.firstState<ScaffoldState>(find.byType(Scaffold)).openDrawer()`, `_frames`, tap `find.byKey(ValueKey<String>(AppKeys.userDrawerRow(DrawerDestination.profile.name)))`, `_frames`.
- `_tapInSettings(tester, String text)`: `final f = find.descendant(of: find.byType(SettingsScreen), matching: find.text(text));` `ensureVisible(f)`, `tap(f)`, `_frames`.
- `_openAllergies(tester)`: `_tapInSettings(tester, 'נהל אלרגיות')`.
- `_toggle(tester, String nameHe)`: tap `find.descendant(of: find.byType(AllergenManagementScreen), matching: find.text(nameHe))`, `_frames`.
- `_back(tester)`: `tester.pageBack()`, `_frames`.
- `_editName(tester, String name)`: `_tapInSettings(tester, 'ערוך פרופיל')`; `enterText(find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextField)).first, name)`; tap `find.text('שמור')`; `_frames`.
- `_homeVerdict(tester)`: `tester.widget<HomeScreen>(find.byType(HomeScreen)).recentActivity!.single.status` (call after leaving Settings with `_back`).
- `_selected(tester, String nameHe)`: `tester.widget<AllergenCard>(find.ancestor(of: find.text(nameHe), matching: find.byType(AllergenCard))).isSelected`.

`setUp`: `SharedPreferences.setMockInitialValues({})`, then `await ScanHistoryService.record(_milkDrink, _start)` (gives the home feed one checked product that contains milk).

Tests in `group('one visit to Settings keeps every change (#704)', ...)`:

```dart
testWidgets('case A: an allergy added, then a filter change', (tester) async {
  final saved = <UserProfile>[];
  await _pump(tester, saved);
  await _openSettings(tester);
  await _openAllergies(tester);
  await _toggle(tester, 'חלב');
  await _back(tester);
  await _tapInSettings(tester, 'בטוח לחלוטין ללא חשש עקבות');

  expect(saved.last.selectedAllergenIds, {'gluten', 'milk'});
  expect(saved.last.productFilterLevel, ProductFilterLevel.safeOnly);
  expect(saved.last.statusFor(_milkDrink), AllergenStatus.avoid);
  await _back(tester); // leave Settings
  expect(_homeVerdict(tester), AllergenStatus.avoid);
});

testWidgets('case B: the allergy screen opened again shows the current selection',
    (tester) async {
  // pump, open Settings, open allergies, toggle חלב, back, open allergies again
  expect(find.text('אלרגנים פעילים: 2'), findsOneWidget);
  expect(_selected(tester, 'חלב'), isTrue);
  await _toggle(tester, 'ביצים');
  expect(saved.last.selectedAllergenIds, {'gluten', 'milk', 'eggs'});
  // back twice to Home
  expect(_homeVerdict(tester), AllergenStatus.avoid);
});

testWidgets('case C: an allergy added, then the name changed', (tester) async {
  // pump, open Settings, open allergies, toggle חלב, back, _editName('נועה')
  expect(saved.last.displayName, 'נועה');
  expect(saved.last.selectedAllergenIds, {'gluten', 'milk'});
  expect(saved.last.statusFor(_milkDrink), AllergenStatus.avoid);
});

testWidgets('removed allergen stays removed after a filter change', (tester) async {
  // initial: _start.copyWith(selectedAllergenIds: {'gluten', 'milk'})
  // open Settings, open allergies, toggle ביצים on and off, toggle חלב (removes it), back,
  // tap 'לא בטוח מכיל אלרגנים'
  expect(saved.last.selectedAllergenIds, {'gluten'});
  expect(saved.last.productFilterLevel, ProductFilterLevel.showAll);
  expect(saved.last.statusFor(_milkDrink), AllergenStatus.safe);
});

testWidgets('filter chosen first is kept when an allergen is added', (tester) async {
  // open Settings, tap 'בטוח לחלוטין ללא חשש עקבות', open allergies, toggle חלב
  expect(saved.last.productFilterLevel, ProductFilterLevel.safeOnly);
  expect(saved.last.selectedAllergenIds, {'gluten', 'milk'});
});

testWidgets('name changed first is kept when an allergen is added', (tester) async {
  // open Settings, _editName('נועה'), open allergies, toggle חלב
  expect(saved.last.displayName, 'נועה');
  expect(saved.last.selectedAllergenIds, {'gluten', 'milk'});
});
```

Each commented body follows the same helper sequence as case A; write it out in full.

- [ ] **Step 2: Run the test to verify it fails**

Run: `env -C <repo>/app flutter test test/widgets/screens/settings_same_visit_edits_test.dart`
Expected: FAIL. Cases A, C and the removed-allergen test fail on the `selectedAllergenIds` expectation (actual `{gluten}` / `{gluten, milk}`), case B fails on `'אלרגנים פעילים: 2'`, the filter-first test fails on `productFilterLevel` (`cautionAndAbove`), and the name-first test fails on `displayName` (`דנה`), because the allergy screen is opened with the profile from when Settings opened. If a test fails for a different reason (finder not found, layout overflow), fix the test helper first, not the app.

- [ ] **Step 3: Implement the funnel in `app/lib/screens/settings_screen.dart`**

- Add `_updateProfile` and `_onAllergensChanged` (signatures in Interfaces) with a short doc comment: Settings is a pushed route built once, so `widget.userProfile` is the profile from when it opened; `_userProfile` is the current one for this visit and every write starts from it (#704).
- `_onFilterSelected(level)`: keep the early return when the level is already selected; replace the copy/setState/forward lines with `_updateProfile((current) => current.copyWith(productFilterLevel: level))`.
- `_openProfileEdit()`: keep `showProfileEditSheet(context, _userProfile)`; on a non-null result call `_updateProfile((current) => current.copyWith(displayName: result.displayName, email: result.email, avatarData: result.avatarData))` (only the sheet's fields; with `copyWith` the email behavior is unchanged, which keeps the email-clearing issue out of scope).
- "נהל אלרגיות" tile: build `AllergenManagementScreen(allergens: widget.allergens, userProfile: _userProfile, onProfileUpdated: _onAllergensChanged)`.
- Leave `_logout` (it intentionally writes `const UserProfile()`), `didUpdateWidget` and the admin row check unchanged.

- [ ] **Step 4: Run the new test to verify it passes**

Run: `env -C <repo>/app flutter test test/widgets/screens/settings_same_visit_edits_test.dart`
Expected: PASS (6 tests).

- [ ] **Step 5: Run the existing Settings and allergy-screen tests**

Run: `env -C <repo>/app flutter test test/widgets/screens/settings_screen_test.dart test/widgets/screens/allergen_management_screen_test.dart test/widgets/screens/settings_logout_navigation_test.dart test/widgets/screens/main_container_account_test.dart`
Expected: all PASS (the filter-chip test still sees exactly one `onProfileUpdated` call per tap; the no-op test still sees zero).

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/screens/settings_screen.dart app/test/widgets/screens/settings_same_visit_edits_test.dart
git -C <repo> commit -m "fix(safety): an allergy added in Settings survives other changes in the same visit (#704)"
```
(one command per tool call; commit body ends with the Co-Authored-By trailer — see A8.)

---

### Task 2: Spec and index (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md` §5.4
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` row 15 (`settings-profile`) only

- [ ] **Step 1: Add to settings-profile.md §5.4** one bullet: "Settings is a pushed route built once. During one visit every change (allergy screen, filter level, profile sheet) is applied to Settings' current profile, never to the profile it was opened with, so a later change cannot write back an older value; the allergy screen always opens with the current selection (#704)."

- [ ] **Step 2: index.md row 15** — append to the V-Spec cell, after the `#647: ...` clause and before its closing `)`: `; #704: every change in one visit (allergy screen, filter, profile sheet) starts from Settings' current profile, so an added allergy is no longer lost when the filter or name changes next; covered through the real MainContainer by \`settings_same_visit_edits_test.dart\``. Code/V-Art columns unchanged (no visual change). Do not touch any other row (PR #695 edits the `allergen-management` and `home-dashboard` rows).

- [ ] **Step 3: Path check** — Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` — Expected: no output.

- [ ] **Step 4: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(settings): every change in one visit starts from the current profile (#704)"
```

---

### Task 3: Full verification

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get` — Expected: exits 0.
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] **Step 3:** Run: `env -C <repo>/app flutter test --exclude-tags golden` — Expected: all tests pass.
- [ ] **Step 4:** Run: `env -C <repo>/app flutter test --tags golden test/goldens/settings_golden_test.dart test/goldens/allergen_management_golden_test.dart` — Expected: PASS with no golden changes (no visual change; if the host is not Linux + Flutter 3.47.7, note it in the PR body and skip instead of regenerating).

---

### Task 4: Drift check, PR, issue (A7–A9)

- [ ] **A7 drift check:** Run `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's commits (plan commit + Task 1 + Task 2). Any foreign commit → release the claim and return `STOPPED foreign commits on branch`.
- [ ] **A8 push and PR:** `git -C <repo> push -u origin agent/issue-704-settings-keeps-allergy-edits`, then `gh pr create --repo Maortz/allergy-detector --base master --title "fix(safety): an allergy added in Settings is no longer lost by the next change (#704)" --body-file <tmp file>`. Body: `Closes #704`; summary (Settings' current profile is the single source for the visit; allergy screen opens with it and merges only the allergen set; filter and profile sheet write from it; no change to `main_container.dart` / `allergen_management_screen.dart`, so no code overlap with #695); the new test and the cases it covers (A, B, C, removal, reverse direction); analyze/test/golden results; no goldens changed. End the body with the PR attribution line from your session instructions. Every commit message ends with the Co-Authored-By trailer from your session's attribution instructions (the skill's default is `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`).
- [ ] **A9:** `gh issue comment 704 --repo Maortz/allergy-detector --body "PR: <url>"`, then `gh issue edit 704 --repo Maortz/allergy-detector --remove-label agent-in-progress`.

---

## Risks and overlaps

- **PR #695 (#692, offline catalog)** changes `main_container.dart` (wraps the Settings route in a `ValueListenableBuilder` with a captured profile) and `allergen_management_screen.dart` (a comment at lines 54-57) plus the `home-dashboard` and `allergen-management` rows of `index.md`. This plan edits none of those, so no textual conflict is expected. Behaviorally the fix composes with #695: its builder rebuilds `SettingsScreen` with the same captured profile instance, `UserProfile` has no `==` override, so `didUpdateWidget` does not reset `_userProfile` and edits made in the visit survive a catalog refresh. #695's `AppShell` also re-applies `isAdmin` on every update, so an older `isAdmin` copied by Settings cannot win. `MainContainer`'s new optional params in #695 have defaults, so the new test compiles on either base.
- **PR #715 (#702)** edits `main.dart` only on the app side; no overlap.
- **PR #691 (#681)** edits `main_container.dart` (camera visibility) and **#694/#696/#697/#711** do not touch these files; none edits index.md row 15 or `settings-profile.md`.
- `didUpdateWidget` still copies a *changed* `widget.userProfile` into `_userProfile`. If a future parent rebuilds Settings with a different but older profile, that would reintroduce the bug; out of scope here because no current parent does so.
- The new test pumps `MainContainer` without Supabase (account and fetchers null), like `main_container_account_test.dart`; Settings' account card is then hidden, which moves the filter card up but `ensureVisible` handles scrolling.
