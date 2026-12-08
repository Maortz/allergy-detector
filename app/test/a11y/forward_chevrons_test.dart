import 'package:app/screens/saved_products_screen.dart';
import 'package:app/widgets/brand_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/ux_guidelines.dart';
import 'ux_fixtures.dart';

/// Issue #452: forward chevrons the UX suite does not render (the populated
/// Saved Products list and BrandCard) must still point left in RTL.
void main() {
  for (final theme in UxTheme.values) {
    testWidgets('[${theme.name}] saved-products rows: forward chevron points left',
        (tester) async {
      await UxFixtures.oneFavorite();
      final violations = await uxViolations(
        tester,
        UxScreen('saved-products-list', () => const SavedProductsScreen()),
        UxCheck.rtlChevrons,
        theme,
      );
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      expect(violations, isEmpty);
    });

    testWidgets('[${theme.name}] BrandCard: forward chevron points left',
        (tester) async {
      final violations = await uxViolations(
        tester,
        UxScreen(
          'brand-card',
          () => Scaffold(
            body: BrandCard(name: 'תנובה', productCount: 3, onTap: () {}),
          ),
        ),
        UxCheck.rtlChevrons,
        theme,
      );
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      expect(violations, isEmpty);
    });
  }
}
