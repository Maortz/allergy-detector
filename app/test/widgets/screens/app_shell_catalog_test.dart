import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/prefs_keys.dart';
import 'package:app/main.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/home_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/onboarding_screen.dart';
import 'package:app/services/allergen_catalog.dart';
import 'package:app/services/profile_service.dart';
import '../../helpers/test_fixtures.dart';

// Never pumpAndSettle: MainContainer's Scan tab laser repeats forever.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

final _storedJson =
    jsonEncode(TestFixtures.sampleAllergens.map((a) => a.toJson()).toList());

void _seed({bool onboarded = true, bool stored = false}) =>
    SharedPreferences.setMockInitialValues({
      if (onboarded) PrefsKeys.selectedAllergenIds: ['1', '2'],
      if (onboarded) PrefsKeys.hasCompletedOnboarding: true,
      if (stored) PrefsKeys.allergenCatalog: _storedJson,
    });

Future<List<Allergen>> _never() => Completer<List<Allergen>>().future;
Future<List<Allergen>> _fails() async => throw Exception('SocketException: offline');

Future<void> _pumpShell(WidgetTester tester,
    {required AllergenFetcher fetch, AdminCheck? isAdmin}) async {
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
    home: AppShell(
      onThemeModeChanged: (_) {},
      fetchAllergens: fetch,
      fetchIsAdmin: isAdmin ?? () async => false,
    ),
  ));
  await _frames(tester);
}

UserProfile _shellProfile(WidgetTester tester) =>
    tester.widget<MainContainer>(find.byType(MainContainer)).userProfile;

