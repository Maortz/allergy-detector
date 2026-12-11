// The real transport for the E2E seed (#428): a thin `dart:io` HttpClient
// implementation of [SendRequest]. It is the only place the service-role key
// is attached to a request; the key is never logged.
//
// No `package:` imports: the CLI runs on the plain Dart VM.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'seed_plan.dart';
import 'seed_runner.dart';

/// How long to wait for a TCP connection to the local stack.
const seedConnectTimeout = Duration(seconds: 10);

/// How long to wait for one request's full response (status and body) once
/// connected. A wedged stack (PostgREST up, Postgres hung) would otherwise
/// hang the CLI and any E2E harness step calling it forever.
const seedResponseTimeout = Duration(seconds: 30);

/// An [HttpClient] for the seed CLI, with [seedConnectTimeout] applied.
HttpClient seedHttpClient() =>
    HttpClient()..connectionTimeout = seedConnectTimeout;

/// Sends PostgREST requests with [client], authenticated with
/// [serviceRoleKey] (local stack only: the config guard refuses other hosts).
///
/// A request whose response does not arrive within [responseTimeout] is
/// aborted and fails with a [TimeoutException].
SendRequest httpSender(
  HttpClient client, {
  required String serviceRoleKey,
  Duration responseTimeout = seedResponseTimeout,
}) {
  return (PostgrestRequest request) async {
    final req = await client.openUrl(request.method, request.uri);
    req.headers.set('apikey', serviceRoleKey);
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $serviceRoleKey');
    request.headers.forEach(req.headers.set);
    final body = request.body;
    if (body != null) {
      // Encode explicitly: IOSink.write() would encode Hebrew as Latin-1.
      final bytes = utf8.encode(body);
      req.headers.contentType = ContentType.json;
      req.contentLength = bytes.length;
      req.add(bytes);
    }

    Future<PostgrestResponse> exchange() async {
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      return PostgrestResponse(statusCode: res.statusCode, body: text);
    }

    return exchange().timeout(
      responseTimeout,
      onTimeout: () {
        final timeout = TimeoutException(
          '${request.method} ${request.uri.path}: no response',
          responseTimeout,
        );
        req.abort(timeout);
        throw timeout;
      },
    );
  };
}
