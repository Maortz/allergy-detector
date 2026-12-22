# Issue #468: Onboarding Hero Gradient Band Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the onboarding hero's 1×1 black placeholder photo with a brand gradient band (the community hub hero scrim over a `primaryContainer` fill), delete the placeholder asset, pin it with tests, regenerate only the 8 `onboarding__*` goldens, and update the spec and tracker to the gradient-only look.

**Architecture:** The community hub "עזרו לקהילה" card already paints `LinearGradient(topCenter → bottomCenter, [transparent, primary @ 60 %, primary])` inline in `community_screen.dart`. Task 1 extracts it, unchanged, into a new theme helper `AppGradients.heroScrim(ColorScheme)` (`app/lib/theme/app_gradients.dart`) and points the community card at it, so the community hub renders byte-identically (its goldens must pass untouched). Task 2 rebuilds the onboarding hero as a 192 pt full-bleed `SizedBox` → `ColoredBox(colorScheme.primaryContainer)` → `DecoratedBox(gradient: AppGradients.heroScrim(colorScheme))`: no `Image`, no icon, colours only from the active `ColorScheme`, so light and dark follow the theme. Without a photo, the scrim over a flat `primary` base would be invisible, which is why the base is `primaryContainer`: light reads bright Medical Blue (`#005EB8`) at the top deepening to `#00478D`; dark reads deep blue (`#00468C`) lightening to `#A9C7FF`. When the real photo arrives (#576) it slots between the two layers, exactly like the community card. The `onboarding_hero.jpg` placeholder is deleted; `pubspec.yaml` registers the `assets/images/` directory (which still holds `community_hero.jpg`), so it needs no change.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test` (`matchesGoldenFile` platform goldens), `gh` CLI.

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/onboarding-allergen-selection.md` §2 (layout row), §3 (inventory row 5), §4.4, §7.1; community hub scrim: `community-hub.md` §4.4. Issue and maintainer decision (last comment, 2026-12-21): `gh issue view 468 --repo Maortz/allergy-detector --comments`. Real photo follow-up: #576.

`<repo>` below means the root of the git worktree for branch `agent/issue-468-onboarding-hero-gradient` (created by the planner under `.claude/worktrees/issue-468` of the main checkout). Never `cd`; never work in the main checkout.

## Global Constraints

- ONE shell command per Bash call: no `&&`, no `;`, no pipes. Use `git -C <repo>` and `env -C <repo>/app ...`.
- Flutter binary: `$HOME/development/flutter/bin/flutter`. It must report Flutter 3.47.7 before any golden regeneration.
- RTL only: never add LTR test variants.
- Theme tokens only: colours come from `Theme.of(context).colorScheme` (backed by `AppColors` / `AppDarkColors`) or `AppGradients`; no hex literals in `lib/`. `Colors.transparent` is allowed (it is already the scrim's first stop).
- The community hub's visible output must not change: Task 1 is a pure extraction. No `community_hub__*` (or any non-onboarding) golden may be regenerated.
- Scope fence (files touched by open PRs #575 / #577 / #578; do not edit): `settings_screen.dart`, `main_container.dart`, every `admin_*` screen, `brand_app_bar.dart`, `app/test/goldens/support/golden_fixtures.dart`, `app/test/goldens/support/golden_hosts.dart`, the `settings__*` / `dialog_logout__*` / `drawer_admin__*` goldens, and the 8 screens of #578 (`scan_instructions`, `help_tips`, `about`, `help_center`, `app_preferences`, `active_discussion`, `weekly_tip`, `ai_feedback`).
- Every commit message ends with exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>` and no other `Co-Authored-By` line. After each commit verify with `git -C <repo> log -1 --format=%B`.
- Never merge, approve, force-push, or push to `master`. Push with an explicit refspec (the branch was created from `origin/master` and tracks it). Never write a bare `@name` in GitHub text (wrap in backticks).
- Do not run the E2E runner and do not touch any Supabase stack (local or hosted). The PR body says E2E was skipped.

## Review Focus

- Community hub unchanged: after Task 1, `community_hub_golden_test.dart` passes against the committed PNGs (byte-identical render). Pinned by Task 1 Step 7 and the full golden run in Task 3.
- Light and dark: the band follows the active scheme (`primaryContainer` base, `primary` scrim). Pinned by the two theme-parameterised widget tests in Task 2 and the `__light__` / `__dark__` goldens.
- Phone and wide: the band is full-bleed (no margin, no radius) at every width. Pinned by the 800 × 192 size test in Task 2 and the `__phone` / `__wide` goldens.
- No image left behind: no `Image` widget in the onboarding tree, no `onboarding_hero` string anywhere under `app/`, asset file deleted. Pinned by Task 2 tests and the Task 2 Step 8 grep.
- Large text (#454): the hero keeps its fixed 192 pt height inside `_OnboardingIntro`, so the existing text-scale tests (`intro placement by text scale (#454)`) must still pass unchanged.

## File Structure

- Create: `app/lib/theme/app_gradients.dart`: `AppGradients.heroScrim(ColorScheme)`.
- Create: `app/test/unit/theme/app_gradients_test.dart`: unit tests for the scrim.
- Modify: `app/lib/screens/community_screen.dart`: import + `_buildHelpCard` gradient uses `AppGradients.heroScrim` (pixel-identical).
- Modify: `app/lib/screens/onboarding_screen.dart`: `kOnboardingHeroKey`, hero band replaces `Image.asset`, import, doc comment.
- Modify: `app/test/widgets/screens/onboarding_screen_test.dart`: replace the two hero-image tests with gradient tests (light + dark) and a size test.
- Modify: `app/test/goldens/onboarding_golden_test.dart`: the `// divergence: #468` comment only.
- Delete: `app/assets/images/onboarding_hero.jpg`.
- Modify (regenerated, 8): `app/test/goldens/images/onboarding__{none_selected,two_selected}__{light,dark}__{phone,wide}.png`.
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/onboarding-allergen-selection.md` (§2 row, §3 row 5, §4.4, §7.1).
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: row 16 (`onboarding-allergen-selection`) only.
- Add: this plan file (already committed by the planner as the branch's first commit).

## Shared hotspots (open PRs at planning time)

- #575 (issue #480), #577 (issue #478), #578 (issue #573) all edit `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`, on their own rows (admin drawer / nav drawers, settings, the 8 tier-3 screens). This plan changes row 16 only; a textual conflict is unlikely. If one occurs on rebase, keep both sides.
- No open PR touches `community_screen.dart`, `onboarding_screen.dart`, `app/lib/theme/`, `onboarding_screen_test.dart`, `onboarding_golden_test.dart`, the `onboarding__*` / `community_hub__*` goldens, `onboarding-allergen-selection.md`, `ux_guidelines_test.dart` or `ux_known_issues.dart`.
- #396 (pipeline / docker / CI) does not overlap.
- No `DD-<n>` number is introduced.

---

### Task 0: Environment

- [ ] **Step 1: Check the Flutter version**

Run: `$HOME/development/flutter/bin/flutter --version`
Expected: `Flutter 3.47.7`. If not, STOP: goldens must not be regenerated on another version.

- [ ] **Step 2: Confirm the branch**

Run: `git -C <repo> branch --show-current`
Expected: `agent/issue-468-onboarding-hero-gradient`.

- [ ] **Step 3: Install dependencies**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`
Expected: `Got dependencies!`.

### Task 1: Extract the community hub hero scrim into `AppGradients`

**Files:**
- Create: `app/lib/theme/app_gradients.dart`
- Create: `app/test/unit/theme/app_gradients_test.dart`
- Modify: `app/lib/screens/community_screen.dart` (imports; `_buildHelpCard`, the `Positioned.fill` → `DecoratedBox` gradient around lines 593-607)

**Interfaces:**
- Produces: `AppGradients.heroScrim(ColorScheme colorScheme) → LinearGradient` (used by Task 2).

- [ ] **Step 1: Write the failing unit test**

Create `app/test/unit/theme/app_gradients_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/theme/app_colors.dart';
import 'package:app/theme/app_gradients.dart';

void main() {
  // Plain ColorSchemes (not buildAppTheme) keep these pure: no google_fonts
  // load, so a plain `test()` is safe.
  group('AppGradients.heroScrim (community-hub §4.4)', () {
    test('runs top to bottom: transparent, primary 60 %, primary', () {
      const scheme = ColorScheme.light(primary: AppColors.primary);
      final gradient = AppGradients.heroScrim(scheme);

      expect(gradient.begin, Alignment.topCenter);
      expect(gradient.end, Alignment.bottomCenter);
      expect(gradient.stops, isNull);
      expect(gradient.colors, [
        Colors.transparent,
        AppColors.primary.withValues(alpha: 0.60),
        AppColors.primary,
      ]);
    });

    test('follows the dark-theme primary', () {
      const scheme = ColorScheme.dark(primary: AppDarkColors.primary);
      final gradient = AppGradients.heroScrim(scheme);

      expect(gradient.colors[1], AppDarkColors.primary.withValues(alpha: 0.60));
      expect(gradient.colors.last, AppDarkColors.primary);
    });

    test('is value-equal for the same scheme', () {
      const scheme = ColorScheme.light(primary: AppColors.primary);
      expect(AppGradients.heroScrim(scheme), AppGradients.heroScrim(scheme));
    });
  });
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/theme/app_gradients_test.dart`
Expected: FAIL to compile: `app_gradients.dart` does not exist / `AppGradients` undefined.

- [ ] **Step 3: Create `app/lib/theme/app_gradients.dart`**

```dart
import 'package:flutter/material.dart';

/// Shared brand gradients for the Clinical Clarity RTL design system.
///
/// Built from the active [ColorScheme], so light and dark themes follow
/// automatically. Never hard-code their colours.
class AppGradients {
  AppGradients._();

  /// Top-to-bottom brand scrim: transparent at the top, `primary` at 60 % in
  /// the middle, solid `primary` at the bottom.
  ///
  /// Painted over the photo of the community hub "עזרו לקהילה" hero card
  /// (community-hub.md §4.4) and over the `primaryContainer` fill of the
  /// onboarding hero band (onboarding-allergen-selection.md §4.4, #468).
  static LinearGradient heroScrim(ColorScheme colorScheme) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          colorScheme.primary.withValues(alpha: 0.60),
          colorScheme.primary,
        ],
      );
}
```

- [ ] **Step 4: Run the unit test to verify it passes**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/theme/app_gradients_test.dart`
Expected: `+3: All tests passed!`

- [ ] **Step 5: Point the community card at the shared scrim**

In `app/lib/screens/community_screen.dart`:
- add `import '../theme/app_gradients.dart';` directly after the existing `import '../theme/app_colors.dart';` line;
- in `_buildHelpCard()`, replace

```dart
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    colorScheme.primary.withValues(alpha: 0.60),
                    colorScheme.primary,
                  ],
                ),
              ),
            ),
