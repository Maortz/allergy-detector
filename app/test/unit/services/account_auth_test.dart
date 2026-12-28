import 'dart:async';

import 'package:app/services/account_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/fake_account_auth.dart';

void main() {
  group('classifySignInError (#647)', () {
    test('a fetch that never reached the server is network', () {
      expect(
        classifySignInError(AuthRetryableFetchException(message: 'x')),
        SignInFailure.network,
      );
    });

    test('a 5xx retryable fetch is unknown', () {
      expect(
        classifySignInError(
          AuthRetryableFetchException(message: 'x', statusCode: '503'),
        ),
        SignInFailure.unknown,
      );
    });

    test('a timeout is network', () {
      expect(classifySignInError(TimeoutException('t')), SignInFailure.network);
    });

    test('HTTP 429 is tooManyRequests', () {
      expect(
        classifySignInError(const AuthApiException('m', statusCode: '429')),
        SignInFailure.tooManyRequests,
      );
    });

    test('rate-limit codes are tooManyRequests', () {
      for (final code in [
        'over_email_send_rate_limit',
        'over_request_rate_limit',
      ]) {
        expect(
          classifySignInError(
            AuthApiException('m', statusCode: '400', code: code),
          ),
          SignInFailure.tooManyRequests,
        );
      }
    });

    test('otp_expired is wrongCode (the controller decides "expired")', () {
      expect(
        classifySignInError(
          const AuthApiException('m', statusCode: '403', code: 'otp_expired'),
        ),
        SignInFailure.wrongCode,
      );
    });

    test('invalid address codes are invalidEmail', () {
      for (final code in ['email_address_invalid', 'validation_failed']) {
        expect(
          classifySignInError(
            AuthApiException('m', statusCode: '400', code: code),
          ),
          SignInFailure.invalidEmail,
        );
      }
    });

    test('anything else is unknown', () {
      expect(classifySignInError(StateError('x')), SignInFailure.unknown);
    });
  });

  group('performLogout (#647, settings-profile §5.6)', () {
    test('no account clears the local profile', () async {
      var cleared = 0;
      expect(
        await performLogout(account: null, clearLocalProfile: () => cleared++),
        LogoutOutcome.profileCleared,
      );
      expect(cleared, 1);
    });

    test('a guest clears the local profile and is not signed out', () async {
      final account = FakeAccountAuth();
      var cleared = 0;
      expect(
        await performLogout(
          account: account,
          clearLocalProfile: () => cleared++,
        ),
        LogoutOutcome.profileCleared,
      );
      expect(cleared, 1);
      expect(account.signOutCalls, 0);
    });

    test(
      'a registered account signs out and keeps the local profile',
      () async {
        final account = FakeAccountAuth(registeredEmail: 'dana@example.com');
        var cleared = 0;
        expect(
          await performLogout(
            account: account,
            clearLocalProfile: () => cleared++,
          ),
          LogoutOutcome.signedOut,
        );
        expect(cleared, 0);
        expect(account.signOutCalls, 1);
        expect(account.isRegistered, isFalse);
      },
    );
  });

  group('performAccountDeletion (#654)', () {
    test('deletes the account and keeps the local profile', () async {
      final account = FakeAccountAuth(registeredEmail: 'dana@example.com');
      var cleared = 0;

      final deleted = await performAccountDeletion(
        account: account,
        clearLocalProfile: false,
        onClearLocalProfile: () => cleared++,
      );

      expect(deleted, isTrue);
      expect(account.deleteCalls, 1);
      expect(account.isRegistered, isFalse);
      expect(cleared, 0);
    });

    test('clears the local profile only when asked', () async {
      final account = FakeAccountAuth(registeredEmail: 'dana@example.com');
      var cleared = 0;

      final deleted = await performAccountDeletion(
        account: account,
        clearLocalProfile: true,
        onClearLocalProfile: () => cleared++,
      );

      expect(deleted, isTrue);
      expect(cleared, 1);
    });

    test('a failure keeps the account and the local profile', () async {
      final account = FakeAccountAuth(registeredEmail: 'dana@example.com')
        ..deleteError = const PostgrestException(message: 'down', code: '500');
      var cleared = 0;

      final deleted = await performAccountDeletion(
        account: account,
        clearLocalProfile: true,
        onClearLocalProfile: () => cleared++,
      );

      expect(deleted, isFalse);
      expect(account.isRegistered, isTrue);
      expect(cleared, 0);
    });

    test('a timeout is a failure too', () async {
      final account = FakeAccountAuth(registeredEmail: 'dana@example.com')
        ..deleteError = TimeoutException('no answer');

      expect(
        await performAccountDeletion(
          account: account,
          clearLocalProfile: false,
          onClearLocalProfile: () {},
        ),
        isFalse,
      );
      expect(account.isRegistered, isTrue);
    });
  });

  group('logoutKeepsProfile (#674)', () {
    test('no account does not keep the profile', () {
      expect(logoutKeepsProfile(null), isFalse);
    });

    test('a guest does not keep the profile', () {
      expect(logoutKeepsProfile(FakeAccountAuth()), isFalse);
    });

    test('a registered account keeps the profile', () {
      expect(
        logoutKeepsProfile(FakeAccountAuth(registeredEmail: 'dana@example.com')),
        isTrue,
      );
    });
  });

  test('CodeRequest compares by value', () {
    expect(
      const CodeRequest(email: 'a@b.co', route: CodeRoute.upgradeGuest),
      const CodeRequest(email: 'a@b.co', route: CodeRoute.upgradeGuest),
    );
  });
}
