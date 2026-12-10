// The real transport for the E2E seed (#428): a thin `dart:io` HttpClient
// implementation of [SendRequest]. It is the only place the service-role key
// is attached to a request; the key is never logged.
//
// No `package:` imports: the CLI runs on the plain Dart VM.

import 'dart:convert';
import 'dart:io';

import 'seed_plan.dart';
import 'seed_runner.dart';

/// Sends PostgREST requests with [client], authenticated with
/// [serviceRoleKey] (local stack only: the config guard refuses other hosts).
SendRequest httpSender(HttpClient client, {required String serviceRoleKey}) {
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
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    return PostgrestResponse(statusCode: res.statusCode, body: text);
  };
}