```

with

```dart
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: AppGradients.heroScrim(colorScheme),
              ),
            ),
```

Change nothing else in the file (the `Image.asset('assets/images/community_hero.jpg', …)` layer, the `primary` container colour, radius and copy all stay).

- [ ] **Step 6: Community widget tests**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/community_screen_test.dart`
Expected: `All tests passed!`

- [ ] **Step 7: Community hub goldens are byte-identical**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/community_hub_golden_test.dart`
Expected: `All tests passed!` against the committed PNGs (no `--update-goldens`). Any failure means the extraction changed the render: STOP and fix the extraction (systematic-debugging); never regenerate a `community_hub__*` golden.

- [ ] **Step 8: Analyze**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 9: Commit**

Run: `git -C <repo> add app/lib/theme/app_gradients.dart app/test/unit/theme/app_gradients_test.dart app/lib/screens/community_screen.dart`

Run: `git -C <repo> commit -m "refactor(theme): share the community hub hero scrim as AppGradients.heroScrim (#468)" -m "The community hub help card painted its transparent -> primary 60% -> primary scrim inline. It now lives in lib/theme/app_gradients.dart, built from the active ColorScheme, so the onboarding hero can reuse it. The community card renders byte-identically (community_hub goldens unchanged)." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

Run: `git -C <repo> log -1 --format=%B`
Expected: last line is exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`, and no other `Co-Authored-By` line. If not, `git -C <repo> commit --amend` (local, unpushed) to fix it.

### Task 2: Onboarding hero becomes the gradient band; delete the placeholder

**Files:**
- Modify: `app/lib/screens/onboarding_screen.dart`
- Modify: `app/test/widgets/screens/onboarding_screen_test.dart`
- Modify: `app/test/goldens/onboarding_golden_test.dart` (comment only)
- Delete: `app/assets/images/onboarding_hero.jpg`

**Interfaces:**
- Consumes: `AppGradients.heroScrim` (Task 1); `buildAppTheme` / `buildDarkAppTheme` (`package:app/theme/app_theme.dart`); `AppColors` / `AppDarkColors` (`package:app/theme/app_colors.dart`).
- Produces: public `const Key kOnboardingHeroKey` in `onboarding_screen.dart` (used by the tests).

- [ ] **Step 1: Write the failing tests**

In `app/test/widgets/screens/onboarding_screen_test.dart`:

a) Add imports (keep the existing ones):

```dart
import 'package:app/theme/app_colors.dart';
import 'package:app/theme/app_gradients.dart';
import 'package:app/theme/app_theme.dart';
```

b) Replace the whole `testWidgets('displays hero banner image', …)` test (the one asserting `'assets/images/onboarding_hero.jpg'`, in group `OnboardingScreen Widget Tests`) with:

```dart
    testWidgets('hero banner is a full-bleed 192 pt band (§4.4)',
        (tester) async {
      useTallSurface(tester);
      await tester.pumpWidget(createWidgetUnderTest());

      final hero = find.byKey(kOnboardingHeroKey);
      expect(hero, findsOneWidget);
      // useTallSurface: 800 wide; the band spans the full width, no margin.
      expect(tester.getSize(hero), const Size(800, 192));
    });
