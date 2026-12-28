import 'package:app/utils/search_query.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SearchQuery.parse (#701)', () {
    test('text is trimmed', () {
      expect(
        SearchQuery.parse('  במבה אסם '),
        isA<TextSearch>().having((s) => s.text, 'text', 'במבה אסם'),
      );
    });

    test('an empty or blank field is an empty text search', () {
      for (final raw in ['', '   ']) {
        expect(
          SearchQuery.parse(raw),
          isA<TextSearch>().having((s) => s.text, 'text', ''),
          reason: '"$raw"',
        );
      }
    });

    test('a valid EAN-13 is a barcode search', () {
      expect(
        SearchQuery.parse('7290000066318'),
        isA<BarcodeSearch>()
            .having((s) => s.barcode, 'barcode', '7290000066318')
            .having((s) => s.isInStore, 'isInStore', isFalse),
      );
    });

    test('a UPC-A is searched in its 13-digit form', () {
      expect(
        SearchQuery.parse(' 036000291452 '),
        isA<BarcodeSearch>().having(
          (s) => s.barcode,
          'barcode',
          '0036000291452',
        ),
      );
    });

    test('digits with a wrong check digit are text', () {
      expect(
        SearchQuery.parse('7290000066319'),
        isA<TextSearch>().having((s) => s.text, 'text', '7290000066319'),
      );
    });

    test('an in-store code is a barcode search marked in-store', () {
      expect(
        SearchQuery.parse('2000000000008'),
        isA<BarcodeSearch>().having((s) => s.isInStore, 'isInStore', isTrue),
      );
    });

    test('a word with a barcode is text', () {
      expect(SearchQuery.parse('במבה 7290000066318'), isA<TextSearch>());
    });

    test('searchDebounce is 300 ms (active-search-results §7.7)', () {
      expect(searchDebounce, const Duration(milliseconds: 300));
    });
  });
}
