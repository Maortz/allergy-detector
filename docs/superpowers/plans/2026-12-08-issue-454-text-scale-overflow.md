# Issue #454 — Text-Scale Overflow (1.3x / 2.0x) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove every `RenderFlex` overflow the UX guideline suite reports at 1.3x / 2.0x text scale on a 360 dp phone (17 screens), un-skip every `uxTextScale130` / `uxTextScale200` check, and leave the 1.0x design unchanged.

**Architecture:** Mechanical layout fixes only, never clamping text: rows get `Flexible` / `Expanded` / `Wrap`; fixed-height tiles become min-height; fixed-ratio allergen grids get taller as text grows through one pure helper (`allergenTileAspectRatio`) fed by one context helper (`textScaleOf`). Two screens get a text-scale-aware breakpoint (admin brands bento + brand row card) and onboarding moves its intro + grid into one `CustomScrollView`. TDD loop per screen: delete the screen's skip → the suite fails with the overflow → fix → green.

**Tech Stack:** Flutter / Dart, `flutter_test`, the in-repo UX guideline harness (`app/test/helpers/ux_guidelines.dart`).

**Spec:** GitHub issue #454 (Maortz/allergy-detector); per-screen design specs in `docs/superpowers/specs/2026-05-19-stitch-screens/` (index: `index.md`).

**Status before execution:** the branch `agent/issue-454-text-scale-overflow` is already created from up-to-date `master` and holds only this plan's commit. Start at Task 1. Every fix below was prototyped and verified by the planner (all 200 text-scale checks green, full `flutter test` green after the one test update in Task 6, `flutter analyze lib test` clean, CI E2E-mode subset green), then reverted. Not prototyped: the new unit tests (Task 1) and the two Review-Focus widget tests (Tasks 6 and 9) — if one of those fails after its fix, debug the test's geometry/harness before touching the layout. `<repo>` below means the repository root.

## Global Constraints

