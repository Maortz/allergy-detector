import 'package:app/core/app_keys.dart';
import 'package:app/screens/admin_brands_screen.dart';
import 'package:app/screens/admin_navigation_drawer.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/widgets/brand_app_bar.dart';
import 'package:app/widgets/profile_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../harness/e2e_waits.dart';
import 'settings_page.dart';

/// The admin drawer (`nav-drawer-admin.md`), the settings admin row
/// (`settings-profile.md`) and the admin brands screen
/// (`admin-trusted-brands.md`, `admin-brand-form.md`).
final class AdminPage {
  AdminPage(this.tester);

  final WidgetTester tester;

  static const sectionSystem = 'ניהול מערכת';
  static const sectionContent = 'ניהול תוכן';
  static const greetingDefault = 'שלום, מנהל';
  static const settingsBrandsRow = 'נהל מותגים';
  static const deniedTitle = 'הגישה מוגבלת למנהלים בלבד';
  static const brandsLoadError = 'שגיאה בטעינת המותגים';
  static const brandSaved = 'המותג נשמר';
  static const brandSaveError = 'שגיאה בשמירת המותג';
  static const brandToggleError = 'שגיאה בעדכון סטטוס המותג';
  static const addBrandButton = 'הוספת מותג חדש';
  static const brandSearchHint = 'הקלד שם מותג…';
  static const brandNameHint = 'הזן שם מותג';
  static const saveBrandButton = 'שמור שינויים';

  Future<void> openAdminDrawer() async {
    await tester.tap(find.byKey(const ValueKey<String>(AppKeys.navMenu)));
    await settle(tester);
    await pumpUntilFound(tester, find.byType(AdminNavigationDrawer));
  }

  Finder row(AdminDrawerDestination d) =>
      find.byKey(ValueKey<String>(AppKeys.adminDrawerRow(d.name)));

  /// Any admin-drawer row, whatever its destination.
  Finder get anyAdminRow => find.byWidgetPredicate((w) {
        final key = w.key;
        return key is ValueKey<String> &&
            key.value.startsWith(AppKeys.adminDrawerRow(''));
      });

  Future<void> openBrandsFromDrawer() async {
    await openAdminDrawer();
    await tester.tap(row(AdminDrawerDestination.brandManagement));
    await settle(tester);
    await pumpUntilFound(tester, find.byType(AdminBrandsScreen));
  }

  /// The DD-8 brand-bar avatar of the open admin brands screen (#564).
  ///
  /// Scoped to [AdminBrandsScreen], so the shell's own brand bar on the route
  /// below never matches.
  Finder get brandsBarAvatar => find.descendant(
        of: find.descendant(
          of: find.byType(AdminBrandsScreen),
          matching: find.byType(BrandAppBar),
        ),
        matching: find.byType(ProfileAvatar),
      );

  /// Types [name] into the open add/edit brand sheet and taps "שמור שינויים".
  ///
  /// The save button stays disabled until a frame rebuilds the sheet after
  /// the name changes, and `enterText` does not pump one (#587, like #530).
  /// Without the `pump()` the tap lands on the disabled button and nothing is
  /// saved.
  Future<void> fillBrandNameAndSave(String name) async {
    await tester.enterText(
        find.widgetWithText(TextField, brandNameHint), name);
    await tester.pump();
    await tester.tap(find.text(saveBrandButton));
  }

  /// Pushes the screen exactly as production does (the public constructor),
  /// bypassing the drawer so a non-admin can reach it.
  Future<void> pushProductionBrandsScreen() async {
    Navigator.of(tester.element(find.byType(MainContainer))).push(
      MaterialPageRoute<void>(
        builder: (_) => AdminBrandsScreen(client: Supabase.instance.client),
      ),
    );
    await tester.pump();
    await pumpUntilFound(tester, find.byType(AdminBrandsScreen));
  }

  /// Opens settings, scrolls to "אודות" (the row after the admin row) and
  /// reports whether "נהל מותגים" is shown.
  Future<bool> settingsShowsBrandsRow() async {
    await SettingsPage(tester).open();
    await tester.scrollUntilVisible(
      find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.text('אודות'),
          )
          .hitTestable(),
      120,
      scrollable: find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    return find
        .descendant(
          of: find.byType(SettingsScreen),
          matching: find.text(settingsBrandsRow),
        )
        .evaluate()
        .isNotEmpty;
  }
}
