import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/screens/search_scan_screen.dart';
import 'package:app/widgets/barcode_not_found_sheet.dart';
import 'package:app/widgets/status_badge.dart';
import 'package:flutter/material.dart' show SnackBar, ValueKey;
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/e2e_fixtures.dart';
import '../harness/e2e_app.dart';
import '../harness/e2e_waits.dart';
import 'main_shell_page.dart';

/// The Scan tab (`search-scan.md`): barcode injection through
/// `E2EAppServices.barcodeInjector` (the camera path, #430) and the recently
/// scanned card (§7.4).
final class ScanPage {
  ScanPage(this.app);

  final E2eApp app;

  WidgetTester get tester => app.tester;

  static const recentHeading = 'נסרק לאחרונה';
  static const recentEmptyTitle = 'אין סריקות אחרונות';

  /// The failed-lookup SnackBar: a lookup error never opens the not-found
  /// sheet (#643).
  static const lookupErrorSnack = 'שגיאה בחיפוש מוצר';

  Finder get screen => find.byType(SearchScanScreen);

  /// The not-found sheet (search-scan.md §7.9, #643).
  Finder get notFoundSheet => find.byType(BarcodeNotFoundSheet);
  Finder get addProductAction =>
      find.byKey(const ValueKey<String>(AppKeys.scanNotFoundAddProduct));
  Finder get scanAgainAction =>
      find.byKey(const ValueKey<String>(AppKeys.scanNotFoundScanAgain));

  /// [text] inside a SnackBar. Not scoped to [screen]: the ScaffoldMessenger
  /// decides which Scaffold shows it.
  Finder snack(String text) => find.descendant(
        of: find.byType(SnackBar),
        matching: find.text(text),
      );

  Finder get recentHeadingText =>
      find.descendant(of: screen, matching: find.text(recentHeading));

  Finder get recentEmpty =>
      find.descendant(of: screen, matching: find.text(recentEmptyTitle));

  Finder recentScan(FixtureProduct p) =>
      find.descendant(of: screen, matching: find.text(p.nameHe));

  Finder get recentBadge =>
      find.descendant(of: screen, matching: find.byType(StatusBadge));

  AllergenStatus get recentStatus =>
      tester.widget<StatusBadge>(recentBadge).status;

  Future<void> open() => MainShellPage(tester).selectTab(1);

  /// Injects [barcode] as a camera scan. Does not wait for a result.
  Future<void> inject(String barcode) async {
    app.services.barcodeInjector.inject(barcode);
    await tester.pump();
  }

  Future<void> waitForRecentScan(FixtureProduct p) async {
    await pumpUntilFound(tester, recentScan(p));
    await tester.ensureVisible(recentScan(p));
    await settle(tester);
  }
}
