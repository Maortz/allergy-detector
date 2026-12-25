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
      'uncheckedText on uncheckedBackground (unchecked status pill, #640)',
      text: (cs, c) => c.uncheckedText,
      background: (cs, c) => c.uncheckedBackground,
    ),
    _TokenPair(
      'uncheckedText on surface (product-details unchecked note, #640)',
      text: (cs, c) => c.uncheckedText,
      background: (cs, c) => cs.surface,
    ),
    _TokenPair(
      'uncheckedText on surfaceContainerLow (product card row text, #640)',
      text: (cs, c) => c.uncheckedText,
      background: (cs, c) => cs.surfaceContainerLow,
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
      'outline on surfaceContainerLow (community-review contributor note, '
      '"may contain" tile label)',
      text: (cs, c) => cs.outline,
      background: (cs, c) => cs.surfaceContainerLow,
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
      'uncheckedText on uncheckedBackground (unchecked status pill, #640)',
      text: (cs, c) => c.uncheckedText,
      background: (cs, c) => c.uncheckedBackground,
    ),
    _TokenPair(
      'uncheckedText on surface (product-details unchecked note, #640)',
      text: (cs, c) => c.uncheckedText,
      background: (cs, c) => cs.surface,
    ),
    _TokenPair(
      'uncheckedText on surfaceContainerLow (product card row text, #640)',
      text: (cs, c) => c.uncheckedText,
      background: (cs, c) => cs.surfaceContainerLow,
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
    _TokenPair(
      'outline on surface (muted caption)',
      text: (cs, c) => cs.outline,
      background: (cs, c) => cs.surface,
    ),
    _TokenPair(
      'outline on surfaceContainerLow (muted caption on a dark card)',
      text: (cs, c) => cs.outline,
      background: (cs, c) => cs.surfaceContainerLow,
    ),
  ]);

  // DD-19: `outline` is a text colour only on surface, surfaceContainerLowest
  // and surfaceContainerLow (pinned above). On surfaceContainer and higher it
  // drops below 4.5:1 (light: 4.27 / 4.05 / 3.86), so it may appear there only
  // as a non-text graphic (borders, placeholder icons) or as the label of a
  // disabled control (review-next "בדוק עכשיו" on surfaceContainerHigh) — both
  // outside WCAG 1.4.3. Muted text on those containers uses onSurfaceVariant.
  // Non-text use must still reach 3:1 (WCAG 1.4.11) on every container:
  for (final (themeName, buildTheme) in <(String, ThemeData Function())>[
    ('light', buildAppTheme),
    ('dark', buildDarkAppTheme),
  ]) {
    _expectPairs(
      '$themeName theme outline non-text contrast (WCAG 1.4.11)',
      buildTheme,
      _wcagNonText,
      <_TokenPair>[
        for (final (name, surfaceOf) in _containerSurfaces)
          _TokenPair(
            'outline on $name (border / placeholder icon)',
            text: (cs, c) => cs.outline,
            background: (cs, c) => surfaceOf(cs),
          ),
      ],
    );
  }
}

/// Every surface role `outline` borders and icons are drawn on.
final List<(String, Color Function(ColorScheme))> _containerSurfaces = [
  ('surface', (cs) => cs.surface),
  ('surfaceContainerLowest', (cs) => cs.surfaceContainerLowest),
  ('surfaceContainerLow', (cs) => cs.surfaceContainerLow),
  ('surfaceContainer', (cs) => cs.surfaceContainer),
  ('surfaceContainerHigh', (cs) => cs.surfaceContainerHigh),
  ('surfaceContainerHighest', (cs) => cs.surfaceContainerHighest),
];

/// WCAG AA minimum contrast for normal-size text.
const double _wcagAaNormalText = 4.5;

/// WCAG AA minimum contrast for meaningful non-text graphics (1.4.11).
const double _wcagNonText = 3;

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
) =>
    _expectPairs(
      '$themeName theme text contrast (WCAG AA)',
      buildTheme,
      _wcagAaNormalText,
      pairs,
    );

void _expectPairs(
  String groupName,
  ThemeData Function() buildTheme,
  double minRatio,
  List<_TokenPair> pairs,
) {
  group(groupName, () {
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
          greaterThanOrEqualTo(minRatio),
          reason: '${pair.label}: ${ratio.toStringAsFixed(2)}:1',
        );
      });
    }
  });
}