- ONE shell command per Bash tool call — never chain with `&&`, `;` or pipes into a second command. Use `git -C <repo> ...` for git. All `flutter` commands below are written as run from `app/` (run them with the working directory set to `app/`; do not prefix `cd app`).
- Never `pumpAndSettle` in `app/test/search_scan_screen_test.dart`. (The UX harness may — it freezes the laser.)
- Never merge PRs, never force-push.
- Do NOT clamp or disable text scaling (`TextScaler.noScaling`, `MediaQuery` overrides, `FittedBox` shrinking text, `maxLines` truncation of primary content). Fixes must let layouts grow/reflow.
- Preserve 1.0x: existing widget tests and specs must still pass unchanged (the one exception is the `GridView` type assertion in Task 6).
- Theme tokens only (`AppSpacing`, `AppTypography`, `colorScheme`/`context.colors`), `const` where possible, RTL-first.
- Touch only `uxTextScale130` / `uxTextScale200` skips. Leave every `uxChevrons` (#452 / PR #459), `uxContrast*` (#453 / PR #460) and `uxNarrow320` (#455) skip exactly as is.
- Keep personal info (emails, absolute home paths) out of commits, PR body and comments; use repo-relative paths.
- Every commit message ends with the footer line `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` (pass it as a second `-m`). The PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- iOS is a blocking CI check; do not touch CI config.
- Do not run `dart format` over whole files (unrelated churn); match the formatting shown.

## Review Focus

1. **User shrinks system fonts (< 1.0x)** — tiles must keep the design ratio, not get wider/shorter. Pinned by `allergenTileAspectRatio` test `'never widens tiles below 1.0x'` (Task 1).
2. **Admin brand row at 1.0x on a 390 dp phone** must stay the single-row design; at 2.0x it must stack. Pinned by `'brand row stays single-row at 1.0x and stacks at 2.0x'` (Task 9).
3. **Onboarding "המשך" CTA reachable at 2.0x on a 360x800 phone** (the old fixed column pushed it off-screen). Pinned by `'continue CTA stays on-screen at 2.0x text'` (Task 6).
4. **1.0x pixel drift:** `Flexible`-wrapped single-line texts shift by a sub-pixel at 1.0x (verified against PR #451's goldens: home-dashboard and onboarding images change, product-details and community-review do not). Accepted; reported in the PR body, no test.
5. **Non-linear Android 14+ font scaling** — `textScaleOf` samples `TextScaler.scale(14) / 14` instead of the deprecated linear factor. Pinned by `'reads the factor from MediaQuery.textScaler'` (Task 1).

---

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `app/lib/utils/text_scale.dart` | Create | `textScaleOf(BuildContext)` — effective text-scale factor |
| `app/lib/utils/grid_layout.dart` | Modify | add pure `allergenTileAspectRatio(double, double)` |
| `app/lib/screens/home_screen.dart` | Modify | status-card title row |
| `app/lib/screens/product_details.dart` | Modify | feedback row |
| `app/lib/screens/add_product_screen.dart` | Modify | brand dropdown + step-3/4 grids |
| `app/lib/screens/allergen_management_screen.dart` | Modify | grid ratio |
| `app/lib/screens/onboarding_screen.dart` | Modify | progress row + scroll restructure |
| `app/lib/screens/add_product_success_screen.dart`, `feedback_success_screen.dart` | Modify | badge pair `Row` → `Wrap` |
| `app/lib/screens/review_next_screen.dart` | Modify | section header row |
| `app/lib/screens/contact_screen.dart` | Modify | contact-method row |
| `app/lib/screens/feedback_screen.dart` | Modify | issue chips + photo zone min-height |
| `app/lib/widgets/admin_brand_form_sheet.dart` | Modify | header + logo-preview rows |
| `app/lib/screens/admin_brands_screen.dart` | Modify | bento breakpoint, stats row, brand row card |
| `app/test/grid_layout_test.dart`, `app/test/utils/text_scale_test.dart` | Modify / Create | helper unit tests |
| `app/test/widgets/screens/onboarding_screen_test.dart`, `admin_brands_screen_test.dart` | Modify | type assertion + Review-Focus tests |
| `app/test/a11y/ux_guidelines_test.dart`, `ux_known_issues.dart` | Modify | remove text-scale skips / constants |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Modify | status-summary bullet |

**Per-screen verify command** (used in every task; `<name>` is a substring of the suite's group name):

`flutter test test/a11y/ux_guidelines_test.dart --plain-name "<name>"`

Before a fix this prints `Some tests failed.` with `A RenderFlex overflowed by …` lines; after it prints `All tests passed!`.

---

### Task 1: Text-scale helpers

**Files:**
- Create: `app/lib/utils/text_scale.dart`
- Modify: `app/lib/utils/grid_layout.dart` (append after `allergenGridColumns`)
- Test: `app/test/grid_layout_test.dart` (new group), `app/test/utils/text_scale_test.dart` (new)

**Interfaces:**
- Produces: `double textScaleOf(BuildContext context)` in `package:app/utils/text_scale.dart`; `double allergenTileAspectRatio(double baseRatio, double textScale)` in `package:app/utils/grid_layout.dart`.

- [ ] **Step 1: Write the failing tests**

Append to `app/test/grid_layout_test.dart` inside `main()`:

```dart
  group('allergenTileAspectRatio (#454)', () {
    test('is the base ratio at 1.0x', () {
      expect(allergenTileAspectRatio(1.6, 1.0), 1.6);
      expect(allergenTileAspectRatio(1, 1.0), 1);
    });

    test('shrinks the ratio (taller tile) as text grows', () {
      expect(allergenTileAspectRatio(1, 2.0), 0.5);
      expect(allergenTileAspectRatio(1.6, 1.3), closeTo(1.2308, 0.0001));
    });

    test('never widens tiles below 1.0x', () {
      expect(allergenTileAspectRatio(1.6, 0.85), 1.6);
    });
  });
```

Create `app/test/utils/text_scale_test.dart`:

```dart
import 'package:app/utils/text_scale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<double> _scaleUnder(WidgetTester tester, TextScaler scaler) async {
  late double factor;
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(textScaler: scaler),
      child: Builder(
        builder: (context) {
          factor = textScaleOf(context);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return factor;
}

void main() {
  testWidgets('is 1.0 with no scaling', (tester) async {
    expect(await _scaleUnder(tester, TextScaler.noScaling), 1.0);
  });

  testWidgets('reads the factor from MediaQuery.textScaler', (tester) async {
    expect(await _scaleUnder(tester, const TextScaler.linear(2.0)), 2.0);
    expect(
      await _scaleUnder(tester, const TextScaler.linear(1.3)),
      closeTo(1.3, 1e-9),
    );
  });
}
```

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/grid_layout_test.dart test/utils/text_scale_test.dart`
Expected: compile FAIL — `allergenTileAspectRatio` isn't defined / `text_scale.dart` doesn't exist.

- [ ] **Step 3: Implement**

`app/lib/utils/text_scale.dart` (whole file — the doc comment carries the decision):

```dart
import 'package:flutter/widgets.dart';

/// Body-text size the factor is sampled at (`AppTypography.bodySm` /
/// `labelBold`).
const double _kReferenceFontSize = 14;

/// Effective system text-scale factor for [context] (1.0 = default size).
///
/// Sampled through [TextScaler.scale] at a 14 pt reference size instead of
/// the deprecated linear `textScaleFactor`, so Android 14+'s non-linear font
/// scaling is honoured. Layouts use it to grow fixed-ratio tiles or reflow
/// rows at large text sizes (issue #454) — never to clamp the text itself.
double textScaleOf(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(_kReferenceFontSize) /
    _kReferenceFontSize;
```

Append to `app/lib/utils/grid_layout.dart` (pure Dart, no new import):

```dart
/// Grid `childAspectRatio` for allergen tiles at the given [textScale]
/// (see `textScaleOf`): shrunk as text grows so a tile gets taller instead
/// of overflowing its label (issue #454). At 1.0x — or a scale that shrinks
/// text — [baseRatio] is returned unchanged, so the default design is
/// pixel-identical.
double allergenTileAspectRatio(double baseRatio, double textScale) =>
    textScale <= 1 ? baseRatio : baseRatio / textScale;
```

- [ ] **Step 4: Run to verify they pass**

Run: `flutter test test/grid_layout_test.dart test/utils/text_scale_test.dart`
Expected: `All tests passed!`

- [ ] **Step 5: Commit**

`git -C <repo> add app/lib/utils/text_scale.dart app/lib/utils/grid_layout.dart app/test/grid_layout_test.dart app/test/utils/text_scale_test.dart`

`git -C <repo> commit -m "feat(a11y): text-scale helpers for growing allergen tiles (#454)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: home-dashboard + product-details (title rows)

**Files:**
- Modify: `app/lib/screens/home_screen.dart` (`_buildSafetyStatusCard`, title `Row` ~line 156)
- Modify: `app/lib/screens/product_details.dart` (`_buildFeedbackRow`, ~line 519)
- Test: `app/test/a11y/ux_guidelines_test.dart`

- [ ] **Step 1: Remove the skips (failing test)** — in `ux_guidelines_test.dart` set:
  - `home-dashboard`: `skips: const [uxContrastLight],`
  - `product-details-safe`: `skips: const [uxContrast],`
  - `product-details-caution`: `skips: const [uxContrast],`
  - `product-details-avoid`: `skips: const [uxContrast, uxChevrons],`

- [ ] **Step 2: Verify failure**

Run the per-screen command with `"home-dashboard"`, then with `"product-details"`.
Expected: FAIL — `overflowed by 62 pixels on the right. at lib/screens/home_screen.dart:156` and `overflowed by 51 pixels on the right. at lib/screens/product_details.dart:519` (2.0x, both themes).

- [ ] **Step 3: Fix**
  - `home_screen.dart`: wrap the `Text('הפרופיל שלך פעיל', …)` after the icon in `Flexible(child: …)`.
  - `product_details.dart`: wrap the `Text('האם המידע היה מועיל?', …)` (first child of the `spaceBetween` row) in `Flexible(child: …)`. The thumbs `Row` stays rigid.

- [ ] **Step 4: Verify pass** — both commands: `All tests passed!`

- [ ] **Step 5: Commit** — add the two screens + `ux_guidelines_test.dart`; message `fix(a11y): home + product-details rows reflow at 2.0x text (#454)` + footer.

---

### Task 3: add-product steps 1–4 + allergen-management (dropdown + grids)

Steps 2–4 report the step-1 overflow too: the harness pumps step 1 before `goToStepForTest`.

**Files:**
- Modify: `app/lib/screens/add_product_screen.dart` (brand `DropdownButtonFormField` ~line 702; `_buildStep3Grid` / `_buildStep4Grid` `childAspectRatio: 1.6`)
- Modify: `app/lib/screens/allergen_management_screen.dart` (`childAspectRatio: 1.0`)
- Test: `app/test/a11y/ux_guidelines_test.dart`

**Interfaces:** Consumes `textScaleOf`, `allergenTileAspectRatio` (Task 1).

- [ ] **Step 1: Remove the skips**
  - `add-product-step-1-barcode`: `skips: const [uxContrast, uxChevrons],`
  - `add-product-step-2-photos`: `skips: const [uxChevrons],`
  - `add-product-step-3-contains`: `skips: const [uxNarrow320, uxChevrons],`
  - `add-product-step-4-may-contain`: `skips: const [uxNarrow320],`
  - `allergen-management`: `skips: const [uxNarrow320],`

- [ ] **Step 2: Verify failure** — commands with `"add-product-step"` and `"allergen-management"`.
Expected: FAIL — `78 pixels on the right. at lib/screens/add_product_screen.dart:702`, plus `8.0 pixels on the bottom. at lib/widgets/allergen_card.dart:71` (steps 3–4) and 7–48 px bottom at `allergen_card.dart:71` (allergen-management).

- [ ] **Step 3: Fix**
  - Brand dropdown: add `isExpanded: true,` right after `initialValue: _selectedBrand,` with the comment `// Lay the hint / selected brand out at the field's width instead of its intrinsic one, so large text scales wrap inside the field rather than overflow it (#454).`
  - Both wizard grids: `childAspectRatio: allergenTileAspectRatio(1.6, textScaleOf(context)),`
  - Allergen-management grid: `childAspectRatio: allergenTileAspectRatio(1, textScaleOf(context)),`
  - Add imports `../utils/grid_layout.dart` (add_product only — allergen_management already has it) and `../utils/text_scale.dart` to both files, alphabetically after the `../theme/…` / `../utils/grid_layout.dart` imports.
  - Do NOT change `AllergenCard` itself.

- [ ] **Step 4: Verify pass** — both commands green.

- [ ] **Step 5: Commit** — `fix(a11y): wizard dropdown + allergen grids grow with text scale (#454)` + footer.

---

### Task 4: add-product-success + report-success (badge pairs)

PR #460 also edits these two files (colour tokens); expect a trivial rebase conflict, not here.

**Files:**
- Modify: `app/lib/screens/add_product_success_screen.dart` (`_buildStatusBadgePair`, ~line 119)
- Modify: `app/lib/screens/feedback_success_screen.dart` (`_buildBadgePair`, ~line 125)

- [ ] **Step 1: Remove the skips** — `add-product-success`: `skips: const [uxContrastLight],`; `report-success`: `skips: const [uxContrast],`
- [ ] **Step 2: Verify failure** — `"add-product-success"` → 93 px right at `add_product_success_screen.dart:121`; `"report-success"` → 87 px right at `feedback_success_screen.dart:128`.
- [ ] **Step 3: Fix** — in both methods replace the `Row(mainAxisAlignment: center, mainAxisSize: min, …)` with

```dart
    // Wrap (not Row): at large text scales the second badge drops to a new
    // line instead of overflowing (#454). Identical to a centred Row at 1.0x.
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [ /* the two existing _buildBadge(...) calls */ ],
    );
```

and delete the `const SizedBox(width: AppSpacing.sm)` between the badges (now `spacing`). Badge internals unchanged.
- [ ] **Step 4: Verify pass** — both green.
- [ ] **Step 5: Commit** — `fix(a11y): success badge pairs wrap at large text (#454)` + footer.

---

### Task 5: review-next-item + admin-brand-form (header rows)

**Files:**
- Modify: `app/lib/screens/review_next_screen.dart` (`_buildNextProductSection` header row ~line 216)
- Modify: `app/lib/widgets/admin_brand_form_sheet.dart` (header row ~line 201, logo-preview row ~line 287)

- [ ] **Step 1: Remove the skips** — `review-next-item`: `skips: const [uxContrastLight, uxChevrons],`; `admin-brand-form`: `skips: const [uxContrast],`
- [ ] **Step 2: Verify failure** — `"review-next-item"` → 145 px right at `review_next_screen.dart:216`; `"admin-brand-form"` → 25 / 40 px right at `admin_brand_form_sheet.dart:201` and `:287`.
- [ ] **Step 3: Fix** — wrap in `Expanded(child: …)`:
  - review_next: `Text('המוצר הבא לבדיקה', …)` (the "דלג" `TextButton` stays rigid).
  - form sheet header: the `Text(widget.brand == null ? 'הוספת מותג חדש' : 'עריכת מותג', …)` (close `IconButton` stays rigid).
  - form sheet logo preview: `Text('תצוגה מקדימה של הלוגו', …)` after the 12 px gap.
- [ ] **Step 4: Verify pass** — both green.
- [ ] **Step 5: Commit** — `fix(a11y): review-next + brand-form header rows reflow (#454)` + footer.

---

### Task 6: onboarding-allergen-selection

Two overflows: the step/count `Row` (74 px right, `:129`) and the whole non-scrolling body `Column` (121 px bottom, `:65`) — at 2.0x the fixed intro + 192 pt hero + footer exceed 800 dp and the `Expanded` grid collapses to 0.

**Files:**
- Modify: `app/lib/screens/onboarding_screen.dart`
- Test: `app/test/widgets/screens/onboarding_screen_test.dart`

**Interfaces:** Consumes `textScaleOf`, `allergenTileAspectRatio`, existing `allergenGridColumns`.

- [ ] **Step 1: Failing tests**
  - `ux_guidelines_test.dart` → `onboarding-allergen-selection`: `skips: const [uxNarrow320],`
  - `onboarding_screen_test.dart`: in `'displays all allergen options'` replace `expect(find.byType(GridView), findsOneWidget);` with

```dart
      expect(find.byType(SliverGrid), findsOneWidget);
      expect(find.byType(AllergenCard), findsWidgets);
```

  (add `import 'package:app/widgets/allergen_card.dart';`), and add to the `'OnboardingScreen Widget Tests'` group:

```dart
    testWidgets('continue CTA stays on-screen at 2.0x text (#454)',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(createWidgetUnderTest());

      expect(tester.takeException(), isNull);
      expect(tester.getBottomLeft(find.text('המשך')).dy, lessThanOrEqualTo(800));
    });
```

- [ ] **Step 2: Verify failure** — `"onboarding-allergen-selection"` → FAIL (`74 pixels on the right … :129`, `121 pixels on the bottom … :65`); `flutter test test/widgets/screens/onboarding_screen_test.dart` → the two edited tests FAIL (no `SliverGrid`; overflow exception).

- [ ] **Step 3: Fix**
  - Step/count row: wrap both `Text`s in `Flexible`, put `const SizedBox(width: AppSpacing.sm)` between them, give the count text `textAlign: TextAlign.end`. Keep `mainAxisAlignment: spaceBetween`.
  - Body: keep the `SafeArea > Column` with the brand header row first and the disclaimer `Padding` + CTA `Padding` last, unchanged. Replace everything between them (intro `Padding`, `SizedBox(lg)`, progress `Padding`, `SizedBox(md)`, hero `SizedBox(height: 192)`, `SizedBox(lg)`, `Expanded(LayoutBuilder(GridView.builder))`) with:

```dart
              // Intro, progress, hero and grid scroll as one unit so large
              // text scales can't push the fixed footer off-screen (#454).
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(child: _buildIntro(cs)),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.margin,
                        ),
                        sliver: SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount:
                                allergenGridColumns(constraints.maxWidth),
                            mainAxisSpacing: AppSpacing.md,
                            crossAxisSpacing: AppSpacing.md,
                            childAspectRatio: allergenTileAspectRatio(
                              1,
                              textScaleOf(context),
                            ),
                          ),
                          itemCount: widget.allergens.length,
                          itemBuilder: /* the existing itemBuilder, unchanged */,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
```

  - Add `/// Welcome copy, step progress and hero image above the allergen grid.` `Widget _buildIntro(ColorScheme cs)` returning a `Column` (default centre cross-alignment — same as the old root `Column`, so 1.0x is identical) whose children are, verbatim, the moved intro `Padding`, `SizedBox(height: AppSpacing.lg)`, progress `Padding`, `SizedBox(height: AppSpacing.md)`, hero `SizedBox`, and a trailing `const SizedBox(height: AppSpacing.lg)`.
  - Add import `../utils/text_scale.dart`.

- [ ] **Step 4: Verify pass** — `"onboarding-allergen-selection"` green; `flutter test test/widgets/screens/onboarding_screen_test.dart` → `All tests passed!` (20 tests).

- [ ] **Step 5: Commit** — `fix(a11y): onboarding scrolls intro with grid; step row reflows (#454)` + footer.

---

### Task 7: contact-us (1.3x + 2.0x)

**Files:** Modify `app/lib/screens/contact_screen.dart` (`_buildContactRow`, inner `Row` ~line 400).

- [ ] **Step 1: Remove the skips** — delete the whole `skips: const [uxTextScale130, uxTextScale200],` line from `contact-us`.
- [ ] **Step 2: Verify failure** — `"contact-us"` → 9.7 px right (1.3x), 145 / 44 px right (2.0x) at `contact_screen.dart:400`.
- [ ] **Step 3: Fix** — replace `Expanded(child: Text(label…))` + rigid `Text(value…)` with:

```dart
            // Label at the start, value at the end — as a Wrap so the value
            // drops under the label when both don't fit on one line at large
            // text scales instead of overflowing (#454). Same as the former
            // Row(Expanded(label), value) when they fit.
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                children: [ /* existing label Text, existing value Text */ ],
              ),
            ),
```

  (The `Expanded` gives the `Wrap` a tight width, which is what makes `spaceBetween` push the value to the end.)
- [ ] **Step 4: Verify pass** — green; also `flutter test test/widgets/screens/contact_screen_test.dart` green.
- [ ] **Step 5: Commit** — `fix(a11y): contact method rows wrap at large text (#454)` + footer.

---

### Task 8: report-issue (1.3x + 2.0x)

**Files:** Modify `app/lib/screens/feedback_screen.dart` (`_IssueChipGrid.buildRow`, `_IssueChip` ~line 385, `_PhotoUploadZone` ~line 482).

- [ ] **Step 1: Remove the skips** — delete the `skips: const [uxTextScale130, uxTextScale200],` line from `report-issue`.
- [ ] **Step 2: Verify failure** — `"report-issue"` → 15 px bottom (1.3x) at `feedback_screen.dart:482`; 46–50 px bottom (2.0x) at `:385` ×4 and `:482`.
- [ ] **Step 3: Fix**
  - `_IssueChip` `Container`: replace `height: 56,` with `constraints: const BoxConstraints(minHeight: 56),` and `padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: AppSpacing.xs),` (comment: min, not fixed, height — grows with text scale; 56 pt at 1.0x per spec §4.4). Add `textAlign: TextAlign.center` to the label `Text`.
  - `buildRow`: wrap the `Row` in `IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: …))` so both chips of a row share the taller height (comment it).
  - `_PhotoUploadZone` `Container`: replace `height: 88,` with `constraints: const BoxConstraints(minHeight: 88),` and `padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),` (88 pt at 1.0x per spec §4.6). Add `textAlign: TextAlign.center` to `Text('צלם תמונה של תווית המוצר', …)`.
- [ ] **Step 4: Verify pass** — `"report-issue"` green; `flutter test test/feedback_test.dart` green.
- [ ] **Step 5: Commit** — `fix(a11y): report-issue chips and photo zone grow with text (#454)` + footer.

---

### Task 9: admin-trusted-brands (1.3x + 2.0x)

All 17 screens are fixable without a design decision; there is no "Needs human decision" item.

Three overflows: stats-card row (`:319`, the 1/3-width bento card can't hold label + count), brand row card (`:466`, ×2). Already overflows at 1.3x.

**Files:**
- Modify: `app/lib/screens/admin_brands_screen.dart`
- Test: `app/test/widgets/screens/admin_brands_screen_test.dart`

**Interfaces:** Consumes `textScaleOf` (Task 1).

- [ ] **Step 1: Failing tests**
  - `admin-trusted-brands`: `skips: const [uxContrast, uxNarrow320],`
  - Add to `admin_brands_screen_test.dart` (new group, uses the file's `_wrap` / `_screen`):

```dart
  group('AdminBrandsScreen — large text (#454)', () {
    Future<void> pumpAt(WidgetTester tester, double textScale) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_wrap(_screen(
        brands: const [Brand(id: 'b1', name: 'תנובה', isVerified: true)],
      )));
      await tester.pump();
    }

    testWidgets('brand row stays single-row at 1.0x and stacks at 2.0x',
        (tester) async {
      await pumpAt(tester, 1.0);
      expect(
        tester.getTopLeft(find.byType(Switch)).dy,
        lessThan(tester.getBottomLeft(find.text('תנובה')).dy),
      );

      await pumpAt(tester, 2.0);
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.byType(Switch)).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('תנובה')).dy),
      );
    });
  });
```

- [ ] **Step 2: Verify failure** — `"admin-trusted-brands"` → 67/29/108 px (1.3x), 138/114/234 px (2.0x) right at `:319` / `:466`; the new widget test FAILs on the 2.0x expectations.

- [ ] **Step 3: Fix**
  - Import `../utils/text_scale.dart`; add top-level constants with doc comments:
    - `const double _kBentoMinWidth = 300;` — below this text-scale-adjusted width the search/stats bento stacks; 300 keeps the side-by-side bento on 360 dp+ phones at 1.0x.
    - `const double _kBrandRowInlineMinWidth = 260;` — below it the brand row card drops its controls under the details; 260 keeps the single row on 360 dp+ phones at 1.0x (360 dp → 272 content width).
  - `_buildBentoRow`: wrap in `LayoutBuilder`; when `constraints.maxWidth / textScaleOf(context) < _kBentoMinWidth` return `Column(crossAxisAlignment: stretch, children: [_buildSearchCard(), const SizedBox(height: AppSpacing.md), _buildStatsCard()])`, else the existing `Row` unchanged.
  - `_buildStatsCard` row: wrap `Text('מותגים רשומים', …)` in `Flexible`, add `const SizedBox(width: AppSpacing.sm)` before the count.
  - `_BrandRowCard.build`: inside the existing `Padding(all: lg)`, replace the `Row` with a `LayoutBuilder` that builds two lists —
    `controls` = the existing `MergeSemantics(Column(label, Switch))`, `SizedBox(width: md)`, edit `IconButton`;
    `details` = `Expanded(child: _buildDetails(context, cs))`, `SizedBox(width: md)`, `_BrandThumbnail(brand: brand)` —
    and returns `Row(children: [...controls, ...details])` when `constraints.maxWidth / textScaleOf(context) >= _kBrandRowInlineMinWidth`, otherwise `Column(crossAxisAlignment: stretch, children: [Row(children: details), const SizedBox(height: AppSpacing.sm), Row(children: controls)])`.
    Move the name + metadata `Column` (unchanged: `crossAxisAlignment: end`, `mainAxisSize: min`, both `textAlign: right`) into `Widget _buildDetails(BuildContext context, ColorScheme cs)`. The old `Spacer` disappears: `Expanded` + `CrossAxisAlignment.end` puts the text at the same spot next to the thumbnail at 1.0x.

- [ ] **Step 4: Verify pass** — `"admin-trusted-brands"` green; `flutter test test/widgets/screens/admin_brands_screen_test.dart` green.
- [ ] **Step 5: Commit** — `fix(a11y): admin brands bento and row cards reflow at large text (#454)` + footer.

---

### Task 10: Retire the text-scale skip constants + full verification

**Files:** Modify `app/test/a11y/ux_known_issues.dart`.

- [ ] **Step 1: Confirm no usages remain**

Run: `git -C <repo> grep -n -E "uxTextScale|largeTextOverflow" -- app`
Expected: hits only in `app/test/a11y/ux_known_issues.dart`.

- [ ] **Step 2: Delete** the `largeTextOverflow` field (+ its doc comment) from `UxKnownIssues` and the `uxTextScale130` / `uxTextScale200` constants. Leave all other entries.

- [ ] **Step 3: Verify, one command per call**
  1. `flutter pub get` → resolves.
  2. `flutter analyze lib test` → `No issues found!`
  3. `flutter test test/a11y/ux_guidelines_test.dart --plain-name "text scale"` → `All tests passed!` (200 tests, none skipped).
  4. `flutter test` → `All tests passed!` (skips `~` are fine: they are the remaining #452/#453/#455 checks).
  5. `flutter test --dart-define=E2E=true test/e2e_mode test/unit/e2e test/widgets/e2e_keys_test.dart test/widgets/screens/search_scan_screen_e2e_mode_test.dart` → `All tests passed!`

  Any failure: fix it in the owning task's files (systematic-debugging), never by re-adding a skip or clamping text.

- [ ] **Step 4: Commit** — `test(a11y): drop retired text-scale skip constants (#454)` + footer.

---

### Task 11 (A6): Spec tracker

**Files:** Modify `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`.

- [ ] **Step 1:** In `## Status summary`, insert a new bullet directly **after** the `- **Next:** …` line (not next to the `Tier 2 active-search…` line — PR #460 inserts there; keeping one unchanged line between avoids a merge conflict):

```markdown
- **Large text (1.3×/2.0×, 360 dp):** #454 — every screen passes the UX-suite text-scale checks. Rows reflow (`Flexible`/`Expanded`/`Wrap`), fixed-height chips/zones became min-height, allergen grids grow taller via `allergenTileAspectRatio` + `textScaleOf`, onboarding's intro/hero now scroll with the grid, and admin brands stacks its bento / brand-row controls below a text-scale-adjusted width. 1.0x layout unchanged.
```

- [ ] **Step 2: Commit** — `docs(specs): note #454 large-text reflow in spec tracker` + footer.

---

### Task 12 (A7): Drift check

- [ ] `git -C <repo> fetch origin`
- [ ] `git -C <repo> log origin/master..HEAD --oneline` — expected: only this branch's commits (the plan commit `docs(plan): issue #454 …` and Tasks 1–11). Any other commit (concurrent agents share the working copy) → stop, do not push, and return `STOPPED foreign commits on branch: <hashes>`.
- [ ] `git -C <repo> status --short` — expected clean except the pre-existing untracked `.claude/jobs/` (never add it).

---

### Task 13 (A8): Push + PR

- [ ] `git -C <repo> push -u origin agent/issue-454-text-scale-overflow`
- [ ] Write the PR body to a scratch file **outside the repo** (Write tool), then `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-454-text-scale-overflow --title "fix(a11y): no layout overflow at 1.3x/2.0x text scale (#454)" --body-file <that file>`. Body (fill the two result lines from Task 10 Step 3):

```markdown
Closes #454

Removes every `RenderFlex` overflow the UX guideline suite reported at 1.3× / 2.0× text on a 360 dp phone and un-skips all `uxTextScale130` / `uxTextScale200` checks (the skip constants are deleted). No text clamping — layouts grow or reflow.

## Per-screen fixes
| Screen | Fix |
|---|---|
| home-dashboard | status-card title `Flexible` |
| product-details safe/caution/avoid | feedback-row question `Flexible` |
| add-product steps 1–4 | brand dropdown `isExpanded`; step-3/4 grids taller via `allergenTileAspectRatio` |
| allergen-management | grid taller via `allergenTileAspectRatio` |
| onboarding-allergen-selection | step/count row `Flexible`s; intro + hero + grid in one `CustomScrollView` (footer CTA stays pinned) |
| add-product-success, report-success | badge pair `Row` → centred `Wrap` |
| review-next-item | section title `Expanded` |
| contact-us | label/value row → `Wrap(spaceBetween)` |
| report-issue | issue chips + photo zone min-height (56 / 88 pt at 1.0×), equal-height chip rows |
| admin-brand-form | header + logo-preview text `Expanded` |
| admin-trusted-brands | bento stacks and brand-row controls drop below a text-scale-adjusted width; stats label `Flexible` |

New helpers: `lib/utils/text_scale.dart` (`textScaleOf`, samples `TextScaler.scale(14)/14` so non-linear Android 14+ scaling is honoured) and `allergenTileAspectRatio` in `lib/utils/grid_layout.dart` (unit-tested). Behaviour note: on onboarding the intro/hero now scroll away with the grid instead of staying fixed (first frame at 1.0× is unchanged).

## Verification
- `flutter analyze lib test`: <result>
- `flutter test`: <result>; text-scale checks: 200/200 pass, 0 skipped
- CI E2E-mode subset: pass

## Needs human decision
None — every screen was fixable without a design change.

## Notes for sibling work
- **PR #451 (goldens, #436):** verified against its head — `home__populated__*` (4) and `onboarding__*` (8) need regenerating (sub-pixel shift of the `Flexible`-wrapped single-line texts at 1.0×); `product_details__*` and `community_review__*` are unaffected.
- **Expected small conflicts** in `app/test/a11y/ux_guidelines_test.dart` / `ux_known_issues.dart` skip lists with #459 (chevrons) and #460 (contrast); also #459 touches `add_product_screen.dart`, `product_details.dart`, `review_next_screen.dart` and #460 touches `add_product_success_screen.dart`, `feedback_success_screen.dart`, `admin_brand_form_sheet.dart` and `index.md` — different lines, trivial resolution.
- **#455 (320 dp):** `uxNarrow320` skips were left untouched. `admin-trusted-brands` may now pass at 320 dp (bento stacks below 300 dp effective width, brand row below 260) — please verify. The grid screens (`add-product-step-3/4`, `onboarding`, `allergen-management`) are unlikely to change: their tile ratio is unchanged at 1.0×.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

---

### Task 14 (A9): Hand back the issue

- [ ] `gh issue comment 454 --repo Maortz/allergy-detector --body "Implemented in <PR URL> — all text-scale skips removed, suite green. Needs human decision: none."`
- [ ] `gh issue edit 454 --repo Maortz/allergy-detector --remove-label agent-in-progress`
