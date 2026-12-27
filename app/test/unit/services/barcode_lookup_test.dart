import 'dart:async';

import 'package:app/models/product.dart';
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
  // The issue's step 2: the server now lists a `contains` allergen and the
  // product lost its check.
  final corrected = Product(
    id: product.id,
    nameHe: product.nameHe,
    barcode: code,
    verified: false,
    allergens: [
      ProductAllergen(
          allergenId: '9', allergenNameHe: 'בוטנים', severity: 'contains'),
    ],
  );

  test('a catalog hit is found, not from the cache, and cached', () async {
    var calls = 0;
    final lookup = BarcodeLookup(fetch: (_) async {
      calls++;
      return product;
    });

    final result = await lookup.lookup(code, now: now) as BarcodeFound;

    expect(result.product.id, product.id);
    expect(result.fromCache, isFalse);
    expect(calls, 1);
    expect(await SearchCache.loadBarcode(code, now: now), isNotNull);
  });

  test('an online scan asks the server even when the barcode is cached, '
      'and replaces the entry (#678)', () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup = BarcodeLookup(fetch: (_) async => corrected);

    final result = await lookup.lookup(code, now: now) as BarcodeFound;

    expect(result.fromCache, isFalse);
    expect(result.product.containsAllergens.single.allergenId, '9');
    final saved = await SearchCache.loadBarcode(code, now: now);
    expect(saved!.containsAllergens.single.allergenId, '9');
    expect(saved.verified, isFalse);
  });

  test('issue steps: a rescan within 30 minutes returns the corrected '
      'product (#678)', () async {
    var served = product;
    var calls = 0;
    final lookup = BarcodeLookup(fetch: (_) async {
      calls++;
      return served;
    });

    await lookup.lookup(code, now: now);
    served = corrected;
    final second = await lookup.lookup(
      code,
      now: now.add(const Duration(minutes: 5)),
    ) as BarcodeFound;

    expect(calls, 2);
    expect(second.product.containsAllergens, isNotEmpty);
  });

  test('offline, a saved entry is served and marked fromCache', () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup =
        BarcodeLookup(fetch: (_) async => throw Exception('offline'));

    final result = await lookup.lookup(
      code,
      now: now.add(const Duration(minutes: 10)),
    ) as BarcodeFound;

    expect(result.fromCache, isTrue);
    expect(result.product.id, product.id);
  });

  test('offline with nothing saved throws, never not found (#643)', () async {
    final lookup =
        BarcodeLookup(fetch: (_) async => throw Exception('offline'));

    await expectLater(lookup.lookup(code, now: now), throwsException);
  });

  test('offline, an entry older than staleThreshold is not used', () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup =
        BarcodeLookup(fetch: (_) async => throw Exception('offline'));

    await expectLater(
      lookup.lookup(
        code,
        now: now.add(SearchCache.staleThreshold + const Duration(minutes: 1)),
      ),
      throwsException,
    );
  });

  test('a slow server falls back to the saved entry after the timeout',
      () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup = BarcodeLookup(
      fetch: (_) => Completer<Product?>().future,
      timeout: const Duration(milliseconds: 20),
    );

    final result = await lookup.lookup(code, now: now) as BarcodeFound;

    expect(result.fromCache, isTrue);
  });

  test('a slow server with nothing saved throws a TimeoutException',
      () async {
    final lookup = BarcodeLookup(
      fetch: (_) => Completer<Product?>().future,
      timeout: const Duration(milliseconds: 20),
    );

    await expectLater(
      lookup.lookup(code, now: now),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('the default timeout is 5 seconds', () {
    expect(BarcodeLookup.defaultTimeout, const Duration(seconds: 5));
  });

  test('a product the server no longer returns is removed from the cache '
      'and not found (#678)', () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup = BarcodeLookup(fetch: (_) async => null);

    final result = await lookup.lookup(code, now: now);

    expect(result, isA<BarcodeNotFound>());
    expect((result as BarcodeNotFound).barcode, code);
    expect(await SearchCache.loadBarcode(code, now: now), isNull);
  });

  test('an Error from the server call is not hidden by the cache', () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup = BarcodeLookup(fetch: (_) async => throw StateError('bug'));

    await expectLater(lookup.lookup(code, now: now), throwsStateError);
  });

  test('a removed product\'s barcode is BarcodeRemoved and its saved entry '
      'is dropped (#713)', () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final asked = <String>[];
    final lookup = BarcodeLookup(
      fetch: (_) async => null,
      isRemoved: (barcode) async {
        asked.add(barcode);
        return true;
      },
    );

    final result = await lookup.lookup(code, now: now);

    expect(result, isA<BarcodeRemoved>());
    expect((result as BarcodeRemoved).barcode, code);
    expect(asked, [code]);
    expect(await SearchCache.loadBarcode(code, now: now), isNull);
  });

  test('a barcode no product ever had is BarcodeNotFound (#713)', () async {
    final lookup = BarcodeLookup(
      fetch: (_) async => null,
      isRemoved: (_) async => false,
    );

    expect(await lookup.lookup(code, now: now), isA<BarcodeNotFound>());
  });

  test('a found product never asks whether the barcode was removed (#713)',
      () async {
    var asked = 0;
    final lookup = BarcodeLookup(
      fetch: (_) async => product,
      isRemoved: (_) async {
        asked++;
        return true;
      },
    );

    expect(await lookup.lookup(code, now: now), isA<BarcodeFound>());
    expect(asked, 0);
  });

  test('a failed removed check throws and never serves the cache (#713)',
      () async {
    await SearchCache.saveBarcode(code, product, now: now);
    final lookup = BarcodeLookup(
      fetch: (_) async => null,
      isRemoved: (_) async => throw Exception('offline'),
    );

    await expectLater(lookup.lookup(code, now: now), throwsException);
  });

  test('a slow removed check throws a TimeoutException (#713)', () async {
    final lookup = BarcodeLookup(
      fetch: (_) async => null,
      isRemoved: (_) => Completer<bool>().future,
      timeout: const Duration(milliseconds: 20),
    );

    await expectLater(
      lookup.lookup(code, now: now),
      throwsA(isA<TimeoutException>()),
    );
  });
}