```

c) Replace the whole `testWidgets('OB2: renders the hero asset, not the shield placeholder', …)` test (group `OnboardingScreen V-Art (OB1–OB4)`) with:

```dart
    for (final (name, buildTheme, base, primary)
        in <(String, ThemeData Function(), Color, Color)>[
      ('light', buildAppTheme, AppColors.primaryContainer, AppColors.primary),
      (
        'dark',
        buildDarkAppTheme,
        AppDarkColors.primaryContainer,
        AppDarkColors.primary,
      ),
    ]) {
      testWidgets(
          'OB2: hero is the brand gradient band, no image asset '
          '($name, #468)', (tester) async {
        useTallSurface(tester);
        final theme = buildTheme();
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: OnboardingScreen(
            allergens: allergens,
            userProfile: const UserProfile(),
            onProfileUpdated: (_) {},
          ),
        ));

        final hero = find.byKey(kOnboardingHeroKey);
        expect(hero, findsOneWidget);

        final fill = tester.widget<ColoredBox>(
          find.descendant(of: hero, matching: find.byType(ColoredBox)),
        );
        expect(fill.color, base);

        final band = tester.widget<DecoratedBox>(
          find.descendant(of: hero, matching: find.byType(DecoratedBox)),
        );
        final gradient = (band.decoration as BoxDecoration).gradient;
        expect(gradient, isA<LinearGradient>());
        expect(gradient, AppGradients.heroScrim(theme.colorScheme));
        expect(gradient!.colors.last, primary);

        // No photo, no placeholder icon (the 1x1 asset is gone).
        expect(find.byType(Image), findsNothing);
        expect(find.byIcon(Icons.shield_outlined), findsNothing);
      });
    }
