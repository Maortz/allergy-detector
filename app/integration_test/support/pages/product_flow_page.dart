import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/screens/feedback_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/e2e_fixtures.dart';
import '../harness/e2e_app.dart';
import '../harness/e2e_waits.dart';
import 'main_shell_page.dart';
import 'search_page.dart';

/// Opening product details: through the real search UI, or by barcode through
/// `E2EAppServices.barcodeInjector` (the camera-scan path, #430).
final class ProductFlowPage {
  ProductFlowPage(this.app);

  final E2eApp app;

  WidgetTester get _tester => app.tester;

  Finder status(AllergenStatus s) =>
      find.byKey(ValueKey<String>(AppKeys.productStatus(s.name)));

  /// Opens [p]'s details through the search overlay. The target row is
  /// tapped only after the typed query's results are on screen, never a row
  /// of the list shown before typing (#530), and only once it can be hit, so
  /// a row below the viewport fails here rather than as a missed tap.
  Future<void> searchAndOpen(FixtureProduct p) async {
    final search = SearchPage(_tester);
    await search.open();
    await search.search(p.nameHe);
    await pumpUntilFound(_tester, search.row(p).hitTestable());
    await search.openRow(p);
  }

  Future<void> openByBarcode(String barcode) async {
    await MainShellPage(_tester).selectTab(1);
    app.services.barcodeInjector.inject(barcode);
    await _tester.pump();
    await pumpUntilFound(_tester, find.byType(ProductDetailsScreen));
    await settle(_tester);
  }

  // ── Favorite toggle and report entry (Suite D, #435) ───────────────────────

  static const addFavoriteTooltip = 'הוסף למועדפים';
  static const removeFavoriteTooltip = 'הסר ממועדפים';
  static const favoriteAddedToast = 'נוסף למועדפים';

  Finder get favoriteButton =>
      find.byKey(const ValueKey<String>(AppKeys.productFavorite));

  IconButton get _favoriteIconButton => _tester.widget<IconButton>(
        find.descendant(of: favoriteButton, matching: find.byType(IconButton)),
      );

  /// Whether the details heart shows the favorited state.
  bool get isFavorited =>
      _favoriteIconButton.tooltip == removeFavoriteTooltip;

  /// Taps the heart once the async favorite load has finished, then waits for
  /// [expectToast].
  Future<void> toggleFavorite({required String expectToast}) async {
    await pumpUntil(
      _tester,
      () => _favoriteIconButton.onPressed != null,
      reason: 'favorite state to load',
    );
    await _tester.tap(favoriteButton);
    await _tester.pump();
    await pumpUntilFound(_tester, find.text(expectToast));
  }

  /// Opens the report screen (`report-issue.md`) from product details.
  Future<void> openReport() async {
    final entry = find.byKey(const ValueKey<String>(AppKeys.productReport));
    await _tester.ensureVisible(entry);
    await settle(_tester);
    await _tester.tap(entry);
    await _tester.pump();
    await pumpUntilFound(_tester, find.byType(FeedbackScreen));
    await settle(_tester);
  }
}
