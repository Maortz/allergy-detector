import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Issue #430: the E2E fakes under `lib/e2e/` must be reachable from
/// production code only through the const-guarded selector, so builds without
/// `--dart-define=E2E=true` tree-shake them away.
void main() {
  test('only app_services_selector.dart imports lib/e2e/ from production code',
      () {
    final importPattern = RegExp(
      r'''^import\s+['"]([^'"]+)['"]''',
      multiLine: true,
    );
    final offenders = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final file in files) {
      final path = file.path.replaceAll(r'\', '/');
      if (path.startsWith('lib/e2e/')) continue;
      final source = file.readAsStringSync();
      final importsE2e = importPattern
          .allMatches(source)
          .any((m) => m.group(1)!.split('/').contains('e2e'));
      if (importsE2e) offenders.add(path);
    }
    expect(offenders, ['lib/core/app_services_selector.dart']);
  });

  test('selector guards the E2E branch with the const switch', () {
    final source =
        File('lib/core/app_services_selector.dart').readAsStringSync();
    expect(source, contains('if (E2EConfig.enabled)'));
  });
}
