import 'package:app/core/app_keys.dart';
import 'package:app/core/app_locale.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/screens/sign_in_screen.dart';
import 'package:app/services/account_auth.dart';
import 'package:app/utils/app_dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_account_auth.dart';
import '../../helpers/test_fixtures.dart';

const _guestSubtitle =
    'גולשים כאורח. התחברות עם קוד במייל שומרת את התרומות שלך בכל מכשיר.';

Finder _key(String id) => find.byKey(ValueKey<String>(id));

/// Pushes Settings above a plain home route, as the user drawer does.
Future<void> _pumpSettings(
  WidgetTester tester, {
  required AccountAuth? account,
  required List<UserProfile> emitted,
}) async {
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    AppServicesScope(
      services: E2EAppServices(),
      child: MaterialApp(
        locale: AppLocale.locale,
        supportedLocales: AppLocale.supportedLocales,
        localizationsDelegates: AppLocale.localizationsDelegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SettingsScreen(
                      userProfile: TestFixtures.sampleProfile,
                      allergens: TestFixtures.sampleAllergens,
                      onProfileUpdated: emitted.add,
                      currentNavIndex: 0,
                      onNavIndexChanged: (_) {},
                      account: account,
                    ),
                  ),
                ),
                child: const Text('open settings'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open settings'));
  await tester.pumpAndSettle();
}

Future<void> _confirmLogout(WidgetTester tester) async {
  await tester.ensureVisible(find.text('התנתק מהחשבון'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('התנתק מהחשבון'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(TextButton, 'התנתק'));
  await tester.pumpAndSettle();
}

Future<void> _openLogoutDialog(WidgetTester tester) async {
  await tester.ensureVisible(find.text('התנתק מהחשבון'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('התנתק מהחשבון'));
  await tester.pumpAndSettle();
}

void main() {
  group('Settings account (#647)', () {
    testWidgets('no account: no account card', (tester) async {
      await _pumpSettings(tester, account: null, emitted: []);

      expect(find.text('חשבון'), findsNothing);
      expect(_key(AppKeys.settingsSignIn), findsNothing);
    });

    testWidgets('guest: card with the sign-in button', (tester) async {
      await _pumpSettings(tester, account: FakeAccountAuth(), emitted: []);

      expect(find.text(_guestSubtitle), findsOneWidget);
      await tester.ensureVisible(_key(AppKeys.settingsSignIn));
      await tester.tap(_key(AppKeys.settingsSignIn));
      await tester.pumpAndSettle();

      expect(find.byType(SignInScreen), findsOneWidget);
    });

    testWidgets('signing in returns to Settings with the address and a toast', (
      tester,
    ) async {
      await _pumpSettings(tester, account: FakeAccountAuth(), emitted: []);
      await tester.ensureVisible(_key(AppKeys.settingsSignIn));
      await tester.tap(_key(AppKeys.settingsSignIn));
      await tester.pumpAndSettle();

      await tester.enterText(_key(AppKeys.signInEmail), 'dana@example.com');
      await tester.tap(_key(AppKeys.signInSendCode));
      await tester.pumpAndSettle();
      await tester.enterText(_key(AppKeys.signInCode), '123456');
      await tester.tap(_key(AppKeys.signInVerify));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('החשבון מחובר לכתובת'), findsOneWidget);
      expect(find.text('dana@example.com'), findsOneWidget);
      expect(find.text('התחברת בהצלחה'), findsOneWidget);
    });

    testWidgets('registered: the address is shown LTR', (tester) async {
      await _pumpSettings(
        tester,
        account: FakeAccountAuth(registeredEmail: 'dana@example.com'),
        emitted: [],
      );

      expect(
        Directionality.of(tester.element(find.text('dana@example.com'))),
        TextDirection.ltr,
      );
      expect(_key(AppKeys.settingsSignIn), findsNothing);
    });

    testWidgets('the card follows account changes', (tester) async {
      final account = FakeAccountAuth();
      await _pumpSettings(tester, account: account, emitted: []);

      account.signInAs('dana@example.com');
      // The change event arrives in a microtask, then the card rebuilds.
      await tester.pumpAndSettle();

      expect(find.text('dana@example.com'), findsOneWidget);
    });

    testWidgets('registered logout signs out and keeps the profile', (
      tester,
    ) async {
      final account = FakeAccountAuth(registeredEmail: 'dana@example.com');
      final emitted = <UserProfile>[];
      await _pumpSettings(tester, account: account, emitted: emitted);

      await _confirmLogout(tester);

      expect(account.signOutCalls, 1);
      expect(emitted, isEmpty);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('התנתקת מהחשבון. הפרופיל נשמר במכשיר.'), findsOneWidget);
      expect(find.text(_guestSubtitle), findsOneWidget);
    });

    testWidgets('guest logout still clears the profile and pops to the root', (
      tester,
    ) async {
      final account = FakeAccountAuth();
      final emitted = <UserProfile>[];
      await _pumpSettings(tester, account: account, emitted: emitted);

      await _confirmLogout(tester);

      expect(account.signOutCalls, 0);
      expect(emitted.single.hasCompletedOnboarding, isFalse);
      expect(find.byType(SettingsScreen), findsNothing);
    });

    testWidgets('guest logout dialog says the profile will be deleted (#674)',
        (tester) async {
      await _pumpSettings(tester, account: FakeAccountAuth(), emitted: []);
      await _openLogoutDialog(tester);
      expect(find.text(logoutBodyClearsProfile), findsOneWidget);
      expect(find.text(logoutBodyKeepsProfile), findsNothing);
    });

    testWidgets('no account: the dialog says the profile will be deleted',
        (tester) async {
      await _pumpSettings(tester, account: null, emitted: []);
      await _openLogoutDialog(tester);
      expect(find.text(logoutBodyClearsProfile), findsOneWidget);
    });

    testWidgets('registered logout dialog says the profile stays (#674)',
        (tester) async {
      await _pumpSettings(
        tester,
        account: FakeAccountAuth(registeredEmail: 'dana@example.com'),
        emitted: [],
      );
      await _openLogoutDialog(tester);
      expect(find.text(logoutBodyKeepsProfile), findsOneWidget);
      expect(find.text(logoutBodyClearsProfile), findsNothing);
    });

    testWidgets('guest who signs in then taps logout sees the kept-profile body',
        (tester) async {
      final account = FakeAccountAuth();
      await _pumpSettings(tester, account: account, emitted: []);
      account.signInAs('dana@example.com');
      await tester.pumpAndSettle();
      await _openLogoutDialog(tester);
      expect(find.text(logoutBodyKeepsProfile), findsOneWidget);
    });
  });
}
