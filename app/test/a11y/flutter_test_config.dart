import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../helpers/bundled_fonts.dart';

/// UX-guideline bootstrap (issue #438). Replaces `test/flutter_test_config.dart`
/// for files under `test/a11y/` (flutter test uses the nearest config only):
/// loads the bundled text fonts (#429) plus every font family in the test
/// bundle's FontManifest.json, notably `MaterialIcons`, so the contrast
/// guideline samples real glyphs instead of placeholder boxes.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  await loadBundledFonts();
  await _loadManifestFonts();
  await testMain();
}

Future<void> _loadManifestFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json'))
          as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(entry['family'] as String);
    for (final font
        in (entry['fonts'] as List<dynamic>).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}
