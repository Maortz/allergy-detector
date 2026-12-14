// Suite D (#435): the Favorites tab (spec tracker index.md §3 "FavoritesScreen"
// rows; bottom-nav tab 3).
import 'package:app/screens/favorites_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../harness/e2e_waits.dart';
import 'main_shell_page.dart';

final class FavoritesPage {
  FavoritesPage(this.tester);

  final WidgetTester tester;

  static const emptyTitle = 'לא שמרת מוצרים עדיין';
  static const emptyBody = 'סרוק מוצר כדי להוסיף למועדפים';
  static const scanCta = 'סרוק מוצר';
  static const removeTooltip = 'הסר ממועדפים';

  Finder get screen => find.byType(FavoritesScreen);

  Finder text(String s) =>
      find.descendant(of: screen, matching: find.text(s));

  Finder name(String nameHe) => text(nameHe);

  Future<void> open() async {
    await MainShellPage(tester).selectTab(3);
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

  Future<void> remove(String nameHe) async {
    final tile = find
        .ancestor(of: name(nameHe), matching: find.byType(InkWell))
        .first;
    await tester.tap(
      find.descendant(of: tile, matching: find.byTooltip(removeTooltip)),
    );
    await tester.pump();
    await pumpUntilGone(tester, name(nameHe));
  }
}
