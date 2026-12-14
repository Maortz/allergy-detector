import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen.dart';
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
}
