import 'package:app/core/app_keys.dart';
import 'package:app/core/app_locale.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/e2e/manual_clock.dart';
import 'package:app/screens/sign_in_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/fake_account_auth.dart';

Future<ManualClock> _pump(
  WidgetTester tester,
  FakeAccountAuth account, {
  String? reason,
  ValueChanged<bool?>? onResult,
}) async {
  final clock = ManualClock(DateTime.utc(2026, 1, 15, 9));
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    AppServicesScope(
      services: E2EAppServices(clock: clock),
      child: MaterialApp(
        locale: AppLocale.locale,
        supportedLocales: AppLocale.supportedLocales,
        localizationsDelegates: AppLocale.localizationsDelegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  // Push first: `onResult?.call(await ...)` would skip the
                  // push entirely when no callback is given.
                  final result = await Navigator.of(context).push<bool>(
                    MaterialPageRoute(
                      builder: (_) =>
                          SignInScreen(account: account, reason: reason),
                    ),
                  );
                  onResult?.call(result);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return clock;
}

Finder _key(String id) => find.byKey(ValueKey<String>(id));

TextField _field(WidgetTester tester, String id) => tester.widget<TextField>(
  find.descendant(of: _key(id), matching: find.byType(TextField)),
);

Future<void> _sendCode(
  WidgetTester t, [
  String email = 'dana@example.com',
]) async {
  await t.enterText(_key(AppKeys.signInEmail), email);
  await t.tap(_key(AppKeys.signInSendCode));
  await t.pumpAndSettle();
}

Future<void> _verify(WidgetTester t, String code) async {
  await t.enterText(_key(AppKeys.signInCode), code);
  await t.tap(_key(AppKeys.signInVerify));
  await t.pumpAndSettle();
}

void main() {
  group('SignInScreen (#647)', () {
    testWidgets('email step: RTL screen, LTR email field, send button', (
      tester,
    ) async {
      await _pump(tester, FakeAccountAuth());

      expect(find.text('התחברות'), findsOneWidget);
      expect(find.text('כניסה עם קוד במייל'), findsOneWidget);
      final email = _field(tester, AppKeys.signInEmail);
      expect(email.textDirection, TextDirection.ltr);
      expect(email.keyboardType, TextInputType.emailAddress);
      expect(
        Directionality.of(tester.element(find.text('כניסה עם קוד במייל'))),
        TextDirection.rtl,
      );
      expect(_key(AppKeys.signInSendCode), findsOneWidget);
      expect(
        find.text('הפרופיל והאלרגנים שלך נשמרים במכשיר גם אחרי ההתחברות.'),
        findsOneWidget,
      );
    });

    testWidgets('an invalid address shows its message', (tester) async {
      final account = FakeAccountAuth();
      await _pump(tester, account);

      await _sendCode(tester, 'dana@');

      expect(find.text('נא להזין כתובת מייל תקינה'), findsOneWidget);
      expect(account.requestedEmails, isEmpty);
    });

    testWidgets('sending shows the code step with the address and a locked '
        'resend', (tester) async {
      await _pump(tester, FakeAccountAuth());

      await _sendCode(tester);

      expect(find.text('הזנת הקוד'), findsOneWidget);
      expect(find.text('dana@example.com'), findsOneWidget);
      expect(find.text('שליחת קוד חדש בעוד 60 שניות'), findsOneWidget);
      final resend = tester.widget<TextButton>(
        find.descendant(
          of: _key(AppKeys.signInResend),
          matching: find.byType(TextButton),
        ),
      );
      expect(resend.onPressed, isNull);
    });

    testWidgets('the code field keeps digits only, at most 6', (tester) async {
      await _pump(tester, FakeAccountAuth());
      await _sendCode(tester);

      await tester.enterText(_key(AppKeys.signInCode), 'ab12 34567');
      await tester.pump();

      final code = _field(tester, AppKeys.signInCode);
      expect(code.controller!.text, '123456');
      expect(code.textDirection, TextDirection.ltr);
    });

    testWidgets('a wrong code shows the wrong-code message', (tester) async {
      await _pump(tester, FakeAccountAuth());
      await _sendCode(tester);

      await _verify(tester, '654321');

      expect(find.text('הקוד שגוי. נא לבדוק ולנסות שוב'), findsOneWidget);
      expect(find.text('הזנת הקוד'), findsOneWidget);
    });

    testWidgets('an expired code shows the expired message', (tester) async {
      final clock = await _pump(tester, FakeAccountAuth());
      await _sendCode(tester);
      clock.advance(const Duration(hours: 1));

      await _verify(tester, '654321');

      expect(find.text('תוקף הקוד פג. נא לבקש קוד חדש'), findsOneWidget);
    });

    testWidgets('the right code pops with true', (tester) async {
      bool? result;
      await _pump(tester, FakeAccountAuth(), onResult: (r) => result = r);
      await _sendCode(tester);

      await _verify(tester, '123456');

      expect(result, isTrue);
      expect(find.byType(SignInScreen), findsNothing);
    });

    testWidgets('no network shows the network message', (tester) async {
      final account = FakeAccountAuth()
        ..requestError = AuthRetryableFetchException(message: 'x');
      await _pump(tester, account);

      await _sendCode(tester);

      expect(
        find.text('אין חיבור לאינטרנט. נא לבדוק את החיבור ולנסות שוב'),
        findsOneWidget,
      );
    });

    testWidgets('too many requests shows its message', (tester) async {
      final account = FakeAccountAuth()
        ..requestError = const AuthApiException('m', statusCode: '429');
      await _pump(tester, account);

      await _sendCode(tester);

      expect(
        find.text('יותר מדי ניסיונות. נא לחכות מעט ולנסות שוב'),
        findsOneWidget,
      );
    });

    testWidgets('resend unlocks after the wait', (tester) async {
      final account = FakeAccountAuth();
      final clock = await _pump(tester, account);
      await _sendCode(tester);

      clock.advance(const Duration(seconds: 60));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('שליחת קוד חדש'), findsOneWidget);

      await tester.tap(_key(AppKeys.signInResend));
      await tester.pumpAndSettle();

      expect(account.resendCalls, 1);
      expect(find.text('שליחת קוד חדש בעוד 60 שניות'), findsOneWidget);
    });

    testWidgets(
      'changing the address returns to the email step with the address kept',
      (tester) async {
        await _pump(tester, FakeAccountAuth());
        await _sendCode(tester);

        await tester.tap(find.text('שינוי כתובת המייל'));
        await tester.pumpAndSettle();

        expect(find.text('כניסה עם קוד במייל'), findsOneWidget);
        expect(
          _field(tester, AppKeys.signInEmail).controller!.text,
          'dana@example.com',
        );
      },
    );

    testWidgets('the reason is shown above the form', (tester) async {
      await _pump(
        tester,
        FakeAccountAuth(),
        reason: 'כדי להוסיף מוצר יש להתחבר',
      );

      expect(find.text('כדי להוסיף מוצר יש להתחבר'), findsOneWidget);
    });

    testWidgets('neither the code nor the address is printed', (tester) async {
      final printed = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) printed.add(message);
      };
      // Restored in the body: the binding checks debugPrint is unchanged
      // before tear-downs run.
      try {
        await _pump(tester, FakeAccountAuth());
        await _sendCode(tester);
        await _verify(tester, '654321');
        await _verify(tester, '123456');
      } finally {
        debugPrint = original;
      }

      for (final line in printed) {
        expect(line, isNot(contains('123456')));
        expect(line, isNot(contains('654321')));
        expect(line, isNot(contains('dana@example.com')));
      }
    });

    test('resendLabel', () {
      expect(resendLabel(0), 'שליחת קוד חדש');
      expect(resendLabel(1), 'שליחת קוד חדש בעוד שנייה');
      expect(resendLabel(42), 'שליחת קוד חדש בעוד 42 שניות');
    });
  });
}
