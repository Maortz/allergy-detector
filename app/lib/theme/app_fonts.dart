/// Bundled font configuration (issue #429).
///
/// Public Sans and Inter (the Clinical Clarity RTL type faces used by
/// `AppTypography`) contain no Hebrew glyphs, so every style chains to
/// [hebrewFamily] through `fontFamilyFallback`. The Hebrew family is declared
/// under the pubspec `fonts:` section and ships in the app bundle.
abstract final class AppFonts {
  /// Family name of the bundled Noto Sans Hebrew fallback (pubspec `fonts:`).
  static const String hebrewFamily = 'NotoSansHebrew';

  /// `fontFamilyFallback` applied to every text style and both themes.
  static const List<String> fallback = <String>[hebrewFamily];

  /// The bundled Noto Sans Hebrew files, one per weight (400/500/600/700).
  static const List<String> hebrewFontAssets = <String>[
    'assets/fonts/noto_sans_hebrew/NotoSansHebrew-Regular.ttf',
    'assets/fonts/noto_sans_hebrew/NotoSansHebrew-Medium.ttf',
    'assets/fonts/noto_sans_hebrew/NotoSansHebrew-SemiBold.ttf',
    'assets/fonts/noto_sans_hebrew/NotoSansHebrew-Bold.ttf',
  ];
}
