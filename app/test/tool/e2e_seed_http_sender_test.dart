import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_seed/http_sender.dart';
import '../../tool/e2e_seed/seed_plan.dart';

/// The base [HttpOverrides] creates a real dart:io client, bypassing the
/// flutter_test binding's global override that answers every request 400.
final class _RealHttp extends HttpOverrides {}

void main() {
  late HttpServer server;
  late HttpClient client;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    client = HttpOverrides.runWithHttpOverrides(HttpClient.new, _RealHttp());
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
  });

  PostgrestRequest getProducts() => PostgrestRequest(
        method: 'GET',
        uri: Uri.parse('http://127.0.0.1:${server.port}/rest/v1/products'),
      );

  test('the seed client has a connect timeout', () {
    final seedClient = seedHttpClient();
    addTearDown(() => seedClient.close(force: true));
    expect(seedClient.connectionTimeout, seedConnectTimeout);
  });

  test('a wedged backend times out instead of hanging', () async {
    // Accept the request but never answer: PostgREST up, Postgres hung.
    server.listen((_) {});
    final send = httpSender(
      client,
      serviceRoleKey: 'test-key',
      responseTimeout: const Duration(milliseconds: 100),
    );

    await expectLater(
      send(getProducts()),
      throwsA(isA<TimeoutException>()
          .having((e) => e.message, 'message', contains('GET /rest/v1/products'))
          .having((e) => e.message, 'message', isNot(contains('test-key')))),
    );
  });

  test('a prompt response is returned with credentials attached', () async {
    server.listen((req) {
      req.response
        ..statusCode = 200
        ..write('[${req.headers.value('apikey') == 'test-key'}]')
        ..close();
    });
    final send = httpSender(client, serviceRoleKey: 'test-key');

    final res = await send(getProducts());

    expect(res.statusCode, 200);
    expect(res.body, '[true]');
  });
}
