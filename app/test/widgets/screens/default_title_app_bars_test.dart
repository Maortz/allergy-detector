import 'package:app/screens/about_screen.dart';
import 'package:app/screens/active_discussion_screen.dart';
import 'package:app/screens/ai_feedback_screen.dart';
import 'package:app/screens/app_preferences_screen.dart';
import 'package:app/screens/help_center_screen.dart';
import 'package:app/screens/help_tips_screen.dart';
import 'package:app/screens/scan_instructions_screen.dart';
import 'package:app/screens/weekly_tip_screen.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Issue #573: the remaining pushed app bars that rendered the Material default
/// title (`titleLarge` in `primary`) now use the glossary detail-bar title —
/// `AppTypography.titleSm` (the specs' `titleMedium`) in `onSurface`,
/// right-aligned (DD-15) — like #484 (`tier3_detail_bar_title_test.dart`) and
/// #559 (`detail_bar_title_test.dart`).
typedef _Case = ({String title, Widget Function() screen});

final List<_Case> _cases = <_Case>[
  (title: 'הוראות סריקה', screen: () => const ScanInstructionsScreen()),
  (title: 'טיפים לבטיחות', screen: () => const HelpTipsScreen()),
  (title: 'אודות', screen: () => const AboutScreen()),
  (title: 'מרכז עזרה', screen: () => const HelpCenterScreen()),
  (title: 'העדפות אפליקציה', screen: () => const AppPreferencesScreen()),
  (title: 'דיון פעיל', screen: () => const ActiveDiscussionScreen()),
  (title: 'טיפ השבוע', screen: () => const WeeklyTipScreen()),
  (title: 'עוזר משוב חכם', screen: () => const AiFeedbackScreen()),
];

/// The app-bar title only: "דיון פעיל" and "טיפ השבוע" also appear as a
/// badge in the body.
Finder _barTitle(String title) => find.descendant(
      of: find.byType(AppBar),
      matching: find.text(title),
    );

/// SharedPreferences (AppPreferences) and PackageInfo (About) are read on
/// first build; mock both so every screen pumps without platform channels.
void _mockPlatform() {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  PackageInfo.setMockInitialValues(
    appName: 'app',
    packageName: 'com.example.app',
    version: '1.0.0',
    buildNumber: '1',
    buildSignature: '',
  );
}

Future<void> _pumpDirect(
    WidgetTester tester, Widget screen, ThemeData theme) async {
  _mockPlatform();
  await tester.pumpWidget(MaterialApp(theme: theme, home: screen));
  await tester.pump();
  await tester.pump();
}

Future<void> _pumpPushed(WidgetTester tester, Widget screen) async {
  _mockPlatform();
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => screen)),
        child: const Text('open'),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  for (final c in _cases) {
    group(c.title, () {
      testWidgets('title is AppTypography.titleSm in onSurface (#573)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildAppTheme());
        final title = tester.widget<Text>(_barTitle(c.title));
        final scheme =
            Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
        expect(title.style?.fontSize, 16);
        expect(title.style?.fontWeight, FontWeight.w600);
        expect(title.style?.height, 24 / 16);
        expect(title.style?.fontFamily, AppTypography.titleSm.fontFamily);
        expect(title.style?.color, scheme.onSurface);
      });

      testWidgets('title follows the dark-theme onSurface (#573)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildDarkAppTheme());
        final title = tester.widget<Text>(_barTitle(c.title));
        final scheme =
            Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
        expect(title.style?.color, scheme.onSurface);
        expect(title.style?.color, isNot(scheme.primary));
      });

      testWidgets('title is right-aligned, not centred (DD-15, #573)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildAppTheme());
        final bar = tester.getRect(find.byType(AppBar));
        final text = tester.getRect(_barTitle(c.title));
        expect(
          text.right,
          moreOrLessEquals(bar.right - NavigationToolbar.kMiddleSpacing,
              epsilon: 1),
        );
      });

      testWidgets('pushed: back arrow on the right, title beside it (#573)',
          (tester) async {
        await _pumpPushed(tester, c.screen());
        final bar = tester.getRect(find.byType(AppBar));
        final back = tester.getRect(find.byType(BackButton));
        final text = tester.getRect(_barTitle(c.title));
        expect(back.center.dx, greaterThan(bar.center.dx));
        expect(
          text.right,
          moreOrLessEquals(
              bar.right - kToolbarHeight - NavigationToolbar.kMiddleSpacing,
              epsilon: 1),
        );
      });
    });
  }
}
