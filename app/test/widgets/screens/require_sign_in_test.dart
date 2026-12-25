import 'package:app/core/app_keys.dart';
import 'package:app/core/app_locale.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/screens/sign_in_screen.dart';
import 'package:app/services/account_auth.dart';
import 'package:app/utils/require_sign_in.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_account_auth.dart';

/// A caller that continues only after [requireSignIn] says yes.
class _Host extends StatefulWidget {
  const _Host({required this.account});

  final AccountAuth account;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  bool _continued = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ElevatedButton(
              onPressed: () async {
                if (await requireSignIn(context, account: widget.account)) {
                  setState(() => _continued = true);
                }
              },
              child: const Text('continue'),
            ),
            Text(_continued ? 'continued' : 'waiting'),
          ],
        ),
      ),
    );
  }
}

Future<void> _pump(WidgetTester tester, FakeAccountAuth account) async {
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    AppServicesScope(
      services: E2EAppServices(),
      child: MaterialApp(
        locale: AppLocale.locale,
        supportedLocales: AppLocale.supportedLocales,
        localizationsDelegates: AppLocale.localizationsDelegates,
        home: _Host(account: account),
      ),
    ),
  );
}

Finder _key(String id) => find.byKey(ValueKey<String>(id));

void main() {
  group('requireSignIn (#647)', () {
    testWidgets('a registered account continues without the sign-in screen', (
      tester,
    ) async {
      await _pump(tester, FakeAccountAuth(registeredEmail: 'dana@example.com'));

      await tester.tap(find.text('continue'));
      await tester.pumpAndSettle();

      expect(find.byType(SignInScreen), findsNothing);
      expect(find.text('continued'), findsOneWidget);
    });

    testWidgets('a guest signs in and the caller continues', (tester) async {
      await _pump(tester, FakeAccountAuth());

      await tester.tap(find.text('continue'));
      await tester.pumpAndSettle();
      expect(find.byType(SignInScreen), findsOneWidget);

      await tester.enterText(_key(AppKeys.signInEmail), 'dana@example.com');
      await tester.tap(_key(AppKeys.signInSendCode));
      await tester.pumpAndSettle();
      await tester.enterText(_key(AppKeys.signInCode), '123456');
      await tester.tap(_key(AppKeys.signInVerify));
      await tester.pumpAndSettle();

      expect(find.text('continued'), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
    });

    testWidgets('backing out returns false', (tester) async {
      await _pump(tester, FakeAccountAuth());

      await tester.tap(find.text('continue'));
      await tester.pumpAndSettle();
      expect(find.byType(SignInScreen), findsOneWidget);

      // `pageBack()` looks for the English 'Back' tooltip; the app is Hebrew.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(find.text('waiting'), findsOneWidget);
    });
  });
}
