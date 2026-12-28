import 'dart:async';
import 'dart:convert';

import 'package:app/services/account_auth.dart';
import 'package:app/services/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> _user(
  String id, {
  required bool anonymous,
  String? email,
  String? newEmail,
}) => {
  'id': id,
  'aud': 'authenticated',
  'created_at': '2026-01-01T00:00:00Z',
  'app_metadata': <String, dynamic>{},
  'user_metadata': <String, dynamic>{},
  'is_anonymous': anonymous,
  'email': ?email,
  'new_email': ?newEmail,
};

Map<String, dynamic> _session(Map<String, dynamic> user) => {
  'access_token': 'token-${user['id']}',
  'token_type': 'bearer',
  'expires_in': 3600,
  'refresh_token': 'refresh-${user['id']}',
  'user': user,
};

typedef _Call = ({String method, String path, Map<String, dynamic> body});

/// Answers the GoTrue endpoints [AuthService] calls (#647), recording every
/// request. Routes by method and path suffix.
class _GotrueStub extends http.BaseClient {
  /// POST /signup answers guest-1, guest-2, ...
  int guests = 0;

  /// POST /signup answers HTTP 500.
  bool signupFails = false;

  /// PUT /user answers 422 email_exists.
  bool emailExists = false;

  /// PUT /user answers 422 with this code.
  String? putUserErrorCode;

  /// POST /logout answers HTTP 500.
  bool logoutFails = false;

  /// Every call throws [http.ClientException].
  bool networkDown = false;

  /// POST /verify answer; null → 403 otp_expired.
  Map<String, dynamic> Function(Map<String, dynamic> body)? verify;

  /// POST /rest/v1/rpc/delete_my_account answers this status (#654).
  int deleteStatus = 204;

  final List<_Call> calls = <_Call>[];

  Iterable<_Call> where(String method, String suffix) =>
      calls.where((c) => c.method == method && c.path.endsWith(suffix));

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (networkDown) throw http.ClientException('offline', request.url);
    final typed = request as http.Request;
    final raw = typed.body;
    // An rpc() without params sends the JSON `null` (#654).
    final decoded = raw.isEmpty ? null : jsonDecode(raw);
    final body = decoded is Map
        ? decoded.cast<String, dynamic>()
        : <String, dynamic>{};
    final path = request.url.path;
    calls.add((method: request.method, path: path, body: body));

    http.StreamedResponse answer(int status, Object? json) =>
        http.StreamedResponse(
          Stream.value(utf8.encode(json == null ? '' : jsonEncode(json))),
          status,
          request: request,
          headers: const {
            'content-type': 'application/json',
            'x-supabase-api-version': '2024-01-01',
          },
        );

    final method = request.method;
    if (method == 'POST' && path.endsWith('/signup')) {
      if (signupFails) return answer(500, {'msg': 'down'});
      return answer(200, _session(_user('guest-${++guests}', anonymous: true)));
    }
    if (method == 'PUT' && path.endsWith('/user')) {
      if (emailExists) {
        return answer(422, {'code': 'email_exists', 'msg': 'exists'});
      }
      final code = putUserErrorCode;
      if (code != null) return answer(422, {'code': code, 'msg': 'bad'});
      return answer(
        200,
        _user('guest-$guests', anonymous: true, newEmail: body['email']),
      );
    }
    if (method == 'POST' && path.endsWith('/otp')) {
      return answer(200, <String, dynamic>{});
    }
    if (method == 'POST' && path.endsWith('/verify')) {
      final handler = verify;
      if (handler == null) {
        return answer(403, {
          'code': 'otp_expired',
          'msg': 'Token has expired or is invalid',
        });
      }
      return answer(200, handler(body));
    }
    if (method == 'POST' && path.endsWith('/logout')) {
      if (logoutFails) return answer(500, {'msg': 'down'});
      return answer(204, null);
    }
    if (method == 'POST' && path.endsWith('/rpc/delete_my_account')) {
      if (deleteStatus >= 400) {
        return answer(deleteStatus, {
          'code': '42501',
          'message': 'refused',
          'details': null,
          'hint': null,
        });
      }
      return answer(deleteStatus, null);
    }
    return answer(404, {'msg': 'not stubbed'});
  }
}

AuthService _service(_GotrueStub stub) {
  final client = SupabaseClient(
    'http://localhost',
    'anon-key',
    httpClient: stub,
    authOptions: const AuthClientOptions(
      autoRefreshToken: false,
      authFlowType: AuthFlowType.implicit,
    ),
  );
  addTearDown(client.dispose);
  return AuthService(client);
}

