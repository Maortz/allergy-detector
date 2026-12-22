import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/widgets/brand_app_bar.dart';

Widget _buildHost(GlobalKey<MainContainerState> key) {
  return MaterialApp(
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

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('MainContainer brand bar (DD-8, #469)', () {
    testWidgets('shell app bar shows the brand text and the profile initial (#469)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(440, 950));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final key = GlobalKey<MainContainerState>();
      await tester.pumpWidget(_buildHost(key));

      expect(find.text('בטוח לאכול'), findsOneWidget);
      expect(find.text('ד'), findsOneWidget);
      expect(find.byType(BrandAppBar), findsOneWidget);
    });

    testWidgets(
        'avatar tap pushes Settings & Profile and marks the profile destination, '
        'kept after back (DD-11, #494)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(440, 950));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final key = GlobalKey<MainContainerState>();
      await tester.pumpWidget(_buildHost(key));

      await tester.tap(find.byTooltip('פרופיל'));
      await _settle(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(key.currentState!.activeUserDestination, DrawerDestination.profile);

      Navigator.of(key.currentContext!).pop();
      await _settle(tester);
      expect(find.byType(SettingsScreen), findsNothing);
      // nav-drawer-user §5.3 (#494): the last-visited row survives the pop.
      expect(key.currentState!.activeUserDestination, DrawerDestination.profile);
    });
  });
}
