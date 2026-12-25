import 'package:app/services/barcode_lookup.dart';
import 'package:app/services/search_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_fixtures.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final now = DateTime(2026, 12, 25, 12);
  final product = TestFixtures.sampleProduct;
  final code = product.barcode!;

  test('a catalog hit is found and cached', () async {
    var calls = 0;
    final lookup = BarcodeLookup(fetch: (_) async {
      calls++;
      return product;
    });

    final result = await lookup.lookup(code, now: now);

    expect(result, isA<BarcodeFound>());
    expect((result as BarcodeFound).product.id, product.id);
    expect(calls, 1);
    expect(await SearchCache.loadBarcode(code, now: now), isNotNull);
  });

  test('a cached barcode skips the catalog', () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup = BarcodeLookup(
      fetch: (_) => throw StateError('catalog must not be asked'),
    );

    final result = await lookup.lookup(code, now: now);

    expect((result as BarcodeFound).product.id, product.id);
  });

  test('a completed lookup with no product is not found and not cached',
      () async {
    final lookup = BarcodeLookup(fetch: (_) async => null);

    final result = await lookup.lookup('0000000000000', now: now);

    expect(result, isA<BarcodeNotFound>());
    expect((result as BarcodeNotFound).barcode, '0000000000000');
    expect(await SearchCache.loadBarcode('0000000000000', now: now), isNull);
  });

  test('a failed lookup throws, never not found (#643)', () async {
    final lookup =
        BarcodeLookup(fetch: (_) async => throw Exception('offline'));

    await expectLater(lookup.lookup(code, now: now), throwsException);
  });
}
