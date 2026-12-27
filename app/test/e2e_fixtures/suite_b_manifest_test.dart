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
        for (var i = 1; i <= 18; i++) 'SRC-${i.toString().padLeft(2, '0')}',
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
    /// The server rule (`search_products`, #701): every non-empty word of [q]
    /// appears in the product name and the brand name joined by one space,
    /// ignoring case.
    bool matches(String name, String? brand, String q) {
      final haystack = '$name ${brand ?? ''}'.toLowerCase();
      return q
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .every(haystack.contains);
    }

    List<String> matching(String q) => [
          for (final p in E2eProducts.all)
            if (matches(p.nameHe, E2eBrands.byId(p.brandId)?.nameHe, q)) p.key,
        ];

    /// The base seed's products and their brand names
    /// (`supabase/seed.sql`).
    const baseSeedBrands = {
      'חטיף בוטנים': 'סניקרס',
      'רוגלך שוקולד': 'מאפיית א.א.',
      'קרקר גלוטן פרי': 'אסם',
    };

    List<String> baseSeedMatching(String q) => [
          for (final name in E2eBaseSeed.productNames)
            if (matches(name, baseSeedBrands[name], q)) name,
        ];

    test('the base seed brand map mirrors seed.sql', () {
      final seed = File('../supabase/seed.sql').readAsStringSync();
      expect(baseSeedBrands.keys, unorderedEquals(E2eBaseSeed.productNames));
      for (final entry in baseSeedBrands.entries) {
        expect(seed, contains("'${entry.key}'"), reason: entry.key);
        expect(seed, contains("'${entry.value}'"), reason: entry.value);
      }
    });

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
      expect(baseSeedMatching(SuiteBQueries.statusMix), ['רוגלך שוקולד']);
    });

    test('the Latin query matches only the bidi fixture', () {
      expect(matching(SuiteBQueries.latin), [E2eProducts.mixedBidi.key]);
      expect(baseSeedMatching(SuiteBQueries.latin), isEmpty);
    });

    test('the series prefix matches exactly the 12 series fixtures', () {
      expect(
        matching(E2eSearch.seriesPrefix),
        [for (final p in E2eProducts.searchSeries) p.key],
      );
      expect(E2eProducts.searchSeries.length, greaterThanOrEqualTo(12));
    });

    test('the brand query matches exactly its two products (#701)', () {
      expect(
        matching(SuiteBQueries.brand),
        unorderedEquals([for (final p in SuiteBQueries.brandFixtures) p.key]),
      );
      expect(baseSeedMatching(SuiteBQueries.brand), isEmpty);
    });

    test('each name-and-brand query matches only the cracker (#701)', () {
      for (final q in SuiteBQueries.nameAndBrand) {
        expect(matching(q), [E2eProducts.noImage.key], reason: q);
        expect(baseSeedMatching(q), isEmpty, reason: q);
      }
    });

    test('the lower-case Latin brand matches its two products (#701)', () {
      expect(
        matching(SuiteBQueries.latinBrandLower),
        unorderedEquals(
          [for (final p in SuiteBQueries.latinBrandFixtures) p.key],
        ),
      );
      expect(baseSeedMatching(SuiteBQueries.latinBrandLower), isEmpty);
    });

    test('the known barcode is the peanut snack (#701)', () {
      expect(E2eBarcodes.known, E2eProducts.containsPeanut.barcode);
    });
  });
}
