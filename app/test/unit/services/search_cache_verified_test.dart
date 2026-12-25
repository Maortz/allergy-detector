import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app/models/product.dart';
import 'package:app/services/search_cache.dart';

final _t0 = DateTime.utc(2026, 1, 15, 9);

const _checked =
    Product(id: 'p-ok', nameHe: 'מוצר', barcode: '111', verified: true);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('SearchCache keeps products.verified (#640)', () {
    test('text cache round-trips verified', () async {
      await SearchCache.save('q', [_checked], now: _t0);

      expect((await SearchCache.load('q', now: _t0))!.single.verified, isTrue);
    });

    test('barcode cache round-trips verified', () async {
      await SearchCache.saveBarcode('111', _checked, now: _t0);

      expect((await SearchCache.loadBarcode('111', now: _t0))!.verified,
          isTrue);
    });

    test('an entry saved before #640 (no verified key) loads as not checked',
        () async {
      SharedPreferences.setMockInitialValues({
        'search_cache_v2': jsonEncode({
          'q': {
            'saved_at': _t0.toIso8601String(),
            'products': [
              {'id': 'p', 'name_he': 'מוצר'},
            ],
          },
        }),
        'search_cache_barcode_v3': jsonEncode({
          '111': {
            'saved_at': _t0.toIso8601String(),
            'product': {'id': 'p', 'name_he': 'מוצר'},
          },
        }),
      });

      expect((await SearchCache.load('q', now: _t0))!.single.verified, isFalse);
      expect((await SearchCache.loadBarcode('111', now: _t0))!.verified,
          isFalse);
    });
  });
}
