// Issue #738: ensureSession renews an expired saved session first, and signs
// in the shared new guest when the server refuses the renewal.
import 'dart:async';
import 'dart:convert';

import 'package:app/services/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/anonymous_signup_response.dart';
import '../../helpers/session_json.dart';

const _savedUserId = 'saved-user';

/// How the simulated server answers the token renewal.
enum _Renewal { renews, refuses, offline, hangs }

/// Answers `/auth/v1/token` per [renewal] and the anonymous sign-up with the
/// `anon-user-1` guest; counts both. Everything else is 404.
class _RenewalServer extends http.BaseClient {
  _RenewalServer(this.renewal, {this.email});

  final _Renewal renewal;

  /// The saved account's email; null for a guest.
  final String? email;

  int renewals = 0;
  int signUps = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final path = request.url.path;
    if (path == '/auth/v1/token') {
      renewals++;
      switch (renewal) {
        case _Renewal.renews:
          return _json(
            request,
            200,
            sessionJson(
              userId: _savedUserId,
              expiresIn: const Duration(hours: 1),
              anonymous: email == null,
              email: email,
              refreshToken: 'renewed-refresh',
            ),
          );
        case _Renewal.refuses:
          return _json(
            request,
            400,
            '{"code":"refresh_token_not_found",'
            '"message":"Invalid Refresh Token: Refresh Token Not Found"}',
          );
        case _Renewal.offline:
          throw http.ClientException('offline', request.url);
        case _Renewal.hangs:
          return Completer<http.StreamedResponse>().future;
      }
    }
    if (request.method == 'POST' && path == anonymousSignUpPath) {
      signUps++;
      return anonymousSignUpResponse(request);
    }
    return _json(request, 404, '{"msg":"not stubbed"}');
  }

  http.StreamedResponse _json(
    http.BaseRequest request,
    int status,
    String body,
  ) =>
      http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        status,
        request: request,
        headers: const {
          'content-type': 'application/json',
          'x-supabase-api-version': '2024-01-01',
        },
      );
}

/// A client whose saved session for [_savedUserId] expired an hour ago, as
/// `supabase_flutter` restores it at start-up. [dispose] is false under
/// testWidgets' fake clock, where the dispose never finishes.
Future<SupabaseClient> _clientWithExpiredSession(
  _RenewalServer server, {
  bool dispose = true,
}) async {
  final client = SupabaseClient(
    'http://localhost',
    'anon-key',
    httpClient: server,
    authOptions: const AuthClientOptions(
      autoRefreshToken: false,
      authFlowType: AuthFlowType.implicit,
    ),
  );
  if (dispose) addTearDown(client.dispose);
  await client.auth.setInitialSession(
    sessionJson(
      userId: _savedUserId,
      expiresIn: const Duration(hours: -1),
      anonymous: server.email == null,
      email: server.email,
    ),
  );
  expect(client.auth.currentSession!.isExpired, isTrue);
  return client;
}

void main() {
  group('AuthService.ensureSession with an expired saved session (#738)', () {
    test('renews it and keeps the same user, without a new guest', () async {
      final server = _RenewalServer(_Renewal.renews);
      final client = await _clientWithExpiredSession(server);

      final user = await AuthService(client).ensureSession();

      expect(user.id, _savedUserId);
      expect(server.renewals, 1);
      expect(server.signUps, 0);
      expect(client.auth.currentSession!.isExpired, isFalse);
    });

    test('a renewal the server refuses signs in one new guest on the first '
        'call', () async {
      final server = _RenewalServer(_Renewal.refuses);
      final client = await _clientWithExpiredSession(server);

      final user = await AuthService(client).ensureSession();

      expect(user.id, 'anon-user-1');
      expect(server.renewals, 1);
      expect(server.signUps, 1);
      expect(client.auth.currentUser?.id, 'anon-user-1');
    });

    test('concurrent calls share the refused renewal and the one new guest',
        () async {
      final server = _RenewalServer(_Renewal.refuses);
      final client = await _clientWithExpiredSession(server);

      final users = await Future.wait([
        AuthService(client).ensureSession(),
        AuthService(client).ensureSession(),
      ]);

      expect(users.map((u) => u.id), everyElement('anon-user-1'));
      expect(server.renewals, 1);
      expect(server.signUps, 1);
    });

    test('a registered account whose renewal is refused becomes a guest, as '
        'the next write did before', () async {
      final server = _RenewalServer(_Renewal.refuses, email: 'dana@example.com');
      final client = await _clientWithExpiredSession(server);
      expect(AuthService(client).isRegistered, isTrue);

      final user = await AuthService(client).ensureSession();

      expect(user.id, 'anon-user-1');
      expect(user.isAnonymous, isTrue);
      expect(AuthService(client).isRegistered, isFalse);
    });

    test('a renewal that fails on the network keeps the saved session and '
        'signs in no guest', () async {
      final server = _RenewalServer(_Renewal.offline, email: 'dana@example.com');
      final client = await _clientWithExpiredSession(server);
      // gotrue reports a retryable refresh failure on this stream.
      final events = client.auth.onAuthStateChange.listen(
        (_) {},
        onError: (Object _) {},
      );
      addTearDown(events.cancel);

      // gotrue retries the refresh with real-time backoff for about 6 s.
      await expectLater(
        AuthService(client).ensureSession(),
        throwsA(isA<AuthRetryableFetchException>()),
      );

      expect(server.signUps, 0);
      expect(client.auth.currentUser?.id, _savedUserId);
      expect(AuthService(client).isRegistered, isTrue);
    }, timeout: const Timeout(Duration(seconds: 30)));

    testWidgets('a renewal that never answers fails the caller after '
        'signInTimeout', (tester) async {
      final server = _RenewalServer(_Renewal.hangs);
      final client = await _clientWithExpiredSession(server, dispose: false);
      Object? error;
      AuthService(client).ensureSession().then<void>(
        (_) {},
        onError: (Object e) {
          error = e;
        },
      );
      await tester.pump();
      expect(server.renewals, 1);

      await tester.pump(AuthService.signInTimeout - const Duration(seconds: 1));
      expect(error, isNull);
      await tester.pump(const Duration(seconds: 2));
      expect(error, isA<TimeoutException>());
      expect(server.signUps, 0);
      expect(client.auth.currentUser?.id, _savedUserId);
    });
  });
}
