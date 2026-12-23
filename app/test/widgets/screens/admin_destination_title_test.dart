import 'package:app/screens/admin_destination_screen.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Issue #601: the shared app bar of the five admin destination screens
/// (`AdminDestinationScaffold`) styled its title with `h3` (20 pt). It now uses
/// the glossary detail-bar title — `AppTypography.titleSm` (the specs'
/// `titleMedium`, Public Sans SemiBold 16 pt) in `onSurface` — like #484,
/// #559, #573 and #581.
typedef _Case = ({String title, Widget Function() screen});

final List<_Case> _cases = <_Case>[
  (
    title: 'לוח בקרה',
    screen: () =>
        AdminDashboardScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  (
    title: 'דיווחים',
    screen: () => ReportsScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  (
    title: 'הגדרות מערכת',
    screen: () =>
        SystemSettingsScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  (
    title: 'סריקות מוצרים',
    screen: () =>
        ProductScansScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  (
    title: 'ניהול קהילה',
    screen: () => CommunityManagementScreen(
      onDestinationSelected: (_) {},
      onLogout: () {},
    ),
  ),
];

/// The app-bar title only: the placeholder body repeats the title as an
/// `h3` heading.
Finder _barTitle(String title) =>
    find.descendant(of: find.byType(AppBar), matching: find.text(title));

Future<void> _pumpDirect(
  WidgetTester tester,
  Widget screen,
  ThemeData theme,
) async {
  await tester.pumpWidget(MaterialApp(theme: theme, home: screen));
  await tester.pump();
}

/// `MainContainer` pushes these screens onto a route.
Future<void> _pumpPushed(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => screen)),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  for (final c in _cases) {
    group('${c.title} app bar', () {
      testWidgets('title is AppTypography.titleSm in onSurface (#601)', (
        tester,
      ) async {
        await _pumpDirect(tester, c.screen(), buildAppTheme());
        final title = tester.widget<Text>(_barTitle(c.title));
        final scheme = Theme.of(
          tester.element(find.byType(Scaffold)),
        ).colorScheme;
        expect(title.style?.fontSize, 16);
        expect(title.style?.fontWeight, FontWeight.w600);
        expect(title.style?.height, 24 / 16);
        expect(title.style?.fontFamily, AppTypography.titleSm.fontFamily);
        expect(title.style?.color, scheme.onSurface);
      });

      testWidgets('title follows the dark-theme onSurface (#601)', (
        tester,
      ) async {
        await _pumpDirect(tester, c.screen(), buildDarkAppTheme());
        final title = tester.widget<Text>(_barTitle(c.title));
        final scheme = Theme.of(
          tester.element(find.byType(Scaffold)),
        ).colorScheme;
        expect(title.style?.color, scheme.onSurface);
        expect(title.style?.color, isNot(scheme.primary));
        expect(title.style?.fontSize, 16);
      });

      testWidgets('title is right-aligned, not centred (DD-15, #601)', (
        tester,
      ) async {
        await _pumpDirect(tester, c.screen(), buildAppTheme());
        expect(tester.widget<AppBar>(find.byType(AppBar)).centerTitle, isFalse);
        final bar = tester.getRect(find.byType(AppBar));
        final text = tester.getRect(_barTitle(c.title));
        expect(
          text.right,
          moreOrLessEquals(
            bar.right - NavigationToolbar.kMiddleSpacing,
            epsilon: 1,
          ),
        );
      });

      testWidgets(
        'pushed: no back button, title stays at the right edge (#601)',
        (tester) async {
          await _pumpPushed(tester, c.screen());
          expect(find.byType(BackButton), findsNothing);
          final bar = tester.getRect(find.byType(AppBar));
          final text = tester.getRect(_barTitle(c.title));
          expect(
            text.right,
            moreOrLessEquals(
              bar.right - NavigationToolbar.kMiddleSpacing,
              epsilon: 1,
            ),
          );
        },
      );
    });
  }
}
