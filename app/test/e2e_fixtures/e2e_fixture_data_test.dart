import 'dart:io';

import 'package:app/utils/gtin.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../test_fixtures/e2e_fixture_data.dart';

final _fixtureUuid = RegExp(r'^e2e00000-0000-4000-80(0[1-4])-[0-9a-f]{12}$');
final _hebrew = RegExp(r'[֐-׿]');
final _latin = RegExp(r'[A-Za-z]');

bool _inFixtureRange(String id) =>
    id.compareTo(E2eIds.rangeLow) >= 0 && id.compareTo(E2eIds.rangeHigh) <= 0;

/// `flutter test` runs from app/, so the repo's seed is one level up.
String _seedSql() => File('../supabase/seed.sql').readAsStringSync();

Iterable<String> _allNames() => [
      for (final p in E2eProducts.all) p.nameHe,
      ...E2eBaseSeed.productNames,
    ];

void main() {
  group('ids', () {
    test('every fixture uuid is unique, well-formed and in the fixture range',
        () {
      final ids = [
        for (final b in E2eBrands.all) b.id,
        for (final p in E2eProducts.all) p.id,
        for (final r in E2ePendingReviews.all) r.id,
        E2eIds.contributor,
        E2eIds.reviewer,
      ];
      expect(ids.toSet(), hasLength(ids.length));
      for (final id in ids) {
        expect(id, matches(_fixtureUuid));
        expect(_inFixtureRange(id), isTrue, reason: id);
      }
    });

    test('the table code in each uuid matches its table', () {
      String code(String id) => _fixtureUuid.firstMatch(id)!.group(1)!;
      expect(E2eBrands.all.map((b) => code(b.id)).toSet(), {'01'});
      expect(E2eProducts.all.map((p) => code(p.id)).toSet(), {'02'});
      expect(E2ePendingReviews.all.map((r) => code(r.id)).toSet(), {'03'});
      expect({code(E2eIds.contributor), code(E2eIds.reviewer)}, {'04'});
    });
  });

  group('barcodes', () {
    test('unique, 13 digits, reserved prefix', () {
      final codes = E2eProducts.all.map((p) => p.barcode).toList();
      expect(codes.toSet(), hasLength(codes.length));
      for (final c in codes) {
        expect(c, matches(RegExp(r'^\d{13}$')));
        expect(c, startsWith(E2eBarcodes.reservedPrefix));
      }
    });

    test('known barcode is seeded, unknown barcode is reserved but never seeded',
        () {
      final codes = E2eProducts.all.map((p) => p.barcode).toSet();
      expect(codes, contains(E2eBarcodes.known));
      expect(E2eBarcodes.unknown, matches(RegExp(r'^\d{13}$')));
      expect(E2eBarcodes.unknown, startsWith(E2eBarcodes.reservedPrefix));
      expect(codes, isNot(contains(E2eBarcodes.unknown)));
    });

    test(
        'every fixture barcode is a valid product barcode the add flow '
        'accepts (#679)', () {
      for (final c in [
        for (final p in E2eProducts.all) p.barcode,
        E2eBarcodes.known,
        E2eBarcodes.unknown,
      ]) {
        expect(Gtin.canonical(c), c, reason: c);
        expect(Gtin.problemForAdding(c), isNull, reason: c);
      }
    });

    test('the reserved prefix is the GS1 example prefix 952', () {
      expect(E2eBarcodes.reservedPrefix, '9520428');
    });
  });

  group('product matrix (#428 AC)', () {
    test('no allergens', () {
      expect(E2eProducts.noAllergens.allergens, isEmpty);
    });

    test('may_contain milk only', () {
      final links = E2eProducts.mayContainMilk.allergens;
      expect(links, hasLength(1));
      expect(links.single.allergenId, E2eAllergens.dairyId);
      expect(links.single.severity, FixtureSeverity.mayContain);
    });

    test('contains peanut / contains peanut + may_contain milk', () {
      expect(
        E2eProducts.containsPeanut.allergens
            .map((l) => (l.allergenId, l.severity)),
        [(E2eAllergens.peanutsId, FixtureSeverity.contains)],
      );
      expect(
        E2eProducts.containsPeanutMayContainMilk.allergens
            .map((l) => (l.allergenId, l.severity))
            .toSet(),
        {
          (E2eAllergens.peanutsId, FixtureSeverity.contains),
          (E2eAllergens.dairyId, FixtureSeverity.mayContain),
        },
      );
    });

    test('only unselected allergens (sesame)', () {
      final ids = E2eProducts.unselectedOnly.allergens.map((l) => l.allergenId);
      expect(ids, isNotEmpty);
      expect(ids.toSet().intersection(E2eAllergens.peanutMilkIds), isEmpty);
    });

    test('contains every catalog allergen', () {
      final links = E2eProducts.everyAllergen.allergens;
      expect(links.every((l) => l.severity == FixtureSeverity.contains), isTrue);
      expect(links.map((l) => l.allergenId).toSet(),
          E2eAllergens.all.map((a) => a.id).toSet());
    });

    test('no brand / no image / long Hebrew name / bidi name', () {
      expect(E2eProducts.noBrand.brandId, isNull);
      expect(E2eProducts.noImage.imageUrl, isNull);
      expect(E2eProducts.longHebrewName.nameHe.length, greaterThanOrEqualTo(80));
      expect(E2eProducts.mixedBidi.nameHe, matches(_hebrew));
      expect(E2eProducts.mixedBidi.nameHe, matches(_latin));
    });

    test('ingredients mention a contained, selected allergen by catalog name',
        () {
      final p = E2eProducts.ingredientsHighlight;
      final keywords = p.allergens
          .where((l) => l.severity == FixtureSeverity.contains)
          .where((l) => E2eAllergens.peanutMilkIds.contains(l.allergenId))
          .map((l) => E2eAllergens.byId(l.allergenId).nameHe);
      expect(keywords.any(p.ingredients!.contains), isTrue);
    });

    test('verified and unverified variants', () {
      expect(E2eProducts.noAllergens.verified, isTrue);
      expect(E2eProducts.unverified.verified, isFalse);
    });

    test('every brand / allergen reference resolves; no duplicate links', () {
      final brandIds = E2eBrands.all.map((b) => b.id).toSet();
      final allergenIds = E2eAllergens.all.map((a) => a.id).toSet();
      for (final p in E2eProducts.all) {
        if (p.brandId != null) expect(brandIds, contains(p.brandId), reason: p.key);
        final pairs = p.allergens.map((l) => (l.allergenId, l.severity)).toList();
        expect(pairs.toSet(), hasLength(pairs.length), reason: p.key);
        for (final l in p.allergens) {
          expect(allergenIds, contains(l.allergenId), reason: p.key);
        }
      }
    });

    test('product keys are unique', () {
      final keys = E2eProducts.all.map((p) => p.key).toList();
      expect(keys.toSet(), hasLength(keys.length));
    });
  });

  group('search', () {
    test('>= 12 products share the series prefix, and nothing else contains it',
        () {
      expect(E2eProducts.searchSeries.length, greaterThanOrEqualTo(12));
      final matching =
          _allNames().where((n) => n.contains(E2eSearch.seriesPrefix)).toList();
      expect(matching, E2eProducts.searchSeries.map((p) => p.nameHe).toList());
    });

    test('the zero-result query matches no product or brand name', () {
      final q = E2eSearch.zeroResultQuery;
      expect(q.trim(), isNotEmpty);
      expect(_allNames().where((n) => n.contains(q)), isEmpty);
      expect(E2eBrands.all.where((b) => b.nameHe.contains(q)), isEmpty);
    });

    test('every product name is unique and no name contains another', () {
      final names = _allNames().toList();
      for (final a in names) {
        expect(names.where((b) => b.contains(a)), [a], reason: a);
      }
    });
  });

  group('brands', () {
    test('>= 5 brands covering trusted, unverified, Hebrew, English, long', () {
      expect(E2eBrands.all.length, greaterThanOrEqualTo(5));
      expect(E2eBrands.trusted.trustScore, greaterThanOrEqualTo(0.7));
      expect(E2eBrands.unverified.trustScore, lessThan(0.7));
      expect(E2eBrands.hebrewOnly.nameEn, isNull);
      expect(E2eBrands.hebrewOnly.nameHe, matches(_hebrew));
      expect(E2eBrands.englishName.nameHe, isNot(matches(_hebrew)));
      expect(E2eBrands.longName.nameHe.length, greaterThanOrEqualTo(50));
    });
  });

  group('pending reviews', () {
    List<FixturePendingReview> withStatus(FixtureReviewStatus s) =>
        E2ePendingReviews.all.where((r) => r.status == s).toList();

    test('>= 3 pending, >= 1 approved, >= 1 rejected', () {
      expect(withStatus(FixtureReviewStatus.pending).length,
          greaterThanOrEqualTo(3));
      expect(withStatus(FixtureReviewStatus.approved), isNotEmpty);
      expect(withStatus(FixtureReviewStatus.rejected), isNotEmpty);
    });

    test('pending queue order is strictly by created_at (deterministic)', () {
      final pending = withStatus(FixtureReviewStatus.pending);
      for (var i = 1; i < pending.length; i++) {
        expect(
          DateTime.parse(pending[i - 1].createdAt)
              .isBefore(DateTime.parse(pending[i].createdAt)),
          isTrue,
        );
      }
      expect(E2ePendingReviews.pendingInQueueOrder, pending);
    });

    test('decided reviews carry reviewer + reviewed_at; pending carry neither',
        () {
      for (final r in E2ePendingReviews.all) {
        final decided = r.status != FixtureReviewStatus.pending;
        expect(r.reviewedAt != null, decided, reason: r.key);
        expect(r.reviewerId != null, decided, reason: r.key);
        expect(r.rejectionReason != null,
            r.status == FixtureReviewStatus.rejected, reason: r.key);
      }
    });

    test('reviews point at fixture products and catalog allergens', () {
      final productIds = E2eProducts.all.map((p) => p.id).toSet();
      final allergenIds = E2eAllergens.all.map((a) => a.id).toSet();
      for (final r in E2ePendingReviews.all) {
        expect(productIds, contains(r.productId), reason: r.key);
        for (final rep in r.reports) {
          expect(allergenIds, contains(rep.allergenId), reason: r.key);
        }
      }
    });
  });

  test('every timestamp is a fixed UTC instant', () {
    final stamps = [
      E2eTimestamps.catalog,
      for (final r in E2ePendingReviews.all) ...[r.createdAt, ?r.reviewedAt],
    ];
    for (final s in stamps) {
      expect(s, endsWith('Z'));
      expect(DateTime.parse(s).isUtc, isTrue);
    }
  });

  group('pinned to supabase/seed.sql (no duplicated catalog drift)', () {
    test('allergen ids and Hebrew names match the base seed exactly', () {
      final rows = RegExp(
        r"\('(a0000000-0000-0000-0000-\d{12})', '([^']+)', '([^']+)'\)",
      ).allMatches(_seedSql()).map((m) => (m.group(1)!, m.group(2)!)).toSet();
      expect(rows, E2eAllergens.all.map((a) => (a.id, a.nameHe)).toSet());
    });

    test('base pending review ids and product names match the base seed', () {
      final sql = _seedSql();
      expect(
        RegExp(r"\(\s*'(e0000000-0000-0000-0000-\d{12})'")
            .allMatches(sql)
            .map((m) => m.group(1)!)
            .toSet(),
        E2eBaseSeed.pendingReviewIds.toSet(),
      );
      expect(
        // Anchored on the barcode that follows the name, so product_allergens
        // rows ('c…', 'a…', …) never match.
        RegExp(r"\('c0000000-0000-0000-0000-\d{12}', '([^']+)', '\d+'")
            .allMatches(sql)
            .map((m) => m.group(1)!)
            .toSet(),
        E2eBaseSeed.productNames.toSet(),
      );
    });

    test('pending queue length after a db reset = fixtures + base seed', () {
      expect(
        E2eBaseSeed.pendingQueueLengthAfterReset,
        E2ePendingReviews.pendingInQueueOrder.length +
            E2eBaseSeed.pendingReviewIds.length,
      );
    });
  });

  test('the data file stays import-free (the seed CLI runs without Flutter)',
      () {
    final src = File(
      'integration_test/support/fixtures/e2e_fixture_data.dart',
    ).readAsStringSync();
    expect(
      RegExp(r'^\s*(import|export|part)\s', multiLine: true).hasMatch(src),
      isFalse,
    );
  });
}
