# Issue #453 — Text Contrast (WCAG AA) Token Fixes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make every real text-contrast failure flagged by the UX guideline suite meet WCAG AA through the smallest set of `AppColors` / dark-theme token changes (plus a handful of token-*reference* fixes where a widget paired the wrong roles), un-skip every fixed screen's `uxContrast*` check, and keep documented skips only for triaged measurement artefacts.

**Architecture:** A new pure token-pair unit test (`app_colors_contrast_test.dart`) computes WCAG ratios straight from the theme tokens — it is the RED/GREEN anchor for the token changes and also guards the pairs behind screens the pixel-sampling suite cannot measure. Screen-level checks in `test/a11y/ux_guidelines_test.dart` are un-skipped and act as the RED/GREEN anchor for the widget token-reference fixes. Artefact skips move to dedicated, documented `UxSkip` constants.

**Tech Stack:** Flutter / Dart, `flutter_test` (`textContrastGuideline`), `ThemeExtension<AppColorsExt>`, Material 3 `ColorScheme`.

**Spec:** GitHub issue #453 (problem table + "Done when") and the maintainer decision comment on it: *"agent fixes the tokens. First triage each failure, since some may be measurement artefacts over a gradient or placeholder. Then make the smallest set of `AppColors` / dark-theme token changes that reach WCAG AA, and list every changed token (old → new, plus the screens it affects) in the PR description for review."* Design canon: `docs/superpowers/specs/2026-05-19-stitch-screens/` (`index.md`, `_components-glossary.md`, `_design-decisions.md`).

**Branch:** `agent/issue-453-contrast-tokens` — **already created** from up-to-date `master` and checked out; this plan file is its first commit. Execution starts at Task 1. Issue #453 is already claimed (`agent-in-progress`).

## Global Constraints

