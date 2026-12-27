import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'anonymous_signup_response.dart';

/// Holds gotrue's anonymous sign-up until [release], or answers it 500
/// while [failNextSignUps] > 0 (#702). Every other request goes to [other]
/// (default 404).
class HeldSignUpClient extends http.BaseClient {
  HeldSignUpClient({this.other});

  final Future<http.StreamedResponse> Function(http.BaseRequest request)? other;

  /// Sign-up requests received so far.
  int signUps = 0;

  /// The next this-many sign-ups are answered HTTP 500.
  int failNextSignUps = 0;

  final List<(http.BaseRequest, Completer<http.StreamedResponse>)> _held = [];

  bool get hasHeldSignUp => _held.isNotEmpty;

  /// Answers every held sign-up with the `anon-user-1` session.
  void release() {
    for (final (request, answer) in _held) {
      answer.complete(anonymousSignUpResponse(request));
    }
    _held.clear();
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request.method == 'POST' && request.url.path == anonymousSignUpPath) {
      signUps++;
      if (failNextSignUps > 0) {
        failNextSignUps--;
        return Future.value(http.StreamedResponse(
          Stream.value(utf8.encode('{"msg":"down"}')),
          500,
          request: request,
          headers: const {'content-type': 'application/json'},
        ));
      }
      final answer = Completer<http.StreamedResponse>();
      _held.add((request, answer));
      return answer.future;
    }
    final fallback = other;
    if (fallback != null) return fallback(request);
    return Future.value(http.StreamedResponse(
      Stream.value(utf8.encode('{"msg":"not stubbed"}')),
      404,
      request: request,
      headers: const {'content-type': 'application/json'},
    ));
  }
}

/// A [SupabaseClient] on [httpClient], disposed at tear-down.
SupabaseClient heldSignUpSupabase(HeldSignUpClient httpClient) {
  final client = SupabaseClient(
    'http://localhost',
    'anon-key',
    httpClient: httpClient,
    authOptions: const AuthClientOptions(
      autoRefreshToken: false,
      authFlowType: AuthFlowType.implicit,
    ),
  );
  addTearDown(client.dispose);
  return client;
}
