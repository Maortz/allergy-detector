import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/main.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/theme/app_breakpoints.dart';
import 'package:app/widgets/max_content_width.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Issue #600: one max content width for every screen on wide web windows.
// Native wide windows stay full width.

const _cap = AppBreakpoints.maxContentWidth;

/// Desktop-monitor windows the cap must hold on.
const _wideWindows = [Size(1280, 800), Size(1920, 1080), Size(2560, 1440)];

/// Sizes the test view (not just the render surface), so the root
/// [MediaQuery] and the layout constraints agree, as they do in a browser.
void _setWindow(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

/// The shell the way MyApp mounts it on web: [MaxContentWidth.appBuilderFor]
/// around the root navigator, plus an optional text scale.
Widget _shell(GlobalKey<MainContainerState> key, {double textScale = 1}) {
  final capped = MaxContentWidth.appBuilderFor(isWeb: true);
  return MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: capped(context, child),
    ),
    home: MainContainer(
      key: key,
      userProfile: const UserProfile(
        hasCompletedOnboarding: true,
        displayName: 'דניאל',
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

Rect _rootNavigatorRect(WidgetTester tester) =>
    tester.getRect(find.byType(Navigator).first);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('MyApp max content width on web (#600)', () {
    for (final window in _wideWindows) {
      testWidgets('caps and centres the app at ${_cap.toInt()} dp on a '
          '${window.width.toInt()} dp window', (tester) async {
        _setWindow(tester, window);
        await tester.pumpWidget(MyApp(services: E2EAppServices(), isWeb: true));

        final rect = _rootNavigatorRect(tester);
        expect(rect.width, _cap);
        expect(rect.left, (window.width - _cap) / 2);
        expect(rect.height, window.height);

        final shellContext = tester.element(find.byType(AppShell));
        expect(MediaQuery.sizeOf(shellContext), Size(_cap, window.height));
      });
    }

    testWidgets('leaves a mobile window untouched', (tester) async {
      const window = Size(412, 915);
      _setWindow(tester, window);
      await tester.pumpWidget(MyApp(services: E2EAppServices(), isWeb: true));

      expect(_rootNavigatorRect(tester), Offset.zero & window);
      expect(MediaQuery.sizeOf(tester.element(find.byType(AppShell))), window);
    });

    testWidgets('a window exactly at the cap is full width', (tester) async {
      const window = Size(_cap, 900);
      _setWindow(tester, window);
      await tester.pumpWidget(MyApp(services: E2EAppServices(), isWeb: true));

      expect(_rootNavigatorRect(tester), Offset.zero & window);
    });
  });

  // The cap is web-only: native wide windows (landscape tablets, foldables,
  // iPad) keep the full window.
  group('MyApp on native leaves wide windows full width (#600)', () {
    for (final window in _wideWindows) {
      testWidgets('a ${window.width.toInt()} dp window is not capped', (
        tester,
      ) async {
        _setWindow(tester, window);
        await tester.pumpWidget(
          MyApp(services: E2EAppServices(), isWeb: false),
        );

        expect(_rootNavigatorRect(tester), Offset.zero & window);
        expect(
          MediaQuery.sizeOf(tester.element(find.byType(AppShell))),
          window,
        );
      });
    }
  });

  group('MainContainer inside the capped column (#600)', () {
    for (final window in _wideWindows) {
      for (final textScale in [1.3, 2.0]) {
        testWidgets(
          'every tab fits ${_cap.toInt()} dp on a ${window.width.toInt()} dp '
          'window at ${textScale}x text',
          (tester) async {
            _setWindow(tester, window);
            final key = GlobalKey<MainContainerState>();
            await tester.pumpWidget(_shell(key, textScale: textScale));

            for (var tab = 0; tab < 4; tab++) {
              key.currentState!.setActiveTab(tab);
              await _settle(tester);
              expect(tester.takeException(), isNull, reason: 'tab $tab');
              final shell = tester.getRect(find.byType(Scaffold).first);
              expect(shell.width, _cap, reason: 'tab $tab');
              expect(shell.left, (window.width - _cap) / 2, reason: 'tab $tab');
            }
          },
        );
      }
    }

    testWidgets('a pushed screen renders inside the same column', (
      tester,
    ) async {
      const window = Size(1920, 1080);
      _setWindow(tester, window);
      final key = GlobalKey<MainContainerState>();
      await tester.pumpWidget(_shell(key));

      await tester.tap(find.byTooltip('פרופיל'));
      await _settle(tester);

      final settings = tester.getRect(find.byType(SettingsScreen));
      expect(settings.width, _cap);
      expect(settings.left, (window.width - _cap) / 2);
      expect(
        MediaQuery.sizeOf(tester.element(find.byType(SettingsScreen))).width,
        _cap,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('resizing across the cap keeps the pushed route', (
      tester,
    ) async {
      _setWindow(tester, const Size(412, 915));
      final key = GlobalKey<MainContainerState>();
      await tester.pumpWidget(_shell(key));

      await tester.tap(find.byTooltip('פרופיל'));
      await _settle(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);

      tester.view.physicalSize = const Size(1920, 1080);
      await _settle(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(tester.getRect(find.byType(SettingsScreen)).width, _cap);
      // The shell under the pushed route kept its state too.
      expect(key.currentState, isNotNull);
      expect(key.currentState!.activeUserDestination, isNotNull);
    });
  });
}
