// Suite D (#435): saved products (nav-drawer-user.md §3 row 3). It reads the
// same store as the Favorites tab (`FavoritesService`).
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/saved_products_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../harness/e2e_waits.dart';
import 'main_shell_page.dart';

final class SavedProductsPage {
  SavedProductsPage(this.tester);

  final WidgetTester tester;

  static const emptyTitle = 'אין מוצרים שמורים';
  static const emptyBody = 'שמור מוצרים מועדפים כדי לגשת אליהם במהירות';

  Finder get screen => find.byType(SavedProductsScreen);

  Finder text(String s) =>
      find.descendant(of: screen, matching: find.text(s));

  Finder name(String nameHe) => text(nameHe);

  Future<void> open() async {
    await MainShellPage(tester)
        .openDrawerDestination(DrawerDestination.savedProducts);
    await pumpUntilGone(
      tester,
      find.descendant(
        of: screen,
        matching: find.byType(CircularProgressIndicator),
      ),
    );
  }

  Future<void> openProduct(String nameHe) async {
    await tester.tap(name(nameHe));
    await tester.pump();
    await pumpUntilFound(tester, find.byType(ProductDetailsScreen));
    await settle(tester);
  }
}
