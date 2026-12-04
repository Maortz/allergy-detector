import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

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

  /// SIL OFL 1.1 license text of each bundled family, keyed by family name.
  static const Map<String, String> licenseAssets = <String, String>{
    'Public Sans': 'assets/fonts/google_fonts/PublicSans-OFL.txt',
    'Inter': 'assets/fonts/google_fonts/Inter-OFL.txt',
    'Noto Sans Hebrew': 'assets/fonts/noto_sans_hebrew/OFL.txt',
  };

  /// Call once at startup, before the first frame: turns off google_fonts
  /// network fetching (every variant is bundled) and registers the font
  /// licenses with [LicenseRegistry].
  static void configure() {
    GoogleFonts.config.allowRuntimeFetching = false;
    LicenseRegistry.addLicense(_fontLicenses);
  }

  static Stream<LicenseEntry> _fontLicenses() async* {
    for (final MapEntry(key: package, value: asset) in licenseAssets.entries) {
      yield LicenseEntryWithLineBreaks(
        <String>[package],
        await rootBundle.loadString(asset),
      );
    }
  }
}
