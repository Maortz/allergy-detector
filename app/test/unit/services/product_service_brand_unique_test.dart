import 'dart:convert';

import 'package:app/services/product_service.dart';
import '../../helpers/anonymous_signup_response.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// A PostgREST fake for `brands`. The exact-name lookup (`name_he=eq.…`)
/// finds nothing, as when the stored name differs in case or padding. The
/// brand insert fails with [insertStatus] / [insertCode] (the unique index
/// `brands_name_he_unique_idx`, #505). The `ilike` lookup that follows answers
/// with [ilikeRows].
class _UniqueIndexHttpClient extends http.BaseClient {
  _UniqueIndexHttpClient({
    this.ilikeRows = const [],
    this.insertStatus = 409,
    this.insertCode = '23505',
  });

  final List<Map<String, dynamic>> ilikeRows;
  final int insertStatus;
  final String insertCode;
  final List<http.Request> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    final path = request.url.path;
    if (path == anonymousSignUpPath) return anonymousSignUpResponse(request);
    String body;
    var status = 200;
    if (request.method == 'GET' && path.endsWith('/rest/v1/brands')) {
      body = jsonEncode(
        request.url.queryParameters.containsKey('name_he') &&
                request.url.queryParameters['name_he']!.startsWith('ilike.')
            ? ilikeRows
            : const <Object>[],
      );
    } else if (request.method == 'POST' && path.endsWith('/rest/v1/brands')) {
      status = insertStatus;
      body = jsonEncode({
        'code': insertCode,
        'message': 'duplicate key value violates unique constraint '
            '"brands_name_he_unique_idx"',
        'details': null,
        'hint': null,
      });
    } else if (path.endsWith('/rest/v1/rpc/add_product_with_allergens')) {
      status = 201;
      body = jsonEncode([
        {'id': 'p1', 'name_he': 'מוצר', 'brand_id': 'b-existing'},
      ]);
    } else {
      body = '[]';
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      status,
      request: request,
      headers: {'content-type': 'application/json'},
    );
  }
}

ProductService _serviceWith(_UniqueIndexHttpClient httpClient) =>
    ProductService(
      SupabaseClient(
        'http://localhost',
        'anon-key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );

Iterable<http.Request> _ilikeLookups(_UniqueIndexHttpClient c) =>
    c.requests.where((r) =>
        r.method == 'GET' &&
        (r.url.queryParameters['name_he'] ?? '').startsWith('ilike.'));

void main() {
  group('normalizedBrandName (lower(btrim(name_he)))', () {
    test('trims spaces and lower-cases', () {
      expect(normalizedBrandName('  Osem '), 'osem');
      expect(normalizedBrandName('OSEM'), normalizedBrandName('osem'));
      expect(normalizedBrandName('אסם'), 'אסם');
    });

    test('trims spaces only, like btrim, and keeps inner spaces', () {
      expect(normalizedBrandName('\tOsem'), '\tosem');
      expect(normalizedBrandName('Os  em'), 'os  em');
    });
  });

  group('addBrand on a unique violation (23505) reuses the existing row', () {
    test('returns the stored name of the row the index matched', () async {
      final httpClient = _UniqueIndexHttpClient(ilikeRows: const [
        {'id': 'b-1', 'name_he': 'Osem'},
      ]);

      final name = await _serviceWith(httpClient).addBrand('osem');

      expect(name, 'Osem');
      expect(
        httpClient.requests.where((r) => r.method == 'POST'),
        hasLength(1),
        reason: 'one insert attempt, no retry insert',
      );
      expect(_ilikeLookups(httpClient), hasLength(1));
    });

    test('matches a stored name with padding spaces', () async {
      final httpClient = _UniqueIndexHttpClient(ilikeRows: const [
        {'id': 'b-1', 'name_he': ' Osem '},
      ]);

      expect(await _serviceWith(httpClient).addBrand('osem'), ' Osem ');
    });

    test('skips a row that only contains the name', () async {
      final httpClient = _UniqueIndexHttpClient(ilikeRows: const [
        {'id': 'b-1', 'name_he': 'Osem Plus'},
        {'id': 'b-2', 'name_he': 'Osem'},
      ]);

      expect(await _serviceWith(httpClient).addBrand('osem'), 'Osem');
    });

    test('escapes LIKE wildcards in the lookup pattern', () async {
      final httpClient = _UniqueIndexHttpClient(ilikeRows: const [
        {'id': 'b-1', 'name_he': '100%_brand'},
      ]);

      await _serviceWith(httpClient).addBrand('100%_brand');

      expect(
        _ilikeLookups(httpClient).single.url.queryParameters['name_he'],
        r'ilike.%100\%\_brand%',
      );
    });

    test('rethrows when no row matches after the violation', () async {
      final httpClient = _UniqueIndexHttpClient();

      await expectLater(
        _serviceWith(httpClient).addBrand('osem'),
        throwsA(isA<PostgrestException>()
            .having((e) => e.code, 'code', '23505')),
      );
    });

    test('rethrows any other insert error without a lookup', () async {
      final httpClient = _UniqueIndexHttpClient(
        insertStatus: 403,
        insertCode: '42501',
      );

      await expectLater(
        _serviceWith(httpClient).addBrand('osem'),
        throwsA(isA<PostgrestException>()
            .having((e) => e.code, 'code', '42501')),
      );
      expect(_ilikeLookups(httpClient), isEmpty);
    });
  });

  group('addProduct on a unique violation (23505) links the existing brand',
      () {
    test('submits the existing brand id to the RPC', () async {
      final httpClient = _UniqueIndexHttpClient(ilikeRows: const [
        {'id': 'b-existing', 'name_he': 'Osem'},
      ]);

      await _serviceWith(httpClient)
          .addProduct(nameHe: 'מוצר', brandName: 'osem');

      final rpc = httpClient.requests.singleWhere(
          (r) => r.url.path.endsWith('/rpc/add_product_with_allergens'));
      expect((jsonDecode(rpc.body) as Map)['p_brand_id'], 'b-existing');
    });

    test('a violation with no matching row fails the submit', () async {
      final httpClient = _UniqueIndexHttpClient();

      await expectLater(
        _serviceWith(httpClient)
            .addProduct(nameHe: 'מוצר', brandName: 'osem'),
        throwsA(isA<PostgrestException>()),
      );
      expect(
        httpClient.requests
            .where((r) => r.url.path.endsWith('/rpc/add_product_with_allergens')),
        isEmpty,
      );
    });
  });
}