const _upgrade = CodeRequest(
  email: 'dana@example.com',
  route: CodeRoute.upgradeGuest,
);

/// Requests and verifies an upgrade of guest-1 to dana@example.com.
Future<void> _upgradeGuest(AuthService service, _GotrueStub stub) async {
  final request = await service.requestCode('dana@example.com');
  stub.verify = (b) => _session(
    _user('guest-1', anonymous: false, email: b['email'] as String?),
  );
  await service.verifyCode(request, '123456');
}

void main() {
  group('AuthService email code (#647)', () {
    test('requestCode upgrades the guest in place', () async {
      final stub = _GotrueStub();
      final service = _service(stub);
      await service.ensureSession();

      final r = await service.requestCode('dana@example.com');

      expect(r, _upgrade);
      final put = stub.where('PUT', '/user').single;
      expect(put.body['email'], 'dana@example.com');
      expect(stub.where('POST', '/otp'), isEmpty);
      expect(service.isRegistered, isFalse);
      expect(service.currentUserId, 'guest-1');
    });

    test(
      'requestCode signs in to an existing account on email_exists',
      () async {
        final stub = _GotrueStub()..emailExists = true;
        final service = _service(stub);
        await service.ensureSession();

        final r = await service.requestCode('dana@example.com');

        expect(r.route, CodeRoute.existingAccount);
        final otp = stub.where('POST', '/otp').single;
        expect(otp.body['email'], 'dana@example.com');
        expect(otp.body['create_user'], false);
      },
    );

    test('requestCode rethrows other API errors', () async {
      final stub = _GotrueStub()..putUserErrorCode = 'email_address_invalid';
      final service = _service(stub);
      await service.ensureSession();

      await expectLater(
        service.requestCode('dana@example.com'),
        throwsA(
          isA<AuthApiException>().having(
            (e) => e.code,
            'code',
            'email_address_invalid',
          ),
        ),
      );
      expect(stub.where('POST', '/otp'), isEmpty);
    });

    test(
      'requestCode starts a guest session first when there is none',
      () async {
        final stub = _GotrueStub();
        final service = _service(stub);

        await service.requestCode('dana@example.com');

        final signup = stub.calls.indexWhere(
          (c) => c.method == 'POST' && c.path.endsWith('/signup'),
        );
        final put = stub.calls.indexWhere(
          (c) => c.method == 'PUT' && c.path.endsWith('/user'),
        );
        expect(signup, isNonNegative);
        expect(put, greaterThan(signup));
      },
    );

    test('requestCode refuses an already registered account', () async {
      final stub = _GotrueStub();
      final service = _service(stub);
      await service.ensureSession();
      await _upgradeGuest(service, stub);

      await expectLater(
        service.requestCode('x@example.com'),
        throwsA(isA<AuthSessionException>()),
      );
    });

    test('verifyCode on the upgrade route keeps the guest id', () async {
      final stub = _GotrueStub();
      final service = _service(stub);
      await service.ensureSession();

      await _upgradeGuest(service, stub);

      final verify = stub.where('POST', '/verify').single;
      expect(verify.body['type'], 'email_change');
      expect(verify.body['token'], '123456');
      expect(verify.body['email'], 'dana@example.com');
      expect(service.isRegistered, isTrue);
      expect(service.currentUserId, 'guest-1');
      expect(service.registeredEmail, 'dana@example.com');
    });

    test('verifyCode on the existing-account route uses type email', () async {
      final stub = _GotrueStub()..emailExists = true;
      final service = _service(stub);
      await service.ensureSession();
      final r = await service.requestCode('dana@example.com');
      stub.verify = (b) => _session(
        _user('member-1', anonymous: false, email: b['email'] as String?),
      );

      await service.verifyCode(r, '123456');

      expect(stub.where('POST', '/verify').single.body['type'], 'email');
      expect(service.currentUserId, 'member-1');
    });

    test('a wrong code throws otp_expired and stays a guest', () async {
      final stub = _GotrueStub();
      final service = _service(stub);
      await service.ensureSession();
      final r = await service.requestCode('dana@example.com');

      await expectLater(
        service.verifyCode(r, '654321'),
        throwsA(
          isA<AuthApiException>().having((e) => e.code, 'code', 'otp_expired'),
        ),
      );
      expect(service.isRegistered, isFalse);
    });

    test(
      'verifyCode rejects a response without a registered session',
      () async {
        final stub = _GotrueStub();
        final service = _service(stub);
        await service.ensureSession();
        final r = await service.requestCode('dana@example.com');
        stub.verify = (_) => {'user': _user('guest-1', anonymous: true)};

        await expectLater(
          service.verifyCode(r, '123456'),
          throwsA(isA<AuthSessionException>()),
        );
      },
    );

    test('resendCode repeats the request on the same route', () async {
      final upgradeStub = _GotrueStub();
      final upgradeService = _service(upgradeStub);
      await upgradeService.ensureSession();
      final up = await upgradeService.requestCode('dana@example.com');
      await upgradeService.resendCode(up);
      final puts = upgradeStub.where('PUT', '/user').toList();
      expect(puts, hasLength(2));
      expect(puts.last.body['email'], 'dana@example.com');

      final existingStub = _GotrueStub()..emailExists = true;
      final existingService = _service(existingStub);
      await existingService.ensureSession();
      final ex = await existingService.requestCode('dana@example.com');
      await existingService.resendCode(ex);
      final otps = existingStub.where('POST', '/otp').toList();
      expect(otps, hasLength(2));
      expect(otps.last.body['create_user'], false);
    });

    test('signOut leaves a fresh guest session', () async {
      final stub = _GotrueStub();
      final service = _service(stub);
      await service.ensureSession();
      await _upgradeGuest(service, stub);

      await service.signOut();

      expect(stub.where('POST', '/logout'), hasLength(1));
      expect(stub.where('POST', '/signup'), hasLength(2));
      expect(service.isRegistered, isFalse);
      expect(service.currentUserId, 'guest-2');
    });

    test('signOut offline still leaves a guest', () async {
      final stub = _GotrueStub();
      final service = _service(stub);
      await service.ensureSession();
      await _upgradeGuest(service, stub);
      stub
        ..logoutFails = true
        ..signupFails = true;

      await service.signOut();

      expect(service.isRegistered, isFalse);
      expect(service.currentUser, isNull);
    });

    test('accountChanges emits after verifyCode', () async {
      final stub = _GotrueStub();
      final service = _service(stub);
      await service.ensureSession();
      var events = 0;
      final sub = service.accountChanges.listen((_) => events++);
      addTearDown(sub.cancel);

      await _upgradeGuest(service, stub);
      await pumpEventQueue();

      expect(events, greaterThanOrEqualTo(1));
    });

    test('deleteAccount deletes on the server, then leaves a new guest '
        '(#654)', () async {
      final stub = _GotrueStub();
      final service = _service(stub);
      await service.ensureSession();
      await _upgradeGuest(service, stub);

      await service.deleteAccount();

      final rpc = stub.calls.indexWhere(
        (c) => c.method == 'POST' && c.path.endsWith('/rpc/delete_my_account'),
      );
      final logout = stub.calls.indexWhere(
        (c) => c.method == 'POST' && c.path.endsWith('/logout'),
      );
      expect(rpc, isNonNegative);
      expect(logout, greaterThan(rpc));
      expect(service.isRegistered, isFalse);
      expect(service.currentUserId, 'guest-2');
    });

    test('a refused deletion throws and keeps the account (#654)', () async {
      final stub = _GotrueStub()..deleteStatus = 500;
      final service = _service(stub);
      await service.ensureSession();
      await _upgradeGuest(service, stub);

      await expectLater(
        service.deleteAccount(),
        throwsA(isA<PostgrestException>()),
      );

      expect(stub.where('POST', '/logout'), isEmpty);
      expect(service.isRegistered, isTrue);
      expect(service.currentUserId, 'guest-1');
    });

    test('a deletion offline throws and keeps the account (#654)', () async {
      final stub = _GotrueStub();
      final service = _service(stub);
      await service.ensureSession();
      await _upgradeGuest(service, stub);
      stub.networkDown = true;

      await expectLater(service.deleteAccount(), throwsA(isA<Exception>()));

      expect(service.isRegistered, isTrue);
    });

    test('a network failure surfaces as network', () async {
      final stub = _GotrueStub()..networkDown = true;
      final service = _service(stub);

      Object? error;
      try {
        await service.requestCode('dana@example.com');
      } catch (e) {
        error = e;
      }

      expect(error, isNotNull);
      expect(classifySignInError(error!), SignInFailure.network);
    });
  });
}
