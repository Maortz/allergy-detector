import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/models/product.dart';
import 'package:app/services/product_service.dart';
import 'package:app/services/save_timeouts.dart';

/// Captures every PostgREST request and answers with a canned JSON body, so
/// the tests exercise the real `.from().select().order()` chain.
class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient(this._bodyForRequest);

  final String Function(http.BaseRequest request) _bodyForRequest;
  final List<http.Request> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    return http.StreamedResponse(
      Stream.value(utf8.encode(_bodyForRequest(request))),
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

bool _isProducts(http.BaseRequest r) =>
    r.url.path.endsWith('/rest/v1/products');

/// The catalog text search RPC (#701).
const _searchRpcPath = '/rest/v1/rpc/search_products';

bool _isSearch(http.BaseRequest r) => r.url.path.endsWith(_searchRpcPath);

/// Paging needs a total order: `name_he` has ties, `id` is the primary key (#522).
const _searchOrder = 'name_he.asc.nullslast,id.asc.nullslast';

void main() {
  group('ProductService', () {
    test('Product model correctly parses from JSON', () {
      final json = {
        'id': 'prod-1',
        'name_he': 'פסטו',
        'barcode': '7290123456789',
        'brand_id': 'brand-1',
        'brands': {'name_he': 'טרה'},
        'is_kosher': true,
      };

      final product = Product.fromJson(json);

      expect(product.id, 'prod-1');
      expect(product.nameHe, 'פסטו');
      expect(product.brandNameHe, 'טרה');
    });

    test('Product model handles null optional fields', () {
      final json = {
        'id': 'prod-2',
        'name_he': 'מוצר',
      };
      
      final product = Product.fromJson(json);
      
      expect(product.id, 'prod-2');
      expect(product.barcode, isNull);
      expect(product.brandNameHe, isNull);
    });

    test('maps the flat add_product_with_allergens RPC row shape', () {
      // The atomic insert RPC (issue #45) returns brand fields flattened as
      // `brand_name_he` / `brand_trust_score` (not the nested `brands` object
      // the REST select returns); the app reads only `brand_name_he` (#642).
      // addProduct maps that flat shape — assert the fields it reads so the
      // mapping can't silently drift.
      final row = <String, dynamic>{
        'id': 'new-id',
        'name_he': 'מוצר חדש',
        'barcode': '7290000000001',
        'brand_id': 'brand-9',
        'ingredients': 'מים, סוכר',
        'is_kosher': true,
        'image_url': null,
        'is_archived': false,
        'brand_name_he': 'תנובה',
        // Still returned by the RPC; the app ignores it (#642).
        'brand_trust_score': 1,
      };

      final product = Product(
        id: row['id'] as String,
        nameHe: row['name_he'] as String,
        barcode: row['barcode'] as String?,
        brandId: row['brand_id'] as String?,
        brandNameHe: row['brand_name_he'] as String?,
        imageUrl: row['image_url'] as String?,
        ingredients: row['ingredients'] as String?,
        isKosher: row['is_kosher'] as bool? ?? false,
        isArchived: row['is_archived'] as bool? ?? false,
      );

      expect(product.id, 'new-id');
      expect(product.nameHe, 'מוצר חדש');
      expect(product.brandNameHe, 'תנובה');
      expect(product.isKosher, isTrue);
    });

    test('Product allergen filtering works', () {
      final product = Product(
        id: 'prod-1',
        nameHe: 'מוצר',
        allergens: [
          ProductAllergen(allergenId: '1', allergenNameHe: 'גלוטן', severity: 'contains'),
          ProductAllergen(allergenId: '2', allergenNameHe: 'חלב', severity: 'may_contain'),
        ],
      );
      
      expect(product.containsAllergens.length, 1);
      expect(product.containsAllergens[0].allergenId, '1');
      expect(product.mayContainAllergens.length, 1);
      expect(product.mayContainAllergens[0].allergenId, '2');
    });
  });

  group('ProductService.searchProducts (#514, #522, #701)', () {
    test('an empty query asks the search function for every product, ordered '
        'by name_he then id', () async {
      final httpClient = _RecordingHttpClient((_) => '[]');

      await _serviceWith(httpClient).searchProducts('');

      final request = httpClient.requests.single;
      final uri = request.url;
      expect(uri.path, endsWith(_searchRpcPath));
      expect(request.method, 'POST');
      expect(jsonDecode(request.body), {'p_query': ''});
      expect(uri.queryParameters['order'], _searchOrder);
      expect(uri.queryParameters['select'], contains('brands(name_he)'));
      // The function hides archived rows and does the matching.
      expect(uri.queryParameters.containsKey('is_archived'), isFalse);
      expect(uri.queryParameters.containsKey('name_he'), isFalse);
    });

    test('a whitespace-only query is sent as empty', () async {
      final httpClient = _RecordingHttpClient((_) => '[]');

      await _serviceWith(httpClient).searchProducts('   ');

      expect(jsonDecode(httpClient.requests.single.body), {'p_query': ''});
    });

    test('a typed query sends the trimmed text and pages with a total order',
        () async {
      final httpClient = _RecordingHttpClient((_) => '[]');

      await _serviceWith(httpClient).searchProducts('  במבה אסם ', page: 1);

      final request = httpClient.requests.single;
      final uri = request.url;
      expect(jsonDecode(request.body), {'p_query': 'במבה אסם'});
      expect(uri.queryParameters['order'], _searchOrder);
      expect(uri.queryParameters['offset'], '20');
      expect(uri.queryParameters['limit'], '20');
    });

    test('sends %, _ and \\ verbatim', () async {
      final httpClient = _RecordingHttpClient((_) => '[]');

      await _serviceWith(httpClient).searchProducts(r'50%_a\b');

      expect(
        jsonDecode(httpClient.requests.single.body),
        {'p_query': r'50%_a\b'},
      );
    });

    test('keeps the server row order when attaching allergens', () async {
      final httpClient = _RecordingHttpClient((req) => _isSearch(req)
          ? jsonEncode([
              {'id': 'p1', 'name_he': 'סדרת בדיקה 01', 'brands': null},
              {'id': 'p2', 'name_he': 'סדרת בדיקה 02', 'brands': null},
              {'id': 'p3', 'name_he': 'סדרת בדיקה 12', 'brands': null},
            ])
          : jsonEncode([
              {
                'product_id': 'p3',
                'allergen_id': 'milk',
                'severity': 'contains',
                'allergens': {'name_he': 'חלב'},
              },
              {
                'product_id': 'p1',
                'allergen_id': 'gluten',
                'severity': 'may_contain',
                'allergens': {'name_he': 'גלוטן'},
              },
            ]));

      final results = await _serviceWith(httpClient).searchProducts('סדרת');

      expect(results.map((p) => p.nameHe),
          ['סדרת בדיקה 01', 'סדרת בדיקה 02', 'סדרת בדיקה 12']);
      expect(results.first.allergens.single.allergenId, 'gluten');
      expect(results.last.allergens.single.allergenId, 'milk');
    });
  });

  group('a typed barcode is looked up like a scan (#701)', () {
    test('a known barcode returns its product without calling the search '
        'function', () async {
      final httpClient = _RecordingHttpClient((req) => _isProducts(req)
          ? jsonEncode([
              {
                'id': 'p1',
                'name_he': 'במבה',
                'barcode': '7290000066318',
                'is_archived': false,
                'brands': null,
              },
            ])
          : '[]');

      final results =
          await _serviceWith(httpClient).searchProducts('7290000066318');

      expect(results.map((p) => p.id), ['p1']);
      final first = httpClient.requests.first.url;
      expect(first.path, endsWith('/rest/v1/products'));
      expect(first.queryParameters['barcode'], 'eq.7290000066318');
      expect(
        httpClient.requests.where((r) => r.url.path.endsWith(_searchRpcPath)),
        isEmpty,
      );
    });

    test('a UPC-A is looked up in its 13-digit form', () async {
      final httpClient = _RecordingHttpClient((_) => '[]');

      await _serviceWith(httpClient).searchProducts('036000291452');

      expect(
        httpClient.requests.first.url.queryParameters['barcode'],
        'eq.0036000291452',
      );
    });

    test('an unknown barcode returns an empty list', () async {
      final httpClient = _RecordingHttpClient((_) => '[]');

      final results =
          await _serviceWith(httpClient).searchProducts('7290000066318');

      expect(results, isEmpty);
    });

    test('an in-store code sends no request', () async {
      final httpClient = _RecordingHttpClient((_) => '[]');

      final results =
          await _serviceWith(httpClient).searchProducts('2000000000008');

      expect(results, isEmpty);
      expect(httpClient.requests, isEmpty);
    });

    test('later pages of a barcode are empty and send no request', () async {
      final httpClient = _RecordingHttpClient((_) => '[]');

      final results = await _serviceWith(httpClient)
          .searchProducts('7290000066318', page: 1);

      expect(results, isEmpty);
      expect(httpClient.requests, isEmpty);
    });
  });

  // PR #623 review / #175: the RPC attributes the queued review row to
  // auth.uid() (#506), so addProduct must establish a session first and must
  // not write anything when it cannot.
  group('ProductService.addProduct session pre-flight (#623)', () {
    test('a failed anonymous sign-in aborts before any write', () async {
      final httpClient = _AuthAwareHttpClient(signInFails: true);

      await expectLater(
        _addProductWith(httpClient),
        throwsA(isA<AddProductSessionException>()),
      );

      expect(httpClient.paths, [_signUpPath]);
      expect(httpClient.paths, isNot(contains(_rpcPath)));
      expect(httpClient.paths, isNot(contains(_brandsPath)));
    });

    test('without a session it signs in anonymously, then calls the RPC',
        () async {
      final httpClient = _AuthAwareHttpClient();

      final product = await _addProductWith(httpClient);

      expect(product.id, 'new-id');
      expect(httpClient.paths, [_signUpPath, _brandsPath, _rpcPath]);
      expect(
        httpClient.requests.last.headers['Authorization'],
        'Bearer ${_AuthAwareHttpClient.accessToken}',
        reason: 'the RPC must run as the new session, so auth.uid() is set',
      );
    });

    test('sends the photo paths as p_image_url and p_label_photo_path (#648)',
        () async {
      final httpClient = _AuthAwareHttpClient();
      await ProductService(
        SupabaseClient(
          'http://localhost',
          'anon-key',
          httpClient: httpClient,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      ).addProduct(
        nameHe: 'מוצר חדש',
        imageUrl: 'f0000000-0000-4000-8000-000000000000/1.jpeg',
        labelPhotoPath: 'f0000000-0000-4000-8000-000000000000/2.jpeg',
      );
      final body =
          jsonDecode(httpClient.requests.last.body) as Map<String, dynamic>;
      expect(httpClient.paths.last, _rpcPath);
      expect(
        body['p_image_url'],
        'f0000000-0000-4000-8000-000000000000/1.jpeg',
      );
      expect(
        body['p_label_photo_path'],
        'f0000000-0000-4000-8000-000000000000/2.jpeg',
      );
    });

    test('without photos both photo params are null (#648)', () async {
      final httpClient = _AuthAwareHttpClient();
      await _addProductWith(httpClient);
      final body =
          jsonDecode(httpClient.requests.last.body) as Map<String, dynamic>;
      expect(body, containsPair('p_label_photo_path', null));
      expect(body, containsPair('p_image_url', null));
    });
  });

  group('ProductService.addProduct time limits and request id (#703)', () {
    ProductService service(_AuthAwareHttpClient httpClient) => ProductService(
          SupabaseClient(
            'http://localhost',
            'anon-key',
            httpClient: httpClient,
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          ),
          timeouts: const SaveTimeouts(request: Duration(milliseconds: 50)),
        );

    test('sends the request id as p_request_id', () async {
      final httpClient = _AuthAwareHttpClient();
      await service(httpClient).addProduct(
        nameHe: 'מוצר חדש',
        requestId: '0b5f4d4e-6b8a-4f7e-9c1d-2a3b4c5d6e7f',
      );
      final body =
          jsonDecode(httpClient.requests.last.body) as Map<String, dynamic>;
      expect(body['p_request_id'], '0b5f4d4e-6b8a-4f7e-9c1d-2a3b4c5d6e7f');
    });

    test('without a request id p_request_id is null', () async {
      final httpClient = _AuthAwareHttpClient();
      await _addProductWith(httpClient);
      final body =
          jsonDecode(httpClient.requests.last.body) as Map<String, dynamic>;
      expect(body, containsPair('p_request_id', null));
    });

    test(
        'an RPC that never answers fails with an AddProductNoAnswerException, '
        'after onSaveSent', () async {
      final httpClient = _AuthAwareHttpClient(hangingPaths: {_rpcPath});
      final sentAt = <int>[];
      await expectLater(
        service(httpClient).addProduct(
          nameHe: 'מוצר חדש',
          onSaveSent: () => sentAt.add(httpClient.requests.length),
        ),
        throwsA(isA<AddProductNoAnswerException>()),
      );
      expect(sentAt, hasLength(1));
      expect(httpClient.paths.sublist(sentAt.single), [_rpcPath],
          reason: 'onSaveSent runs right before the RPC is sent');
    });

    test(
        'a brand lookup that never answers fails with a plain '
        'TimeoutException, without onSaveSent (PR #741 review)', () async {
      final httpClient = _AuthAwareHttpClient(hangingPaths: {_brandsPath});
      var sent = false;
      await expectLater(
        service(httpClient).addProduct(
          nameHe: 'מוצר חדש',
          brandName: 'תנובה',
          onSaveSent: () => sent = true,
        ),
        throwsA(
          isA<TimeoutException>()
              .having((e) => e, 'error', isNot(isA<AddProductNoAnswerException>())),
        ),
      );
      expect(httpClient.paths, isNot(contains(_rpcPath)));
      expect(sent, isFalse);
    });

    test('an injected session pre-flight replaces the anonymous sign-in',
        () async {
      final httpClient = _AuthAwareHttpClient();
      var ensured = 0;
      await ProductService(
        SupabaseClient(
          'http://localhost',
          'anon-key',
          httpClient: httpClient,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
        ensureSession: () async => ensured++,
      ).addProduct(nameHe: 'מוצר חדש');
      expect(ensured, 1);
      expect(httpClient.paths, isNot(contains(_signUpPath)));
    });
  });
}

const _signUpPath = '/auth/v1/signup';
const _rpcPath = '/rest/v1/rpc/add_product_with_allergens';
const _brandsPath = '/rest/v1/brands';

Future<Product> _addProductWith(_AuthAwareHttpClient httpClient) =>
    ProductService(
      SupabaseClient(
        'http://localhost',
        'anon-key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    ).addProduct(
      nameHe: 'מוצר חדש',
      brandName: 'תנובה',
      containAllergenIds: const ['milk'],
    );

/// Answers the anonymous sign-up (or fails it like an offline device), the
/// brand lookup and the add-product RPC, recording every request in order.
class _AuthAwareHttpClient extends http.BaseClient {
  _AuthAwareHttpClient({
    this.signInFails = false,
    this.hangingPaths = const <String>{},
  });

  final bool signInFails;
  final Set<String> hangingPaths;
  final List<http.Request> requests = [];

  List<String> get paths => [for (final r in requests) r.url.path];

  /// An unsigned JWT for an anonymous user; gotrue only decodes its payload.
  static final accessToken = [
    _b64({'alg': 'HS256', 'typ': 'JWT'}),
    _b64({
      'sub': 'anon-user-1',
      'role': 'authenticated',
      'is_anonymous': true,
      'exp': DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
          1000,
    }),
    'signature',
  ].join('.');

  static String _b64(Map<String, Object> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    final path = request.url.path;
    if (hangingPaths.contains(path)) {
      return Completer<http.StreamedResponse>().future;
    }
    if (path == _signUpPath) {
      if (signInFails) throw http.ClientException('offline', request.url);
      return _json(request, {
        'access_token': accessToken,
        'token_type': 'bearer',
        'expires_in': 3600,
        'refresh_token': 'refresh-token',
        'user': {
          'id': 'anon-user-1',
          'aud': 'authenticated',
          'role': 'authenticated',
          'app_metadata': <String, Object>{},
          'user_metadata': <String, Object>{},
          'created_at': '2026-12-24T00:00:00Z',
          'is_anonymous': true,
        },
      });
    }
    if (path == _brandsPath) return _json(request, {'id': 'brand-1'});
    if (path == _rpcPath) {
      return _json(request, [
        {'id': 'new-id', 'name_he': 'מוצר חדש', 'brand_id': 'brand-1'},
      ]);
    }
    return _json(request, <Object>[]);
  }

  http.StreamedResponse _json(http.BaseRequest request, Object body) =>
      http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(body))),
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );
}