```

Do not add any LTR variant.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/onboarding_screen_test.dart`
Expected: FAIL to compile: `kOnboardingHeroKey` is undefined.

- [ ] **Step 3: Implement the band in `app/lib/screens/onboarding_screen.dart`**

a) Add `import '../theme/app_gradients.dart';` directly before `import '../theme/app_spacing.dart';`.

b) Directly after the `kOnboardingFixedIntroMaxTextScale` constant (and its blank line), add:

```dart
/// Key of the decorative hero band (onboarding-allergen-selection §4.4):
/// a brand gradient, no photo (#468; real photo tracked in #576).
const Key kOnboardingHeroKey = ValueKey<String>('onboarding_hero');
```

c) Change the `_OnboardingIntro` doc comment from `/// Welcome copy, step progress and hero image above the allergen grid.` to `/// Welcome copy, step progress and hero band above the allergen grid.`

d) In `_OnboardingIntro.build`, replace the whole hero `SizedBox` (the one whose child is `Image.asset('assets/images/onboarding_hero.jpg', …)` with the `errorBuilder` shield fallback) with:

```dart
        SizedBox(
          key: kOnboardingHeroKey,
          width: double.infinity,
          height: 192,
          // §4.4 (#468): gradient-only hero, no photo. The community hub's
          // hero scrim over a primaryContainer fill; the real photo (#576)
          // will slot between the two layers, as on the community card.
          child: ColoredBox(
            color: cs.primaryContainer,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: AppGradients.heroScrim(cs),
              ),
            ),
          ),
        ),
```

