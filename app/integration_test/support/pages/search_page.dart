import 'dart:math' as math;

import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/search_screen.dart';
import 'package:app/theme/app_colors.dart';
import 'package:app/utils/search_query.dart';
import 'package:app/widgets/barcode_not_found_sheet.dart';
import 'package:app/widgets/product_card.dart';
import 'package:app/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/e2e_fixtures.dart';
import '../harness/e2e_waits.dart';
import 'main_shell_page.dart';

/// The active-search overlay (`active-search-results.md`, glossary
/// `#product-row` and `#status-pill`, DD-3, DD-16).
///
/// Every action that starts a load waits until the skeleton is gone and rows
/// or a state view are on screen, so a late initial (empty-query) load can
/// never be mistaken for the typed query's results.
final class SearchPage {
  SearchPage(this.tester);

  final WidgetTester tester;

  /// DD-3 fixed verdict labels.
  static const Map<AllergenStatus, String> pillLabels = {
    AllergenStatus.safe: 'בטוח',
    AllergenStatus.caution: 'זהירות',
    AllergenStatus.avoid: 'להימנע',
    AllergenStatus.unchecked: 'לא נבדק',
  };

  /// §5.3 zero-result state.
  static const emptyTitle = 'לא נמצאו תוצאות';
  static const emptyBody = 'נסה מילת חיפוש אחרת או סרוק ברקוד';

  /// §5.4 error state.
  static const errorTitle = 'שגיאה בטעינת תוצאות';
  static const retry = 'נסה שוב';

  /// The banner shown above results served from `SearchCache` (app copy).
  static const offlineBanner = 'מצב לא מקוון - מציג תוצאות שמורות';

  /// DD-3's fixed labels, so a row's badge text is found whichever status it shows.
  static const _anyPillLabel = {'בטוח', 'זהירות', 'להימנע', 'לא נבדק'};

  Finder get screen => find.byType(SearchScreenContent);

  Finder get field => find.descendant(
        of: find.byKey(const ValueKey<String>(AppKeys.searchField)),
        matching: find.byType(TextField),
      );

  Finder get cards =>
      find.descendant(of: screen, matching: find.byType(ProductCard));

  /// The results list's [Scrollable]. The text field has its own, so never
  /// use a bare `find.byType(Scrollable)`.
  Finder get list => find
      .descendant(
        of: find.descendant(of: screen, matching: find.byType(ListView)),
        matching: find.byType(Scrollable),
      )
      .first;

  /// The state shown for a typed valid barcode with no product (#701).
  Finder get barcodeNotFound =>
      find.byKey(const ValueKey<String>(AppKeys.searchBarcodeNotFound));

  /// "הוספת המוצר" in [barcodeNotFound] (#701).
  Finder get addProductAction => find.descendant(
        of: screen,
        matching: find.widgetWithText(
          FilledButton,
          BarcodeNotFoundSheet.addProductLabel,
        ),
      );

  Finder get retryButton => find.descendant(
        of: screen,
        matching: find.widgetWithText(FilledButton, retry),
      );

  Finder row(FixtureProduct p) =>
      find.byKey(ValueKey<String>(AppKeys.searchResultRow(p.id)));

  Finder text(String s) =>
      find.descendant(of: screen, matching: find.text(s));

  String get query => tester.widget<TextField>(field).controller!.text;

  double get scrollOffset =>
      tester.state<ScrollableState>(list).position.pixels;

  /// The product names of the result rows built right now (the list is lazy:
  /// rows far below the viewport are not built).
  List<String> get builtNames =>
      [for (final c in tester.widgetList<ProductCard>(cards)) c.product.nameHe];

  Finder get _skeleton =>
      find.descendant(of: screen, matching: find.byType(SearchLoadingSkeleton));

  Finder get _stateViews =>
      find.descendant(of: screen, matching: find.byType(StateView));