void main() {
  group('returning user (#692)', () {
    testWidgets('stored list, request never answers: Home opens with the saved allergens',
        (tester) async {
      _seed(stored: true);
      await _pumpShell(tester, fetch: _never);
      expect(find.byType(MainContainer), findsOneWidget);
      expect(find.text('גלוטן'), findsOneWidget);
      expect(find.text('חלב'), findsOneWidget);
      expect(find.text('לא נבחרו אלרגנים'), findsNothing);
    });

    testWidgets('nothing stored, request never answers: Home opens at once without "לא נבחרו אלרגנים"',
        (tester) async {
      _seed();
      await _pumpShell(tester, fetch: _never);
      expect(find.byType(MainContainer), findsOneWidget);
      expect(find.byKey(HomeScreen.catalogLoadingKey), findsOneWidget);
      expect(find.text('לא נבחרו אלרגנים'), findsNothing);
    });

    testWidgets('a late load reaches Home and is stored', (tester) async {
      _seed();
      final answer = Completer<List<Allergen>>();
      await _pumpShell(tester, fetch: () => answer.future);
      answer.complete(TestFixtures.sampleAllergens);
      await _frames(tester);
      expect(find.text('גלוטן'), findsOneWidget);
      expect(find.byKey(HomeScreen.catalogLoadingKey), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PrefsKeys.allergenCatalog), isNotNull);
    });

    testWidgets('nothing stored, request fails: Home says so and "נסה שוב" recovers',
        (tester) async {
      _seed();
      var calls = 0;
      await _pumpShell(tester, fetch: () async {
        calls++;
        if (calls == 1) throw Exception('SocketException: offline');
        return TestFixtures.sampleAllergens;
      });
      expect(find.text('לא ניתן לטעון את רשימת האלרגנים'), findsOneWidget);
      expect(find.text('לא נבחרו אלרגנים'), findsNothing);
      expect(find.widgetWithText(ElevatedButton, 'נסה שוב'), findsNothing);
      await tester.tap(find.text('נסה שוב'));
      await _frames(tester);
      expect(calls, 2);
      expect(find.text('גלוטן'), findsOneWidget);
    });

    testWidgets('a failed refresh keeps the stored list and the saved profile', (tester) async {
      _seed(stored: true);
      await _pumpShell(tester, fetch: _fails);
      expect(find.text('גלוטן'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PrefsKeys.allergenCatalog), _storedJson);
      expect(prefs.getStringList(PrefsKeys.selectedAllergenIds), ['1', '2']);
      expect(prefs.getBool(PrefsKeys.hasCompletedOnboarding), isTrue);
    });

    testWidgets('an empty refresh keeps the stored list', (tester) async {
      _seed(stored: true);
      await _pumpShell(tester, fetch: () async => const []);
      expect(find.text('גלוטן'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PrefsKeys.allergenCatalog), _storedJson);
    });

    testWidgets('logout with no list shows the first-start error screen', (tester) async {
      _seed();
      await _pumpShell(tester, fetch: _fails);
      tester
          .widget<MainContainer>(find.byType(MainContainer))
          .onProfileUpdated(const UserProfile());
      await _frames(tester);
      expect(find.widgetWithText(ElevatedButton, 'נסה שוב'), findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing);
    });
  });

  group('first start (#692)', () {
    testWidgets('waits for the server and keeps its error screen, which recovers',
        (tester) async {
      _seed(onboarded: false);
      var calls = 0;
      await _pumpShell(tester, fetch: () async {
        calls++;
        if (calls == 1) throw Exception('SocketException: offline');
        return TestFixtures.sampleAllergens;
      });
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.text('אין חיבור לאינטרנט'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'נסה שוב'));
      await _frames(tester);
      expect(find.byType(OnboardingScreen), findsOneWidget);
    });

    testWidgets('a request that never answers keeps the spinner', (tester) async {
      _seed(onboarded: false);
      await _pumpShell(tester, fetch: _never);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(find.byType(MainContainer), findsNothing);
    });
  });

  group('admin check (#692)', () {
    testWidgets('never answering: the first screen opens, not admin', (tester) async {
      _seed(stored: true);
      await _pumpShell(tester,
          fetch: _never, isAdmin: () => Completer<bool>().future);
      expect(find.byType(MainContainer), findsOneWidget);
      expect(_shellProfile(tester).isAdmin, isFalse);
    });

    testWidgets('a failing check defaults to not admin', (tester) async {
      _seed(stored: true);
      await _pumpShell(tester,
          fetch: _never, isAdmin: () async => throw Exception('rls'));
      expect(_shellProfile(tester).isAdmin, isFalse);
    });

    testWidgets('a late answer applies and survives a profile update from a screen',
        (tester) async {
      _seed(stored: true);
      final admin = Completer<bool>();
      await _pumpShell(tester, fetch: _never, isAdmin: () => admin.future);
      admin.complete(true);
      await _frames(tester);
      expect(_shellProfile(tester).isAdmin, isTrue);

      tester.widget<MainContainer>(find.byType(MainContainer)).onProfileUpdated(
          TestFixtures.sampleProfile.copyWith(displayName: 'דניאל'));
      await _frames(tester);
      expect(_shellProfile(tester).isAdmin, isTrue);
      expect(_shellProfile(tester).displayName, 'דניאל');
    });

    testWidgets('a guest logout drops the admin flag: the next onboarding is not admin',
        (tester) async {
      _seed(stored: true);
      final admin = Completer<bool>();
      await _pumpShell(tester, fetch: _never, isAdmin: () => admin.future);
      admin.complete(true);
      await _frames(tester);
      expect(_shellProfile(tester).isAdmin, isTrue);

      tester
          .widget<MainContainer>(find.byType(MainContainer))
          .onProfileUpdated(const UserProfile());
      await _frames(tester);
      tester.widget<OnboardingScreen>(find.byType(OnboardingScreen)).onProfileUpdated(
          TestFixtures.sampleProfile);
      await _frames(tester);
      expect(_shellProfile(tester).isAdmin, isFalse);
    });

    testWidgets('an answer that lands after a guest logout is ignored', (tester) async {
      _seed(stored: true);
      final admin = Completer<bool>();
      await _pumpShell(tester, fetch: _never, isAdmin: () => admin.future);

      tester
          .widget<MainContainer>(find.byType(MainContainer))
          .onProfileUpdated(const UserProfile());
      await _frames(tester);
      admin.complete(true);
      await _frames(tester);
      expect(
          tester.widget<OnboardingScreen>(find.byType(OnboardingScreen)).userProfile.isAdmin,
          isFalse);
      tester.widget<OnboardingScreen>(find.byType(OnboardingScreen)).onProfileUpdated(
          TestFixtures.sampleProfile);
      await _frames(tester);
      expect(_shellProfile(tester).isAdmin, isFalse);
    });
  });
}
