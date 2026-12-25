// Pins the Suite B (#433) manifest: screenshot ids, case coverage, screen
// slugs, and the search queries against the fixture seed (so a fixture rename
// cannot make the filter cases pass vacuously).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/fixtures/e2e_fixture_data.dart';
import '../../integration_test/support/harness/e2e_shot.dart';
import '../../integration_test/support/suite_b/suite_b_queries.dart';
import '../../integration_test/support/suite_b/suite_b_shots.dart';

void main() {
  group('Suite B shots', () {
    final ids = [for (final s in SuiteBShots.all) s.id];

    test('ids match the #439 pattern and are unique', () {
      for (final id in ids) {
        expect(E2eShot.idPattern.hasMatch(id), isTrue, reason: id);
      }
      expect(ids.toSet().length, ids.length);
    });

    test('every Suite B case has at least one shot', () {
      expect(SuiteBShots.all.map((s) => s.caseId).toSet(), {
        for (var i = 1; i <= 16; i++) 'SRC-${i.toString().padLeft(2, '0')}',
        'SCN-01', 'SCN-02', 'SCN-03', //
        'DET-01', 'DET-02',
      });
    });

    test('every screen slug exists in the spec tracker', () {
      final index = File(
        '../docs/superpowers/specs/2026-05-19-stitch-screens/index.md',
      ).readAsStringSync();
      for (final shot in SuiteBShots.all) {
        expect(index, contains('`${shot.screen}`'), reason: shot.id);
      }
    });
  });

  group('Suite B queries', () {
    List<String> matching(String q) =>
        [for (final p in E2eProducts.all) if (p.nameHe.contains(q)) p.key];

    test(
        'the status-mix query matches one Safe, one Caution and one Avoid '
        'fixture', () {
      expect(
        matching(SuiteBQueries.statusMix),
        unorderedEquals(
          [for (final p in SuiteBQueries.statusMixFixtures) p.key],
        ),
      );
      expect(
        {
          for (final p in SuiteBQueries.statusMixFixtures)
            p.expectedWithPeanutMilk,
        },
        {FixtureStatus.safe, FixtureStatus.caution, FixtureStatus.avoid},
      );
      expect(
        E2eBaseSeed.productNames
            .where((n) => n.contains(SuiteBQueries.statusMix)),
        ['רוגלך שוקולד'],
      );
    });

    test('the Latin query matches only the bidi fixture', () {
      expect(matching(SuiteBQueries.latin), [E2eProducts.mixedBidi.key]);
      expect(
        E2eBaseSeed.productNames.where((n) => n.contains(SuiteBQueries.latin)),
        isEmpty,
      );
    });

    test('the series prefix matches exactly the 12 series fixtures', () {
      expect(
        matching(E2eSearch.seriesPrefix),
        [for (final p in E2eProducts.searchSeries) p.key],
      );
      expect(E2eProducts.searchSeries.length, greaterThanOrEqualTo(12));
    });
  });
}
