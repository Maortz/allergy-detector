import 'dart:io';

import 'package:app/services/scan_history_service.dart';
import 'package:app/utils/validators.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/fixtures/e2e_fixture_data.dart';
import '../../integration_test/support/harness/e2e_shot.dart';
import '../../integration_test/support/suite_a/suite_a_shots.dart';
import '../../integration_test/support/suite_d/suite_d_data.dart';
import '../../integration_test/support/suite_d/suite_d_shots.dart';

void main() {
  group('Suite D shots', () {
    final ids = [for (final s in SuiteDShots.all) s.id];

    test('ids match the #439 pattern and are unique', () {
      for (final id in ids) {
        expect(E2eShot.idPattern.hasMatch(id), isTrue, reason: id);
      }
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('ids never reuse a Suite A id', () {
      final a = {for (final s in SuiteAShots.all) s.id};
      expect(ids.where(a.contains), isEmpty);
    });

    test('every Suite D case has at least one shot', () {
      expect(SuiteDShots.all.map((s) => s.caseId).toSet(), {
        'FAV-01', 'FAV-02', 'HIS-01', 'HIS-02', 'SAV-01', //
        'FDB-01', 'FDB-02', 'FDB-03', 'FDB-04', 'AIF-01', //
        'CNT-01', 'CNT-02', 'CON-01',
      });
    });

    test('every screen slug exists in the spec tracker', () {
      final index = File(
        '../docs/superpowers/specs/2026-05-19-stitch-screens/index.md',
      ).readAsStringSync();
      for (final shot in SuiteDShots.all) {
        expect(index, contains('`${shot.screen}`'), reason: shot.id);
      }
    });
  });

  group('Suite D data', () {
    test('synthetic history never collides with fixtures', () {
      final ids = {for (final p in E2eProducts.all) p.id};
      final names = {for (final p in E2eProducts.all) p.nameHe};
      final synthetic = [
        for (var n = 1; n <= SuiteDData.historySyntheticCount; n++) n,
      ];
      expect(synthetic.map(SuiteDData.historySyntheticId).toSet(),
          hasLength(synthetic.length));
      for (final n in synthetic) {
        expect(ids, isNot(contains(SuiteDData.historySyntheticId(n))));
        expect(names, isNot(contains(SuiteDData.historySyntheticName(n))));
      }
    });

    test('HIS-02 seeds plus three scans exceed the history cap', () {
      expect(SuiteDData.historySyntheticCount + 3,
          greaterThan(ScanHistoryService.maxEntries));
      expect(SuiteDData.historySyntheticCount,
          lessThan(ScanHistoryService.maxEntries));
    });

    test('contact e-mails are valid / invalid for the app validator', () {
      expect(Validators.isValidEmail(SuiteDData.contactEmail), isTrue);
      expect(Validators.isValidEmail(SuiteDData.contactBadEmail), isFalse);
    });
  });
}
