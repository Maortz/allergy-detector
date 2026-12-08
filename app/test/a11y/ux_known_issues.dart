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
      'https://github.com/Maortz/allergy-detector/issues/452';

  /// Text below WCAG AA contrast (4.5:1 normal, 3:1 large).
  static const String textContrast =
      'https://github.com/Maortz/allergy-detector/issues/453';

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

  /// RenderFlex overflow at 1.3x / 2.0x text scale on a 360 dp phone.
  static const String largeTextOverflow =
      'https://github.com/Maortz/allergy-detector/issues/454';

  /// RenderFlex overflow on a 320 dp wide phone.
  static const String narrowOverflow =
      'https://github.com/Maortz/allergy-detector/issues/455';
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

const UxSkip uxContrastArtefact = UxSkip(
  UxCheck.contrast,
  UxKnownIssues.textContrastArtefact,
);

const UxSkip uxContrastArtefactLight = UxSkip(
  UxCheck.contrast,
  UxKnownIssues.textContrastArtefact,
  theme: UxTheme.light,
);

const UxSkip uxContrastArtefactDark = UxSkip(
  UxCheck.contrast,
  UxKnownIssues.textContrastArtefact,
  theme: UxTheme.dark,
);

/// The #455 RenderFlex overflow paints Flutter's debug overflow stripes over
/// text on admin-trusted-brands, and the dark-theme contrast check samples
/// them. Delete together with that screen's [uxNarrow320] skip.
const UxSkip uxContrastOverflowDark = UxSkip(
  UxCheck.contrast,
  UxKnownIssues.narrowOverflow,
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
