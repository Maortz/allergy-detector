import 'dart:async';

import 'package:app/services/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/held_sign_up_client.dart';

void main() {
  group('AuthService guest sign-in (#702)', () {
    test('a second AuthService joins the sign-in in flight', () async {
      final stub = HeldSignUpClient();
      final client = heldSignUpSupabase(stub);

      final first = AuthService(client).ensureSession();
      await pumpEventQueue();
      final second = AuthService(client).ensureSession();
      await pumpEventQueue();

      expect(stub.signUps, 1);
      stub.release();
      expect((await first).id, 'anon-user-1');
      expect((await second).id, 'anon-user-1');
      expect(stub.signUps, 1);
    });

    test('a session that arrives later is seen by a new AuthService', () async {
      final stub = HeldSignUpClient();
      final client = heldSignUpSupabase(stub);
      final pending = AuthService(client).ensureSession();
      await pumpEventQueue();
      stub.release();
      await pending;

      final later = AuthService(client);
      expect(later.isAuthenticated, isTrue);
      expect(later.currentUserId, 'anon-user-1');
      expect((await later.ensureSession()).id, 'anon-user-1');
      expect(stub.signUps, 1);
    });

    test('bootstrapSession swallows a failure and a later ensureSession retries',
        () async {
      final stub = HeldSignUpClient()..failNextSignUps = 1;
      final client = heldSignUpSupabase(stub);

      await expectLater(AuthService(client).bootstrapSession(), completes);
      expect(AuthService(client).isAuthenticated, isFalse);

      final retry = AuthService(client).ensureSession();
      await pumpEventQueue();
      expect(stub.signUps, 2);
      stub.release();
      expect((await retry).id, 'anon-user-1');
    });

    test('clients do not share a sign-in', () async {
      final httpA = HeldSignUpClient();
      final httpB = HeldSignUpClient();
      // Never released: ignore the timeout these hit after the test ends.
      AuthService(heldSignUpSupabase(httpA)).ensureSession().ignore();
      AuthService(heldSignUpSupabase(httpB)).ensureSession().ignore();
      await pumpEventQueue();
      expect(httpA.signUps, 1);
      expect(httpB.signUps, 1);
    });

    testWidgets('a caller times out, and a late answer still makes one guest',
        (tester) async {
      final stub = HeldSignUpClient();
      final client = _fakeClockSupabase(stub);
      Object? error;
      AuthService(client).ensureSession().then<void>(
        (_) {},
        onError: (Object e) {
          error = e;
        },
      );
      await tester.pump();
      expect(stub.signUps, 1);

      await tester.pump(
        AuthService.signInTimeout - const Duration(seconds: 1),
      );
      expect(error, isNull);
      await tester.pump(const Duration(seconds: 2));
      expect(error, isA<TimeoutException>());
      expect(client.auth.currentSession, isNull);

      // The request is still running: the next write joins it instead of
      // sending a second sign-up, and gets the late answer.
      String? retriedUserId;
      AuthService(client)
          .ensureSession()
          .then((user) => retriedUserId = user.id);
      await tester.pump();
      expect(stub.signUps, 1);
      stub.release();
      await tester.pump();
      expect(retriedUserId, 'anon-user-1');
      expect(client.auth.currentUser?.id, 'anon-user-1');
      expect(stub.signUps, 1);
    });

    testWidgets('a sign-in that never answers is abandoned and the next write '
        'retries', (tester) async {
      final stub = HeldSignUpClient();
      final client = _fakeClockSupabase(stub);
      AuthService(client).ensureSession().ignore();
      await tester.pump();
      expect(stub.signUps, 1);

      await tester.pump(
        AuthService.signInAbandonAfter - const Duration(seconds: 1),
      );
      AuthService(client).ensureSession().ignore();
      await tester.pump();
      expect(stub.signUps, 1, reason: 'still shared before the bound');

      await tester.pump(const Duration(seconds: 2));
      String? retriedUserId;
      AuthService(client)
          .ensureSession()
          .then((user) => retriedUserId = user.id);
      await tester.pump();
      expect(stub.signUps, 2);
      stub.release();
      await tester.pump();
      expect(retriedUserId, 'anon-user-1');
    });
  });
}

/// A [SupabaseClient] on [stub] for testWidgets' fake clock. Not
/// heldSignUpSupabase: its tear-down dispose awaits a real isolate, which
/// never finishes under the fake clock.
SupabaseClient _fakeClockSupabase(HeldSignUpClient stub) => SupabaseClient(
      'http://localhost',
      'anon-key',
      httpClient: stub,
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
    );