- ONE shell command per Bash tool call — never chain with `&&` or `;`. Use `git -C <repo-root> …` for git.
- Flutter/dart commands run from `app/` (commands below are written as run from `app/`; if the shell's cwd does not persist, use `env -C <repo-root>/app flutter <args>`). Never prefix `cd app` when already in `app/`.
- Never `pumpAndSettle` in `app/test/search_scan_screen_test.dart` (this plan does not touch it).
- Never merge PRs, never force-push.
- No personal info (emails, absolute home paths) in commits, PR bodies, comments or files — repo-relative paths only.
- Every commit message ends with the footer line: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`
- PR body ends with: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- iOS is a blocking CI check; do not touch or weaken CI.
- Theme tokens only — no hex literals in widgets; `const` wherever possible; idiomatic Dart.
- Brand primary `#00478D` does NOT change. Do not touch any `uxChevrons` (#452 / PR #459), `uxTextScale130`/`uxTextScale200` (#454) or `uxNarrow320` (#455) skip.
- WCAG AA thresholds: 4.5:1 normal text, 3:1 large text (≥18 px, or ≥14 px bold).

## Review Focus

1. **Dark avoid banner now uses dark ink.** Dark `onAvoid` becomes `#0C0F11` (banner text/icons on `#EF4444`), mirroring M3's dark `onError` convention; `avoid` itself is NOT changed because dark `avoid` is also used as a *text* colour (report button, wizard error text, ingredient highlight) where `#EF4444` passes on dark surfaces and a darker red would fail. Pinned by `onAvoid on avoid (product-details avoid banner)` in Task 1 and by un-skipping `product-details-avoid` in Task 2.
2. **Artefact skips hide future regressions** on search-scan, product-details-safe/caution, add-product step 1 (light), community-hub (dark), community-review (light). Mitigated by the token-pair test covering each artefact's real pair (Task 1 list includes `safeText/cautionText on surface`, `onSurfaceVariant on surface`, `secondary on secondaryContainer`, dark `onPrimary on primary`, dark `outline on surfaceContainerLowest`).
3. **Destructive red on dialog surfaces.** `avoidText` is drawn on `surfaceContainerHighest` in dialogs (light maps that role to `#E7E8E9`, dark to `#323538`); both pinned in Task 1.
4. **`outline` is also a border colour** (inputs, thumbnails, allergen cards). Darkening `#727783 → #6B707B` is a uniform ~6% luminance drop (hue kept); pinned as text by `outline on surface` / `outline on surfaceContainerLowest` in Task 1. Existing `allergen_card_test.dart` compares against `AppColors.outline` and keeps passing.
5. **report-success footer keeps its 60% decorative fade only on the brand row** (large text, 3.27:1 light / 4.58:1 dark ≥ 3:1); the small "תודה על תרומתך…" line drops the fade and uses `onSurfaceVariant`. Pinned by un-skipping `report-success` in Task 3.

---

## Triage (done during planning — do not redo, just apply)

Method: all #453 skips were removed and `flutter test test/a11y/ux_guidelines_test.dart --plain-name "text contrast meets WCAG AA"` was run; for each failure the sampled light/dark colours were mapped back to the widget's tokens, and the screen screenshot's pixel histogram was inspected where the sampled colour was not a token. `textContrastGuideline` samples the text's paint box inflated by 4 px and compares the *most frequent* light and dark colours — the source of every artefact below.

| Screen | Theme | Text | Measured | Verdict | Cause → handling |
|---|---|---|---|---|---|
| home-dashboard | light | "בטוח" pill | 3.70 | **Real** | `safeText #1E8E3E` on `safeBackground #E6F4EA` → token `safeText` |
| search-scan | light/dark | "הצמד את הברקוד למצלמה" | 1.05 / 1.25 | **Artefact** (placeholder) | Hint is drawn only when the scanner controller is null, i.e. camera-disabled E2E/test mode (never in production); its `ColoredBox(inverseSurface)` backdrop is a non-positioned `Stack` child, collapses to 0×0, so the guideline samples page background only → `uxContrastArtefact` |
| product-details-safe | light | "בטוח" pill | 3.70 | **Real** | same pair as home → token `safeText` |
| product-details-safe / -caution | light/dark | "ללא אלרגנים עבורך" / "עלול להכיל אלרגנים" | 1.16 / 1.28 | **Artefact** (placeholder edge) | Status row sits flush on the image placeholder; the inflated box catches one full row of `surfaceContainerHigh` (119 px) which outnumbers the solid glyph pixels (≈34). Real pairs: `safeText`/`cautionText` on `surface` (pinned in Task 1) → `uxContrastArtefact` |
| product-details-avoid | light | "גלוטן" chip | 4.05 | **Real** | `chipDetectedFg #D93025` on `#FCE8E6` → token |
| product-details-avoid | dark | "הימנע – מכיל אלרגנים" banner | 3.76 | **Real** | white `onAvoid` on `avoid #EF4444` → dark token `onAvoid` |
| add-product step 1 | light | "שלב 1 מתוך 4" | 2.21 | **Artefact** (anti-aliasing) | `onSurfaceVariant #424752` on `#F8F9FA` is 8.84:1; thin 12 px Regular glyphs have 7 solid pixels vs 15 of an AA grey `#A7AAB0`, which wins the mode → `uxContrastArtefactLight` |
| add-product step 1 | dark | "המצלמה לא זמינה" | 3.67 | **Real** | dark `iconMuted #6B7280` on `cameraSurfaceUnavailable #111827` → dark token `iconMuted` |
| add-product-success | light | "סטטוס בדיקה" | 1.44 | **Real** (wrong pairing) | `primary` text on `primaryContainer` fill; spec §4.5 Badge B = `#00478D` on `#EBF4FF`/border `#BFDBFE` → widget uses `primaryTint`/`primaryTintBorder` |
| community-hub | dark | "מצאתם מוצר חדש?…" | 1.35 | **Artefact** (photo + gradient) | Text over hero photo at 30% + primary gradient; both sampled modes are backdrop pixels. Real pair dark `onPrimary #002F65` on `primary #A9C7FF` ≈ 6.3:1 (pinned) → `uxContrastArtefactDark` |
| community-review | light | "תרומת הקהילה…", "מותג: …" | 4.26 / 4.49 | **Real** | `outline #727783` as caption on `#F8F9FA`/white → token `outline` |
| community-review | light | "חטיפים" chip | 1.29 | **Artefact** (tight chip) | Chip has the spec'd 2 px vertical padding, so the 4 px inflation catches white card rows; the chip fill becomes the "dark" mode. Real pair `secondary #006B5B` on `secondaryContainer #78F8DD` = 5.00:1 (pinned) → `uxContrastArtefactLight` (screen still loses its light check; outline fix is verified on review-next-item / admin screens) |
| review-next-item | light | "נקודות קהילה", "דירוג שבועי", "חטיפים" | 4.49 | **Real** | `outline` on white → token `outline` |
| report-success | light | "נבדק ע״י מערכת" | 3.70 | **Real** | `safeText` on `safeBackground` → token `safeText` |
| report-success | light | "קהילה בטוחה" | 1.02 | **Real** (wrong pairing) | `onPrimaryContainer #C8DAFF` text on a 20% tint → widget label uses `primary` (spec §4.4: `#00468C` ≈ primary) |
| report-success | light | "תודה על תרומתך…" | 4.47 | **Real** | `onSurface` under `Opacity(0.6)` → line drops the fade, uses `onSurfaceVariant` |
| report-success | light/dark | "בדיקת אלרגנים" (20 pt) | 2.79 / 1.43 | **Real** (wrong role) | `primaryContainer` used as a text colour (dark `#00468C` on near-black) → `primary` |
| nav-drawer-user / -admin | light | "התנתקות" | 4.05 | **Real** | `onDestructiveSubtle #D93025` on `#FCE8E6` → token |
| nav-drawer-user | light/dark | version "1.0.0" | 2.54 / 3.98 | **Real** (wrong role) | decorative-icon token `iconMuted` used for text → `colorScheme.outline` |
| admin-trusted-brands | light | "סטטוס אימות" | 4.49 | **Real** | `outline` on white → token `outline` |
| admin-trusted-brands | dark | "מותגים רשומים", "סטטוס אימות" | 2.00 | **Artefact** (overflow paint) | The #455 RenderFlex overflow (already at 390 dp) paints Flutter's red/yellow debug stripes over the text; sampled "light" colour is the stripe `#900000` → `uxContrastOverflowDark` linked to #455 |
| profile-edit sheet | dark | avatar "?" | 1.32 | **Real** (wrong pairing) | dark `primary #A9C7FF` on constant `primaryFixed #D6E3FF` → `onPrimaryFixed` (precedent: admin drawer avatar) |
| admin-brand-form sheet | light | "המותג טרם עבר…" | 4.49 | **Real** | `outline` on white → token `outline` |
| admin-brand-form sheet | dark | logo "?" | 1.32 | **Real** (wrong pairing) | same as profile-edit → `onPrimaryFixed` |
| dialogs D-1/D-2/D-3 | light / dark | "צא" / "התנתק" / "מחק" | 3.89 / 4.45 | **Real** | `avoidText` on `surfaceContainerHighest` (`#E7E8E9` light, `#323538` dark) → tokens `avoidText` light + dark |
| active-discussion | dark | "דיון פעיל" badge | 1.32 | **Real** (wrong pairing) | `primary` on `primaryFixed` → `onPrimaryFixed` (icon too) |

Verified end state (trial run during planning, then reverted): with all changes below, the only contrast failures left are exactly the 10 artefact theme-checks above, and the full `flutter test` run was green (`+1558 ~85`), `flutter analyze lib test` clean.

## Token changes (the PR's review table)

| Token | Theme | Old | New | Ratio old → new (pair) | Screens affected |
|---|---|---|---|---|---|
| `AppColorsExt.safeText` (+ deprecated mirror `AppColors.safeText`) | light | `#1E8E3E` | `#137333` | 3.70 → 5.24 (on `safeBackground`); 3.99 → 5.65 (on `surface`) | home-dashboard (safety hero + status pills), product-details-safe (pill, adjacent text, kosher label), report-success badge, search results / product cards / scan-history `StatusBadge` |
| `AppColorsExt.avoidText` (+ deprecated mirror `AppColors.avoidText`) | light | `#D93025` | `#C5221F` | 3.89 → 4.72 (dialog `#E7E8E9`); 4.05 → 4.92 (on `avoidBackground`) | dialogs D-1/D-2/D-3, `StatusBadge`/`ContributionStatusPill` avoid, product cards, settings-profile destructive button, admin-brand-form delete button |
| `AppColorsExt.chipDetectedFg` | light | `#D93025` | `#C5221F` | 4.05 → 4.92 (on `chipDetectedBg`) | product-details-avoid detected chips, product-card detected chips (search results) |
| `AppColorsExt.onDestructiveSubtle` | light | `#D93025` | `#C5221F` | 4.05 → 4.92 (on `destructiveSubtle`) | nav-drawer-user, nav-drawer-admin logout |
| `AppColors.outline` (light `ColorScheme.outline`) | light | `#727783` | `#6B707B` | 4.26 → 4.71 (on `surface`); 4.49 → 4.97 (on white) | captions on community-review, review-next-item, review-all-clear, admin-trusted-brands, admin-brand-form, nav-drawer-user version; outline borders/icons on onboarding + allergen-management + add-product 3–4 (`AllergenCard`), add-product 2 (`PhotoUploadCard`), product thumbnails, search-scan, onboarding-step-2 input, home-dashboard, product-details |
| `AppColorsExt.onAvoid` | dark | `#FFFFFF` | `#0C0F11` | 3.76 → 5.08 (on dark `avoid #EF4444`) | product-details-avoid banner (dark) |
| `AppColorsExt.avoidText` | dark | `#FF6B6B` | `#F2897F` | 4.45 → 5.09 (dialog `#323538`) | dialogs D-1/D-2/D-3 (dark), dark `StatusBadge`/pills, product cards, settings destructive, admin-brand-form delete. (`#F2897F` is the existing `AppDarkColors.avoidText` value.) |
| `AppColorsExt.iconMuted` | dark | `#6B7280` | `#9CA3AF` | 3.67 → 6.99 (on `cameraSurfaceUnavailable`) | add-product step 1 camera-unavailable icon + label, product-card placeholder icon, `StateView` empty icons, ai-feedback, report-issue hint/icons, review-next favourite icon, nav-drawer-user header icon (all dark) |

Widget token-reference fixes (no new tokens, no hex): add-product-success badge B → `primaryTint`/`primaryTintBorder`; report-success "קהילה בטוחה" label → `primary`; report-success footer (line 1 → `onSurfaceVariant` without fade, brand line `primaryContainer` → `primary`, fade kept on brand row only); nav-drawer-user version → `colorScheme.outline`; profile-edit avatar initial, admin-brand-form logo initial, active-discussion badge icon+text → `colorScheme.onPrimaryFixed`.

## File Structure

- Create `app/test/unit/theme/app_colors_contrast_test.dart` — WCAG token-pair guard (Task 1).
- Modify `app/lib/theme/app_colors.dart` — token values (Task 1).
- Modify `app/test/unit/theme/app_colors_test.dart` — two pinned hex values (Task 1).
- Modify `app/test/a11y/ux_known_issues.dart` — artefact/overflow skip constants; remove obsolete #453 constants (Tasks 2–3).
- Modify `app/test/a11y/ux_guidelines_test.dart` — skip lists (Tasks 2–3).
- Modify widgets: `app/lib/screens/add_product_success_screen.dart`, `app/lib/screens/feedback_success_screen.dart`, `app/lib/screens/drawer_user_screen.dart`, `app/lib/widgets/profile_edit_sheet.dart`, `app/lib/widgets/admin_brand_form_sheet.dart`, `app/lib/screens/active_discussion_screen.dart` (Task 3).
- Modify docs: `docs/superpowers/specs/2026-05-19-stitch-screens/_design-decisions.md`, `_components-glossary.md`, `index.md` (Task 4).

---

### Task 1: Token-pair contrast guard + token value changes

**Files:**
- Create: `app/test/unit/theme/app_colors_contrast_test.dart`
- Modify: `app/lib/theme/app_colors.dart` (`AppColors.outline` ~line 58, deprecated `AppColors.safeText` ~106 and `AppColors.avoidText` ~143, `AppColorsExt._light` ~255–285, `AppColorsExt._dark` ~287–322)
- Modify: `app/test/unit/theme/app_colors_test.dart` (lines 12 and 20)

**Interfaces:**
- Produces: the token values in the "Token changes" table; the test file is self-contained (private helpers).

- [ ] **Step 1: Write the failing test** — create `app/test/unit/theme/app_colors_contrast_test.dart` with exactly this content:

```dart
import 'dart:math' as math;

import 'package:app/theme/app_colors.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Issue #453: text/background token pairs must meet WCAG AA (4.5:1 for
/// normal text). Covers every pair the UX contrast suite flagged, plus the
/// pairs behind the screens it cannot measure reliably
/// (`UxKnownIssues.textContrastArtefact` in `test/a11y/ux_known_issues.dart`).
void main() {
  _expectAaPairs('light', buildAppTheme, <_TokenPair>[
    _TokenPair(
      'safeText on safeBackground (safe status pill)',
      text: (cs, c) => c.safeText,
      background: (cs, c) => c.safeBackground,
    ),
    _TokenPair(
      'safeText on surface (product-details safe status text)',
      text: (cs, c) => c.safeText,
      background: (cs, c) => cs.surface,
    ),
    _TokenPair(
      'cautionText on surface (product-details caution status text)',
      text: (cs, c) => c.cautionText,
      background: (cs, c) => cs.surface,
    ),
    _TokenPair(
      'avoidText on avoidBackground (avoid status badge)',
      text: (cs, c) => c.avoidText,
      background: (cs, c) => c.avoidBackground,
    ),
    _TokenPair(
      'avoidText on surfaceContainerHighest (destructive dialog action)',
      text: (cs, c) => c.avoidText,
      background: (cs, c) => cs.surfaceContainerHighest,
    ),
    _TokenPair(
      'chipDetectedFg on chipDetectedBg (detected allergen chip)',
      text: (cs, c) => c.chipDetectedFg,
      background: (cs, c) => c.chipDetectedBg,
    ),
    _TokenPair(
      'onDestructiveSubtle on destructiveSubtle (drawer logout)',
      text: (cs, c) => c.onDestructiveSubtle,
      background: (cs, c) => c.destructiveSubtle,
    ),
    _TokenPair(
      'outline on surface (muted caption)',
      text: (cs, c) => cs.outline,
      background: (cs, c) => cs.surface,
    ),
    _TokenPair(
      'outline on surfaceContainerLowest (muted caption on a card)',
      text: (cs, c) => cs.outline,
      background: (cs, c) => cs.surfaceContainerLowest,
    ),
    _TokenPair(
      'onSurfaceVariant on surface (wizard step label)',
      text: (cs, c) => cs.onSurfaceVariant,
      background: (cs, c) => cs.surface,
    ),
    _TokenPair(
      'secondary on secondaryContainer (community-review category chip)',
      text: (cs, c) => cs.secondary,
      background: (cs, c) => cs.secondaryContainer,
    ),
  ]);

  _expectAaPairs('dark', buildDarkAppTheme, <_TokenPair>[
    _TokenPair(
      'onAvoid on avoid (product-details avoid banner)',
      text: (cs, c) => c.onAvoid,
      background: (cs, c) => c.avoid,
    ),
    _TokenPair(
      'avoidText on surfaceContainerHighest (destructive dialog action)',
      text: (cs, c) => c.avoidText,
      background: (cs, c) => cs.surfaceContainerHighest,
    ),
    _TokenPair(
      'iconMuted on cameraSurfaceUnavailable (camera-unavailable label)',
      text: (cs, c) => c.iconMuted,
      background: (cs, c) => c.cameraSurfaceUnavailable,
    ),
    _TokenPair(
      'safeText on surface (product-details safe status text)',
      text: (cs, c) => c.safeText,
      background: (cs, c) => cs.surface,
    ),
    _TokenPair(
      'cautionText on surface (product-details caution status text)',
      text: (cs, c) => c.cautionText,
      background: (cs, c) => cs.surface,
    ),
    _TokenPair(
      'onPrimary on primary (community-hub help card)',
      text: (cs, c) => cs.onPrimary,
      background: (cs, c) => cs.primary,
    ),
    _TokenPair(
      'outline on surfaceContainerLowest (muted caption on a card)',
      text: (cs, c) => cs.outline,
      background: (cs, c) => cs.surfaceContainerLowest,
    ),
  ]);
}

/// WCAG AA minimum contrast for normal-size text.
const double _wcagAaNormalText = 4.5;

typedef _ColorOf = Color Function(ColorScheme cs, AppColorsExt c);

/// A text colour drawn on a background colour, both resolved from a theme.
class _TokenPair {
  const _TokenPair(this.label, {required this.text, required this.background});

  final String label;
  final _ColorOf text;
  final _ColorOf background;
}

/// WCAG 2.x contrast ratio between two opaque colours.
double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

// The theme builders pull in AppTypography (google_fonts), so each check runs
// inside `testWidgets` (same reason as app_theme_test.dart).
void _expectAaPairs(
  String themeName,
  ThemeData Function() buildTheme,
  List<_TokenPair> pairs,
) {
  group('$themeName theme text contrast (WCAG AA)', () {
    for (final pair in pairs) {
      testWidgets(pair.label, (tester) async {
        final theme = buildTheme();
        final colors = theme.extension<AppColorsExt>()!;
        final ratio = _contrastRatio(
          pair.text(theme.colorScheme, colors),
          pair.background(theme.colorScheme, colors),
        );
        expect(
          ratio,
          greaterThanOrEqualTo(_wcagAaNormalText),
          reason: '${pair.label}: ${ratio.toStringAsFixed(2)}:1',
        );
      });
    }
  });
}
```

- [ ] **Step 2: Run it to verify it fails**

Run (from `app/`): `flutter test test/unit/theme/app_colors_contrast_test.dart`
Expected: FAIL — 11 failing, 7 passing. Failing: light `safeText on safeBackground` (3.70), `safeText on surface` (3.99), `avoidText on avoidBackground` (4.05), `avoidText on surfaceContainerHighest` (3.89), `chipDetectedFg…` (4.05), `onDestructiveSubtle…` (4.05), `outline on surface` (4.26), `outline on surfaceContainerLowest` (4.49); dark `onAvoid on avoid` (3.76), `avoidText on surfaceContainerHighest` (4.45), `iconMuted on cameraSurfaceUnavailable` (3.67).

- [ ] **Step 3: Change the token values in `app/lib/theme/app_colors.dart`** (values only; keep every other line)

- `AppColors.outline`: `Color(0xFF727783)` → `Color(0xFF6B707B)`
- deprecated `AppColors.safeText`: `Color(0xFF1E8E3E)` → `Color(0xFF137333)`
- deprecated `AppColors.avoidText`: `Color(0xFFD93025)` → `Color(0xFFC5221F)`
- `AppColorsExt._light`: `safeText` → `Color(0xFF137333)`; `avoidText`, `chipDetectedFg`, `onDestructiveSubtle` → `Color(0xFFC5221F)`
- `AppColorsExt._dark`: `iconMuted` → `Color(0xFF9CA3AF)`; `avoidText` → `Color(0xFFF2897F)`; `onAvoid` → `Color(0xFF0C0F11)`. Leave dark `avoid` at `Color(0xFFEF4444)`.
- Add a one-line comment above the dark `onAvoid` entry: `// Dark ink on the red fill (WCAG AA 5.1:1, #453); M3 dark "on" roles are dark.`

Do NOT change `AppColors.onDestructiveSubtle` / `AppColors.chipDetectedFg` deprecated mirrors (they already hold different spec values) or anything in `AppDarkColors`.

- [ ] **Step 4: Update the two pinned values in `app/test/unit/theme/app_colors_test.dart`**

- line 12: `const Color(0xFF1E8E3E)` → `const Color(0xFF137333)`
- line 20: `const Color(0xFFD93025)` → `const Color(0xFFC5221F)`

- [ ] **Step 5: Run the token tests to verify they pass**

Run: `flutter test test/unit/theme/app_colors_contrast_test.dart`
Expected: `+18: All tests passed!`
Run: `flutter test test/unit/theme`
Expected: all pass.

- [ ] **Step 6: Commit** (one command per call)

```bash
git -C <repo-root> add app/test/unit/theme/app_colors_contrast_test.dart app/lib/theme/app_colors.dart app/test/unit/theme/app_colors_test.dart
git -C <repo-root> commit -m "fix(theme): raise text tokens to WCAG AA contrast (#453)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Re-point artefact skips and un-skip the token-fixed screens

**Files:**
- Modify: `app/test/a11y/ux_known_issues.dart`
- Modify: `app/test/a11y/ux_guidelines_test.dart` (skip lists only)

**Interfaces:**
- Consumes: Task 1 token values.
- Produces (in `ux_known_issues.dart`, used by Task 2's and Task 3's skip lists): `UxKnownIssues.textContrastArtefact` (String, value `'https://github.com/Maortz/allergy-detector/issues/453'`), `const UxSkip uxContrastArtefact`, `uxContrastArtefactLight`, `uxContrastArtefactDark`, `uxContrastOverflowDark`. The old `UxKnownIssues.textContrast`, `uxContrast`, `uxContrastLight`, `uxContrastDark` stay until Task 3 removes them.

- [ ] **Step 1: Add the new constants to `app/test/a11y/ux_known_issues.dart`**

Inside `UxKnownIssues`, directly after `textContrast`, add:

```dart
  /// Text-contrast failures triaged in #453 as measurement artefacts, not
  /// WCAG failures. `textContrastGuideline` samples the screenshot inside the
  /// text's paint box inflated by 4 px and compares the most frequent light
  /// and dark colours, so it misreads text whose box also catches an adjacent
  /// surface (image placeholder, tight chip edge), text over a photo or
  /// gradient, and thin 12 px glyphs that have more anti-aliased than solid
  /// pixels. The real token pairs behind every artefact are asserted in
  /// `test/unit/theme/app_colors_contrast_test.dart`.
  static const String textContrastArtefact =
      'https://github.com/Maortz/allergy-detector/issues/453';
```

After the existing `uxContrastDark` constant, add (formatted like the existing multi-line `UxSkip` constants):

- `const UxSkip uxContrastArtefact = UxSkip(UxCheck.contrast, UxKnownIssues.textContrastArtefact);`
- `const UxSkip uxContrastArtefactLight` — same plus `theme: UxTheme.light`
- `const UxSkip uxContrastArtefactDark` — same plus `theme: UxTheme.dark`
- with this doc comment:

```dart
/// The #455 RenderFlex overflow paints Flutter's debug overflow stripes over
/// text on admin-trusted-brands, and the dark-theme contrast check samples
/// them. Delete together with that screen's [uxNarrow320] skip.
const UxSkip uxContrastOverflowDark = UxSkip(
  UxCheck.contrast,
  UxKnownIssues.narrowOverflow,
  theme: UxTheme.dark,
);
```

- [ ] **Step 2: Edit the skip lists in `app/test/a11y/ux_guidelines_test.dart`** (each `UxScreen` named below; change only its `skips:` line)

| Screen | Old `skips:` | New `skips:` |
|---|---|---|
| `home-dashboard` | `[uxContrastLight, uxTextScale200]` | `[uxTextScale200]` |
| `search-scan` | `[uxContrast]` | `[uxContrastArtefact]` |
| `product-details-safe` | `[uxContrast, uxTextScale200]` | `[uxContrastArtefact, uxTextScale200]` |
| `product-details-caution` | `[uxContrast, uxTextScale200]` | `[uxContrastArtefact, uxTextScale200]` |
| `product-details-avoid` | `[uxContrast, uxTextScale200, uxChevrons]` | `[uxTextScale200, uxChevrons]` |
| `add-product-step-1-barcode` | `[uxContrast, uxTextScale200, uxChevrons]` | `[uxContrastArtefactLight, uxTextScale200, uxChevrons]` |
| `community-hub` | `[uxContrastDark]` | `[uxContrastArtefactDark]` |
| `community-review` | `[uxContrastLight]` | `[uxContrastArtefactLight]` |
| `review-next-item` | `[uxContrastLight, uxTextScale200, uxChevrons]` | `[uxTextScale200, uxChevrons]` |
| `nav-drawer-admin` | `[uxContrastLight, uxChevrons]` | `[uxChevrons]` |
| `admin-trusted-brands` | `[uxContrast, uxTextScale130, uxTextScale200, uxNarrow320]` | `[uxContrastOverflowDark, uxTextScale130, uxTextScale200, uxNarrow320]` (one item per line, trailing comma) |
| `dialog-d1-wizard-exit`, `dialog-d2-logout`, `dialog-d3-brand-delete` | `[uxContrast]` | delete the `skips:` line |

Leave `add-product-success`, `report-success`, `nav-drawer-user`, `profile-edit`, `admin-brand-form`, `active-discussion` untouched (Task 3).

- [ ] **Step 3: Run the contrast checks to verify the un-skipped screens pass**

Run: `flutter test test/a11y/ux_guidelines_test.dart --plain-name "text contrast meets WCAG AA"`
Expected: `All tests passed!` (skipped tests listed with their issue URLs; zero failures). If any un-skipped screen fails, re-check Task 1 values — do not re-add a skip.

- [ ] **Step 4: Commit**

```bash
git -C <repo-root> add app/test/a11y/ux_known_issues.dart app/test/a11y/ux_guidelines_test.dart
git -C <repo-root> commit -m "test(a11y): enforce contrast on token-fixed screens, document artefact skips (#453)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Fix wrong token pairings in widgets and un-skip their screens

**Files:**
- Modify: `app/test/a11y/ux_guidelines_test.dart`, `app/test/a11y/ux_known_issues.dart`
- Modify: `app/lib/screens/add_product_success_screen.dart` (`_buildStatusBadgePair`, ~line 119–141)
- Modify: `app/lib/screens/feedback_success_screen.dart` (`_buildBadgePair` ~line 151, `_buildFooter` ~line 211–242)
- Modify: `app/lib/screens/drawer_user_screen.dart` (`_buildVersion`, ~line 235–245)
- Modify: `app/lib/widgets/profile_edit_sheet.dart` (avatar initial `Text`, ~line 169–170)
- Modify: `app/lib/widgets/admin_brand_form_sheet.dart` (`_initialLetter`, ~line 159)
- Modify: `app/lib/screens/active_discussion_screen.dart` (badge `Icon` + `Text`, ~line 43–53)

**Interfaces:**
- Consumes: Task 2 constants; Task 1 `outline` value (version text relies on it).
- Produces: no new symbols. Removes `UxKnownIssues.textContrast`, `uxContrast`, `uxContrastLight`, `uxContrastDark`.

- [ ] **Step 1: Un-skip the remaining screens (failing test)** in `app/test/a11y/ux_guidelines_test.dart`

| Screen | Old `skips:` | New `skips:` |
|---|---|---|
| `add-product-success` | `[uxContrastLight, uxTextScale200]` | `[uxTextScale200]` |
| `report-success` | `[uxContrast, uxTextScale200]` | `[uxTextScale200]` |
| `nav-drawer-user` | `[uxContrast, uxChevrons]` | `[uxChevrons]` |
| `admin-brand-form` | `[uxContrast, uxTextScale200]` | `[uxTextScale200]` |
| `profile-edit`, `active-discussion` | `[uxContrastDark]` | delete the `skips:` line |

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/a11y/ux_guidelines_test.dart --plain-name "text contrast meets WCAG AA"`
Expected: FAIL — 7 failures: add-product-success [light] ("סטטוס בדיקה" 1.44), report-success [light] and [dark], nav-drawer-user [light] ("1.0.0" 2.54; "התנתקות" now passes), admin-brand-form [dark] ("?" 1.32), profile-edit [dark] ("?" 1.32), active-discussion [dark] ("דיון פעיל" 1.32).

- [ ] **Step 3: Fix the widgets** (theme tokens only)

- `add_product_success_screen.dart` `_buildStatusBadgePair`: add `final appColors = context.colors;`; badge "סטטוס בדיקה": `background: appColors.primaryTint`, `border: appColors.primaryTintBorder`, keep `foreground: colorScheme.primary` (spec add-product-success §4.5 Badge B).
- `feedback_success_screen.dart` `_buildBadgePair`: badge "קהילה בטוחה" `labelColor: colorScheme.primary` (was `onPrimaryContainer`).
- `feedback_success_screen.dart` `_buildFooter`: return a plain `Column`; line 1 `'תודה על תרומתך לבטיחות המזון בישראל'` styled `AppTypography.labelSm.copyWith(color: colorScheme.onSurfaceVariant)` with no `Opacity`; then `SizedBox(height: AppSpacing.xs)`; then `Opacity(opacity: 0.6, child: Row(...))` wrapping only the icon + brand row, whose `'בדיקת אלרגנים'` text uses `AppTypography.h3.copyWith(color: colorScheme.primary)` (was `primaryContainer`). Keep the existing "Spec §4.6: this footer line is 'בדיקת אלרגנים'…" comment above that `Text`, and add one line above the `Opacity`: `// Decorative 60% fade (spec §4.6) on the large brand row only — the 12 pt line must stay ≥ 4.5:1 (#453).`
- `drawer_user_screen.dart` `_buildVersion`: `color: Theme.of(context).colorScheme.outline` (was `context.colors.iconMuted`, a decorative-icon token).
- `profile_edit_sheet.dart` avatar initial and `admin_brand_form_sheet.dart` `_initialLetter`: `color: cs.onPrimaryFixed` (was `cs.primary`; `primaryFixed` is constant across themes, so its text must be `onPrimaryFixed` — same as the admin drawer avatar).
- `active_discussion_screen.dart` badge: `Icon` color and `Text` color → `colorScheme.onPrimaryFixed`.

- [ ] **Step 4: Remove the now-unused #453 constants** from `app/test/a11y/ux_known_issues.dart`: delete `UxKnownIssues.textContrast` (and its doc comment) and the `uxContrast`, `uxContrastLight`, `uxContrastDark` constants.

- [ ] **Step 5: Run to verify they pass**

Run: `flutter test test/a11y/ux_guidelines_test.dart --plain-name "text contrast meets WCAG AA"`
Expected: `All tests passed!` — the only skipped contrast tests are search-scan (light+dark), product-details-safe (light+dark), product-details-caution (light+dark), add-product-step-1-barcode [light], community-hub [dark], community-review [light] (all `issues/453`) and admin-trusted-brands [dark] (`issues/455`).
Run: `flutter test test/widgets/screens`
Expected: all pass.

- [ ] **Step 6: Commit**

```bash
git -C <repo-root> add app/lib/screens/add_product_success_screen.dart app/lib/screens/feedback_success_screen.dart app/lib/screens/drawer_user_screen.dart app/lib/widgets/profile_edit_sheet.dart app/lib/widgets/admin_brand_form_sheet.dart app/lib/screens/active_discussion_screen.dart app/test/a11y/ux_guidelines_test.dart app/test/a11y/ux_known_issues.dart
git -C <repo-root> commit -m "fix(ui): pair text with matching on-roles so badges and footers reach WCAG AA (#453)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4 (A6): Record the token changes in the design specs

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/_design-decisions.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md` (line ~441)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`

- [ ] **Step 1: Add `## DD-19 · WCAG AA contrast token adjustments`** to `_design-decisions.md`, after DD-17's `- **Date:**` line and before the `---` that precedes "Cross-screen recurring artifacts". Use DD-17's bullet format: **Element** (text-colour tokens), **Conflict** (issue #453: the UX guideline suite measured text below WCAG AA 4.5:1 / 3:1 on 20 screens), **CHOSEN** (the "Token changes" table from this plan, columns Token · Theme · Old · New · Ratio, plus one bullet listing the widget token-reference fixes), **Rationale** (smallest change that reaches AA; brand primary `#00478D` unchanged; dark `avoid` kept because it doubles as a text colour; DD-19 overrides any `#727783` (`outline`) value written in a per-screen spec — read `#6B707B`; spec'd `#9CA3AF` drawer version text (nav-drawer-user DU10) is superseded by `outline`; report-success §4.6 60% footer fade now applies to the brand row only), **Date:** 2026-12-08.
- [ ] **Step 2: Glossary** — in `_components-glossary.md` line ~441, change `` `outline` `#727783` `` to `` `outline` `#6B707B` (DD-19) ``.
- [ ] **Step 3: index.md** — replace both occurrences of `DD-1..DD-17` with `DD-1..DD-19`; in "Status summary" add a bullet: `- **Contrast (WCAG AA):** #453 — light \`safeText\`, \`avoidText\`, \`chipDetectedFg\`, \`onDestructiveSubtle\`, \`outline\` and dark \`onAvoid\`, \`avoidText\`, \`iconMuted\` raised to AA (DD-19); remaining contrast skips are triaged measurement artefacts (\`UxKnownIssues.textContrastArtefact\`) or the #455 overflow.`
- [ ] **Step 4: Commit**

```bash
git -C <repo-root> add docs/superpowers/specs/2026-05-19-stitch-screens/_design-decisions.md docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo-root> commit -m "docs(spec): DD-19 WCAG AA contrast token adjustments (#453)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 5: Full verification

- [ ] **Step 1:** Run (from `app/`): `flutter pub get` — Expected: `Got dependencies!` (or "no changes").
- [ ] **Step 2:** Run: `flutter analyze lib test` — Expected: `No issues found!`
- [ ] **Step 3:** Run: `flutter test` — Expected: ends with `All other tests passed!` / `All tests passed!`, zero failures (planning trial: `+1558 ~85`). Record the pass/skip counts for the PR body.
- [ ] **Step 4:** Run: `git -C <repo-root> status --short` — Expected: clean (only the pre-existing untracked `.claude/jobs/` may show; never stage it).

---

### Task 6 (A7): Drift check

- [ ] **Step 1:** `git -C <repo-root> fetch origin`
- [ ] **Step 2:** `git -C <repo-root> log origin/master..HEAD --oneline` — Expected: exactly the plan commit (`docs(plan): issue #453 contrast tokens`) plus the Task 1–4 commits. If any commit you did not create appears, **STOP**: do not push; report `STOPPED foreign commits on branch`.

---

### Task 7 (A8): Push and open the PR

- [ ] **Step 1:** `git -C <repo-root> push -u origin agent/issue-453-contrast-tokens`
- [ ] **Step 2:** Write the PR body with the Write tool to a scratch file outside the repo (e.g. the session scratchpad), then run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-453-contrast-tokens --title "[a11y] Raise text tokens to WCAG AA contrast (#453)" --body-file <scratch-file>`. Body content, in this order:
  1. `Closes #453`
  2. `## Summary` — 3 bullets: token changes; widget token-reference fixes; artefact skips documented + new token-pair guard test.
  3. `## Triage` — the full triage table from this plan.
  4. `## Token changes (old → new, screens affected)` — the "Token changes" table from this plan, followed by the widget token-reference fix list.
  5. `## Remaining contrast skips` — the 10 artefact theme-checks with one-line causes; note admin-trusted-brands [dark] now points at #455 and should be removed with #455's overflow fix; note the search-scan camera-disabled placeholder collapses to 0×0 (E2E-only, not reachable in production) as a possible follow-up.
  6. `## Verification` — `flutter analyze lib test`: No issues found; `flutter test`: the counts from Task 5; `app_colors_contrast_test.dart` was RED (11 failures) before the token change.
  7. `## Notes for reviewers` — (a) open PR #451 (golden infra, #436) pilot screens use changed tokens and need their goldens regenerated after either PR merges: home-dashboard (light: `safeText`, `outline`), onboarding (light: `outline` via `AllergenCard` icons), product-details safe/caution/avoid (light: `safeText`, `chipDetectedFg`, `outline`; dark avoid: `onAvoid` banner), community-review (light: `outline` captions); (b) expect small textual conflicts in `app/test/a11y/ux_guidelines_test.dart` skip lists with #459 (chevrons, #452), and the #454 / #455 branches — keep the other branch's skip changes and this PR's contrast changes; (c) design call to confirm: dark avoid banner now uses dark ink (`#0C0F11`) on `#EF4444`.
  8. Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **Step 3:** Record the PR URL printed by `gh pr create`.

---

### Task 8 (A9): Hand back the issue

- [ ] **Step 1:** `gh issue comment 453 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: triage table (real failures vs measurement artefacts) and the old → new token table with affected screens are in the PR description for review."`
- [ ] **Step 2:** `gh issue comment 455 --repo Maortz/allergy-detector --body "FYI from #453 (<PR URL>): admin-trusted-brands' dark contrast check is now skipped as uxContrastOverflowDark, linked to this issue — the overflow paints debug stripes over its text. Delete that skip together with the screen's uxNarrow320 skip when fixing the overflow."`
- [ ] **Step 3:** `gh issue edit 453 --repo Maortz/allergy-detector --remove-label agent-in-progress`
