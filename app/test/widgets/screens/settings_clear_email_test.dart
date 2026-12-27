// Issue #705: an email saved in the profile sheet must be removable. Clearing
// the field and tapping "שמור" removes the address from Settings and from the
// device, and it stays removed after a restart.
//
// The test boots the real MyApp the way the issue was measured. The app boots
// without Supabase, so the catalog load fails and AppShell shows
// MainContainer for an onboarded profile (the `brand names load failed`
// prints are expected).

import 'package:app/core/prefs_keys.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/main.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _email = 'dana@example.com';

// Never pumpAndSettle: the Scan tab's laser animation repeats forever.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _startApp(WidgetTester tester) async {
  await tester.pumpWidget(MyApp(services: E2EAppServices(), isWeb: false));
  await _frames(tester);
}

/// Simulates an app restart: unmounts the app, then boots it again from the
/// same (mock) SharedPreferences store.
Future<void> _restartApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await _startApp(tester);
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byTooltip('פרופיל'));
  await _frames(tester);
}

Finder _inSettings(String text) => find.descendant(
      of: find.byType(SettingsScreen),
      matching: find.text(text),
    );

/// Opens "ערוך פרופיל", types [email] into the email field and taps שמור.
Future<void> _saveSheetWithEmail(WidgetTester tester, String email) async {
  final edit = _inSettings('ערוך פרופיל');
  await tester.ensureVisible(edit);
  await tester.tap(edit);
  await _frames(tester);
  await tester.enterText(
    find.descendant(
      of: find.byType(BottomSheet),
      matching: find.byType(TextFormField),
    ),
    email,
  );
  await tester.tap(find.text('שמור'));
  await _frames(tester);
}

Future<void> _setSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      PrefsKeys.hasCompletedOnboarding: true,
      PrefsKeys.displayName: 'דנה',
      PrefsKeys.email: _email,
    });
  });

  group('profile sheet email (#705)', () {
    testWidgets('saving an empty email removes it from Settings and the device, '
        'also after a restart', (tester) async {
      await _setSurface(tester);
      await _startApp(tester);
      await _openSettings(tester);
      expect(_inSettings(_email), findsOneWidget);

      await _saveSheetWithEmail(tester, '');
      expect(_inSettings(_email), findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PrefsKeys.email), isNull);

      await _restartApp(tester);
      await _openSettings(tester);
      expect(_inSettings('דנה'), findsOneWidget);
      expect(_inSettings(_email), findsNothing);
    });

    testWidgets('saving with the email unchanged keeps it, also after a restart',
        (tester) async {
      await _setSurface(tester);
      await _startApp(tester);
      await _openSettings(tester);

      await _saveSheetWithEmail(tester, _email);
      expect(_inSettings(_email), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(PrefsKeys.email), _email);

      await _restartApp(tester);
      await _openSettings(tester);
      expect(_inSettings(_email), findsOneWidget);
    });
  });
}
