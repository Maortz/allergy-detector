import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/prefs_keys.dart';
import 'package:app/main.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/admin_navigation_drawer.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/widgets/brand_app_bar.dart';
import '../../helpers/fake_account_auth.dart';
import '../../helpers/test_fixtures.dart';

const _adminEmail = 'admin@example.com';

// Never pumpAndSettle: MainContainer's Scan tab laser repeats forever.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The server side of the admin check: only [_adminEmail] is an admin. The
/// account is read when the check starts, as `fetchIsAdmin` reads the
/// current user before its request.
class _AdminServer {
  _AdminServer(this.account);

  final FakeAccountAuth account;
  int calls = 0;

  /// When set, checks wait for it before answering.
  Completer<void>? gate;

  Future<bool> check() async {
    calls++;
    final email = account.registeredEmail;
    final pending = gate;
    if (pending != null) await pending.future;
    return email == _adminEmail;
  }
}

Future<void> _pumpShell(
    WidgetTester tester, FakeAccountAuth account, _AdminServer server) async {
  SharedPreferences.setMockInitialValues({
    PrefsKeys.selectedAllergenIds: ['1', '2'],
    PrefsKeys.hasCompletedOnboarding: true,
    PrefsKeys.allergenCatalog: jsonEncode(
        TestFixtures.sampleAllergens.map((a) => a.toJson()).toList()),
  });
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    home: AppShell(
      onThemeModeChanged: (_) {},
      fetchAllergens: () => Completer<List<Allergen>>().future,
      fetchIsAdmin: server.check,
      account: account,
    ),
  ));
  await _frames(tester);
}

UserProfile _shellProfile(WidgetTester tester) =>
    tester.widget<MainContainer>(find.byType(MainContainer)).userProfile;

Future<void> _openDrawer(WidgetTester tester) async {
  tester.firstState<ScaffoldState>(find.byType(Scaffold)).openDrawer();
  await _frames(tester);
}

void main() {
  group('admin flag follows the account (#673)', () {
    testWidgets('signing in to an admin account opens the admin UI without a restart',
        (tester) async {
      final account = FakeAccountAuth();
      final server = _AdminServer(account);
      await _pumpShell(tester, account, server);
      expect(_shellProfile(tester).isAdmin, isFalse);
      expect(server.calls, 1);

      account.signInAs(_adminEmail);
      await _frames(tester);

      expect(server.calls, 2);
      expect(_shellProfile(tester).isAdmin, isTrue);
      await _openDrawer(tester);
      expect(find.byType(AdminNavigationDrawer), findsOneWidget);
    });

    testWidgets('signing out of an admin account closes the gate at once',
        (tester) async {
      final account = FakeAccountAuth(registeredEmail: _adminEmail);
      final server = _AdminServer(account);
      await _pumpShell(tester, account, server);
      expect(_shellProfile(tester).isAdmin, isTrue);

      final gate = server.gate = Completer<void>();
      await account.signOut();
      await _frames(tester);

      // The new check has not answered, yet the admin UI is already gone.
      expect(server.calls, 2);
      expect(_shellProfile(tester).isAdmin, isFalse);
      await _openDrawer(tester);
      expect(find.byType(DrawerUserScreen), findsOneWidget);
      expect(find.byType(AdminNavigationDrawer), findsNothing);

      gate.complete();
      await _frames(tester);
      expect(_shellProfile(tester).isAdmin, isFalse);
    });

    testWidgets('an answer for the previous account is dropped after a quick sign-out',
        (tester) async {
      final account = FakeAccountAuth();
      final server = _AdminServer(account);
      await _pumpShell(tester, account, server);

      final gate = server.gate = Completer<void>();
      account.signInAs(_adminEmail);
      await _frames(tester);
      await account.signOut();
      await _frames(tester);
      gate.complete();
      await _frames(tester);

      expect(server.calls, 3);
      expect(_shellProfile(tester).isAdmin, isFalse);
    });

    testWidgets('a token refresh does not re-run the check', (tester) async {
      final account = FakeAccountAuth(registeredEmail: _adminEmail);
      final server = _AdminServer(account);
      await _pumpShell(tester, account, server);

      account.emitRefresh();
      account.signInAs(_adminEmail);
      await _frames(tester);

      expect(server.calls, 1);
      expect(_shellProfile(tester).isAdmin, isTrue);
    });

    testWidgets('an auth stream error is not a switch', (tester) async {
      final account = FakeAccountAuth(registeredEmail: _adminEmail);
      final server = _AdminServer(account);
      await _pumpShell(tester, account, server);

      account.emitError(Exception('refresh failed'));
      await _frames(tester);

      expect(tester.takeException(), isNull);
      expect(server.calls, 1);
      expect(_shellProfile(tester).isAdmin, isTrue);
    });

    testWidgets('the shell hands its account to MainContainer', (tester) async {
      final account = FakeAccountAuth();
      await _pumpShell(tester, account, _AdminServer(account));
      expect(
        tester.widget<MainContainer>(find.byType(MainContainer)).account,
        same(account),
      );
    });

    testWidgets('disposing the shell stops listening to the account',
        (tester) async {
      final account = FakeAccountAuth();
      final server = _AdminServer(account);
      await _pumpShell(tester, account, server);
      expect(account.hasListeners, isTrue);

      await tester.pumpWidget(const SizedBox());
      expect(account.hasListeners, isFalse);

      account.signInAs(_adminEmail);
      await tester.pump();
      expect(server.calls, 1);
    });

    testWidgets("Settings' admin row follows a sign-in and a sign-out made there",
        (tester) async {
      final account = FakeAccountAuth();
      final server = _AdminServer(account);
      await _pumpShell(tester, account, server);
      await tester.tap(find.byTooltip(BrandAppBar.profileTooltip));
      await _frames(tester);
      final adminRow = find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.text('נהל מותגים'),
      );
      expect(adminRow, findsNothing);

      account.signInAs(_adminEmail);
      await _frames(tester);
      expect(adminRow, findsOneWidget);

      await account.signOut();
      await _frames(tester);
      expect(adminRow, findsNothing);
    });
  });
}
