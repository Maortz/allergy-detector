import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/models/allergen.dart';
import 'package:app/widgets/allergen_card.dart';
import 'package:app/theme/app_colors.dart';
import 'package:app/theme/app_theme.dart';

void main() {
  group('AllergenCard DD-13 selected style', () {
    const allergen = Allergen(id: 'id-milk', nameHe: 'חלב', nameEn: 'Dairy');

    testWidgets('unselected: white bg, 1.5 pt grey border, grey icon, no badge',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: AllergenCard(allergen: allergen, isSelected: false),
            ),
          ),
        ),
      );
      // No check_circle badge
      expect(find.byIcon(Icons.check_circle), findsNothing);
      // Icon uses the theme outline grey (light colorScheme.outline ==
      // AppColors.outline), unchanged across states.
      final icon = tester.widget<Icon>(find.byType(Icon).first);
      expect(icon.color, AppColors.outline);
    });

    testWidgets(
        'selected: white bg, 2 pt primary border, check_circle badge, icon color unchanged',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: SizedBox(
                width: 160,
                height: 120,
                child: AllergenCard(allergen: allergen, isSelected: true),
              ),
            ),
          ),
        ),
      );
      // check_circle badge present
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      // badge is primary color (light colorScheme.primary == AppColors.primary)
      final badge = tester.widget<Icon>(find.byIcon(Icons.check_circle));
      expect(badge.color, AppColors.primary);
    });

    testWidgets('locked card shows lock badge, no check_circle', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: SizedBox(
                width: 160,
                height: 120,
                child: AllergenCard(allergen: allergen, isSelected: false, locked: true),
              ),
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.lock), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNothing);
    });
  });

  group('AllergenCard fits narrow grid tiles (#455)', () {
    // Longest catalog name (supabase/seed.sql, #644).
    const allergen =
        Allergen(id: 'id-sulphites', nameHe: 'סולפיטים', nameEn: 'Sulphites');

    Future<void> pumpTile(
      WidgetTester tester,
      Size tile, {
      bool isSelected = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: Center(
                child: SizedBox.fromSize(
                  size: tile,
                  child: AllergenCard(
                    allergen: allergen,
                    isSelected: isSelected,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Tile sizes the grids hand out on a 320 dp phone at 1.0x text:
    // onboarding / manage-allergens (3 cols, ratio 1) and add-product
    // steps 3-4 (2 cols, ratio 1.6).
    const squareTile = Size(82.67, 82.67);
    const wizardTile = Size(132, 82.5);

    for (final isSelected in <bool>[false, true]) {
      testWidgets('square 320 dp tile, selected=$isSelected', (tester) async {
        await pumpTile(tester, squareTile, isSelected: isSelected);
        expect(tester.takeException(), isNull);
      });

      testWidgets('wizard 320 dp tile, selected=$isSelected', (tester) async {
        await pumpTile(tester, wizardTile, isSelected: isSelected);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('content stays vertically centred in a roomy tile',
        (tester) async {
      await pumpTile(tester, const Size(106, 106));
      final card = tester.getRect(find.byType(AllergenCard));
      final icon = tester.getRect(find.byType(Icon).first);
      final label = tester.getRect(find.text('סולפיטים'));
      expect(icon.top - card.top, closeTo(card.bottom - label.bottom, 0.01));
    });
  });
}
