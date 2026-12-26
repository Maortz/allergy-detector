import 'package:app/core/app_keys.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_account_auth.dart';

/// Drives animations frame by frame. Never `pumpAndSettle` here: the Scan
/// tab's laser animation repeats forever.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pumpHost(
  WidgetTester tester,
  FakeAccountAuth account,
  List<UserProfile> emitted,
) async {
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: MainContainer(
        userProfile: const UserProfile(hasCompletedOnboarding: true),
        allergens: const [],
        onProfileUpdated: emitted.add,
        account: account,
      ),
    ),
  );
}

Future<void> _openDrawer(WidgetTester tester) async {
  tester.firstState<ScaffoldState>(find.byType(Scaffold)).openDrawer();
  await _frames(tester);
}

Future<void> _drawerLogout(WidgetTester tester) async {
  await _openDrawer(tester);
  await tester.tap(find.text('התנתקות'));
  await _frames(tester);
  await tester.tap(find.widgetWithText(TextButton, 'התנתק'));
  await _frames(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('MainContainer account (#647)', () {
    testWidgets(
      'drawer logout of a registered account signs out and keeps the profile',
      (tester) async {
        final account = FakeAccountAuth(registeredEmail: 'dana@example.com');
        final emitted = <UserProfile>[];
        await _pumpHost(tester, account, emitted);

        await _drawerLogout(tester);

        expect(account.signOutCalls, 1);
        expect(emitted, isEmpty);
      },
    );

    testWidgets('drawer logout of a guest still clears the profile', (
      tester,
    ) async {
      final account = FakeAccountAuth();
      final emitted = <UserProfile>[];
      await _pumpHost(tester, account, emitted);

      await _drawerLogout(tester);

      expect(account.signOutCalls, 0);
      expect(emitted.single.hasCompletedOnboarding, isFalse);
    });

    testWidgets('Settings from the drawer gets the account', (tester) async {
      await _pumpHost(tester, FakeAccountAuth(), <UserProfile>[]);

      await _openDrawer(tester);
      await tester.tap(
        find.byKey(
          ValueKey<String>(
            AppKeys.userDrawerRow(DrawerDestination.profile.name),
          ),
        ),
      );
      await _frames(tester);

      expect(
        find.descendant(
          of: find.byType(SettingsScreen),
          matching: find.text('חשבון'),
        ),
        findsOneWidget,
      );
    });
  });
}
