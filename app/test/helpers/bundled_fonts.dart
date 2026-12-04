import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:app/theme/app_fonts.dart';
import 'package:app/theme/app_typography.dart';

/// Preloads every bundled font into the test engine (issue #429).
///
/// - `flutter test` does not load pubspec `fonts:` families on its own;
///   without this, text renders in the box-glyph "FlutterTest" font.
/// - google_fonts loads each variant lazily, on first use of a style.
/// - Loading everything up front, outside any fake-async zone, makes text
///   metrics deterministic from the first frame of every test.
///
/// Runtime fetching is disabled, so a token whose variant is not bundled
/// makes [GoogleFonts.pendingFonts] throw here, in every test file.
Future<void> loadBundledFonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  // Touching every style starts each google_fonts variant load from the bundle.
  AppTypography.all;
  await GoogleFonts.pendingFonts();

  final loader = FontLoader(AppFonts.hebrewFamily);
  for (final asset in AppFonts.hebrewFontAssets) {
    loader.addFont(rootBundle.load(asset));
  }
  await loader.load();
}
