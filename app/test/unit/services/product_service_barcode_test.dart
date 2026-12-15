import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/services/product_service.dart';

/// Answers every PostgREST request with a canned JSON body chosen by table, so
/// the tests run the real `.from().select().eq().maybeSingle()` chain and the
/// real row mapping. Private to this file on purpose: the same helper name in
/// `product_service_test.dart` (PR #518) must not collide.
class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient({
    required this.productsBody,
    this.productAllergensBody = '[]',
  });

  final String productsBody;
  final String productAllergensBody;
  final List<http.Request> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    final body = request.url.path.endsWith('/rest/v1/products')
        ? productsBody
        : productAllergensBody;
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      request: request,
      headers: {'content-type': 'application/json'},
    );
  }
}

ProductService _serviceWith(_RecordingHttpClient httpClient) => ProductService(
      SupabaseClient(
        'http://localhost',
        'anon-key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );

/// A `products` row as `select('*, brands(name_he, trust_score)')` returns it:
/// a kosher product from a trusted brand (trust_score >= 0.7).
Map<String, dynamic> _kosherTrustedRow({
  Object? trustScore = 0.9,
  Object? isKosher = true,
  Object? isArchived = false,
}) =>
    {
      'id': 'p-bamba',
      'name_he': 'במבה',
      'barcode': '7290000066318',
      'brand_id': 'b-osem',
      'brands': {'name_he': 'אסם', 'trust_score': trustScore},
      'image_url': 'https://example.test/bamba.png',
      'ingredients': 'בוטנים, תירס',
      'is_kosher': isKosher,
      'is_archived': isArchived,
    };

const _peanutRow = {
  'product_id': 'p-bamba',
  'allergen_id': 'peanut',
  'severity': 'contains',
  'allergens': {'name_he': 'בוטנים', 'emoji': '🥜'},
};

void main() {
  group('ProductService.searchProduct (barcode lookup, #520)', () {
    test('maps is_kosher and the brand trust_score of a kosher, trusted product',
        () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherTrustedRow()]),
        productAllergensBody: jsonEncode([_peanutRow]),
      );

      final product =
          await _serviceWith(httpClient).searchProduct('7290000066318');

      expect(product, isNotNull);
      expect(product!.isKosher, isTrue);
      expect(product.brandTrustScore, 0.9);
      expect(product.isArchived, isFalse);
      expect(product.id, 'p-bamba');
      expect(product.nameHe, 'במבה');
      expect(product.barcode, '7290000066318');
      expect(product.brandId, 'b-osem');
      expect(product.brandNameHe, 'אסם');
      expect(product.imageUrl, 'https://example.test/bamba.png');
      expect(product.ingredients, 'בוטנים, תירס');
      // Allergen handling is unchanged by #520 (severities are #495).
      expect(product.allergenIds, ['peanut']);

      final productsRequest = httpClient.requests.first;
      expect(productsRequest.url.path, endsWith('/rest/v1/products'));
      expect(productsRequest.url.queryParameters['barcode'], 'eq.7290000066318');
      expect(productsRequest.url.queryParameters['select'],
          contains('brands(name_he,trust_score)'));
    });

    test('coerces a whole-number trust_score (int over the wire) to double',
        () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherTrustedRow(trustScore: 1)]),
      );

      final product =
          await _serviceWith(httpClient).searchProduct('7290000066318');

      expect(product!.brandTrustScore, 1.0);
    });

    test('maps an archived product as archived', () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherTrustedRow(isArchived: true)]),
      );

      final product =
          await _serviceWith(httpClient).searchProduct('7290000066318');

      expect(product!.isArchived, isTrue);
    });

    test('a brand-less, non-kosher row maps to null trust score and no kosher mark',
        () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([
          {
            'id': 'p-plain',
            'name_he': 'מוצר ללא מותג',
            'barcode': '7290000000002',
            'brand_id': null,
            'brands': null,
            'is_kosher': null,
            'is_archived': false,
          },
        ]),
      );

      final product =
          await _serviceWith(httpClient).searchProduct('7290000000002');

      expect(product!.isKosher, isFalse);
      expect(product.brandTrustScore, isNull);
      expect(product.brandNameHe, isNull);
      expect(product.allergenIds, isEmpty);
    });

    test('an unknown barcode returns null without querying allergens',
        () async {
      final httpClient = _RecordingHttpClient(productsBody: '[]');

      final product = await _serviceWith(httpClient).searchProduct('0000');

      expect(product, isNull);
      expect(httpClient.requests, hasLength(1));
    });
  });

  group('shared row mapping stays in step across lookups (#520)', () {
    test('getById maps kosher, trust score and allergen severities', () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherTrustedRow()]),
        productAllergensBody: jsonEncode([_peanutRow]),
      );

      final product = await _serviceWith(httpClient).getById('p-bamba');

      expect(product!.isKosher, isTrue);
      expect(product.brandTrustScore, 0.9);
      expect(product.brandNameHe, 'אסם');
      expect(product.ingredients, 'בוטנים, תירס');
      expect(product.containsAllergens.single.allergenId, 'peanut');
      expect(product.containsAllergens.single.allergenNameHe, 'בוטנים');
    });

    test('searchProducts maps kosher, trust score and allergen severities',
        () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherTrustedRow()]),
        productAllergensBody: jsonEncode([_peanutRow]),
      );

      final results = await _serviceWith(httpClient).searchProducts('במבה');

      final product = results.single;
      expect(product.isKosher, isTrue);
      expect(product.brandTrustScore, 0.9);
      expect(product.brandNameHe, 'אסם');
      expect(product.ingredients, 'בוטנים, תירס');
      expect(product.containsAllergens.single.allergenId, 'peanut');
    });
  });
}
