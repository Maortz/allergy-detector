import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/services/product_service.dart';

/// Answers every PostgREST request with a canned JSON body chosen by table, so
/// the tests run the real `.from().select().inFilter()` chain and the real row
/// mapping. Private to this file on purpose (the same helper exists in
/// `product_service_verified_test.dart`).
class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient({required this.productsBody});

  final String productsBody;
  final List<http.Request> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    final body = request.url.path.endsWith('/rest/v1/products')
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

const a = '11111111-1111-4111-8111-111111111111';
const b = '22222222-2222-4222-8222-222222222222';

_RecordingHttpClient _client() => _RecordingHttpClient(
      productsBody: jsonEncode([
        _row(a, {
          'verified': true,
          'product_allergens': [
            {
              'allergen_id': 'peanut',
              'severity': 'contains',
              'allergens': {'name_he': 'בוטנים'},
            },
          ],
        }),
        _row(b),
      ]),
    );

void main() {
  group('ProductService.getByIds (#641)', () {
    test('one request for all ids, allergens embedded', () async {
      final client = _client();
      final products = await _serviceWith(client).getByIds([a, b, a]);

      expect(client.requests, hasLength(1));
      final url = client.requests.single.url;
      expect(url.path, endsWith('/rest/v1/products'));
      expect(url.queryParameters['id'], startsWith('in.('));
      expect(url.queryParameters['id'], contains(a));
      expect(url.queryParameters['id'], contains(b));
      expect(url.queryParameters['select'], contains('product_allergens('));

      final byId = {for (final p in products) p.id: p};
      expect(byId[a]!.verified, isTrue);
      expect(byId[a]!.containsAllergens, hasLength(1));
      expect(byId[a]!.containsAllergens.single.allergenId, 'peanut');
      expect(byId[a]!.containsAllergens.single.allergenNameHe, 'בוטנים');
      expect(byId[b]!.verified, isFalse);
      expect(byId[b]!.allergens, isEmpty);
    });

    test('skips ids that are not uuids', () async {
      final client = _client();
      await _serviceWith(client).getByIds(['e2e-his02-01', a]);

      expect(client.requests, hasLength(1));
      expect(client.requests.single.url.queryParameters['id'],
          isNot(contains('e2e-his02-01')));
    });

    test('no valid id makes no request', () async {
      final client = _client();
      final service = _serviceWith(client);

      expect(await service.getByIds(['e2e-his02-01']), isEmpty);
      expect(await service.getByIds(const []), isEmpty);
      expect(client.requests, isEmpty);
    });
  });
}
