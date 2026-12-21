import 'package:app/core/app_keys.dart';
import 'package:app/screens/admin_destination_screen.dart';
import 'package:app/screens/admin_navigation_drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Issue #562: every Tier-3 admin destination screen shows exactly one menu
/// button (RTL trailing side), and it opens the admin drawer from the RTL right
/// edge (#480). Screens are
/// pushed onto a real route, as `MainContainer` does, so an implied back
/// button would show up here.
final Map<String, Widget Function()> _screens = {
  'AdminDashboardScreen': () =>
      AdminDashboardScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  'ReportsScreen': () =>
      ReportsScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  'SystemSettingsScreen': () =>
      SystemSettingsScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  'ProductScansScreen': () =>
      ProductScansScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  'CommunityManagementScreen': () =>
      CommunityManagementScreen(onDestinationSelected: (_) {}, onLogout: () {}),
};

Future<void> _pumpPushed(WidgetTester tester, Widget screen) async {
  // The admin drawer is taller than the default 800x600 surface.
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final navigatorKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(MaterialApp(
    navigatorKey: navigatorKey,
    home: const SizedBox.shrink(),
  ));
  navigatorKey.currentState!
      .push(MaterialPageRoute<void>(builder: (_) => screen));
  await tester.pumpAndSettle();
}

void main() {
  for (final entry in _screens.entries) {
    group('${entry.key} app bar (#562)', () {
      testWidgets('shows exactly one menu button and no back button',
          (tester) async {
        await _pumpPushed(tester, entry.value());

        expect(find.byIcon(Icons.menu), findsOneWidget);
        expect(find.byType(EndDrawerButton), findsNothing);
        expect(find.byType(DrawerButton), findsNothing);
        expect(find.byType(BackButton), findsNothing);
        expect(find.byKey(const ValueKey<String>(AppKeys.navMenu)),
            findsOneWidget);
      });

      testWidgets('menu sits on the RTL trailing (left) side', (tester) async {
        await _pumpPushed(tester, entry.value());

        final bar = tester.getRect(find.byType(AppBar));
        final menu = tester.getCenter(find.byIcon(Icons.menu));
        expect(menu.dx, lessThan(bar.center.dx));
      });

      testWidgets('tapping the menu opens the admin drawer from the right edge',
          (tester) async {
        await _pumpPushed(tester, entry.value());
        expect(find.byType(AdminNavigationDrawer), findsNothing);

        await tester.tap(find.byTooltip('תפריט'));
        await tester.pumpAndSettle();

        expect(find.byType(AdminNavigationDrawer), findsOneWidget);
        final state =
            tester.firstState<ScaffoldState>(find.byType(Scaffold));
        expect(state.isDrawerOpen, isTrue);
        expect(state.hasEndDrawer, isFalse);
        final drawer = tester.getRect(find.byType(Drawer));
        expect(drawer.right, moreOrLessEquals(440));
        expect(drawer.left, greaterThan(0));
      });
    });
  }
}
