import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/models/product.dart';
import 'package:app/services/search_cache.dart';

Product _product(String barcode) => Product(
      id: 'id-$barcode',
      nameHe: 'מוצר $barcode',
      barcode: barcode,
      brandNameHe: 'מותג',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('SearchCache barcode cache', () {
    test('miss on an empty cache', () async {
      expect(await SearchCache.loadBarcode('7290000000001'), isNull);
    });

    test('hit after save returns the cached product', () async {
      await SearchCache.saveBarcode('7290000000001', _product('7290000000001'));

      final hit = await SearchCache.loadBarcode('7290000000001');
      expect(hit, isNotNull);
      expect(hit!.id, 'id-7290000000001');
      expect(hit.nameHe, 'מוצר 7290000000001');
      expect(hit.barcode, '7290000000001');
    });

    test('miss for a different barcode', () async {
      await SearchCache.saveBarcode('111', _product('111'));
      expect(await SearchCache.loadBarcode('222'), isNull);
    });

    test('entry within TTL is still served', () async {
      final t0 = DateTime.utc(2026, 1, 15, 9);
      await SearchCache.saveBarcode('111', _product('111'), now: t0);
      expect(
        await SearchCache.loadBarcode('111',
            now: t0.add(SearchCache.staleThreshold - const Duration(minutes: 1))),
        isNotNull,
      );
    });

    test('entry past TTL expires (returns null)', () async {
      final t0 = DateTime.utc(2026, 1, 15, 9);
      await SearchCache.saveBarcode('111', _product('111'), now: t0);
      expect(
        await SearchCache.loadBarcode('111',
            now: t0.add(SearchCache.staleThreshold + const Duration(minutes: 1))),
        isNull,
      );
    });

    test('barcode cache is independent of the text-search cache', () async {
      await SearchCache.saveBarcode('111', _product('111'));
      await SearchCache.save('cookies', [_product('999')]);

      // Each namespace resolves its own key without cross-talk.
      expect(await SearchCache.loadBarcode('111'), isNotNull);
      expect(await SearchCache.loadBarcode('999'), isNull);
      expect(await SearchCache.load('cookies'), hasLength(1));
    });

    test('preserves allergen payload through a round-trip', () async {
      final product = Product(
        id: 'p',
        nameHe: 'חלב',
        barcode: '111',
        allergens: [
          ProductAllergen(
            allergenId: 'milk',
            allergenNameHe: 'חלב',
            severity: 'contains',
          ),
        ],
      );
      await SearchCache.saveBarcode('111', product);

      final hit = await SearchCache.loadBarcode('111');
      expect(hit!.containsAllergens, hasLength(1));
      expect(hit.containsAllergens.single.allergenId, 'milk');
    });

    test('stored payload is valid JSON under the barcode key', () async {
      await SearchCache.saveBarcode('111', _product('111'));
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('search_cache_barcode_v3');
      expect(raw, isNotNull);
      expect(jsonDecode(raw!), isA<Map<String, dynamic>>());
    });

    test('removeBarcode drops only that barcode (#678)', () async {
      await SearchCache.saveBarcode('111', _product('111'));
      await SearchCache.saveBarcode('222', _product('222'));

      await SearchCache.removeBarcode('111');

      expect(await SearchCache.loadBarcode('111'), isNull);
      expect(await SearchCache.loadBarcode('222'), isNotNull);
    });

    test('removeBarcode of a missing barcode is a no-op (#678)', () async {
      await SearchCache.saveBarcode('222', _product('222'));

      await SearchCache.removeBarcode('111');

      expect(await SearchCache.loadBarcode('222'), isNotNull);
    });
  });
}
