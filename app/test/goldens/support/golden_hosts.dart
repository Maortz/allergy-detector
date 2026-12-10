import 'package:app/models/user_profile.dart';
import 'package:app/screens/main_container.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'golden_fixtures.dart';
import 'golden_harness.dart';

/// The real app shell (app bar, drawers, bottom nav) for tab-root goldens.
Widget goldenMainContainer(UserProfile profile) => MainContainer(
      userProfile: profile,
      allergens: GoldenFixtures.catalog,
      onProfileUpdated: (_) {},
    );

/// Switches MainContainer to bottom-nav [index] (0 home, 1 scan,
/// 2 community, 3 favorites) and settles.
Future<void> openMainTab(WidgetTester tester, int index) async {
  tester
      .state<MainContainerState>(find.byType(MainContainer))
      .setActiveTab(index);
  await settleGolden(tester);
}

/// Opens the user drawer / admin end-drawer via the app-bar menu button and
/// settles.
Future<void> openMainDrawer(WidgetTester tester) async {
  await tester.tap(find.byTooltip('תפריט'));
  await settleGolden(tester);
}

/// Shared setUp for MainContainer hosts: empty prefs + PackageInfo mock
/// (drawer version footer).
Future<void> goldenAppSetUp() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  await GoldenFixtures.mockPackageInfo();
}
