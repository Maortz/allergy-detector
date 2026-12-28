// Issue #656: ProductService follows merges and hides removed products from
// barcode lookup. A removed product found by id reads as not checked.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/services/product_service.dart';

/// Answers `products` requests from [rows] by their filter (`id=eq.`,
/// `barcode=eq.`, `id=in.(...)`) and `product_allergens` with `[]`, so the
/// tests run the real query chains. Private to this file on purpose (the same
/// construction is in `product_service_by_ids_test.dart`).
class _RowsHttpClient extends http.BaseClient {
  _RowsHttpClient(this.rows);

  final Map<String, Map<String, dynamic>> rows;
  final List<http.Request> requests = [];

  List<http.Request> get productRequests => [
        for (final r in requests)
          if (r.url.path.endsWith('/rest/v1/products')) r,
      ];

  List<Map<String, dynamic>> _answer(Uri url) {
    final id = url.queryParameters['id'];
    final barcode = url.queryParameters['barcode'];
    if (id != null && id.startsWith('eq.')) {
      return [?rows[id.substring(3)]];
    }
    if (id != null && id.startsWith('in.(')) {
      final ids = id
          .substring(4, id.length - 1)
          .split(',')
          .map((i) => i.replaceAll('"', ''));
      return [for (final i in ids) ?rows[i]];
    }
    if (barcode != null && barcode.startsWith('eq.')) {
      final code = barcode.substring(3);
      return [
        for (final row in rows.values)
          if (row['barcode'] == code) row,
      ];
    }
    return const [];
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    final body = request.url.path.endsWith('/rest/v1/products')
        ? jsonEncode(_answer(request.url))
        : '[]';
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      request: request,
      headers: {'content-type': 'application/json'},
    );
  }
}

