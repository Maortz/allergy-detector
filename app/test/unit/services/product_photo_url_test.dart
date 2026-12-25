import 'package:app/services/product_photo_url.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('resolveProductImageUrl (#648)', () {
    const base = 'http://127.0.0.1:54321';
    const path = '1b4e28ba-2fa1-41d2-883f-0016d3cca427/1766671200000000.jpeg';

    test('null and empty stay null', () {
      expect(resolveProductImageUrl(null, baseUrl: base), isNull);
      expect(resolveProductImageUrl('', baseUrl: base), isNull);
    });

    test('a full URL is returned unchanged', () {
      expect(
        resolveProductImageUrl('https://images.example/x.jpg', baseUrl: base),
        'https://images.example/x.jpg',
      );
      expect(
        resolveProductImageUrl('http://images.example/x.jpg', baseUrl: base),
        'http://images.example/x.jpg',
      );
    });

    test('an object path becomes the bucket public URL', () {
      expect(
        resolveProductImageUrl(path, baseUrl: base),
        '$base/storage/v1/object/public/product-photos/$path',
      );
    });

    test('a trailing slash on the base URL is not doubled', () {
      expect(
        resolveProductImageUrl(path, baseUrl: '$base/'),
        '$base/storage/v1/object/public/product-photos/$path',
      );
    });

    test('without a base URL a path cannot be resolved', () {
      expect(resolveProductImageUrl(path, baseUrl: ''), isNull);
    });
  });
}
