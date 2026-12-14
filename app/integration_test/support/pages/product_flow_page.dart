import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/screens/feedback_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/search_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/e2e_fixtures.dart';
import '../harness/e2e_app.dart';
import '../harness/e2e_waits.dart';
import 'main_shell_page.dart';

/// Opening product details: through the real search UI, or by barcode through
/// `E2EAppServices.barcodeInjector` (the camera-scan path, #430).
final class ProductFlowPage {
  ProductFlowPage(this.app);

  final E2eApp app;

  WidgetTester get _tester => app.tester;

  Finder status(AllergenStatus s) =>
      find.byKey(ValueKey<String>(AppKeys.productStatus(s.name)));

  Future<void> searchAndOpen(FixtureProduct p) async {
    await MainShellPage(_tester).selectTab(1);
    await _tester.tap(find.byKey(const ValueKey<String>(AppKeys.scanSearchEntry)));
    await _tester.pump();
    await pumpUntilFound(_tester, find.byType(SearchScreenContent));
    await settle(_tester);
    await _tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey<String>(AppKeys.searchField)),
        matching: find.byType(TextField),
      ),
      p.nameHe,
    );
    final row = find.byKey(ValueKey<String>(AppKeys.searchResultRow(p.id)));
    await pumpUntilFound(_tester, row);
    await _tester.tap(row);
    await _tester.pump();
    await pumpUntilFound(_tester, find.byType(ProductDetailsScreen));
    await settle(_tester);
  }

  Future<void> openByBarcode(String barcode) async {
    await MainShellPage(_tester).selectTab(1);
    app.services.barcodeInjector.inject(barcode);
    await _tester.pump();
    await pumpUntilFound(_tester, find.byType(ProductDetailsScreen));
    await settle(_tester);
  }

  // ── Search without the initial-load race (Suite D, #435) ───────────────────

  /// [searchAndOpen], but race-free (app bug #512). `SearchScreenContent`
  /// loads the unfiltered list on open, and again when the field is first
  /// focused (placing the caret changes the controller value); it applies
  /// whichever response lands last. A late empty-query load can then replace
  /// the typed query's results, the target row is found below the viewport
  /// and the tap misses. This waits out both empty-query loads before typing
  /// and taps only a hit-testable row.
  ///
  /// PR #502's `SearchPage.open()`/`search()` does the same; whichever of the
  /// two merges second should reuse the other instead of keeping two copies.
  Future<void> searchAndOpenSettled(FixtureProduct p) async {
    await MainShellPage(_tester).selectTab(1);
    await _tester.tap(find.byKey(const ValueKey<String>(AppKeys.scanSearchEntry)));
    await _tester.pump();
    await pumpUntilFound(_tester, find.byType(SearchScreenContent));
    // The initial load starts in a post-frame callback; this frame builds its
    // skeleton, which the next wait sees out.
    await _tester.pump();
    await pumpUntilGone(_tester, find.byType(SearchLoadingSkeleton));
    await settle(_tester);
    final field = find.descendant(
      of: find.byKey(const ValueKey<String>(AppKeys.searchField)),
      matching: find.byType(TextField),
    );
    // Focus first: the caret placement starts the second empty-query load,
    // which must also land before the query is typed.
    await _tester.showKeyboard(field);
    await _tester.pump();
    await pumpUntilGone(_tester, find.byType(SearchLoadingSkeleton));
    await settle(_tester);
    await _tester.enterText(field, p.nameHe);
    final row = find.byKey(ValueKey<String>(AppKeys.searchResultRow(p.id)));
    await pumpUntilGone(_tester, find.byType(SearchLoadingSkeleton));
    await pumpUntilFound(_tester, row.hitTestable());
    await _tester.tap(row);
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
