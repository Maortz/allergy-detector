import 'package:app/models/product.dart';
import 'package:app/services/saved_product_lookup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('lookUpSavedProduct', () {
    const product = Product(id: 'p1', nameHe: 'חלב סויה');

    test('a product is found', () async {
      final received = <String>[];
      final result = await lookUpSavedProduct((id) async {
        received.add(id);
        return product;
      }, 'p1');

      expect(result, isA<SavedProductFound>());
      expect((result as SavedProductFound).product.id, 'p1');
      expect(received, ['p1']);
    });

    test('null means the product is gone', () async {
      final result = await lookUpSavedProduct((_) async => null, 'p1');

      expect(result, isA<SavedProductGone>());
    });

    test('an async error is unavailable', () async {
      final result = await lookUpSavedProduct(
        (_) async => throw Exception('offline'),
        'p1',
      );

      expect(result, isA<SavedProductUnavailable>());
    });

    test('a lookup that throws synchronously is unavailable', () async {
      final result = await lookUpSavedProduct(
        (_) => throw StateError('no client'),
        'p1',
      );

      expect(result, isA<SavedProductUnavailable>());
    });
  });
}
