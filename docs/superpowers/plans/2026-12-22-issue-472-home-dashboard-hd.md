# Issue #472: Home dashboard HD1-HD5 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the home dashboard deltas HD1-HD5 from issue #472. Where the code and the Stitch art agree, keep the code and correct the spec. Where the spec and the art agree against the code, implement the change. Then bring `home-dashboard.md` and the home-dashboard row of `index.md` in line with the code.

**Architecture:** The greeting and count copy rules go into a pure helper (`HomeGreeting`) that has unit tests. `HomeScreen` only lays the copy out. A private `_HeroCard` shell holds the white card decoration, and the loaded content and the loading skeleton share it. The quick-scan band keeps its colours. Only its icons change.

**Tech Stack:** Flutter 3.47.7 / Dart 3, flutter_test, golden tests (`app/test/goldens/`, tag `golden`).

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/home-dashboard.md` (§2, §3, §4, §7), issue #472, and the maintainer decision of 2026-12-21: neither `index.md` nor §7 is authoritative, and the code plus its tests are the source of truth.

**Workspace:** the worktree `<repo>` is already on branch `agent/issue-472-home-dashboard-hd`, created from origin/master e32b5a6. Do **not** create or switch branches. Execution starts at Task 1. `<repo>` stands for the worktree root in every path and command below.

## Verdicts (decided during planning, binding on the executor)

Evidence for each verdict: the code (`app/lib/screens/home_screen.dart`), the goldens (`home__*.png`), the Stitch art `4cbae145a6a34837ab47bdec527b10df` (read via `get_screen`/`download_file`), the drawer header in `drawer_user_screen.dart:153`, DD-18, and git history. No DD and no merged issue chose the current HD1-HD5 rendering. It comes from the initial redesign (6282122). #291 only migrated its colours. The `index.md` claim "HD1-HD8 all resolved" cites #77/#261/#291, and none of those touched the greeting, the hero card or the band.

| HD | Code before | Art | Spec | Verdict |
|---|---|---|---|---|
| HD1 greeting | small "בוקר טוב," + big name, fallback name "משתמש" | small "שלום, דניאל" + big "בוקר טוב!" | "שלום, {displayName}" + time line, fallback "שלום!" | **Implemented** text "שלום, {name}" (small) + "{time}!" (big), keeping the code's and the art's hierarchy. **Doc-fixed:** the fallback stays "משתמש" (same as the drawer header `שלום, ${userName ?? 'משתמש'}` and Settings). §2/§3 hierarchy is corrected. §7.2 hour bands are corrected to the code (00-11 / 12-16 / 17-23, pinned by `clock_driven_ui_test.dart`, #430). |
| HD2 hero card | no white card; status+chips in a green card | white card (`surface-container-lowest`, border, shadow, radius 12) with the greeting **outside** it | white card wrapping the greeting too | **Implemented** the white card (radius 12, `outlineVariant` border, soft shadow). **Doc-fixed:** the greeting stays above the card (code and art agree). |
| HD3 status row | inside the green card, `safeText` | inside the white card, green-teal text | inside the white card, primary icon | **Implemented** the row moves into the white card. **Kept** the `safeText` colour, because code and art agree on a green "active" signal. Spec colour doc-fixed. |
| HD4 count label | absent | "ניטור פעיל של 5 אלרגנים" | "ניטור פעיל של {N} אלרגנים" | **Implemented**, with N = number of rendered chips. The singular reads "ניטור פעיל של אלרגן אחד". Hidden when no allergen is selected ("לא נבחרו אלרגנים" stays). |
| HD5 quick-scan band | `primaryContainer` band, `qr_code_scanner`, `arrow_forward_ios` | solid `primary-container` band, `photo_camera`, `chevron_left` | `#EBF4FF` band, `photo_camera`, `chevron_left` | **Kept** the solid `primaryContainer` band (code and art agree). `#EBF4FF` is doc-fixed, so no new colour token and no edit to `app_colors.dart`, which #584 touches. **Implemented** the `photo_camera` icon and the forward chevron `Icons.chevron_right` (DD-18). |

## Global Constraints

