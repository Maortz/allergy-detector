// Host-side driver for `flutter drive` runs of app/integration_test/*.
//
// Writes every screenshot taken with `binding.takeScreenshot(name)` to
// `build/e2e_screenshots/<name>.png`, relative to the app/ directory that
// `flutter drive` runs from. `build/` is gitignored, so screenshots are never
// committed. See docs/testing/e2e-framework-decision.md.
import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  await integrationDriver(
    onScreenshot:
        (String name, List<int> bytes, [Map<String, Object?>? args]) async {
          final file = File('build/e2e_screenshots/$name.png');
          await file.create(recursive: true);
          await file.writeAsBytes(bytes);
          stdout.writeln('E2E screenshot written: ${file.absolute.path}');
          return true;
        },
  );
}
