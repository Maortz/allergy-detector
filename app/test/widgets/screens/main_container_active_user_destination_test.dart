import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app/core/app_keys.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/scan_history_screen.dart';
import 'package:app/screens/settings_screen.dart';

// nav-drawer-user.md §5.3 / DU6 (#221, #244, #494): the user drawer highlights
// the last-visited destination. It is set when a destination is pushed, kept
// after that route is popped, replaced by the next destination visited, and
// cleared by a switch to another bottom-nav tab.

Widget _buildHost(GlobalKey<MainContainerState> key) {
  return MaterialApp(
    home: MainContainer(
      key: key,
      userProfile: const UserProfile(
        hasCompletedOnboarding: true,
        isAdmin: false,
      ),
      allergens: const [],
      onProfileUpdated: (_) {},
    ),
  );
}

// Never pumpAndSettle here: the Scan tab's laser animation repeats forever.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _useTallSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Finder _row(DrawerDestination d) =>
    find.byKey(ValueKey<String>(AppKeys.userDrawerRow(d.name)));

Future<void> _openDrawer(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>(AppKeys.navMenu)));
  await _settle(tester);
  expect(find.byType(DrawerUserScreen), findsOneWidget);
}

Future<void> _selectTab(WidgetTester tester, String tabKey) async {
  await tester.tap(find.byKey(ValueKey<String>(tabKey)));
  await _settle(tester);
}

/// Opens the drawer, taps [d]'s row, checks [screen] is pushed, then pops it
/// back to the shell tab the user was on.
Future<void> _visitAndReturn(
  WidgetTester tester,
  GlobalKey<MainContainerState> key,
  DrawerDestination d,
  Type screen,
) async {
  await _openDrawer(tester);
  await tester.tap(_row(d));
  await _settle(tester);
  expect(find.byType(screen), findsOneWidget, reason: d.name);
  Navigator.of(key.currentContext!).pop();
  await _settle(tester);
  expect(find.byType(screen), findsNothing, reason: d.name);
}

bool _isHighlighted(WidgetTester tester, DrawerDestination d) => tester
    .widget<ListTile>(
      find.descendant(of: _row(d), matching: find.byType(ListTile)),
    )
    .selected;

void _expectHighlightedOnly(WidgetTester tester, DrawerDestination? active) {
  expect(
    tester.widget<DrawerUserScreen>(find.byType(DrawerUserScreen))
        .activeDestination,
    active,
  );
  for (final d in DrawerDestination.values) {
    expect(_isHighlighted(tester, d), d == active, reason: d.name);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('MainContainer user drawer active row (nav-drawer-user §5.3, #494)',
      () {
    testWidgets('no row is active on a fresh shell', (tester) async {
      await _useTallSurface(tester);
      final key = GlobalKey<MainContainerState>();
      await tester.pumpWidget(_buildHost(key));

      expect(key.currentState!.activeUserDestination, isNull);
      await _openDrawer(tester);
      _expectHighlightedOnly(tester, null);
    });

    testWidgets('tracks the pushed destination while it is shown',
        (tester) async {
      await _useTallSurface(tester);
      final key = GlobalKey<MainContainerState>();
      await tester.pumpWidget(_buildHost(key));

      await _openDrawer(tester);
      await tester.tap(_row(DrawerDestination.scanHistory));
      await _settle(tester);

      expect(find.byType(ScanHistoryScreen), findsOneWidget);
      expect(
        key.currentState!.activeUserDestination,
        DrawerDestination.scanHistory,
      );
    });

    testWidgets('the reopened drawer highlights the visited row after back',
        (tester) async {
      await _useTallSurface(tester);
      final key = GlobalKey<MainContainerState>();
      await tester.pumpWidget(_buildHost(key));

      await _visitAndReturn(
        tester,
        key,
        DrawerDestination.scanHistory,
        ScanHistoryScreen,
      );

      expect(
        key.currentState!.activeUserDestination,
        DrawerDestination.scanHistory,
      );
      await _openDrawer(tester);
      _expectHighlightedOnly(tester, DrawerDestination.scanHistory);
    });

    testWidgets('the next visited destination replaces the highlighted row',
        (tester) async {
      await _useTallSurface(tester);
      final key = GlobalKey<MainContainerState>();
      await tester.pumpWidget(_buildHost(key));

      await _visitAndReturn(
        tester,
        key,
        DrawerDestination.scanHistory,
        ScanHistoryScreen,
      );
      await _visitAndReturn(
        tester,
        key,
        DrawerDestination.profile,
        SettingsScreen,
      );

      await _openDrawer(tester);
      _expectHighlightedOnly(tester, DrawerDestination.profile);
    });

    testWidgets(
        're-selecting the current tab keeps the row; another tab clears it',
        (tester) async {
      await _useTallSurface(tester);
      final key = GlobalKey<MainContainerState>();
      await tester.pumpWidget(_buildHost(key));

      await _visitAndReturn(
        tester,
        key,
        DrawerDestination.scanHistory,
        ScanHistoryScreen,
      );

      // Home is the current tab: tapping it again is not a new visit.
      await _selectTab(tester, AppKeys.navHome);
      expect(key.currentState!.currentIndex, 0);
      expect(
        key.currentState!.activeUserDestination,
        DrawerDestination.scanHistory,
      );

      // Another tab replaces the last-visited drawer destination.
      await _selectTab(tester, AppKeys.navFavorites);
      expect(key.currentState!.currentIndex, 3);
      expect(key.currentState!.activeUserDestination, isNull);

      await _openDrawer(tester);
      _expectHighlightedOnly(tester, null);
    });
  });
}
