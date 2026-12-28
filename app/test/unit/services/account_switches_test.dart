import 'dart:async';

import 'package:app/services/account_switches.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_account_auth.dart';

void main() {
  group('accountSwitches (#673)', () {
    late FakeAccountAuth account;
    late int switches;
    late StreamSubscription<void> subscription;

    void listen() {
      switches = 0;
      subscription = accountSwitches(account).listen((_) => switches++);
      addTearDown(subscription.cancel);
    }

    setUp(() => account = FakeAccountAuth());

    test('a sign-in and a sign-out each emit once', () async {
      listen();
      account.signInAs('dana@example.com');
      await pumpEventQueue();
      expect(switches, 1);
      await account.signOut();
      await pumpEventQueue();
      expect(switches, 2);
    });

    test('a token refresh with the same account emits nothing', () async {
      account = FakeAccountAuth(registeredEmail: 'dana@example.com');
      listen();
      account.emitRefresh();
      account.signInAs('dana@example.com');
      await pumpEventQueue();
      expect(switches, 0);
    });

    test('the account at listen time is the baseline', () async {
      final stream = accountSwitches(account);
      account.signInAs('dana@example.com');
      await pumpEventQueue();
      switches = 0;
      subscription = stream.listen((_) => switches++);
      addTearDown(subscription.cancel);
      account.emitRefresh();
      await pumpEventQueue();
      expect(switches, 0);
    });

    test('an error is dropped and later switches still arrive', () async {
      final errors = <Object>[];
      switches = 0;
      subscription = accountSwitches(account)
          .listen((_) => switches++, onError: errors.add);
      addTearDown(subscription.cancel);
      account.emitError(Exception('refresh failed'));
      account.signInAs('dana@example.com');
      await pumpEventQueue();
      expect(errors, isEmpty);
      expect(switches, 1);
    });

    test('cancelling stops listening to the account', () async {
      listen();
      expect(account.hasListeners, isTrue);
      await subscription.cancel();
      expect(account.hasListeners, isFalse);
    });
  });
}
