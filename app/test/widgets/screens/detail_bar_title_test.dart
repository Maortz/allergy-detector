import 'package:app/models/user_profile.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/search_screen.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../a11y/ux_fixtures.dart';
import '../../helpers/test_fixtures.dart';

/// Issue #559: product-details and active-search use the glossary detail-bar
/// title — `AppTypography.titleSm` (the specs' `titleMedium`) in `onSurface`,
/// right-aligned (DD-15) — like the #484 screens
/// (`tier3_detail_bar_title_test.dart`).
typedef _Case = ({String title, Widget Function() screen});

final List<_Case> _cases = <_Case>[
  (
    title: 'פרטי מוצר',
    screen: () => ProductDetailsScreen(
          product: TestFixtures.sampleProduct,
          userProfile: TestFixtures.sampleProfile,
        ),
  ),
  (
    title: 'חיפוש מוצרים',
    screen: () => SearchScreenContent(
          userProfile: const UserProfile(),
          allergens: const [],
          onProfileUpdated: (_) {},
          productService: UxFakeProductService(),
          isRemovedBarcode: (_) async => false,
        ),
  ),
];

/// Lets the favourites read / initial search resolve. No pumpAndSettle: the
/// search loading skeleton shimmers.
Future<void> _flush(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump();
  }
}

Future<void> _pumpDirect(
    WidgetTester tester, Widget screen, ThemeData theme) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  await tester.pumpWidget(MaterialApp(theme: theme, home: screen));
  await _flush(tester);
}

Future<void> _pumpPushed(WidgetTester tester, Widget screen) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => screen)),
        child: const Text('open'),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await _flush(tester);
}

void main() {
  for (final c in _cases) {
    group(c.title, () {
      testWidgets('title is AppTypography.titleSm in onSurface (#559)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildAppTheme());
        final title = tester.widget<Text>(find.text(c.title));
        final scheme =
            Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
        expect(title.style?.fontSize, 16);
        expect(title.style?.fontWeight, FontWeight.w600);
        expect(title.style?.height, 24 / 16);
        expect(title.style?.fontFamily, AppTypography.titleSm.fontFamily);
        expect(title.style?.color, scheme.onSurface);
      });

      testWidgets('title follows the dark-theme onSurface (#559)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildDarkAppTheme());
        final title = tester.widget<Text>(find.text(c.title));
        final scheme =
            Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
        expect(title.style?.color, scheme.onSurface);
        expect(title.style?.color, isNot(scheme.primary));
      });

      testWidgets('title is right-aligned, not centred (DD-15, #559)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildAppTheme());
        final bar = tester.getRect(find.byType(AppBar));
        final text = tester.getRect(find.text(c.title));
        expect(
          text.right,
          moreOrLessEquals(bar.right - NavigationToolbar.kMiddleSpacing,
              epsilon: 1),
        );
      });

      testWidgets('pushed: back arrow on the right, title beside it (#559)',
          (tester) async {
        await _pumpPushed(tester, c.screen());
        final bar = tester.getRect(find.byType(AppBar));
        final back = tester.getRect(find.byType(BackButton));
        final text = tester.getRect(find.text(c.title));
        expect(back.center.dx, greaterThan(bar.center.dx));
        expect(
          text.right,
          moreOrLessEquals(
              bar.right - kToolbarHeight - NavigationToolbar.kMiddleSpacing,
              epsilon: 1),
        );
      });
    });
  }
}
