import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/services/product_service.dart';

/// Answers every PostgREST request with a canned JSON body chosen by table, so
/// the tests run the real `.from().select().eq().maybeSingle()` chain and the
/// real row mapping. `product_allergens` always answers `[]` here. Private to
/// this file on purpose: the same helper name in `product_service_test.dart`
/// (PR #518) must not collide.
class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient({required this.productsBody});

  final String productsBody;
  final List<http.Request> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    final body = request.url.path.endsWith('/rest/v1/products') ||
            request.url.path.endsWith('/rest/v1/rpc/search_products')
        ? productsBody
        : '[]';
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

/// A `products` row as `select('*, brands(...)')` returns it, plus [extra].
Map<String, dynamic> _row(String id, [Map<String, dynamic> extra = const {}]) =>
    {
      'id': id,
      'name_he': 'מוצר $id',
      'barcode': '7290000066318',
      'brand_id': null,
      'brands': null,
      'is_kosher': false,
      'is_archived': false,
      ...extra,
    };

void main() {
  group('ProductService maps products.verified (#640)', () {
    test('searchProduct: verified = true', () async {
      final product = await _serviceWith(_RecordingHttpClient(
        productsBody: jsonEncode([
          _row('p-1', {'verified': true}),
        ]),
      )).searchProduct('7290000066318');

      expect(product!.verified, isTrue);
    });

    test('searchProduct: a row without verified is not checked', () async {
      final product = await _serviceWith(_RecordingHttpClient(
        productsBody: jsonEncode([_row('p-1')]),
      )).searchProduct('7290000066318');

      expect(product!.verified, isFalse);
    });

    test('getById: verified = true', () async {
      final product = await _serviceWith(_RecordingHttpClient(
        productsBody: jsonEncode([
          _row('p-1', {'verified': true}),
        ]),
      )).getById('p-1');

      expect(product!.verified, isTrue);
    });

    test('searchProducts: verified per row', () async {
      final results = await _serviceWith(_RecordingHttpClient(
        productsBody: jsonEncode([
          _row('p-1', {'verified': true}),
          _row('p-2'),
        ]),
      )).searchProducts('מוצר');

      expect(results.map((p) => p.verified).toList(), [true, false]);
    });
  });
}