  /// Opens the overlay from the Scan tab and waits for the initial load.
  Future<void> open() async {
    await MainShellPage(tester).selectTab(1);
    await tester
        .tap(find.byKey(const ValueKey<String>(AppKeys.scanSearchEntry)));
    await tester.pump();
    await pumpUntilFound(tester, screen);
    await tester.pump();
    await _waitForLoad('the initial results');
    // Since #516, focusing the field starts no load, so the wait below
    // normally returns at once. It stays as a guard.
    await tester.showKeyboard(field);
    await tester.pump();
    await _waitForLoad('the results after focusing the field');
    await settle(tester);
  }

  /// Types [query] and waits for its results. The field waits
  /// [searchDebounce] after the last keystroke before it asks the server
  /// (#701), so the pumps let that timer fire and then build its `setState`
  /// (the skeleton) before the wait. Without them, the wait would see the
  /// list from before typing and the old rows would pass the check (#530;
  /// pinned by `test/e2e_fixtures/search_page_wait_test.dart`).
  Future<void> search(String query) async {
    await tester.enterText(field, query);
    await tester.pump(searchDebounce);
    await tester.pump(const Duration(milliseconds: 100));
    await _waitForLoad('the results for "$query"');
  }

  Future<void> tapRetry() async {
    await tester.tap(retryButton);
    await tester.pump();
    await _waitForLoad('the results after retry');
  }

  /// Scrolls [p]'s row into view, whether it sits above or below. Rows are
  /// sorted by the backend, so callers never assume an order.
  Future<void> scrollTo(FixtureProduct p) async {
    if (row(p).evaluate().isEmpty) await scrollToTop();
    await tester.scrollUntilVisible(row(p), 200, scrollable: list);
    await settle(tester);
  }

  Future<void> scrollToTop() async {
    _position.jumpTo(0);
    await tester.pump();
    await settle(tester);
  }

  /// Every result row (product id → computed status), collected by scrolling
  /// the lazy list from top to bottom. Ends scrolled to the top.
  Future<Map<String, AllergenStatus>> collectRows() async {
    await scrollToTop();
    final position = _position;
    final rows = <String, AllergenStatus>{};
    while (true) {
      for (final c in tester.widgetList<ProductCard>(cards)) {
        rows[c.product.id] = c.status;
      }
      if (position.pixels >= position.maxScrollExtent) break;
      position.jumpTo(math.min(
        position.pixels + position.viewportDimension / 2,
        position.maxScrollExtent,
      ));
      await tester.pump();
    }
    await scrollToTop();
    return rows;
  }

  ScrollPosition get _position => tester.state<ScrollableState>(list).position;

  Future<void> openRow(FixtureProduct p) async {
    await tester.tap(row(p));
    await tester.pump();
    await pumpUntilFound(tester, find.byType(ProductDetailsScreen));
    await settle(tester);
  }

  /// The badge label `Text` inside [p]'s row.
  Text rowStatusLabel(FixtureProduct p) => tester.widget<Text>(
        find.descendant(
          of: row(p),
          matching: find.byWidgetPredicate(
            (w) => w is Text && _anyPillLabel.contains(w.data),
          ),
        ),
      );

  /// The DD-16 list-row colour token for [s].
  Color statusToken(AllergenStatus s) {
    final colors = tester.element(screen).colors;
    return switch (s) {
      AllergenStatus.safe => colors.safeText,
      AllergenStatus.caution => colors.cautionText,
      AllergenStatus.avoid => colors.avoid,
      AllergenStatus.unchecked => colors.uncheckedText,
    };
  }

  /// [p]'s row shows status [s]: the badge colour is [s]'s token and the label is DD-3's.
  void expectRowStatus(FixtureProduct p, AllergenStatus s) {
    final label = rowStatusLabel(p);
    expect(label.style?.color, statusToken(s), reason: '${p.key}: $s colour');
    expect(label.data, pillLabels[s], reason: '${p.key}: $s label');
  }

  void expectRowText(FixtureProduct p, String s) => expect(
        find.descendant(of: row(p), matching: find.text(s)),
        findsOneWidget,
        reason: '${p.key}: "$s"',
      );

  Future<void> _waitForLoad(String what) => pumpUntil(
        tester,
        () =>
            _skeleton.evaluate().isEmpty &&
            (cards.evaluate().isNotEmpty || _stateViews.evaluate().isNotEmpty),
        reason: what,
      );
}
