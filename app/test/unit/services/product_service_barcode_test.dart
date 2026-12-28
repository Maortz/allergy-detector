import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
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
    final body = request.url.path.endsWith('/rest/v1/products') ||
            request.url.path.endsWith('/rest/v1/rpc/search_products')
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

/// A `products` row as `select('*, brands(name_he)')` returns it: a kosher product.
Map<String, dynamic> _kosherRow({
  Object? isKosher = true,
  Object? isArchived = false,
}) =>
    {
      'id': 'p-bamba',
      'name_he': 'במבה',
      'barcode': '7290000066318',
      'brand_id': 'b-osem',
      'brands': {'name_he': 'אסם'},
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

const _milkMayContainRow = {
  'product_id': 'p-bamba',
  'allergen_id': 'milk',
  'severity': 'may_contain',
  'allergens': {'name_he': 'חלב', 'emoji': '🥛'},
};

/// Scans the kosher fixture whose `product_allergens` rows are
/// [allergenRows].
Future<Product> _scan(List<Map<String, Object?>> allergenRows) async {
  final product = await _serviceWith(_RecordingHttpClient(
    productsBody: jsonEncode([_kosherRow()]),
    productAllergensBody: jsonEncode(allergenRows),
  )).searchProduct('7290000066318');
  return product!;
}

AllergenStatus _statusFor(Set<String> selected, Product product) =>
    UserProfile(selectedAllergenIds: selected).statusFor(product);

void main() {
  group('ProductService.searchProduct (barcode lookup, #520)', () {
    test('maps is_kosher and the brand name of a kosher product', () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherRow()]),
        productAllergensBody: jsonEncode([_peanutRow]),
      );

      final product =
          await _serviceWith(httpClient).searchProduct('7290000066318');

      expect(product, isNotNull);
      expect(product!.isKosher, isTrue);
      expect(product.isArchived, isFalse);
      expect(product.id, 'p-bamba');
      expect(product.nameHe, 'במבה');
      expect(product.barcode, '7290000066318');
      expect(product.brandId, 'b-osem');
      expect(product.brandNameHe, 'אסם');
      expect(product.imageUrl, 'https://example.test/bamba.png');
      expect(product.ingredients, 'בוטנים, תירס');
      // The legacy id list is still filled alongside the severities (#495).
      expect(product.allergenIds, ['peanut']);

      final productsRequest = httpClient.requests.first;
      expect(productsRequest.url.path, endsWith('/rest/v1/products'));
      expect(productsRequest.url.queryParameters['barcode'], 'eq.7290000066318');
      expect(productsRequest.url.queryParameters['select'],
          contains('brands(name_he)'));
    });

    test('a removed (archived, not merged) product is not found (#656)',
        () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherRow(isArchived: true)]),
      );

      final product =
          await _serviceWith(httpClient).searchProduct('7290000066318');

      expect(product, isNull);
    });

    test('a brand-less, non-kosher row maps to no brand and no kosher mark',
        () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([
          {
            'id': 'p-plain',
            'name_he': 'מוצר ללא מותג',
            'barcode': '7290000000022',
            'brand_id': null,
            'brands': null,
            'is_kosher': null,
            'is_archived': false,
          },
        ]),
      );

      final product =
          await _serviceWith(httpClient).searchProduct('7290000000022');

      expect(product!.isKosher, isFalse);
      expect(product.brandNameHe, isNull);
      expect(product.allergenIds, isEmpty);
      expect(product.allergens, isEmpty);
    });

    test('an unknown valid barcode returns null without querying allergens',
        () async {
      final httpClient = _RecordingHttpClient(productsBody: '[]');

      final product =
          await _serviceWith(httpClient).searchProduct('7290000066318');

      expect(product, isNull);
      expect(httpClient.requests, hasLength(1));
    });

    test('an invalid barcode names no product and sends no request (#679)',
        () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherRow()]),
      );
      final service = _serviceWith(httpClient);

      expect(await service.searchProduct('0000'), isNull);
      expect(await service.searchProduct('7290000066319'), isNull);
      expect(
        await service.searchProduct('https://example.com/promo?id=1'),
        isNull,
      );
      expect(httpClient.requests, isEmpty);
    });

    test('a UPC-A is looked up in its 13-digit form (#679)', () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherRow()]),
      );

      await _serviceWith(httpClient).searchProduct('042100005264');

      expect(
        httpClient.requests.first.url.queryParameters['barcode'],
        'eq.0042100005264',
      );
    });
  });

  group('ProductService.searchProduct allergen severities (#495)', () {
    test('fills allergens with each row severity', () async {
      final product = await _scan([_peanutRow, _milkMayContainRow]);

      expect(product.containsAllergens.map((a) => a.allergenId), ['peanut']);
      expect(product.containsAllergens.single.allergenNameHe, 'בוטנים');
      expect(product.mayContainAllergens.map((a) => a.allergenId), ['milk']);
      expect(product.mayContainAllergens.single.allergenNameHe, 'חלב');
      expect(product.allergenIds, ['peanut', 'milk']);
    });

    test('a scanned product is Avoid / Caution / Unchecked against the profile',
        () async {
      final product = await _scan([_peanutRow, _milkMayContainRow]);

      expect(_statusFor({'peanut'}, product), AllergenStatus.avoid);
      expect(_statusFor({'milk'}, product), AllergenStatus.caution);
      expect(_statusFor({'peanut', 'milk'}, product), AllergenStatus.avoid);
      // The row has no verified column, so no match is "not checked" (#640).
      expect(_statusFor({'sesame'}, product), AllergenStatus.unchecked);
    });

    test('an allergen listed as both contains and may_contain stays Avoid',
        () async {
      final product = await _scan([
        _peanutRow,
        {..._peanutRow, 'severity': 'may_contain'},
      ]);

      expect(_statusFor({'peanut'}, product), AllergenStatus.avoid);
    });

    test('a row without a joined allergen name still counts', () async {
      final product = await _scan([
        {
          'product_id': 'p-bamba',
          'allergen_id': 'sesame',
          'severity': 'contains',
          'allergens': null,
        },
      ]);

      expect(product.containsAllergens.single.allergenNameHe, 'לא ידוע');
      expect(_statusFor({'sesame'}, product), AllergenStatus.avoid);
    });

    test('an unknown severity is treated as contains (fail-safe, #105)',
        () async {
      final product = await _scan([
        {..._peanutRow, 'severity': 'trace'},
      ]);

      expect(product.containsAllergens.single.severity, 'trace');
      expect(_statusFor({'peanut'}, product), AllergenStatus.avoid);
    });
  });

  group('shared row mapping stays in step across lookups (#520)', () {
    test('getById maps kosher, brand name and allergen severities', () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherRow()]),
        productAllergensBody: jsonEncode([_peanutRow]),
      );

      final product = await _serviceWith(httpClient).getById('p-bamba');

      expect(product!.isKosher, isTrue);
      expect(product.brandNameHe, 'אסם');
      expect(product.ingredients, 'בוטנים, תירס');
      expect(product.containsAllergens.single.allergenId, 'peanut');
      expect(product.containsAllergens.single.allergenNameHe, 'בוטנים');
    });

    test('searchProducts maps kosher, brand name and allergen severities',
        () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherRow()]),
        productAllergensBody: jsonEncode([_peanutRow]),
      );

      final results = await _serviceWith(httpClient).searchProducts('במבה');

      final product = results.single;
      expect(product.isKosher, isTrue);
      expect(product.brandNameHe, 'אסם');
      expect(product.ingredients, 'בוטנים, תירס');
      expect(product.containsAllergens.single.allergenId, 'peanut');
    });
  });

  group('no lookup reads the brand trust score (#642)', () {
    Future<String?> selectOf(
        Future<Object?> Function(ProductService service) lookup) async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherRow()]),
      );
      await lookup(_serviceWith(httpClient));
      return httpClient.requests.first.url.queryParameters['select'];
    }

    test('searchProduct selects only the brand name', () async {
      final select = await selectOf((s) => s.searchProduct('7290000066318'));
      expect(select, contains('brands(name_he)'));
      expect(select, isNot(contains('trust_score')));
    });

    test('getById selects only the brand name', () async {
      final select = await selectOf((s) => s.getById('p-bamba'));
      expect(select, contains('brands(name_he)'));
      expect(select, isNot(contains('trust_score')));
    });

    test('searchProducts selects only the brand name', () async {
      final select = await selectOf((s) => s.searchProducts('במבה'));
      expect(select, contains('brands(name_he)'));
      expect(select, isNot(contains('trust_score')));
    });
  });
}
