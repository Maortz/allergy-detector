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
      brandTrustScore: 4.5,
      imageUrl: 'https://example.test/p.png',
      ingredients: 'סוכר, קקאו, אגוזי לוז',
      isKosher: true,
      isArchived: true,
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
  expect(actual.brandTrustScore, expected.brandTrustScore);
  expect(actual.imageUrl, expected.imageUrl);
  expect(actual.ingredients, expected.ingredients);
  expect(actual.isKosher, expected.isKosher);
  expect(actual.isArchived, expected.isArchived);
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

    test('integer trust score loads as double', () async {
      SharedPreferences.setMockInitialValues({
        'search_cache_barcode_v2': jsonEncode({
          '111': {
            'saved_at': _t0.toIso8601String(),
            'product': {
              'id': 'p',
              'name_he': 'מוצר',
              'brand_trust_score': 4,
            },
          },
        }),
      });

      final hit = await SearchCache.loadBarcode('111', now: _t0);
      expect(hit!.brandTrustScore, 4.0);
    });
  });
}
