import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../../test_fixtures/e2e_fixture_data.dart';
import '../../tool/e2e_seed/seed_plan.dart';
import '../../tool/e2e_seed/seed_runner.dart';

final _rest = Uri.parse('http://127.0.0.1:54321/rest/v1');
const _uid = '0f8b2c4e-1d2a-4b3c-9e8f-0123456789ab';

/// Records every request; answers from [responses] in order, then 201s.
class _FakeBackend {
  _FakeBackend(this.responses);
  final List<PostgrestResponse> responses;
  final requests = <PostgrestRequest>[];

  Future<PostgrestResponse> send(PostgrestRequest r) async {
    requests.add(r);
    return requests.length <= responses.length
        ? responses[requests.length - 1]
        : const PostgrestResponse(statusCode: 201, body: '');
  }

  List<String> get trace => requests
      .map((r) => '${r.method} ${r.uri.pathSegments.last}')
      .toList();
}

PostgrestResponse _ok(Object json) =>
    PostgrestResponse(statusCode: 200, body: jsonEncode(json));

void main() {
  test('scope query, then purge (feedback first), then writes', () async {
    final backend = _FakeBackend([
      _ok([
        {'id': 'e2e00000-0000-4000-8002-000000000001'},
        {'id': 'deadbeef-0000-4000-8000-000000000001'},
      ]),
    ]);
    final summary = await runSeed(send: backend.send, restUrl: _rest);

    expect(backend.trace, [
      'GET products',
      'DELETE feedback_reports',
      'DELETE products',
      'DELETE pending_reviews',
      'POST brands',
      'DELETE brands',
      'POST products',
      'POST product_allergens',
      'POST pending_reviews',
    ]);
    expect(backend.requests[1].uri.queryParameters['product_id'],
        'in.(deadbeef-0000-4000-8000-000000000001,'
        'e2e00000-0000-4000-8002-000000000001)');
    expect(summary.purgedProducts, 2);
    expect(summary.rowsWritten, {
      'brands': E2eBrands.all.length,
      'products': E2eProducts.all.length,
      'product_allergens':
          E2eProducts.all.fold<int>(0, (n, p) => n + p.allergens.length),
      'pending_reviews': E2ePendingReviews.all.length,
    });
  });

  test('an empty scope skips the product purge', () async {
    final backend = _FakeBackend([_ok([])]);
    final summary = await runSeed(send: backend.send, restUrl: _rest);
    expect(backend.trace.take(2), ['GET products', 'DELETE pending_reviews']);
    expect(summary.purgedProducts, 0);
  });

  test('stops at the first failing step and reports it', () async {
    final backend = _FakeBackend([
      _ok([]),
      const PostgrestResponse(statusCode: 201, body: ''),
      const PostgrestResponse(statusCode: 409, body: '{"code":"23505"}'),
    ]);
    await expectLater(
      runSeed(send: backend.send, restUrl: _rest),
      throwsA(isA<SeedFailure>()
          .having((f) => f.statusCode, 'statusCode', 409)
          .having((f) => f.step, 'step', contains('brands'))),
    );
    expect(backend.requests, hasLength(3));
  });

  test('a non-list scope body is a failure, not an empty scope', () async {
    final backend = _FakeBackend([_ok({'message': 'oops'})]);
    await expectLater(runSeed(send: backend.send, restUrl: _rest),
        throwsA(isA<SeedFailure>()));
    expect(backend.requests, hasLength(1));
  });

  group('setAdmin', () {
    test('patches the profile row', () async {
      final backend = _FakeBackend([
        _ok([
          {'id': _uid, 'is_admin': true},
        ]),
      ]);
      await setAdmin(send: backend.send, restUrl: _rest, uid: _uid, isAdmin: true);
      final req = backend.requests.single;
      expect(req.method, 'PATCH');
      expect(req.uri.queryParameters, {'id': 'eq.$_uid'});
      expect(jsonDecode(req.body!), {'is_admin': true});
    });

    test('a uid without a profiles row fails loudly', () async {
      final backend = _FakeBackend([_ok([])]);
      await expectLater(
        setAdmin(send: backend.send, restUrl: _rest, uid: _uid, isAdmin: true),
        throwsA(isA<SeedFailure>()
            .having((f) => f.body, 'body', contains('no profiles row'))),
      );
    });
  });

  test('requests never carry credentials (the sender adds them)', () async {
    final backend = _FakeBackend([_ok([])]);
    await runSeed(send: backend.send, restUrl: _rest);
    for (final r in backend.requests) {
      expect(r.headers.keys.map((k) => k.toLowerCase()),
          isNot(anyOf(contains('apikey'), contains('authorization'))));
    }
  });
}
