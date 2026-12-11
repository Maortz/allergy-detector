// Shared helpers for the E2E UX report tests (#439). Not a test file.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_report/png.dart';

/// The real Stitch screen ID of `onboarding-allergen-selection`.
const String onboardingScreenId = '565153749ead4760b7cb331cf3ae28a9';

/// A one-row spec tracker (`index.md`) for the onboarding screen.
const String trackerSample = '''
| # | Stitch title | Slug | Dart file | Stitch | Spec | Code | V-Spec | V-Art | Screen ID |
|---|---|---|---|---|---|---|---|---|---|
| 16 | Onboarding | `onboarding-allergen-selection` | `onboarding_screen.dart` | ✓ | ✓ | ✓ | ✓ | ⚠ | `565153749ead4760b7cb331cf3ae28a9` |
''';

/// A fresh system temp directory, deleted when the test ends.
Directory tempDir() {
  final dir = Directory.systemTemp.createTempSync('e2e_report_test_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return dir;
}

/// A [w]×[h] PNG filled with [rgba]; the pixels at [redPixels] indexes are
/// painted `[255, 0, 0, 255]`.
Uint8List solidPng(
  int w,
  int h,
  List<int> rgba, {
  List<int> redPixels = const [],
}) {
  final pixels = Uint8List(w * h * 4);
  for (var p = 0; p < w * h; p++) {
    pixels.setRange(p * 4, p * 4 + 4, rgba);
  }
  for (final p in redPixels) {
    pixels.setRange(p * 4, p * 4 + 4, const [255, 0, 0, 255]);
  }
  return encodePng(RgbaImage(w, h, pixels));
}

/// Writes [bytes] to `<root>/<platform>/screens/<id>.png`.
File writeShot(Directory root, String platform, String id, List<int> bytes) {
  final file = File('${root.path}/$platform/screens/$id.png');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes);
  return file;
}

/// Writes [trackerSample] as the spec tracker under [repo], plus the
/// onboarding spec file next to it. Returns the `index.md` file.
File writeTracker(Directory repo) {
  final dir = Directory(
    '${repo.path}/docs/superpowers/specs/2026-05-19-stitch-screens',
  )..createSync(recursive: true);
  File('${dir.path}/onboarding-allergen-selection.md')
      .writeAsStringSync('# onboarding-allergen-selection\n');
  return File('${dir.path}/index.md')..writeAsStringSync(trackerSample);
}
