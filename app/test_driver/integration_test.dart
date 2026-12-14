// Host-side driver for `flutter drive` runs of app/integration_test/*.
//
// Writes every screenshot taken with `binding.takeScreenshot(name)` to
// `$E2E_SCREENSHOT_DIR/<name>.png`, defaulting to `build/e2e_screenshots/`
// relative to the app/ directory that `flutter drive` runs from. `build/` is
// gitignored, so screenshots are never committed. The one-command runner
// (scripts/e2e/run.sh, issue #431) sets E2E_SCREENSHOT_DIR per platform
// (build/e2e/<ts>/<platform>/screens/, where the #439 checkpoints land; see
// docs/testing/e2e-screenshots.md) and FLUTTER_TEST_OUTPUTS_DIR per suite;
// the latter is where `flutter_driver`'s `testOutputsDirectory` puts
// `integration_response_data.json`, which is also written when a test fails.
// See docs/testing/e2e-framework-decision.md and docs/testing/e2e-runner.md.
import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  final screenshotDir =
      Platform.environment['E2E_SCREENSHOT_DIR'] ?? 'build/e2e_screenshots';
  await integrationDriver(
    onScreenshot:
        (String name, List<int> bytes, [Map<String, Object?>? args]) async {
          final file = File('$screenshotDir/$name.png');
          await file.create(recursive: true);
          await file.writeAsBytes(bytes);
          stdout.writeln('E2E screenshot written: ${file.absolute.path}');
          return true;
        },
    writeResponseOnFailure: true,
  );
}