Keep the surrounding `SizedBox(height: AppSpacing.md)` before and `SizedBox(height: AppSpacing.lg)` after unchanged. Do not combine `color` and `gradient` in one `BoxDecoration` (the gradient would silently replace the colour).

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/onboarding_screen_test.dart`
Expected: `All tests passed!` (includes the unchanged `intro placement by text scale (#454)` tests).

- [ ] **Step 5: Delete the placeholder asset**

Run: `git -C <repo> rm app/assets/images/onboarding_hero.jpg`
Expected: `rm 'app/assets/images/onboarding_hero.jpg'`. `pubspec.yaml` lists the directory `assets/images/` (still holding `community_hero.jpg`), so it needs no edit.

- [ ] **Step 6: Update the golden test comment**

In `app/test/goldens/onboarding_golden_test.dart`, replace the line
`  // divergence: #468 hero band renders black (1x1 placeholder asset).`
with
`  // #468: the hero is a brand gradient band (no image asset; photo in #576).`
Nothing else in the file changes.

- [ ] **Step 7: No reference to the deleted asset remains in the app**

Run: `git -C <repo> grep -n onboarding_hero -- app`
Expected: exactly one line: the `ValueKey<String>('onboarding_hero')` in `app/lib/screens/onboarding_screen.dart`. Any `onboarding_hero.jpg` hit is a leftover: remove it.

- [ ] **Step 8: Analyze**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 9: Full non-golden suite**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`
Expected: `All tests passed!` (includes `a11y/ux_guidelines_test.dart`, which pumps `OnboardingScreen`, and `unit/theme/app_fonts_test.dart`, which reads the asset manifest).

- [ ] **Step 10: Commit**

Run: `git -C <repo> add app/lib/screens/onboarding_screen.dart app/test/widgets/screens/onboarding_screen_test.dart app/test/goldens/onboarding_golden_test.dart`

Run: `git -C <repo> commit -m "fix(onboarding): brand gradient hero band instead of the black placeholder (#468)" -m "The onboarding hero scaled a 1x1 placeholder JPEG to 192 pt, a solid black band in light and dark. Per the maintainer decision (no photo for now) it is now a full-bleed gradient band: the community hub hero scrim (AppGradients.heroScrim) over a colorScheme.primaryContainer fill, so it follows the light and dark themes. The placeholder onboarding_hero.jpg is deleted; the real photo is tracked in #576. Widget tests pin the band size, base colour and gradient in both themes and that no Image is rendered." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

Run: `git -C <repo> log -1 --format=%B`
Expected: last line is exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

Run: `git -C <repo> show --stat HEAD`
Expected: the three modified files plus `app/assets/images/onboarding_hero.jpg` as deleted.

### Task 3: Regenerate only the 8 onboarding goldens and view each

**Files:**
- Modify (expected, 8): `app/test/goldens/images/`
  - `onboarding__none_selected__light__phone.png`, `onboarding__none_selected__dark__phone.png`, `onboarding__none_selected__light__wide.png`, `onboarding__none_selected__dark__wide.png`
  - `onboarding__two_selected__light__phone.png`, `onboarding__two_selected__dark__phone.png`, `onboarding__two_selected__light__wide.png`, `onboarding__two_selected__dark__wide.png`
- Must NOT change: every other PNG, in particular `community_hub__*` and `onboarding_step2__*`.

- [ ] **Step 1: Run the golden suite before updating to confirm the failure set**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden`
Expected: exactly the 8 `onboarding__*` goldens above FAIL (diff images in `app/test/goldens/failures/`, git-ignored); every other golden test passes, including all `community_hub__*`. If any other golden fails, STOP and investigate (systematic-debugging) before updating; never update to hide an unexplained diff. Inspect `onboarding__none_selected__light__phone_isolatedDiff.png` (or the closest-named file in `failures/`) with the Read tool: the diff must be confined to the 192 pt hero band, nothing above or below it.

- [ ] **Step 2: Update only the onboarding golden file**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/onboarding_golden_test.dart`
Expected: `+8: All tests passed!`

- [ ] **Step 3: List what changed**

Run: `git -C <repo> status --porcelain`
Expected: the 8 PNGs above as ` M`, nothing else. Revert any other modified PNG with `git -C <repo> checkout -- app/test/goldens/images/<name>.png` (one per call) and note why it changed.

- [ ] **Step 4: View each of the 8 regenerated goldens**

Open each file with the Read tool, one call per file:
1. `<repo>/app/test/goldens/images/onboarding__none_selected__light__phone.png`
2. `<repo>/app/test/goldens/images/onboarding__none_selected__dark__phone.png`
3. `<repo>/app/test/goldens/images/onboarding__none_selected__light__wide.png`
4. `<repo>/app/test/goldens/images/onboarding__none_selected__dark__wide.png`
5. `<repo>/app/test/goldens/images/onboarding__two_selected__light__phone.png`
6. `<repo>/app/test/goldens/images/onboarding__two_selected__dark__phone.png`
7. `<repo>/app/test/goldens/images/onboarding__two_selected__light__wide.png`
8. `<repo>/app/test/goldens/images/onboarding__two_selected__dark__wide.png`

For each, check and record one line for the PR body:
- the band below the progress bar is a vertical blue gradient, not black and not flat: light = brighter blue at the top deepening to navy `#00478D` at the bottom; dark = deep navy at the top lightening to light blue `#A9C7FF` at the bottom;
- it spans the full screen width edge to edge (phone and wide), with no text or icon on it;
- everything else matches the previous baseline: SafeBite header + ✕, welcome copy, `שלב 1 מתוך 2` / `בחרו אלרגנים (N נבחרו)` counter (N = 0 or 2), progress bar, allergen grid (two selected cards in `two_selected`), disclaimer, `המשך` button (disabled in `none_selected`, primary in `two_selected`).
If any image shows something else (black band, missing band, layout shift), STOP and investigate before committing.

- [ ] **Step 5: Golden suite green**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden`
Expected: `All tests passed!`

- [ ] **Step 6: Clean up diff output**

Run: `rm -r <repo>/app/test/goldens/failures`
Expected: no output (the directory is git-ignored; skip if it does not exist).

- [ ] **Step 7: Commit**

Run: `git -C <repo> add app/test/goldens/images`

Run: `git -C <repo> commit -m "test(goldens): regenerate onboarding for the gradient hero band (#468)" -m "Only the 8 onboarding__* baselines change: the 192 pt hero is now the brand gradient band instead of a black block, in light and dark, phone and wide. Each diff is confined to the hero band; community_hub__* and every other golden are byte-identical. Regenerated on Linux with Flutter 3.47.7." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

Run: `git -C <repo> log -1 --format=%B`
Expected: last line is exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

### Task 4: Spec and tracker to the gradient-only look

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/onboarding-allergen-selection.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 16 only)

