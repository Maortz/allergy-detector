import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/models/brand.dart';
import 'package:app/services/brand_service.dart';

/// Records every PostgREST request and answers by HTTP method, so the tests
/// run the real `BrandService` query chains and the real row mapping.
class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient({
    this.getStatus = 200,
    this.getBody = '[]',
    this.postBody = const {},
    this.postStatus = 201,
  });

  final int getStatus;
  final String getBody;

  /// A JSON object: `.single()` asks for `application/vnd.pgrst.object+json`.
  final Map<String, dynamic> postBody;
  final int postStatus;
  final List<http.Request> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    final (status, body) = switch (request.method) {
      'GET' => (getStatus, getBody),
      'POST' => (postStatus, jsonEncode(postBody)),
      // PATCH / DELETE: postgrest maps an empty body to null.
      _ => (204, ''),
    };
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      status,
      request: request,
      headers: {'content-type': 'application/json'},
    );
  }
}

BrandService _serviceWith(_RecordingHttpClient httpClient) => BrandService(
      SupabaseClient(
        'http://localhost',
        'anon-key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );

Map<String, dynamic> _body(http.Request request) =>
    jsonDecode(request.body) as Map<String, dynamic>;

void main() {
  group('BrandService (#503)', () {
    test('fetchBrands orders by name_he and maps name_he, is_verified, '
        'last_updated', () async {
      final httpClient = _RecordingHttpClient(
        getBody: jsonEncode([
          {
            'id': 'b1',
            'name_he': 'תנובה',
            'name_en': 'Tnuva',
            'trust_score': 0.9,
            'logo_url': null,
            'external_source_id': null,
            'created_at': '2026-01-01T00:00:00+00:00',
            'is_verified': true,
            'last_updated': '2026-12-16T08:00:00+00:00',
            'notes': null,
          },
        ]),
      );

      final brands = await _serviceWith(httpClient).fetchBrands();

      final request = httpClient.requests.single;
      expect(request.url.path, endsWith('/rest/v1/brands'));
      expect(request.url.queryParameters['order'], startsWith('name_he.asc'));
      final brand = brands.single;
      expect(brand.id, 'b1');
      expect(brand.name, 'תנובה');
      expect(brand.isVerified, isTrue);
      expect(brand.lastUpdated, DateTime.utc(2026, 12, 16, 8));
      expect(brand.notes, isNull);
    });

    test('fetchBrands surfaces a PostgREST error', () async {
      final httpClient = _RecordingHttpClient(
        getStatus: 400,
        getBody: '{"code":"42703","message":"column brands.name does not exist",'
            '"details":null,"hint":null}',
      );

      expect(
        _serviceWith(httpClient).fetchBrands(),
        throwsA(isA<PostgrestException>()
            .having((e) => e.code, 'code', '42703')),
      );
    });

    test('saveBrand inserts a new brand with name_he, no id and no '
        'last_updated (the DB stamps it)', () async {
      final httpClient = _RecordingHttpClient(postBody: {
        'id': 'new',
        'name_he': 'מותג חדש',
        'is_verified': false,
        'last_updated': '2026-12-18T10:00:00+00:00',
      });

      final saved = await _serviceWith(httpClient)
          .saveBrand(const Brand(name: 'מותג חדש'));

      final request = httpClient.requests.single;
      expect(request.method, 'POST');
      expect(request.url.queryParameters['on_conflict'], 'id');
      final body = _body(request);
      expect(body['name_he'], 'מותג חדש');
      expect(body['is_verified'], isFalse);
      expect(body.containsKey('last_updated'), isFalse);
      expect(body.containsKey('id'), isFalse);
      expect(body.containsKey('name'), isFalse);
      expect(saved.id, 'new');
      expect(saved.name, 'מותג חדש');
      // The returned row carries the DB's stamp.
      expect(saved.lastUpdated, DateTime.utc(2026, 12, 18, 10));
    });

    test('saveBrand on an existing brand upserts on id with exactly the form '
        'columns', () async {
      final httpClient = _RecordingHttpClient(postBody: {
        'id': 'b1',
        'name_he': 'תנובה',
        'is_verified': true,
        'notes': 'n',
        'last_updated': '2026-12-18T10:00:00+00:00',
      });

      await _serviceWith(httpClient).saveBrand(
          const Brand(id: 'b1', name: 'תנובה', isVerified: true, notes: 'n'));

      final body = _body(httpClient.requests.single);
      expect(body.keys.toSet(), {
        'id',
        'name_he',
        'logo_url',
        'is_verified',
        'notes',
      });
      expect(body['id'], 'b1');
    });

    test('updateVerification patches only is_verified of one brand (the DB '
        'stamps last_updated)', () async {
      final httpClient = _RecordingHttpClient();

      await _serviceWith(httpClient).updateVerification('b1', true);

      final request = httpClient.requests.single;
      expect(request.method, 'PATCH');
      expect(request.url.queryParameters['id'], 'eq.b1');
      expect(_body(request), {'is_verified': true});
    });

    test('deleteBrand deletes by id', () async {
      final httpClient = _RecordingHttpClient();

      await _serviceWith(httpClient).deleteBrand('b1');

      final request = httpClient.requests.single;
      expect(request.method, 'DELETE');
      expect(request.url.queryParameters['id'], 'eq.b1');
    });
  });

  group('BrandService.saveBrand on a taken name (#505)', () {
    // brands_name_he_unique_idx: unique violation 23505, HTTP 409.
    const uniqueViolation = {
      'code': '23505',
      'message': 'duplicate key value violates unique constraint '
          '"brands_name_he_unique_idx"',
      'details': null,
      'hint': null,
    };

    test('a unique violation becomes DuplicateBrandException', () async {
      final httpClient =
          _RecordingHttpClient(postStatus: 409, postBody: uniqueViolation);

      await expectLater(
        _serviceWith(httpClient).saveBrand(const Brand(name: 'תנובה')),
        throwsA(isA<DuplicateBrandException>()),
      );
    });

    test('any other PostgREST error is rethrown unchanged', () async {
      final httpClient = _RecordingHttpClient(postStatus: 403, postBody: {
        ...uniqueViolation,
        'code': '42501',
        'message': 'new row violates row-level security policy',
      });

      await expectLater(
        _serviceWith(httpClient).saveBrand(const Brand(name: 'תנובה')),
        throwsA(isA<PostgrestException>()
            .having((e) => e.code, 'code', '42501')),
      );
    });
  });

  group('BrandService.fetchBrandNames (#505)', () {
    test('selects only name_he, ordered by name_he, and lists each name once',
        () async {
      final httpClient = _RecordingHttpClient(
        getBody: jsonEncode([
          {'name_he': 'אסם'},
          {'name_he': 'תנובה'},
          {'name_he': 'תנובה'},
        ]),
      );

      final names = await _serviceWith(httpClient).fetchBrandNames();

      final request = httpClient.requests.single;
      expect(request.url.path, endsWith('/rest/v1/brands'));
      expect(request.url.queryParameters['select'], 'name_he');
      expect(request.url.queryParameters['order'], startsWith('name_he.asc'));
      expect(names, ['אסם', 'תנובה']);
    });

    test('surfaces a PostgREST error', () async {
      final httpClient = _RecordingHttpClient(
        getStatus: 400,
        getBody: '{"code":"42703","message":"column brands.name_he does not '
            'exist","details":null,"hint":null}',
      );

      await expectLater(
        _serviceWith(httpClient).fetchBrandNames(),
        throwsA(isA<PostgrestException>()
            .having((e) => e.code, 'code', '42703')),
      );
    });
  });
}