ProductService _serviceWith(_RowsHttpClient httpClient) => ProductService(
      SupabaseClient(
        'http://localhost',
        'anon-key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );

const src = '11111111-1111-4111-8111-111111111111';
const tgt = '22222222-2222-4222-8222-222222222222';
const gone = '33333333-3333-4333-8333-333333333333';
const tgt2 = '44444444-4444-4444-8444-444444444444';
const hop = '55555555-5555-4555-8555-555555555555';

/// A `products` row as `select('*, brands(name_he)')` returns it.
Map<String, dynamic> _row(String id, [Map<String, dynamic> extra = const {}]) =>
    {
      'id': id,
      'name_he': 'מוצר $id',
      'barcode': null,
      'brand_id': null,
      'brands': null,
      'is_kosher': false,
      'is_archived': false,
      'verified': false,
      'merged_into': null,
      ...extra,
    };

Map<String, Map<String, dynamic>> _rows() => {
      src: _row(src, {
        'is_archived': true,
        'merged_into': tgt,
        'barcode': '7290000066318',
        'verified': true,
      }),
      tgt: _row(tgt, {'verified': true}),
      gone: _row(gone, {
        'is_archived': true,
        'barcode': '7290000066325',
        'verified': true,
      }),
      tgt2: _row(tgt2, {'is_archived': true}),
      hop: _row(hop, {'is_archived': true, 'merged_into': tgt2}),
    };

void main() {
  group('ProductService and moderated products (#656)', () {
    test('getById follows merged_into to the target', () async {
      final product = await _serviceWith(_RowsHttpClient(_rows())).getById(src);
      expect(product!.id, tgt);
      expect(product.verified, isTrue);
    });

    test('getById of a removed product returns it as not checked', () async {
      final product =
          await _serviceWith(_RowsHttpClient(_rows())).getById(gone);
      expect(product!.id, gone);
      expect(product.isArchived, isTrue);
      expect(product.verified, isFalse);
    });

    test('getById stops at a removed target', () async {
      final product = await _serviceWith(_RowsHttpClient(_rows())).getById(hop);
      expect(product!.id, tgt2);
      expect(product.isArchived, isTrue);
    });

    test('getById stops after three hops', () async {
      const ids = [
        'a0000000-0000-4000-8000-000000000000',
        'a1000000-0000-4000-8000-000000000000',
        'a2000000-0000-4000-8000-000000000000',
        'a3000000-0000-4000-8000-000000000000',
        'a4000000-0000-4000-8000-000000000000',
      ];
      final client = _RowsHttpClient({
        for (var i = 0; i < ids.length; i++)
          ids[i]: _row(ids[i], {
            'is_archived': true,
            if (i + 1 < ids.length) 'merged_into': ids[i + 1],
          }),
      });
      final product = await _serviceWith(client).getById(ids[0]);
      expect(product!.id, ids[3]);
      expect(client.productRequests, hasLength(4));
    });

    test('searchProduct: a removed barcode is not found', () async {
      expect(
        await _serviceWith(_RowsHttpClient(_rows()))
            .searchProduct('7290000066325'),
        isNull,
      );
    });

    test('searchProduct: a merged barcode leads to the target', () async {
      final product = await _serviceWith(_RowsHttpClient(_rows()))
          .searchProduct('7290000066318');
      expect(product!.id, tgt);
    });

    test('searchProduct: a barcode merged into a removed product is not '
        'found', () async {
      final rows = _rows();
      rows[hop] = {...rows[hop]!, 'barcode': '7290000066332'};
      expect(
        await _serviceWith(_RowsHttpClient(rows)).searchProduct('7290000066332'),
        isNull,
      );
    });

    test('getByIds also returns the targets of merged rows, in one extra '
        'request', () async {
      final client = _RowsHttpClient(_rows());
      final products = await _serviceWith(client).getByIds([src]);
      expect({for (final p in products) p.id}, {src, tgt});
      expect(client.productRequests, hasLength(2));

      final plain = _RowsHttpClient(_rows());
      await _serviceWith(plain).getByIds([tgt]);
      expect(plain.productRequests, hasLength(1));
    });

    test('isRemovedBarcode: a removed product\'s barcode is removed (#713)',
        () async {
      expect(
        await _serviceWith(_RowsHttpClient(_rows()))
            .isRemovedBarcode('7290000066325'),
        isTrue,
      );
    });

    test('isRemovedBarcode: a barcode merged into a removed product is '
        'removed (#713)', () async {
      final rows = _rows();
      rows[hop] = {...rows[hop]!, 'barcode': '7290000066332'};
      expect(
        await _serviceWith(_RowsHttpClient(rows))
            .isRemovedBarcode('7290000066332'),
        isTrue,
      );
    });

    test('isRemovedBarcode: a live product\'s barcode or an unknown one is '
        'not removed (#713)', () async {
      final rows = _rows();
      rows[tgt] = {...rows[tgt]!, 'barcode': '7290000000091'};
      final service = _serviceWith(_RowsHttpClient(rows));
      expect(await service.isRemovedBarcode('7290000000091'), isFalse);
      expect(await service.isRemovedBarcode('7290000066349'), isFalse);
    });

    test('isRemovedBarcode: a UPC-A is checked in its 13-digit form and only '
        'is_archived is selected (#713)', () async {
      final rows = _rows();
      rows[gone] = {...rows[gone]!, 'barcode': '0042100005264'};
      final client = _RowsHttpClient(rows);
      expect(await _serviceWith(client).isRemovedBarcode('042100005264'),
          isTrue);
      final query = client.productRequests.single.url.queryParameters;
      expect(query['barcode'], 'eq.0042100005264');
      expect(query['select'], 'is_archived');
    });

    test('isRemovedBarcode: an invalid barcode sends no request (#713)',
        () async {
      final client = _RowsHttpClient(_rows());
      expect(await _serviceWith(client).isRemovedBarcode('7290000066319'),
          isFalse);
      expect(client.requests, isEmpty);
    });
  });
}
