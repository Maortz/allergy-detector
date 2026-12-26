import 'dart:async';

import 'package:app/services/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';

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
      unawaited(AuthService(heldSignUpSupabase(httpA)).ensureSession());
      unawaited(AuthService(heldSignUpSupabase(httpB)).ensureSession());
      await pumpEventQueue();
      expect(httpA.signUps, 1);
      expect(httpB.signUps, 1);
    });
  });
}
