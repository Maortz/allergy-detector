import 'dart:io';

import 'package:app/utils/gtin.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/fixtures/e2e_fixture_data.dart';
import '../../integration_test/support/harness/e2e_shot.dart';
import '../../integration_test/support/suite_c/suite_c_data.dart';
import '../../integration_test/support/suite_c/suite_c_shots.dart';
import '../../tool/e2e_seed/seed_plan.dart' as seed;

void main() {
  group('Suite C shots', () {
    final ids = [for (final s in SuiteCShots.all) s.id];

    test('ids match the #439 pattern and are unique', () {
      for (final id in ids) {
        expect(E2eShot.idPattern.hasMatch(id), isTrue, reason: id);
      }
      expect(ids.toSet().length, ids.length);
    });

    test('every Suite C case has at least one shot', () {
      expect(SuiteCShots.all.map((s) => s.caseId).toSet(), {
        'ADD-01', 'ADD-02', 'ADD-03', 'ADD-04', 'ADD-05', 'ADD-06', //
        'CMR-01', 'CMR-02', 'CMR-03', 'CMR-04', 'CMR-05', 'CMR-06', //
        'MYR-01', //
        'ADM-01', 'ADM-02', 'ADM-03', 'ADM-04',
      });
    });

    test('every screen slug exists in the spec tracker', () {
      final index = File('../docs/superpowers/specs/2026-05-19-stitch-screens/index.md')
          .readAsStringSync();
      for (final shot in SuiteCShots.all) {
        expect(index, contains('`${shot.screen}`'), reason: shot.id);
      }
    });
  });

  group('Suite C data', () {
    test('barcodes are 13 digits inside the reserved prefix, unique, and never a fixture', () {
      final fixture = {for (final p in E2eProducts.all) p.barcode, E2eBarcodes.unknown};
      expect(SuiteCData.barcodePrefix, startsWith(E2eBarcodes.reservedPrefix));
      expect(SuiteCData.barcodes.toSet(), hasLength(SuiteCData.barcodes.length));
      for (final b in SuiteCData.barcodes) {
        expect(b, matches(RegExp(r'^\d{13}$')));
        expect(b, startsWith(SuiteCData.barcodePrefix));
        expect(fixture, isNot(contains(b)));
        expect(Gtin.problemForAdding(b), isNull, reason: b);
        expect(Gtin.canonical(b), b);
      }
      for (final b in fixture) {
        expect(b, isNot(startsWith(SuiteCData.barcodePrefix)), reason: 'restore would delete $b');
      }
    });

    test('ADD-02 types add02Barcode with non-digits mixed in (#729)', () {
      const typed = SuiteCData.add02TypedBarcode;
      expect(RegExp(r'\D').hasMatch(typed), isTrue,
          reason: 'ADD-02 checks that the barcode field drops non-digits');
      expect(typed.replaceAll(RegExp(r'\D'), ''), SuiteCData.add02Barcode);
    });

    test('no fixture brand starts with the Suite C brand prefix', () {
      for (final b in E2eBrands.all) {
        expect(b.nameHe, isNot(startsWith(SuiteCData.brandPrefix)));
      }
    });

    test('verified + unverified ids cover every fixture product exactly once', () {
      final all = {...SuiteCData.verifiedProductIds, ...SuiteCData.unverifiedProductIds};
      expect(all, containsAll(E2eProducts.all.map((p) => p.id)));
      expect(SuiteCData.verifiedProductIds.toSet().intersection(SuiteCData.unverifiedProductIds.toSet()), isEmpty);
    });

    test('pendingReviewRow matches the seed plan for every fixture review', () {
      for (final r in E2ePendingReviews.all) {
        expect(SuiteCData.pendingReviewRow(r), seed.pendingReviewRow(r), reason: r.key);
      }
    });
  });
}