- [ ] **Step 1: §2 layout table, hero row**

In `onboarding-allergen-selection.md`, replace the line
`| **Hero banner** | Fixed, ~192 pt | Food/allergy-themed image (nuts, milk in a bowl) on a light surface background |`
with
`| **Hero banner** | Fixed, ~192 pt | Brand gradient band, no image (§4.4, #468); a real food photo is tracked in #576 |`

- [ ] **Step 2: §3 component inventory, row 5**

Replace the line

```markdown
| 5 | Hero banner | Screen-specific image container | 192 pt tall, `AppColors.surfaceContainerLow` bg; fallback icon `shield_outlined` |
```

with

```markdown
| 5 | Hero banner | Screen-specific decorative band | 192 pt tall, full-bleed; `colorScheme.primaryContainer` fill under `AppGradients.heroScrim` (shared with community-hub §4.4); no image, no icon |
```

- [ ] **Step 3: §4.4 Hero banner**

Replace the whole body of `### 4.4 Hero banner`: the four bullets between that heading and `### 4.5 Allergen selection cards`, i.e. from the bullet starting `- Container:` through the bullet ending `placeholder is removed (per §7.1 resolution).`. Keep the heading and the blank line before `### 4.5`. New body:

```markdown
- Container: `width: double.infinity`, height 192 pt, full-bleed (no
  horizontal margin, no corner radius), on phone and wide.
- **Gradient-only (maintainer decision 2026-12-21, #468):** no photograph, no
  image asset, no icon. Two layers:
  1. base fill `colorScheme.primaryContainer` (light `AppColors.primaryContainer`
     `#005EB8`, dark `AppDarkColors.primaryContainer` `#00468C`);
  2. on top, the community hub hero scrim (community-hub §4.4):
     `LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
     colors: [Colors.transparent, primary.withValues(alpha: 0.60), primary])`,
     shared in code as `AppGradients.heroScrim(colorScheme)`
     (`lib/theme/app_gradients.dart`).
  Light reads bright Medical Blue at the top deepening to `#00478D`; dark reads
  deep blue at the top lightening to `#A9C7FF`.
