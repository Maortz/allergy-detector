// Guards the E2E file layout (#432): `flutter drive`'s web build roots its
// file system at integration_test/, so nothing there may reach outside it
// with a relative URI (see docs/testing/e2e-suites.md).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/harness/e2e_shot.dart';
import '../../integration_test/support/suite_a/suite_a_shots.dart';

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

  group('Suite A shots', () {
    final ids = [for (final s in SuiteAShots.all) s.id];

    test('ids match the #439 pattern and are unique', () {
      for (final id in ids) {
        expect(E2eShot.idPattern.hasMatch(id), isTrue, reason: id);
      }
      expect(ids.toSet().length, ids.length);
    });

    test('every Suite A case has at least one shot', () {
      expect(SuiteAShots.all.map((s) => s.caseId).toSet(), {
        'ONB-01', 'ONB-02', 'ONB-03', 'ONB-04', 'ONB-05', 'ONB-06', 'ONB-07', //
        'PRF-01', 'PRF-02', //
        'SET-01', 'SET-02', 'SET-03', 'SET-04', 'SET-05', //
        'NAV-01', 'NAV-02',
      });
    });

    test('every screen slug exists in the spec tracker', () {
      final index = File(
        '../docs/superpowers/specs/2026-05-19-stitch-screens/index.md',
      ).readAsStringSync();
      for (final shot in SuiteAShots.all) {
        expect(index, contains('`${shot.screen}`'), reason: shot.id);
      }
    });
  });
}
