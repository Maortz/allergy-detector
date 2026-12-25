import 'dart:async';

import 'package:app/e2e/manual_clock.dart';
import 'package:app/services/account_auth.dart';
import 'package:app/services/sign_in_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/fake_account_auth.dart';

typedef _Harness = ({
  SignInController controller,
  FakeAccountAuth account,
  ManualClock clock,
});

/// Runs [body] with a fresh controller and disposes it at the end of the body
/// (not in a tear-down: the countdown's periodic timer must be gone before the
/// widget-test invariants are checked).
void _testController(
  String description,
  Future<void> Function(WidgetTester tester, _Harness h) body,
) {
  testWidgets(description, (tester) async {
    final clock = ManualClock(DateTime.utc(2026, 1, 15, 9));
    final account = FakeAccountAuth();
    final controller = SignInController(account: account, now: clock.now);
    await body(tester, (
      controller: controller,
      account: account,
      clock: clock,
    ));
    controller.dispose();
  });
}

Future<void> _toCodeStep(_Harness h) =>
    h.controller.submitEmail('dana@example.com');

void main() {
  group('SignInController (#647)', () {
    _testController('an invalid address is refused locally', (tester, h) async {
      await h.controller.submitEmail('dana@');

      expect(h.controller.failure, SignInFailure.invalidEmail);
      expect(h.account.requestedEmails, isEmpty);
      expect(h.controller.step, SignInStep.email);
    });

    _testController(
      'the address is trimmed and lower-cased, then the code step starts',
      (tester, h) async {
        await h.controller.submitEmail(' Dana@Example.com ');

        expect(h.account.requestedEmails, ['dana@example.com']);
        expect(h.controller.step, SignInStep.code);
        expect(h.controller.email, 'dana@example.com');
        expect(h.controller.resendSecondsLeft, 60);
        expect(h.controller.canResend, isFalse);
        expect(h.controller.failure, isNull);
      },
    );

    _testController('a service error on send keeps the email step', (
      tester,
      h,
    ) async {
      h.account.requestError = const AuthApiException('m', statusCode: '429');

      await _toCodeStep(h);

      expect(h.controller.failure, SignInFailure.tooManyRequests);
      expect(h.controller.step, SignInStep.email);
      expect(h.controller.busy, isFalse);
    });

    _testController('a second submit while busy is ignored', (tester, h) async {
      final gate = Completer<void>();
      h.account.requestGate = gate;

      unawaited(h.controller.submitEmail('dana@example.com'));
      unawaited(h.controller.submitEmail('dana@example.com'));
      expect(h.account.requestedEmails, hasLength(1));

      gate.complete();
      await tester.pump();
      expect(h.controller.step, SignInStep.code);
    });

    testWidgets('completing a request after dispose does not throw', (
      tester,
    ) async {
      final clock = ManualClock(DateTime.utc(2026, 1, 15, 9));
      final gate = Completer<void>();
      final account = FakeAccountAuth()..requestGate = gate;
      final controller = SignInController(account: account, now: clock.now);

      unawaited(controller.submitEmail('dana@example.com'));
      controller.dispose();
      gate.complete();
      await tester.pump();

      expect(tester.takeException(), isNull);
    });

    _testController('a short or non-numeric code is refused locally', (
      tester,
      h,
    ) async {
      await _toCodeStep(h);

      expect(await h.controller.submitCode('12345'), isFalse);
      expect(h.controller.failure, SignInFailure.incompleteCode);
      expect(await h.controller.submitCode('12a456'), isFalse);
      expect(h.controller.failure, SignInFailure.incompleteCode);
      expect(h.account.verifiedCodes, isEmpty);
    });

    _testController('a code pasted with spaces is accepted', (tester, h) async {
      await _toCodeStep(h);

      expect(await h.controller.submitCode('123 456'), isTrue);
      expect(h.account.verifiedCodes, ['123456']);
      expect(h.controller.step, SignInStep.done);
    });

    _testController('a wrong code within the lifetime is wrongCode', (
      tester,
      h,
    ) async {
      await _toCodeStep(h);

      expect(await h.controller.submitCode('654321'), isFalse);
      expect(h.controller.failure, SignInFailure.wrongCode);
      expect(h.controller.step, SignInStep.code);
    });

    _testController('the same error after the lifetime is expiredCode', (
      tester,
      h,
    ) async {
      await _toCodeStep(h);
      h.clock.advance(const Duration(hours: 1));

      expect(await h.controller.submitCode('654321'), isFalse);
      expect(h.controller.failure, SignInFailure.expiredCode);
    });

    _testController(
      'resend is locked for 60 seconds, then sends and restarts the wait',
      (tester, h) async {
        await _toCodeStep(h);

        h.clock.advance(const Duration(seconds: 59));
        await tester.pump(const Duration(seconds: 1));
        expect(h.controller.resendSecondsLeft, 1);
        expect(h.controller.canResend, isFalse);
        await h.controller.resend();
        expect(h.account.resendCalls, 0);

        h.clock.advance(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(h.controller.resendSecondsLeft, 0);
        expect(h.controller.canResend, isTrue);
        await h.controller.resend();
        expect(h.account.resendCalls, 1);
        expect(h.controller.resendSecondsLeft, 60);
      },
    );

    _testController('a failed resend shows the error and keeps the step', (
      tester,
      h,
    ) async {
      await _toCodeStep(h);
      h.clock.advance(const Duration(seconds: 60));
      await tester.pump(const Duration(seconds: 1));
      h.account.resendError = AuthRetryableFetchException(message: 'x');

      await h.controller.resend();

      expect(h.controller.failure, SignInFailure.network);
      expect(h.controller.step, SignInStep.code);
    });

    _testController('a frozen clock never notifies', (tester, h) async {
      await _toCodeStep(h);
      var count = 0;
      h.controller.addListener(() => count++);

      await tester.pump(const Duration(seconds: 5));

      expect(count, 0);
    });

    _testController('changeEmail goes back and clears the failure', (
      tester,
      h,
    ) async {
      await _toCodeStep(h);
      await h.controller.submitCode('654321');

      h.controller.changeEmail();

      expect(h.controller.step, SignInStep.email);
      expect(h.controller.failure, isNull);
      expect(h.controller.resendSecondsLeft, 0);
    });
  });
}
