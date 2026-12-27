import 'dart:async';

import 'package:app/core/app_keys.dart';
import 'package:app/core/app_locale.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/services/account_auth.dart';
import 'package:app/utils/app_dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/fake_account_auth.dart';
import '../../helpers/test_fixtures.dart';

const _email = 'dana@example.com';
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

Future<void> _openDialog(WidgetTester tester) async {
  await tester.ensureVisible(_key(AppKeys.settingsDeleteAccount));
  await tester.pumpAndSettle();
  await tester.tap(_key(AppKeys.settingsDeleteAccount));
  await tester.pumpAndSettle();
}

Future<void> _confirm(WidgetTester tester, {bool clearProfile = false}) async {
  if (clearProfile) {
    await tester.tap(_key(AppKeys.deleteAccountClearProfile));
    await tester.pumpAndSettle();
  }
  await tester.tap(_key(AppKeys.deleteAccountConfirm));
  await tester.pumpAndSettle();
}

void main() {
  group('Settings account deletion (#654)', () {
    testWidgets('no account: no delete button', (tester) async {
      await _pumpSettings(tester, account: null, emitted: []);
      expect(_key(AppKeys.settingsDeleteAccount), findsNothing);
    });

    testWidgets('guest: no delete button', (tester) async {
      await _pumpSettings(tester, account: FakeAccountAuth(), emitted: []);
      expect(_key(AppKeys.settingsDeleteAccount), findsNothing);
      expect(find.text('מחיקת חשבון'), findsNothing);
    });

    testWidgets('registered: the button opens D-4, which says what is '
        'deleted and what stays', (tester) async {
      await _pumpSettings(
        tester,
        account: FakeAccountAuth(registeredEmail: _email),
        emitted: [],
      );
      expect(find.text('מחיקת חשבון'), findsOneWidget);

      await _openDialog(tester);

      expect(find.text('למחוק את החשבון?'), findsOneWidget);
      expect(find.text(deleteAccountBody), findsOneWidget);
      expect(find.text(deleteAccountClearProfileLabel), findsOneWidget);
      final box = tester.widget<CheckboxListTile>(
        _key(AppKeys.deleteAccountClearProfile),
      );
      expect(box.value, isFalse);
      expect(
        Directionality.of(tester.element(find.text('למחוק את החשבון?'))),
        TextDirection.rtl,
      );
    });

    testWidgets('cancel deletes nothing', (tester) async {
      final account = FakeAccountAuth(registeredEmail: _email);
      final emitted = <UserProfile>[];
      await _pumpSettings(tester, account: account, emitted: emitted);
      await _openDialog(tester);

      await tester.tap(find.widgetWithText(TextButton, 'ביטול'));
      await tester.pumpAndSettle();

      expect(account.deleteCalls, 0);
      expect(account.isRegistered, isTrue);
      expect(emitted, isEmpty);
    });

    testWidgets('confirm deletes the account, keeps the profile and stays a '
        'guest on Settings', (tester) async {
      final account = FakeAccountAuth(registeredEmail: _email);
      final emitted = <UserProfile>[];
      await _pumpSettings(tester, account: account, emitted: emitted);
      await _openDialog(tester);

      await _confirm(tester);

      expect(account.deleteCalls, 1);
      expect(emitted, isEmpty);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text(deleteAccountDoneMessage), findsOneWidget);
      expect(find.text(_guestSubtitle), findsOneWidget);
      expect(find.text(_email), findsNothing);
      expect(_key(AppKeys.settingsDeleteAccount), findsNothing);
    });

    testWidgets('ticking the box also clears the profile and pops to the '
        'root', (tester) async {
      final account = FakeAccountAuth(registeredEmail: _email);
      final emitted = <UserProfile>[];
      await _pumpSettings(tester, account: account, emitted: emitted);
      await _openDialog(tester);

      await _confirm(tester, clearProfile: true);

      expect(account.deleteCalls, 1);
      expect(emitted.single.hasCompletedOnboarding, isFalse);
      expect(emitted.single.selectedAllergenIds, isEmpty);
      expect(find.byType(SettingsScreen), findsNothing);
    });

    testWidgets('a failure keeps the account and the profile and says so', (
      tester,
    ) async {
      final account = FakeAccountAuth(registeredEmail: _email)
        ..deleteError = const PostgrestException(message: 'down', code: '500');
      final emitted = <UserProfile>[];
      await _pumpSettings(tester, account: account, emitted: emitted);
      await _openDialog(tester);

      await _confirm(tester, clearProfile: true);

      expect(account.deleteCalls, 1);
      expect(account.isRegistered, isTrue);
      expect(emitted, isEmpty);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text(deleteAccountFailedMessage), findsOneWidget);
      expect(find.text(_email), findsOneWidget);
      final button = tester.widget<TextButton>(
        find.descendant(
          of: _key(AppKeys.settingsDeleteAccount),
          matching: find.byWidgetPredicate((w) => w is TextButton),
        ),
      );
      expect(button.onPressed, isNotNull);
    });

    testWidgets('the button is busy while the server deletes', (tester) async {
      final gate = Completer<void>();
      final account = FakeAccountAuth(registeredEmail: _email)
        ..deleteGate = gate;
      await _pumpSettings(tester, account: account, emitted: []);
      await _openDialog(tester);

      await tester.tap(_key(AppKeys.deleteAccountConfirm));
      // The progress indicator never settles: pump frames, not pumpAndSettle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('מוחקים את החשבון…'), findsOneWidget);
      final button = tester.widget<TextButton>(
        find.descendant(
          of: _key(AppKeys.settingsDeleteAccount),
          matching: find.byWidgetPredicate((w) => w is TextButton),
        ),
      );
      expect(button.onPressed, isNull);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(deleteAccountDoneMessage), findsOneWidget);
    });
  });
}
