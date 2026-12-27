import 'package:app/core/app_keys.dart';
import 'package:app/screens/about_screen.dart';
import 'package:app/screens/allergen_management_screen.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/favorites_screen.dart';
import 'package:app/screens/help_center_screen.dart';
import 'package:app/screens/home_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/my_reviews_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/saved_products_screen.dart';
import 'package:app/screens/scan_history_screen.dart';
import 'package:app/screens/search_scan_screen.dart';
import 'package:app/screens/search_screen.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/widgets/allergen_chip.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../harness/e2e_system.dart';
import '../harness/e2e_waits.dart';

/// D-2 logout confirmation copy (`_dialogs.md`).
abstract final class LogoutDialog {
  static const title = 'התנתק מהחשבון?';
  /// The E2E app runs as an anonymous guest, so logout clears the profile (#674).
  static const guestBody =
      'הפרופיל והאלרגנים שלך יימחקו מהמכשיר. כדי לשמור אותם, אפשר להתחבר קודם עם קוד במייל.';
  static const cancel = 'ביטול';
  static const confirm = 'התנתק';
}

/// The root shell: bottom tabs, the user drawer and the Home chips
/// (`_components-glossary.md#bottom-nav`, `nav-drawer-user.md`).
final class MainShellPage {
  MainShellPage(this.tester);

  final WidgetTester tester;

  static const tabKeys = [
    AppKeys.navHome,
    AppKeys.navScan,
    AppKeys.navCommunity,
    AppKeys.navFavorites,
  ];

  /// Glossary bottom-nav labels, RTL right → left.
  static const tabLabels = ['בית', 'סריקה', 'קהילה', 'מועדפים'];

  static const tabScreens = [
    HomeScreen,
    SearchScanScreen,
    CommunityScreen,
    FavoritesScreen,
  ];

  /// `nav-drawer-user.md` §3 row copy.
  static const drawerLabels = <DrawerDestination, String>{
    DrawerDestination.profile: 'פרופיל',
    DrawerDestination.scanHistory: 'היסטוריית סריקה',
    DrawerDestination.savedProducts: 'מוצרים שמורים',
    DrawerDestination.myReviews: 'ביקורות שלי',
    DrawerDestination.helpCenter: 'מרכז עזרה',
    DrawerDestination.about: 'אודות',
  };

  static const drawerScreens = <DrawerDestination, Type>{
    DrawerDestination.profile: SettingsScreen,
    DrawerDestination.scanHistory: ScanHistoryScreen,
    DrawerDestination.savedProducts: SavedProductsScreen,
    DrawerDestination.myReviews: MyReviewsScreen,
    DrawerDestination.helpCenter: HelpCenterScreen,
    DrawerDestination.about: AboutScreen,
  };

  Finder get shell => find.byType(MainContainer);

  int get selectedTab =>
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

  Future<void> selectTab(int index) async {
    await tester.tap(find.byKey(ValueKey<String>(tabKeys[index])));
    await settle(tester);
  }

  Future<void> openDrawer() async {
    await tester.tap(find.byKey(const ValueKey<String>(AppKeys.navMenu)));
    await settle(tester);
    await pumpUntilFound(tester, find.byType(DrawerUserScreen));
  }

  Finder drawerRow(DrawerDestination d) =>
      find.byKey(ValueKey<String>(AppKeys.userDrawerRow(d.name)));

  /// Scoped to the drawer: Home shows "שלום, {name}" too (#472).
  Finder drawerGreeting(String name) => find.descendant(
        of: find.byType(DrawerUserScreen),
        matching: find.text('שלום, $name'),
      );

  bool isDrawerRowHighlighted(DrawerDestination d) => tester
      .widget<ListTile>(
        find.descendant(of: drawerRow(d), matching: find.byType(ListTile)),
      )
      .selected;

  Future<void> openDrawerDestination(DrawerDestination d) async {
    await openDrawer();
    await tester.tap(drawerRow(d));
    await settle(tester);
    await pumpUntilFound(tester, find.byType(drawerScreens[d]!));
  }

  /// The Home allergen chips' labels, in widget order.
  List<String> homeChipLabels() => tester
      .widgetList<AllergenChip>(
        find.descendant(
          of: find.byType(HomeScreen),
          matching: find.byType(AllergenChip),
        ),
      )
      .map((c) => c.label)
      .toList();

  Future<void> tapDrawerLogout() async {
    await openDrawer();
    await tester.tap(
      find.descendant(
        of: find.byType(DrawerUserScreen),
        matching: find.text('התנתקות'),
      ),
    );
    await settle(tester);
    await pumpUntilFound(tester, find.text(LogoutDialog.title));
  }

  /// Presses system back until no pushed route is left above the shell.
  Future<void> backToShellRoot() async {
    bool pushedRouteShown() => [
          find.byType(SettingsScreen),
          find.byType(AllergenManagementScreen),
          find.byType(SearchScreenContent),
          find.byType(ProductDetailsScreen),
          for (final t in drawerScreens.values) find.byType(t),
        ].any((f) => f.evaluate().isNotEmpty);

    for (var i = 0; i < 5 && pushedRouteShown(); i++) {
      await pressSystemBack(tester);
    }
    if (pushedRouteShown()) {
      throw TestFailure('still above the shell root after 5 back presses');
    }
  }
}
