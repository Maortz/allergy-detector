import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/models/product.dart';
import 'package:app/services/search_cache.dart';

final _t0 = DateTime.utc(2026, 1, 15, 9);

Product _fullProduct() => Product(
      id: 'p-full',
      nameHe: 'חטיף שוקולד',
      barcode: '7290000000001',
      brandId: 'brand-1',
      brandNameHe: 'מותג',
      imageUrl: 'https://example.test/p.png',
      ingredients: 'סוכר, קקאו, אגוזי לוז',
      isKosher: true,
      isArchived: true,
      isDiscontinued: true,
      allergenIds: const ['milk', 'hazelnut'],
      allergens: [
        ProductAllergen(
            allergenId: 'milk', allergenNameHe: 'חלב', severity: 'contains'),
        ProductAllergen(
            allergenId: 'hazelnut',
            allergenNameHe: 'אגוזי לוז',
            severity: 'may_contain'),
      ],
    );

void _expectSameProduct(Product actual, Product expected) {
  expect(actual.id, expected.id);
  expect(actual.nameHe, expected.nameHe);
  expect(actual.barcode, expected.barcode);
  expect(actual.brandId, expected.brandId);
  expect(actual.brandNameHe, expected.brandNameHe);
  expect(actual.imageUrl, expected.imageUrl);
  expect(actual.ingredients, expected.ingredients);
  expect(actual.isKosher, expected.isKosher);
  expect(actual.isArchived, expected.isArchived);
  expect(actual.isDiscontinued, expected.isDiscontinued);
  expect(actual.allergenIds, expected.allergenIds);
  expect(actual.allergens.map((a) => a.allergenId).toList(),
      expected.allergens.map((a) => a.allergenId).toList());
  expect(actual.allergens.map((a) => a.allergenNameHe).toList(),
      expected.allergens.map((a) => a.allergenNameHe).toList());
  expect(actual.allergens.map((a) => a.severity).toList(),
      expected.allergens.map((a) => a.severity).toList());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('SearchCache product fidelity (#515)', () {
    test('text cache round-trips every Product field', () async {
      final product = _fullProduct();
      await SearchCache.save('שוקולד', [product], now: _t0);

      final hit = await SearchCache.load('שוקולד', now: _t0);
      expect(hit, hasLength(1));
      _expectSameProduct(hit!.single, product);
    });

    test('barcode cache round-trips every Product field', () async {
      final product = _fullProduct();
      await SearchCache.saveBarcode('7290000000001', product, now: _t0);

      final hit = await SearchCache.loadBarcode('7290000000001', now: _t0);
      expect(hit, isNotNull);
      _expectSameProduct(hit!, product);
    });

    test('optional fields stay null / default through a round-trip', () async {
      const product = Product(id: 'p-min', nameHe: 'מינימלי');
      await SearchCache.save('מינימלי', [product], now: _t0);

      final hit = (await SearchCache.load('מינימלי', now: _t0))!.single;
      expect(hit.brandId, isNull);
      expect(hit.ingredients, isNull);
      expect(hit.isKosher, isFalse);
      expect(hit.isArchived, isFalse);
      expect(hit.allergenIds, isNull);
      expect(hit.allergens, isEmpty);
    });

    test('a saved product carries no brand trust score (#642)', () async {
      await SearchCache.save('שוקולד', [_fullProduct()], now: _t0);
      await SearchCache.saveBarcode('7290000000001', _fullProduct(), now: _t0);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('search_cache_v2'),
          isNot(contains('brand_trust_score')));
      expect(prefs.getString('search_cache_barcode_v3'),
          isNot(contains('brand_trust_score')));
    });

    test('an entry saved before #642 with a brand trust score still loads',
        () async {
      SharedPreferences.setMockInitialValues({
        'search_cache_barcode_v3': jsonEncode({
          '111': {
            'saved_at': _t0.toIso8601String(),
            'product': {
              'id': 'p',
              'name_he': 'מוצר',
              'brand_name_he': 'מותג',
              'brand_trust_score': 4,
            },
          },
        }),
      });

      final hit = await SearchCache.loadBarcode('111', now: _t0);
      expect(hit!.nameHe, 'מוצר');
      expect(hit.brandNameHe, 'מותג');
    });
  });

  group('SearchCache per-entry freshness (#515)', () {
    const a = Product(id: 'a', nameHe: 'א', barcode: '111');
    const b = Product(id: 'b', nameHe: 'ב', barcode: '222');

    test('saving query B does not refresh query A', () async {
      await SearchCache.save('alpha', [a], now: _t0);
      await SearchCache.save('beta', [b],
          now: _t0.add(const Duration(minutes: 20)));

      final later = _t0.add(const Duration(minutes: 31));
      expect(await SearchCache.load('alpha', now: later), isNull);
      expect(await SearchCache.load('beta', now: later), hasLength(1));
    });

    test('saving barcode B does not refresh barcode A', () async {
      await SearchCache.saveBarcode('111', a, now: _t0);
      await SearchCache.saveBarcode('222', b,
          now: _t0.add(const Duration(minutes: 20)));

      final later = _t0.add(const Duration(minutes: 31));
      expect(await SearchCache.loadBarcode('111', now: later), isNull);
      expect((await SearchCache.loadBarcode('222', now: later))?.id, 'b');
    });

    test('an entry exactly at the threshold is still fresh', () async {
      await SearchCache.save('alpha', [a], now: _t0);
      expect(
        await SearchCache.load('alpha', now: _t0.add(SearchCache.staleThreshold)),
        hasLength(1),
      );
    });

    // An entry saved while the device clock ran ahead must not stay fresh
    // for the whole skew once the clock is corrected.
    group('saved_at in the future', () {
      final aheadByADay = _t0.add(const Duration(days: 1));
      final twelveHoursLater = aheadByADay.subtract(const Duration(hours: 12));

      test('text entry beyond the threshold is a miss', () async {
        await SearchCache.save('alpha', [a], now: aheadByADay);
        expect(await SearchCache.load('alpha', now: _t0), isNull);
        expect(await SearchCache.load('alpha', now: twelveHoursLater), isNull);
        expect(await SearchCache.isStale(now: _t0), isTrue);
      });

      test('barcode entry beyond the threshold is a miss', () async {
        await SearchCache.saveBarcode('111', a, now: aheadByADay);
        expect(await SearchCache.loadBarcode('111', now: _t0), isNull);
        expect(
            await SearchCache.loadBarcode('111', now: twelveHoursLater), isNull);
      });

      test('a skew within the threshold still hits', () async {
        await SearchCache.save('alpha', [a],
            now: _t0.add(SearchCache.staleThreshold));
        await SearchCache.saveBarcode('111', a,
            now: _t0.add(SearchCache.staleThreshold));
        expect(await SearchCache.load('alpha', now: _t0), hasLength(1));
        expect((await SearchCache.loadBarcode('111', now: _t0))?.id, 'a');
      });

      test('save prunes it', () async {
        await SearchCache.save('alpha', [a], now: aheadByADay);
        await SearchCache.save('beta', [b], now: _t0);

        final prefs = await SharedPreferences.getInstance();
        final stored = jsonDecode(prefs.getString('search_cache_v2')!)
            as Map<String, dynamic>;
        expect(stored.keys, ['beta']);
      });
    });

    test('isStale is false while any text entry is fresh', () async {
      expect(await SearchCache.isStale(now: _t0), isTrue);
      await SearchCache.save('alpha', [a], now: _t0);
      await SearchCache.save('beta', [b],
          now: _t0.add(const Duration(minutes: 20)));
      expect(
          await SearchCache.isStale(now: _t0.add(const Duration(minutes: 31))),
          isFalse);
      expect(
          await SearchCache.isStale(now: _t0.add(const Duration(minutes: 51))),
          isTrue);
    });

    test('save prunes entries that are already stale', () async {
      await SearchCache.save('alpha', [a], now: _t0);
      await SearchCache.save('beta', [b],
          now: _t0.add(const Duration(minutes: 31)));

      final prefs = await SharedPreferences.getInstance();
      final stored =
          jsonDecode(prefs.getString('search_cache_v2')!) as Map<String, dynamic>;
      expect(stored.keys, ['beta']);
    });

    test('stores a per-entry saved_at under the current keys', () async {
      await SearchCache.save('Alpha', [a], now: _t0);
      await SearchCache.saveBarcode('111', a, now: _t0);

      final prefs = await SharedPreferences.getInstance();
      final text =
          jsonDecode(prefs.getString('search_cache_v2')!) as Map<String, dynamic>;
      final barcode = jsonDecode(prefs.getString('search_cache_barcode_v3')!)
          as Map<String, dynamic>;
      expect(text['alpha']['saved_at'], _t0.toIso8601String());
      expect(text['alpha']['products'], hasLength(1));
      expect(barcode['111']['saved_at'], _t0.toIso8601String());
      expect(barcode['111']['product']['id'], 'a');
    });

    test('legacy keys are ignored and dropped on the next save', () async {
      SharedPreferences.setMockInitialValues({
        'search_cache': jsonEncode({
          'alpha': [
            {'id': 'old', 'name_he': 'ישן'},
          ],
        }),
        'search_cache_timestamp': _t0.toIso8601String(),
        'search_cache_barcode': jsonEncode({
          '111': {'id': 'old', 'name_he': 'ישן'},
        }),
        'search_cache_barcode_timestamp': _t0.toIso8601String(),
      });

      expect(await SearchCache.load('alpha', now: _t0), isNull);
      expect(await SearchCache.loadBarcode('111', now: _t0), isNull);

      await SearchCache.save('beta', [b], now: _t0);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('search_cache'), isNull);
      expect(prefs.getString('search_cache_timestamp'), isNull);
      expect(prefs.getString('search_cache_barcode'), isNull);
      expect(prefs.getString('search_cache_barcode_timestamp'), isNull);
    });

    test('a barcode entry cached before #495 (v2) is a miss and is dropped on '
        'the next save', () async {
      // Saved by the build whose barcode lookup dropped severities: fresh, but
      // `allergens` is empty, so it would render a peanut product as Safe.
      SharedPreferences.setMockInitialValues({
        'search_cache_barcode_v2': jsonEncode({
          '111': {
            'saved_at': _t0.toIso8601String(),
            'product': {
              'id': 'p',
              'name_he': 'במבה',
              'allergen_ids': ['peanut'],
              'allergens': [],
            },
          },
        }),
      });

      expect(await SearchCache.loadBarcode('111', now: _t0), isNull);

      await SearchCache.saveBarcode('222', b, now: _t0);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('search_cache_barcode_v2'), isNull);
      expect((await SearchCache.loadBarcode('222', now: _t0))?.id, 'b');
    });

    test('corrupt v2 payload reads as a miss', () async {
      SharedPreferences.setMockInitialValues({
        'search_cache_v2': 'not json',
        'search_cache_barcode_v3': '[1, 2]',
      });

      expect(await SearchCache.load('alpha', now: _t0), isNull);
      expect(await SearchCache.loadBarcode('111', now: _t0), isNull);
      expect(await SearchCache.isStale(now: _t0), isTrue);
      await SearchCache.save('alpha', [a], now: _t0);
      expect(await SearchCache.load('alpha', now: _t0), hasLength(1));
    });

    test('entry without a parsable saved_at is a miss', () async {
      SharedPreferences.setMockInitialValues({
        'search_cache_v2': jsonEncode({
          'alpha': {
            'products': [
              {'id': 'a', 'name_he': 'א'},
            ],
          },
          'beta': {
            'saved_at': 'yesterday',
            'products': [
              {'id': 'b', 'name_he': 'ב'},
            ],
          },
        }),
      });

      expect(await SearchCache.load('alpha', now: _t0), isNull);
      expect(await SearchCache.load('beta', now: _t0), isNull);
    });

    test('clear removes v2 and legacy keys', () async {
      SharedPreferences.setMockInitialValues({
        'search_cache': '{}',
        'search_cache_timestamp': _t0.toIso8601String(),
        'search_cache_barcode': '{}',
        'search_cache_barcode_timestamp': _t0.toIso8601String(),
        'search_cache_barcode_v2': '{}',
      });
      await SearchCache.save('alpha', [a], now: _t0);
      await SearchCache.saveBarcode('111', a, now: _t0);

      await SearchCache.clear();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
    });
  });
}