- Decorative only: no semantics label.
- The former 1×1 placeholder `assets/images/onboarding_hero.jpg` (it rendered
  as a solid black band) is deleted. The real food photograph (nuts + milk
  bowl) will be supplied by the maintainer later and is tracked in #576; when
  it lands it goes between the base fill and the scrim, as on the community
  hub card.
- The `Icons.shield_outlined` placeholder stays removed.
```

- [ ] **Step 4: §7.1**

Replace the heading and paragraph

```markdown
### 7.1 Hero banner — resolved

A real photograph is the canonical hero. Ship a local asset
`assets/images/onboarding_hero.jpg` (AI-generated or commissioned) and register
it in `pubspec.yaml`. The `Icons.shield_outlined` placeholder is removed.
```

with

```markdown
### 7.1 Hero banner — resolved (gradient-only, #468)

Maintainer decision 2026-12-21: no photograph for now. The hero is a gradient
band in brand colours, the same scrim as the community hub hero card
(community-hub §4.4), in light and dark, phone and wide (§4.4). The 1×1
placeholder `assets/images/onboarding_hero.jpg` was removed. The real
photograph is tracked in #576. The `Icons.shield_outlined` placeholder stays
removed.
```

Leave §7.8 (the dated 2026-05-24 verification pass) unchanged: it is a historical record.

- [ ] **Step 5: index.md row 16 (Code cell)**

In `index.md` row 16 (`onboarding-allergen-selection`), replace the unique text

```markdown
instead of collapsing to its intrinsic size) |
```

with

```markdown
instead of collapsing to its intrinsic size; #468 replaced the 1×1 black placeholder hero with a brand gradient band — `colorScheme.primaryContainer` under `AppGradients.heroScrim`, the community hub scrim — and deleted `onboarding_hero.jpg`) |
```

- [ ] **Step 6: index.md row 16 (V-Art cell)**

In the same row, replace the unique text (it starts with a space)

```markdown
 · golden hero divergence #468 |
```

with

```markdown
 · hero is a brand gradient band, not the art's food photo (spec §4.4/§7.1 override, #468; photo tracked in #576) · golden (#437): `onboarding__*` (8), regenerated for the gradient hero (#468) |
```

V-Art stays ⚠ (the art shows a photo; the deviation is deliberate). V-Spec stays ✓. No other row changes.

- [ ] **Step 7: Path hygiene check**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 8: Commit**

Run: `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/onboarding-allergen-selection.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md`

Run: `git -C <repo> commit -m "docs(onboarding): gradient-only hero in the spec and tracker (#468)" -m "onboarding-allergen-selection sections 2, 3, 4.4 and 7.1 now describe the hero as a brand gradient band (primaryContainer fill under the community hub scrim, AppGradients.heroScrim) with no image asset; the real photo is tracked in #576. index.md row 16 records the change and the 8 regenerated goldens." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

