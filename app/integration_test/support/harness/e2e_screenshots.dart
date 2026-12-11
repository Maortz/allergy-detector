// Interim screenshot helper for Suite A (#432), until #491's `checkpoint()`
// lands. It ports that logic so the migration is mechanical: the same id
// pattern, a per-process uniqueness check and the once-per-test Android
// surface conversion.
//
// The driver (test_driver/integration_test.dart) writes each shot to
// `$E2E_SCREENSHOT_DIR/<id>.png`.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'e2e_shot.dart';

final Set<String> _taken = <String>{};
bool _surfaceConverted = false;

/// Captures [shot] as `<shot.id>.png`.
///
/// Throws a [StateError] for an id that does not match [E2eShot.idPattern] or
/// that was already taken in this process.
Future<void> takeShot(WidgetTester tester, E2eShot shot) async {
  if (!E2eShot.idPattern.hasMatch(shot.id)) {
    throw StateError('E2E screenshot id "${shot.id}" does not match '
        '${E2eShot.idPattern.pattern}');
  }
  if (!_taken.add(shot.id)) {
    throw StateError('E2E screenshot id "${shot.id}" was already taken');
  }
  final binding = IntegrationTestWidgetsFlutterBinding.instance;
  // Android renders to a SurfaceView, which must be converted to an image
  // surface once per test before takeScreenshot can capture it.
  if (!kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      !_surfaceConverted) {
    await binding.convertFlutterSurfaceToImage();
    _surfaceConverted = true;
    addTearDown(() => _surfaceConverted = false);
  }
  await tester.pump();
  await binding.takeScreenshot(shot.id);
}