- All UI copy is hard-coded Hebrew. Use exactly the strings in this plan: "שלום, ", "משתמש", "בוקר טוב!", "צהריים טובים!", "ערב טוב!", "ניטור פעיל של {N} אלרגנים", "ניטור פעיל של אלרגן אחד", "הפרופיל שלך פעיל", "לא נבחרו אלרגנים".
- RTL only. Never add LTR test variants.
- Colours come from `Theme.of(context).colorScheme` or `context.colors`. Text styles come from `AppTypography`, spacing from `AppSpacing`. No hex literals. Do not edit `app/lib/theme/app_colors.dart` (open PR #584).
- Do not touch `search_scan_screen.dart`, `scanner_service.dart`, `app_colors.dart`, `app_colors_ext_test.dart`, search_scan goldens, `search-scan.md`, `app/lib/utils/app_dialogs.dart`, or any add-product or supabase files.
- In `index.md`, change only the home-dashboard row (row 1, line 25).
- Run ONE shell command per tool call: no `&&`, `;` or pipes. Use `git -C <repo>` and `env -C <repo>/app`. The Flutter binary is `$HOME/development/flutter/bin/flutter`.
- Every commit ends with exactly the trailer line `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- E2E is **skipped**: do not run `scripts/e2e/run.sh` and do not touch the local Supabase stack (port 54321) or the hosted project. Task 2 still fixes the E2E page object statically.
- Never merge, approve, force-push or push to master. Never write a bare `@name` in GitHub text.

## Review Focus

1. **Duplicate "שלום, {name}" text when the drawer opens over Home.** E2E `MainShellPage.drawerGreeting` uses a global `find.text('שלום, $name')` with `findsOneWidget` (suite_a SET-03). Task 2 scopes it to `DrawerUserScreen`.
2. **Blank display name** (`'   '` or `''`). This must render "שלום, משתמש" and never "שלום, ". Pinned in Task 1.
3. **Exactly one selected allergen.** Must read "ניטור פעיל של אלרגן אחד" and not "1 אלרגנים". Pinned in Task 1.
4. **Selected id missing from the catalog.** The count must equal the chips shown, which is the resolved list and not `selectedAllergenIds.length`. Pinned in Task 2.
5. **Loading state.** The greeting stays visible, the skeleton sits inside the same white hero card (no layout jump), and "הפרופיל שלך פעיל" is hidden. Pinned in Task 2.

---

## File Structure

- Create `app/lib/utils/home_greeting.dart`: pure copy rules (hello line, time-of-day line, monitored-allergen count label).
- Create `app/test/unit/utils/home_greeting_test.dart`.
- Modify `app/lib/screens/home_screen.dart`: welcome section, `_HeroCard` shell, status content with the count label, skeleton inside the shell, band icons, two `@visibleForTesting` keys.
- Modify `app/test/widgets/screens/home_screen_test.dart` and `app/test/widgets/screens/clock_driven_ui_test.dart`: new copy and the HD2-HD5 assertions.
- Modify `app/integration_test/support/pages/main_shell_page.dart`: scope `drawerGreeting` to the drawer.
- Modify `app/test/goldens/home_states_golden_test.dart`: drop the two `// divergence: #472 …` comments.
- Regenerate goldens: `home__*` (8 files) and `drawer_user__open__*` / `drawer_admin__open__*` (8 files; Home is visible behind the drawer scrim).
- Modify `docs/superpowers/specs/2026-05-19-stitch-screens/home-dashboard.md` (§2, §3, §4, §6, §7) and `index.md` row 1.

---

### Task 1: `HomeGreeting` copy helper

**Files:**
- Create: `app/lib/utils/home_greeting.dart`
- Test: `app/test/unit/utils/home_greeting_test.dart`

**Interfaces:**
- Produces:
  - `abstract final class HomeGreeting` (same style as `AppKeys`)
  - `static const String fallbackName = 'משתמש';`
  - `static String hello(String? displayName)` returns `'שלום, <trimmed name>'`, or `'שלום, משתמש'` when the name is null or blank.
  - `static String timeOfDay(int hour)` returns `'בוקר טוב!'` for hour < 12, `'צהריים טובים!'` for hour < 17, else `'ערב טוב!'` (same bands as the current `_greeting`).
  - `static String monitoredAllergens(int count)` returns `'ניטור פעיל של אלרגן אחד'` when count == 1, else `'ניטור פעיל של $count אלרגנים'`.

- [ ] **Step 1: Write the failing test** `app/test/unit/utils/home_greeting_test.dart`

```dart
import 'package:app/utils/home_greeting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('HomeGreeting.hello (HD1)', () {
    test('prefixes the display name', () {
      expect(HomeGreeting.hello('דניאל'), 'שלום, דניאל');
    });
    test('trims the display name', () {
      expect(HomeGreeting.hello('  דניאל '), 'שלום, דניאל');
    });
    test('null falls back to the drawer/settings name', () {
      expect(HomeGreeting.hello(null), 'שלום, משתמש');
    });
    test('blank falls back too', () {
      expect(HomeGreeting.hello('   '), 'שלום, משתמש');
      expect(HomeGreeting.hello(''), 'שלום, משתמש');
    });
  });

  group('HomeGreeting.timeOfDay (§7.2 bands)', () {
    test('00-11 morning', () {
      expect(HomeGreeting.timeOfDay(0), 'בוקר טוב!');
      expect(HomeGreeting.timeOfDay(11), 'בוקר טוב!');
    });
    test('12-16 afternoon', () {
      expect(HomeGreeting.timeOfDay(12), 'צהריים טובים!');
      expect(HomeGreeting.timeOfDay(16), 'צהריים טובים!');
    });
    test('17-23 evening', () {
      expect(HomeGreeting.timeOfDay(17), 'ערב טוב!');
      expect(HomeGreeting.timeOfDay(23), 'ערב טוב!');
    });
  });

  group('HomeGreeting.monitoredAllergens (HD4)', () {
    test('plural', () {
      expect(HomeGreeting.monitoredAllergens(5), 'ניטור פעיל של 5 אלרגנים');
      expect(HomeGreeting.monitoredAllergens(2), 'ניטור פעיל של 2 אלרגנים');
    });
    test('singular', () {
      expect(HomeGreeting.monitoredAllergens(1), 'ניטור פעיל של אלרגן אחד');
    });
  });
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/utils/home_greeting_test.dart`
Expected: FAIL (compilation error: `home_greeting.dart` not found).

- [ ] **Step 3: Implement `app/lib/utils/home_greeting.dart`** with the Interfaces above. Pure Dart with no Flutter import. Add a class dartdoc that cites `home-dashboard.md §7.1/§7.2`, HD1 and HD4, and notes that `fallbackName` matches the drawer header and Settings.

- [ ] **Step 4: Run it to verify it passes**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/utils/home_greeting_test.dart`
Expected: all tests pass.

- [ ] **Step 5: Commit** (one command per call)

`git -C <repo> add app/lib/utils/home_greeting.dart app/test/unit/utils/home_greeting_test.dart`
`git -C <repo> commit -m "feat(home): HomeGreeting copy helper for greeting and monitored-allergen label (#472)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 2: Home screen layout for HD1-HD5, tests and the E2E page object

**Files:**
- Modify: `app/lib/screens/home_screen.dart` (`_HomeScreenState` lines 69-278, `_SafetyStatusSkeleton` lines 434-464)
- Modify: `app/test/widgets/screens/home_screen_test.dart`
- Modify: `app/test/widgets/screens/clock_driven_ui_test.dart` (lines 34, 40)
- Modify: `app/integration_test/support/pages/main_shell_page.dart` (line 94)

**Interfaces:**
- Consumes: `HomeGreeting.hello`, `HomeGreeting.timeOfDay`, `HomeGreeting.monitoredAllergens` (Task 1).
- Produces, on `HomeScreen`:
  - `@visibleForTesting static const heroCardKey = ValueKey<String>('home.heroCard');`
  - `@visibleForTesting static const quickScanBandKey = ValueKey<String>('home.quickScanBand');`
  - These are not `AppKeys` entries; `AppKeys` is the E2E public API and is unchanged.

- [ ] **Step 1: Update existing assertions and add the failing tests in `home_screen_test.dart`**

Add the imports `package:app/theme/app_colors.dart` and `package:app/widgets/allergen_chip.dart`.

Change the existing tests:
- `'displays greeting based on time of day'`: expect `find.text('$expectedGreeting!')` (the `!` replaces `,`).
- `'displays user name'` → rename it to `'greets "שלום, משתמש" when no display name is set (HD1)'` and expect `find.text('שלום, משתמש')` to find one widget.

Add these tests inside the main group:

```dart
testWidgets('greets the display name with "שלום," (HD1)', (tester) async {
  await tester.pumpWidget(createWidgetUnderTest(
    profile: testProfile.copyWith(displayName: 'דניאל'),
  ));
  expect(find.text('שלום, דניאל'), findsOneWidget);
  expect(find.text('דניאל'), findsNothing);
});

testWidgets('status, count label and chips sit in the white hero card (HD2-HD4)',
    (tester) async {
  await tester.pumpWidget(createWidgetUnderTest(theme: buildAppTheme()));
  final card = find.byKey(HomeScreen.heroCardKey);
  expect(card, findsOneWidget);
  for (final text in ['הפרופיל שלך פעיל', 'ניטור פעיל של 2 אלרגנים', 'גלוטן', 'חלב']) {
    expect(find.descendant(of: card, matching: find.text(text)), findsOneWidget);
  }
  // The greeting stays above the card (code + art).
  expect(find.descendant(of: card, matching: find.text('שלום, משתמש')), findsNothing);

  final deco = tester.widget<Container>(card).decoration! as BoxDecoration;
  final theme = buildAppTheme();
  expect(deco.color, theme.colorScheme.surfaceContainerLowest);
  expect(deco.color, isNot(AppColorsExt.light().safeBackground));
  expect(deco.borderRadius, BorderRadius.circular(12));
  expect(deco.border, isNotNull);
  expect(deco.boxShadow, isNotEmpty);
});

testWidgets('count label counts rendered chips, not unknown ids (HD4)', (tester) async {
  await tester.pumpWidget(createWidgetUnderTest(
    profile: testProfile.copyWith(selectedAllergenIds: {'1', '2', 'missing'}),
  ));
  expect(find.byType(AllergenChip), findsNWidgets(2));
  expect(find.text('ניטור פעיל של 2 אלרגנים'), findsOneWidget);
});

testWidgets('single allergen reads "אלרגן אחד" (HD4)', (tester) async {
  await tester.pumpWidget(createWidgetUnderTest(
    profile: testProfile.copyWith(selectedAllergenIds: {'1'}),
  ));
  expect(find.text('ניטור פעיל של אלרגן אחד'), findsOneWidget);
});

testWidgets('no allergens: no count label, empty copy instead (HD4)', (tester) async {
  await tester.pumpWidget(createWidgetUnderTest(
    profile: testProfile.copyWith(selectedAllergenIds: <String>{}),
  ));
  expect(find.textContaining('ניטור פעיל'), findsNothing);
  expect(find.text('לא נבחרו אלרגנים'), findsOneWidget);
});

testWidgets('quick-scan band: primaryContainer, photo_camera, forward chevron (HD5)',
    (tester) async {
  await tester.pumpWidget(createWidgetUnderTest(theme: buildAppTheme()));
  final band = find.byKey(HomeScreen.quickScanBandKey);
  expect(find.descendant(of: band, matching: find.byIcon(Icons.photo_camera)), findsOneWidget);
  expect(find.descendant(of: band, matching: find.byIcon(Icons.chevron_right)), findsOneWidget);
  expect(find.byIcon(Icons.qr_code_scanner), findsNothing);
  expect(find.byIcon(Icons.arrow_forward_ios), findsNothing);
  final deco = tester.widget<Container>(band).decoration! as BoxDecoration;
  expect(deco.color, buildAppTheme().colorScheme.primaryContainer);
});
```

`copyWith(displayName:)` and `copyWith(selectedAllergenIds:)` must exist on `UserProfile`. Check `app/lib/models/user_profile.dart` first. If `displayName` is not a `copyWith` parameter, build the profile with the `UserProfile(...)` constructor instead. Do not change the model.

In the `'isLoading renders shimmer skeletons'` test, add:

```dart
expect(find.byKey(HomeScreen.heroCardKey), findsOneWidget);
expect(find.descendant(of: find.byKey(HomeScreen.heroCardKey),
    matching: find.byType(SkeletonBox)), findsAtLeastNWidgets(1));
expect(find.text('שלום, משתמש'), findsOneWidget); // greeting stays visible
```

In `clock_driven_ui_test.dart`, line 34 expects `'בוקר טוב!'` and line 40 expects `'ערב טוב!'`.

`buildAppTheme` already comes from the existing `package:app/theme/app_theme.dart` import.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/home_screen_test.dart`
Expected: FAIL (`heroCardKey` / `quickScanBandKey` undefined).

- [ ] **Step 3: Implement in `app/lib/screens/home_screen.dart`**

- Import `../utils/home_greeting.dart`. Add the two keys from the Interfaces block to `HomeScreen`.
- `_greeting` becomes `HomeGreeting.timeOfDay(AppServicesScope.of(context).clock.now().hour)`. Delete `_userName`.
- `_buildWelcomeSection`: line 1 is `HomeGreeting.hello(widget.userProfile.displayName)` in `AppTypography.bodyLg` / `onSurfaceVariant`. Line 2 is `_greeting` in `AppTypography.h1` / `onSurface`. Same styles as today, new strings.
- New private `class _HeroCard extends StatelessWidget` with `const _HeroCard({required this.child})`. It renders a `Container(key: HomeScreen.heroCardKey, width: double.infinity, padding: EdgeInsets.all(AppSpacing.md))` with this `BoxDecoration`: `color: colorScheme.surfaceContainerLowest`, `borderRadius: BorderRadius.circular(12)`, `border: Border.all(color: colorScheme.outlineVariant)`, and `boxShadow: [BoxShadow(color: colorScheme.shadow.withValues(alpha: 0.06), blurRadius: 8, offset: Offset(0, 2))]`.
- `build`: replace the `isLoading ? _SafetyStatusSkeleton : _buildSafetyStatusCard()` branch with `_HeroCard(child: widget.isLoading ? const _SafetyStatusSkeleton() : _buildSafetyStatusContent())`.
- `_buildSafetyStatusCard` → `_buildSafetyStatusContent`. It returns the Column only, with the green `Container` decoration removed. The status row is unchanged (`Icons.verified_user` and the h3 text in `appColors.safeText`, text wrapped in `Flexible`). Then `SizedBox(height: AppSpacing.md)`. If `selected.isEmpty`, show the existing "לא נבחרו אלרגנים" text. Otherwise show `Text(HomeGreeting.monitoredAllergens(selected.length), style: AppTypography.labelBold.copyWith(color: colorScheme.onSurface))`, then `SizedBox(height: AppSpacing.sm)`, then the existing `Wrap` of chips.
- `_SafetyStatusSkeleton`: drop its own `Container` decoration and return the inner `Column` only (it now sits inside `_HeroCard`). Add one `SkeletonBox(width: 140, height: 14)` plus `SizedBox(height: AppSpacing.sm)` before the pill row, to stand for the count label. Keep it `const`.
- `_buildQuickScanCard`: put `key: HomeScreen.quickScanBandKey` on the inner `Container` (the one with the `primaryContainer` decoration). Change `Icons.qr_code_scanner` → `Icons.photo_camera` (keep `onPrimary`, size 32, and the `primary` tile). Change `Icons.arrow_forward_ios` → `Icons.chevron_right` (DD-18: it mirrors under RTL to point left = forward; keep `onPrimaryContainer`, size 20). Colours are unchanged.

- [ ] **Step 4: Fix the E2E page object** `app/integration_test/support/pages/main_shell_page.dart:94`

Home now shows "שלום, {name}" too, so scope the finder to the drawer:

```dart
Finder drawerGreeting(String name) => find.descendant(
      of: find.byType(DrawerUserScreen),
      matching: find.text('שלום, $name'),
    );
```

(`DrawerUserScreen` is already imported.) The admin drawer greeting (`AdminPage.greetingDefault = 'שלום, מנהל'`) cannot collide, because Home falls back to "משתמש", not "מנהל".

- [ ] **Step 5: Run the touched test files**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/home_screen_test.dart`
Expected: all pass.
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/clock_driven_ui_test.dart`
Expected: all pass.
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/a11y/ux_guidelines_test.dart`
Expected: all pass (`rtlChevrons` accepts `chevron_right`; no overflow at 1.3x/2.0x; contrast: `safeText` `#137333` on white passes AA). If a contrast or overflow check fails on Home, fix the code. Do **not** add an entry to `ux_known_issues.dart`.

- [ ] **Step 6: Analyze**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test integration_test`
Expected: `No issues found!`

- [ ] **Step 7: Commit**

`git -C <repo> add app/lib/screens/home_screen.dart app/test/widgets/screens/home_screen_test.dart app/test/widgets/screens/clock_driven_ui_test.dart app/integration_test/support/pages/main_shell_page.dart`
`git -C <repo> commit -m "fix(home): hello greeting, white hero card with allergen count, camera band icon (HD1-HD5) (#472)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 3: Full verification and golden regeneration

**Files:**
- Modify: `app/test/goldens/home_states_golden_test.dart` (delete the two lines `// divergence: #472 greeting, hero card, quick-scan band (HD1-HD5).`)
- Regenerate: `app/test/goldens/images/home__*.png`, `drawer_user__open__*.png`, `drawer_admin__open__*.png`

- [ ] **Step 1:** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`. Expected: success.
- [ ] **Step 2:** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: 0 failures. Record the passed/skipped counts for the PR.
- [ ] **Step 3:** Run `$HOME/development/flutter/bin/flutter --version`. Expected: `Flutter 3.47.7`. If not, STOP and return `FAILED wrong Flutter version for goldens`.
- [ ] **Step 4:** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden`. Expected: failures **only** in `home_dashboard_golden_test.dart`, `home_states_golden_test.dart` and `nav_drawers_golden_test.dart` (Home is visible behind the drawer scrim). Open a few `app/test/goldens/failures/*_testImage.png` to confirm the new layout: "שלום, …" small line, "בוקר טוב!" headline, white card with the count label, blue band with the camera icon. If any other golden file fails, STOP and investigate. Never regenerate an unexplained diff.
- [ ] **Step 5:** Delete the two `// divergence: #472 …` comment lines in `home_states_golden_test.dart`.
- [ ] **Step 6:** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/home_dashboard_golden_test.dart`
- [ ] **Step 7:** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/home_states_golden_test.dart`
- [ ] **Step 8:** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/nav_drawers_golden_test.dart`
- [ ] **Step 9:** Run `git -C <repo> status --porcelain -- app/test/goldens/images`. Expected: only the `home__*` (8) and `drawer_user__open__*` / `drawer_admin__open__*` (8) PNGs are modified. Record the list for the PR.
- [ ] **Step 10:** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden`. Expected: all pass.
- [ ] **Step 11:** Delete `<repo>/app/test/goldens/failures/` if present. It is git-ignored: `rm -r <repo>/app/test/goldens/failures`.
- [ ] **Step 12: Commit**

`git -C <repo> add app/test/goldens/home_states_golden_test.dart app/test/goldens/images`
`git -C <repo> commit -m "test(goldens): regenerate home and drawer-over-home goldens for HD1-HD5 (#472)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

E2E: **skipped**. Per the run rules, the local Supabase stack and the hosted project are off-limits. The only E2E-relevant change (`drawerGreeting` scoping) is analyzed in Task 2 Step 6.

---

### Task 4 (A6): Correct `home-dashboard.md` and the index.md home-dashboard row

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/home-dashboard.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 1 / line 25 **only**)

- [ ] **Step 1: home-dashboard.md §2.** Replace the "Hero greeting card" subsection with two subsections:
  - **Greeting (above the hero card):** line 1 "שלום, דניאל" in `AppTypography.bodyLg`, `onSurfaceVariant` (fallback "שלום, משתמש", same as the drawer header). Line 2 "בוקר טוב!" in `AppTypography.h1`, `onSurface` (time-of-day per §7.2). Hierarchy follows the Stitch art and the code.
  - **Hero card:** `surfaceContainerLowest` (white), radius 12, 1 pt `outlineVariant` border, shadow `shadow` @ 6% / blur 8 / offset (0,2), padding 16. Contents: the status row (`verified_user` + "הפרופיל שלך פעיל", `AppTypography.h3`, `context.colors.safeText`), then "ניטור פעיל של {N} אלרגנים" (`labelBold`, `onSurface`; singular "ניטור פעיל של אלרגן אחד"; hidden when nothing is selected, with "לא נבחרו אלרגנים" shown instead), then the chip `Wrap`.
  - **Quick-scan CTA band:** replace `#EBF4FF` with `colorScheme.primaryContainer` (solid Medical Blue, as in the art). Leading tile in `primary` holding `photo_camera` (`onPrimary`, 32). Title and sub-label in `onPrimaryContainer`. Trailing forward chevron = `Icons.chevron_right` (DD-18).
- [ ] **Step 2: §3 table.** Update the rows "Greeting name" (→ "Hello line", `onSurfaceVariant`, bodyLg, "שלום, דניאל", fallback "משתמש"), "Time greeting" (`onSurface`, h1, "בוקר טוב!"), "Profile status" (`context.colors.safeText`, h3), "Allergen count label" (`onSurface`, labelBold, N = chips rendered), and "Quick-scan band" (`primaryContainer` bg, `photo_camera` + `chevron_right` per DD-18).
- [ ] **Step 3: §4.** In "Hero greeting card", rename it to "Hero card", drop the greeting and use the tokens from Step 1 instead of the `Colors.white` / `Color(0x0F000000)` literals. In "Quick-scan CTA band", change the background to `primaryContainer`.
- [ ] **Step 4: §6.** Change "Time-of-day greeting" to "בוקר טוב!" / "צהריים טובים!" / "ערב טוב!" via `HomeGreeting.timeOfDay` (`app/lib/utils/home_greeting.dart`). Change "Active allergen count" to "number of catalog-resolved selected allergens (the chips shown)".
- [ ] **Step 5: §7.1 / §7.2.** In 7.1, the fallback becomes "שלום, משתמש" (consistent with the drawer header and Settings; corrected by #472) and the greeting is built by `HomeGreeting.hello`. In 7.2, the bands become 00-11 "בוקר טוב!", 12-16 "צהריים טובים!", 17-23 "ערב טוב!", as pinned by `clock_driven_ui_test.dart` (#430) and `home_greeting_test.dart`.
- [ ] **Step 6: §7 deltas table.** Rewrite the HD1-HD5 "Current code" cells as:
  - HD1: `✅ FIXED 2026-12-22 (#472) — "שלום, {name}" + time-of-day headline; fallback name "משתמש" (doc corrected)`
  - HD2: `✅ FIXED 2026-12-22 (#472) — white hero card; greeting stays above it per the art (doc corrected)`
  - HD3: `✅ FIXED 2026-12-22 (#472) — status row inside the hero card, safeText green kept (doc corrected)`
  - HD4: `✅ FIXED 2026-12-22 (#472) — "ניטור פעיל של {N} אלרגנים" above the chips`
  - HD5: `✅ FIXED 2026-12-22 (#472) — photo_camera + forward chevron (chevron_right, DD-18); solid primaryContainer band kept per the art, #EBF4FF dropped (doc corrected)`

  Change the "Result" line to `Result: aligned for HD1-HD7 (#472, 2026-12-22); HD8 not re-checked.` Change "Remaining" to `HD8 (chip variant) only.`
- [ ] **Step 7: index.md row 1 (line 25).** Change only this row. V-Spec stays ✓, with its text replaced by `(V-Spec 2026-12-22, #472: HD1–HD5 re-checked against code + goldens and fixed — "שלום, {name}" greeting, white hero card with "ניטור פעיל של N אלרגנים", photo_camera band; HD6/HD7 resolved 2026-06-09; HD8 not re-checked)`. In V-Art, replace "greeting + "הפרופיל שלך פעיל" banner, monitored-allergen chip row, … help-tips cards all match the Stitch art" with "V-Art 2026-12-22 (#472): "שלום, {name}" + time-of-day headline, white hero card (status row, monitored-allergen count + chips), solid-blue "סריקה מהירה" band with photo_camera + forward chevron, "פעילות אחרונה" feed with status pills match the Stitch art; utility cards dropped per §7.3". Keep the remaining notes (#291, #469, #437, #557) verbatim. Do not touch rows 108/109 or any other row.
- [ ] **Step 8: Path hygiene.** Run `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`. Expected: no output.
- [ ] **Step 9: Commit** (this includes this plan file)

`git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/home-dashboard.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/plans/2026-12-22-issue-472-home-dashboard-hd.md`
`git -C <repo> commit -m "docs(home): correct home-dashboard spec §2-§7 and index row to the code (HD1-HD5) (#472)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 5 (A7): Drift check

- [ ] **Step 1:** Run `git -C <repo> fetch origin`.
- [ ] **Step 2:** Run `git -C <repo> log origin/master..HEAD --oneline`. Expected: exactly the 4 commits from Tasks 1-4. If any foreign commit (not made for #472) shows up, STOP and return `STOPPED foreign commits on branch`.
- [ ] **Step 3:** Run `git -C <repo> diff --name-only origin/master...HEAD`. Expected: no file from the Global Constraints "do not touch" list.

---

### Task 6 (A8): Verify trailer, push, open the PR

- [ ] **Step 1:** Run `git -C <repo> log -1 --format=%B`. Expected: the last line is exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- [ ] **Step 2:** Run `git -C <repo> log origin/master..HEAD --format=%B`. Expected: each of the 4 messages ends with that exact trailer and there is no Opus trailer. If one is wrong, fix it with a new branch-local `git commit --amend` only if it is the tip commit. Otherwise STOP and report it. Never force-push.
- [ ] **Step 3:** Run `git -C <repo> push -u origin agent/issue-472-home-dashboard-hd`.
- [ ] **Step 4:** Write the PR body to a temp file outside the repo (the session scratchpad). Contents:
  - `Closes #472`
  - **HD verdict table** (maintainer decision: code + tests are the source of truth): copy the Verdicts table above (HD / code before / verdict: kept, implemented or doc-fixed, and why).
  - **What changed:** the `HomeGreeting` helper; greeting "שלום, {name}" + "{time}!"; the white `_HeroCard` with the count label (singular handled, count = rendered chips); the skeleton inside the card; band icons `photo_camera` / `chevron_right` (DD-18); E2E `drawerGreeting` scoped to `DrawerUserScreen`; spec §2/§3/§4/§6/§7 and index row 1 corrected (`index.md` had claimed HD1-HD8 resolved, but none of the cited issues touched HD1-HD5).
  - **Verification:** the exact analyze and test outputs from Tasks 2 and 3 (counts).
  - **Goldens regenerated (Linux, Flutter 3.47.7):** the 16 file names from Task 3 Step 9. For before and after, use GitHub's image diff in "Files changed".
  - **E2E:** not run. The local Supabase stack and the hosted project were off-limits for this run. The `drawerGreeting` change is analyzed only.
  - **Follow-ups (not in this PR):** the Home FAB still shows although §7.5 says the band replaces it; HD8 chip variant not re-checked; `index.md` rows 108/109 still say "divergence #472" for the empty and loading cards (art copy and icon differences); the 00-04 hours greet "בוקר טוב!".
  - The last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **Step 5:** Run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-472-home-dashboard-hd --title "fix(home): greeting, white hero card with allergen count, camera band icon (HD1-HD5) (#472)" --body-file <tempfile>`. Record the PR number.

---

### Task 7 (A9): Link the PR and release the claim

- [ ] **Step 1:** Run `gh issue comment 472 --repo Maortz/allergy-detector --body "Implemented in #<PR>: HD1/HD4 implemented, HD2/HD3/HD5 implemented where spec and art agreed, kept where code and art agreed; home-dashboard.md §2-§7 and the index row corrected to the code. See the PR's verdict table."`
- [ ] **Step 2:** Run `gh issue edit 472 --repo Maortz/allergy-detector --remove-label agent-in-progress`.