Run: `git -C <repo> log -1 --format=%B`
Expected: last line is exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

### Task 5: Audit, push, PR, hand back the issue

- [ ] **Step 1: Fetch**

Run: `git -C <repo> fetch origin`

- [ ] **Step 2: Foreign-commit audit**

Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: exactly 5 commits: the planner's `docs(plan): …` commit plus the 4 commits of Tasks 1-4. Any other commit → STOP, report `STOPPED foreign commits on branch`. (If `origin/master` moved, that is fine: the list is still only these 5.)

- [ ] **Step 3: Verify every trailer on the branch**

Run: `git -C <repo> log -5 --format=%B`
Expected: each of the 5 messages ends with `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`, and no message carries any other `Co-Authored-By` line.

- [ ] **Step 4: Push (explicit refspec)**

Run: `git -C <repo> push -u origin agent/issue-468-onboarding-hero-gradient`

- [ ] **Step 5: Write the PR body**

With the Write tool, write the body to a scratch file in the session scratchpad (not the repo):

```markdown
Closes #468

## Summary
Maintainer decision (2026-12-21): no photo for now. The onboarding hero is a brand gradient band instead of the 1×1 placeholder JPEG that rendered as a black block.

- `lib/theme/app_gradients.dart` (new): `AppGradients.heroScrim(ColorScheme)`, the community hub hero scrim (transparent → primary 60 % → primary, top to bottom), extracted unchanged from `community_screen.dart`. The community card now uses it and renders byte-identically (`community_hub__*` goldens untouched).
- `onboarding_screen.dart`: the 192 pt full-bleed hero is `ColoredBox(colorScheme.primaryContainer)` under `AppGradients.heroScrim`, so it follows light and dark. No `Image`, no icon.
- `app/assets/images/onboarding_hero.jpg` deleted (`pubspec.yaml` registers the `assets/images/` directory, so no change there).
- Tests: `unit/theme/app_gradients_test.dart` (scrim stops, light/dark primary); `onboarding_screen_test.dart` replaces the two asset tests with: band is 800 × 192 (full-bleed), and, in light and dark themes, base fill = `primaryContainer`, gradient = `heroScrim`, no `Image`, no shield icon.
- Spec `onboarding-allergen-selection.md` §2, §3, §4.4, §7.1 and `index.md` row 16: gradient-only hero; the real photo is tracked in #576.

## Regenerated goldens (8, Linux, Flutter 3.47.7)
Before/after: GitHub's image diff for each PNG in the Files changed tab. Each diff is confined to the hero band.
<paste the 8 one-line observations from Task 3 Step 4, one per file>

Unchanged: `community_hub__*`, `onboarding_step2__*` and every other golden.

## Verification
- `flutter analyze lib test`: <paste result, expected "No issues found!">
- `flutter test --exclude-tags golden`: <paste pass count>
- `flutter test --tags golden`: <paste pass count>
- E2E was skipped: the E2E runner was not run and no Supabase stack was touched.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Replace every `<paste …>` marker with the real results before creating the PR; if the regenerated set differs from the 8 listed, list the actual files.

- [ ] **Step 6: Create the PR**

Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-468-onboarding-hero-gradient --title "fix(onboarding): brand gradient hero band instead of the black placeholder (#468)" --body-file <scratch-file>`
Expected: a PR URL.

- [ ] **Step 7: Comment on the issue**

Run: `gh issue comment 468 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: the onboarding hero is now a brand gradient band (community hub scrim over primaryContainer, light and dark, phone and wide), the 1x1 placeholder asset is deleted, the spec and tracker describe the gradient-only look, and the 8 onboarding goldens are regenerated. The real photo stays tracked in #576."`

- [ ] **Step 8: Release the claim**

Run: `gh issue edit 468 --repo Maortz/allergy-detector --remove-label agent-in-progress`
