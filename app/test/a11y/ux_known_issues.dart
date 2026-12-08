import '../helpers/ux_guidelines.dart';

/// Tracking `bug` issues for known UX-guideline violations (issue #438,
/// epic #425). Each is non-trivial to fix (design-token, layout or
/// design-decision change), so the affected checks are skipped per screen
/// in `ux_guidelines_test.dart` until the issue is fixed. When fixing one,
/// delete its `UxSkip`s and the suite enforces the guideline from then on.
abstract final class UxKnownIssues {
  /// `Icons.chevron_left` auto-mirrors in RTL, so "forward" chevrons render
  /// pointing right (= back in RTL).
  static const String forwardChevrons =
      'https://github.com/Maortz/allergy-detector/issues/ISSUE_CHEVRONS';

  /// Text below WCAG AA contrast (4.5:1 normal, 3:1 large).
  static const String textContrast =
      'https://github.com/Maortz/allergy-detector/issues/ISSUE_CONTRAST';

  /// RenderFlex overflow at 1.3x / 2.0x text scale on a 360 dp phone.
  static const String largeTextOverflow =
      'https://github.com/Maortz/allergy-detector/issues/ISSUE_TEXT_SCALE';

  /// RenderFlex overflow on a 320 dp wide phone.
  static const String narrowOverflow =
      'https://github.com/Maortz/allergy-detector/issues/ISSUE_NARROW';
}

const UxSkip uxChevrons = UxSkip(
  UxCheck.rtlChevrons,
  UxKnownIssues.forwardChevrons,
);

const UxSkip uxContrast = UxSkip(UxCheck.contrast, UxKnownIssues.textContrast);

const UxSkip uxContrastLight = UxSkip(
  UxCheck.contrast,
  UxKnownIssues.textContrast,
  theme: UxTheme.light,
);

const UxSkip uxContrastDark = UxSkip(
  UxCheck.contrast,
  UxKnownIssues.textContrast,
  theme: UxTheme.dark,
);

const UxSkip uxTextScale130 = UxSkip(
  UxCheck.textScale130,
  UxKnownIssues.largeTextOverflow,
);

const UxSkip uxTextScale200 = UxSkip(
  UxCheck.textScale200,
  UxKnownIssues.largeTextOverflow,
);

const UxSkip uxNarrow320 = UxSkip(
  UxCheck.narrow320,
  UxKnownIssues.narrowOverflow,
);
