// Guards the E2E file layout (#432): `flutter drive`'s web build roots its
// file system at integration_test/, so nothing there may reach outside it
// with a relative URI (see docs/testing/e2e-suites.md).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _directive = RegExp(
  r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

void main() {
  test('integration_test/ never reaches outside itself by relative URI', () {
    final root = Directory('integration_test').absolute.uri;
    final offenders = <String>[];
    for (final file in Directory('integration_test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      for (final m in _directive.allMatches(file.readAsStringSync())) {
        final uri = m.group(1)!;
        if (uri.startsWith('package:') || uri.startsWith('dart:')) continue;
        final resolved = file.absolute.uri.resolve(uri);
        if (!resolved.path.startsWith(root.path)) {
          offenders.add('${file.path} -> $uri');
        }
      }
    }
    expect(offenders, isEmpty,
        reason: 'web builds cannot read these files; move them under '
            'integration_test/ (docs/testing/e2e-suites.md)');
  });

  test('test_fixtures/ only re-exports the integration_test manifest', () {
    const shims = {
      'test_fixtures/e2e_fixtures.dart':
          "export '../integration_test/support/fixtures/e2e_fixtures.dart';",
      'test_fixtures/e2e_fixture_data.dart':
          "export '../integration_test/support/fixtures/e2e_fixture_data.dart';",
    };
    for (final MapEntry(key: path, value: line) in shims.entries) {
      final code = File(path)
          .readAsLinesSync()
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty && !l.startsWith('//'))
          .toList();
      expect(code, [line], reason: path);
    }
  });
}
