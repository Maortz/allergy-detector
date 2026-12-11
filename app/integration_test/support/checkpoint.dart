// E2E screenshot checkpoints (#439): `checkpoint(tester, E2eCheckpoints.x)`
// saves the current frame as `<id>.png`.
//
// The host driver (test_driver/integration_test.dart) writes it to
// $E2E_SCREENSHOT_DIR, which scripts/e2e/run.sh sets to
// build/e2e/<ts>/<platform>/screens/. `dart scripts/e2e-report.dart report`
// then builds the UX review report from those files. Every checkpoint must be
// registered in test_fixtures/e2e_checkpoints.dart, which maps it to its
// screen. See docs/testing/e2e-screenshots.md.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../../test_fixtures/e2e_checkpoints.dart';

/// Checkpoint ids already taken in this suite process.
final Set<String> _taken = {};

/// Whether this test already converted the Android surface to an image.
bool _surfaceConverted = false;

/// Takes the screenshot for [checkpoint].
///
/// Pumps one frame first. On Android, converts the Flutter surface to an
/// image once per test (the binding reverts it at tear-down). Never call
/// `pumpAndSettle` before a checkpoint on a screen with a perpetual animation
/// (SearchScanScreen's laser): pump in bounded steps instead.
///
/// Throws a [StateError] when [checkpoint] is not registered in
/// [E2eCheckpoints.all] or was already taken in this suite.
Future<void> checkpoint(WidgetTester tester, E2eCheckpoint checkpoint) async {
  if (!identical(E2eCheckpoints.byId(checkpoint.id), checkpoint)) {
    throw StateError(
      'checkpoint ${checkpoint.id} is not registered in E2eCheckpoints.all '
      '(test_fixtures/e2e_checkpoints.dart)',
    );
  }
  if (!_taken.add(checkpoint.id)) {
    throw StateError('checkpoint ${checkpoint.id} was already taken');
  }
  final binding = IntegrationTestWidgetsFlutterBinding.instance;
  if (!kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      !_surfaceConverted) {
    await binding.convertFlutterSurfaceToImage();
    _surfaceConverted = true;
    addTearDown(() => _surfaceConverted = false);
  }
  await tester.pump();
  await binding.takeScreenshot(checkpoint.id);
}
