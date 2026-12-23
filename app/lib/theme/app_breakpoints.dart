/// Shared responsive breakpoints for the Community flow (#324, #392, #410).
///
/// The breakpoint value belongs to the wider bucket (Material 3 convention):
/// a width of exactly [twoColumn] renders the two-column layout.
///
/// Callers must pass the full body width (e.g. the `LayoutBuilder` constraints
/// of the scaffold body), not the padded content width, so every screen flips
/// at the same viewport width.
class AppBreakpoints {
  AppBreakpoints._();

  /// Minimum width (logical px) at which two-column layouts are used.
  static const double twoColumn = 600;

  /// Whether [width] (full body width) should use the two-column layout.
  static bool isTwoColumn(double width) => width >= twoColumn;

  /// Widest the app's content column grows on web (#600). On a wider browser
  /// window the whole app renders as a centred column of this width;
  /// narrower windows, and native wide windows (tablets, foldables), are
  /// unchanged. 840 dp is
  /// the Material 3 "expanded" window-class boundary: wide enough for the
  /// two-column Community layouts ([twoColumn]), narrow enough that cards and
  /// the bottom nav keep mobile proportions. See the `content-width` entry in
  /// the spec glossary.
  static const double maxContentWidth = 840;
}
