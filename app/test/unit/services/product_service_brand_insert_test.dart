import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/services/product_service.dart';

/// Records every PostgREST request. GETs find no existing brand; POSTs answer
/// with [_postBody] for the request's path.
class _RecordingHttpClient extends http.BaseClient {
  final List<http.Request> requests = [];

  static String _postBody(Uri url) {
    if (url.path.endsWith('/rest/v1/rpc/add_product_with_allergens')) {
      return jsonEncode([
        {'id': 'p1', 'name_he': 'מוצר', 'brand_id': 'b-new'},
      ]);
    }
    // `.single()` asks for one JSON object.
    return jsonEncode({'id': 'b-new', 'name_he': 'מותג חדש'});
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    final body = request.method == 'GET' ? '[]' : _postBody(request.url);
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      request.method == 'GET' ? 200 : 201,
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

/// The JSON body of the single POST to `/rest/v1/brands`.
Map<String, dynamic> _brandInsert(_RecordingHttpClient httpClient) {
  final insert = httpClient.requests.singleWhere(
      (r) => r.method == 'POST' && r.url.path.endsWith('/rest/v1/brands'));
  return jsonDecode(insert.body) as Map<String, dynamic>;
}

void main() {
  // RLS (brands_contributor_insert_unverified) lets a non-admin insert a
  // brand only with is_verified = false, so the client says so explicitly.
  group('ProductService brand inserts are unverified (#505)', () {
    test('addBrand inserts a new brand with is_verified false', () async {
      final httpClient = _RecordingHttpClient();

      final name = await _serviceWith(httpClient).addBrand('מותג חדש');

      expect(name, 'מותג חדש');
      expect(_brandInsert(httpClient), {
        'name_he': 'מותג חדש',
        'trust_score': 0.5,
        'is_verified': false,
      });
    });

    test('addProduct with an unknown brand name inserts it with is_verified '
        'false', () async {
      final httpClient = _RecordingHttpClient();

      await _serviceWith(httpClient)
          .addProduct(nameHe: 'מוצר', brandName: 'מותג חדש');

      expect(_brandInsert(httpClient), {
        'name_he': 'מותג חדש',
        'trust_score': 0.5,
        'is_verified': false,
      });
    });
  });
}
