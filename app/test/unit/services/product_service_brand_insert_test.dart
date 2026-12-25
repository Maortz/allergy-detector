import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/services/product_service.dart';
import '../../helpers/anonymous_signup_response.dart';

/// Records every PostgREST request. GETs answer with [brandRows] (none by
/// default), cut to the request's `limit` as PostgREST would; POSTs answer
/// with [_postBody] for the request's path.
class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient({this.brandRows = const []});

  final List<Map<String, dynamic>> brandRows;
  final List<http.Request> requests = [];

  String _getBody(Uri url) {
    final limit = int.tryParse(url.queryParameters['limit'] ?? '');
    return jsonEncode(
        limit == null ? brandRows : brandRows.take(limit).toList());
  }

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
    if (request.url.path == anonymousSignUpPath) {
      return anonymousSignUpResponse(request);
    }
    final body =
        request.method == 'GET' ? _getBody(request.url) : _postBody(request.url);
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

  // Any signed-in client may insert a brand and name_he is not unique, so a
  // catalog name can exist twice (PR #622 review: a second `אסם`). The lookups
  // must still find one row instead of throwing 406 for every user.
  group('ProductService brand lookups tolerate a duplicated name', () {
    const duplicates = [
      {'id': 'b-verified', 'name_he': 'אסם'},
      {'id': 'b-copy', 'name_he': 'אסם'},
    ];

    test('addBrand reuses the existing brand, no insert', () async {
      final httpClient = _RecordingHttpClient(brandRows: duplicates);

      final name = await _serviceWith(httpClient).addBrand('אסם');

      expect(name, 'אסם');
      expect(httpClient.requests.where((r) => r.method == 'POST'), isEmpty);
    });

    test('addProduct links the verified, then oldest, row', () async {
      final httpClient = _RecordingHttpClient(brandRows: duplicates);

      await _serviceWith(httpClient)
          .addProduct(nameHe: 'מוצר', brandName: 'אסם');

      final rpc = httpClient.requests.singleWhere(
          (r) => r.url.path.endsWith('/rest/v1/rpc/add_product_with_allergens'));
      expect((jsonDecode(rpc.body) as Map)['p_brand_id'], 'b-verified');
    });

    test('both lookups ask for one row, verified first, then oldest', () async {
      final httpClient = _RecordingHttpClient(brandRows: duplicates);
      final service = _serviceWith(httpClient);

      await service.addBrand('אסם');
      await service.addProduct(nameHe: 'מוצר', brandName: 'אסם');

      final lookups = httpClient.requests.where((r) => r.method == 'GET');
      expect(lookups, hasLength(2));
      for (final lookup in lookups) {
        expect(lookup.url.queryParameters, containsPair('limit', '1'));
        expect(
          lookup.url.queryParameters,
          containsPair(
            'order',
            'is_verified.desc.nullslast,created_at.asc.nullslast,'
                'id.asc.nullslast',
          ),
        );
      }
    });
  });
}
