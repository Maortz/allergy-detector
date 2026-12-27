import 'package:app/main.dart';
import 'package:app/services/auth_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/held_sign_up_client.dart';

void main() {
  group('startApp (#702)', () {
    test('opens the app at once when the sign-in never answers', () async {
      final stub = HeldSignUpClient();
      final client = heldSignUpSupabase(stub);
      Widget? started;

      startApp(client, run: (app) => started = app);

      expect(started, isA<MyApp>()); // before any await
      await pumpEventQueue();
      expect(stub.signUps, 1);
      expect(stub.hasHeldSignUp, isTrue);

      // A write's pre-flight waits for the same sign-in (until it times out,
      // after this test ends).
      var writeReady = false;
      AuthService(client).ensureSession().then<void>(
            (_) => writeReady = true,
            onError: (Object _) {},
          );
      await pumpEventQueue();
      expect(writeReady, isFalse);
      expect(stub.signUps, 1);
    });

    test('a write during the start-up sign-in shares it', () async {
      final stub = HeldSignUpClient();
      final client = heldSignUpSupabase(stub);
      startApp(client, run: (_) {});
      await pumpEventQueue();

      final write = AuthService(client).ensureSession();
      await pumpEventQueue();
      stub.release();

      expect((await write).id, 'anon-user-1');
      expect(client.auth.currentUser?.id, 'anon-user-1');
      expect(stub.signUps, 1);
    });

    test('a failed start-up sign-in still opens the app', () async {
      final stub = HeldSignUpClient()..failNextSignUps = 1;
      final client = heldSignUpSupabase(stub);
      Widget? started;

      startApp(client, run: (app) => started = app);
      await pumpEventQueue();

      expect(started, isA<MyApp>());
      expect(stub.signUps, 1);
      expect(client.auth.currentSession, isNull);
    });

    test('a start with a session sends no sign-up', () async {
      final stub = HeldSignUpClient();
      final client = heldSignUpSupabase(stub);
      final first = AuthService(client).ensureSession();
      await pumpEventQueue();
      stub.release();
      await first;

      startApp(client, run: (_) {});
      await pumpEventQueue();

      expect(stub.signUps, 1);
    });
  });
}
