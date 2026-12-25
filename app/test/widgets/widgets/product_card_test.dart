import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/widgets/product_card.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/theme/app_colors.dart';

void main() {
  group('ProductCard', () {
    final safeProduct = Product(
      id: 'prod-1',
      nameHe: 'פסטו בולו',
      brandNameHe: 'טרה',
      isKosher: true,
      allergens: [
        ProductAllergen(allergenId: '99', allergenNameHe: 'לא רלוונטי', severity: 'contains'),
      ],
      verified: true,
    );

    final avoidProduct = Product(
      id: 'prod-2',
      nameHe: 'לחם חיטה',
      brandNameHe: 'מאפה',
      isKosher: false,
      allergens: [
        ProductAllergen(allergenId: '1', allergenNameHe: 'גלוטן', severity: 'contains'),
      ],
    );

    final cautionProduct = Product(
      id: 'prod-3',
      nameHe: 'עוגיות',
      brandNameHe: 'בית אפייה',
      isKosher: true,
      allergens: [
        ProductAllergen(allergenId: '1', allergenNameHe: 'גלוטן', severity: 'may_contain'),
      ],
    );

    Widget card(Product p, Set<String> ids) => MaterialApp(
          home: Scaffold(
            body: ProductCard(
              product: p,
              userProfile: UserProfile(selectedAllergenIds: ids),
            ),
          ),
        );

    testWidgets('displays Hebrew product name', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductCard(
              product: safeProduct,
              userProfile: const UserProfile(selectedAllergenIds: {}),
            ),
          ),
        ),
      );

      expect(find.text('פסטו בולו'), findsOneWidget);
    });

    testWidgets('displays brand name', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductCard(
              product: safeProduct,
              userProfile: const UserProfile(selectedAllergenIds: {}),
            ),
          ),
        ),
      );

      expect(find.text('טרה'), findsOneWidget);
    });

    testWidgets('displays kosher badge when product is kosher', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductCard(
              product: safeProduct,
              userProfile: const UserProfile(selectedAllergenIds: {}),
            ),
          ),
        ),
      );

      expect(find.text('כשר'), findsOneWidget);
    });

    testWidgets('shows DD-3 "להימנע" status when product contains user allergen', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductCard(
              product: avoidProduct,
              userProfile: const UserProfile(selectedAllergenIds: {'1'}),
            ),
          ),
        ),
      );

      expect(find.text('להימנע'), findsOneWidget);
      expect(find.text('הימנע'), findsNothing);
      expect(find.byIcon(Icons.dangerous), findsOneWidget);
    });

    testWidgets('shows "זהירות" status when product may contain user allergen', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductCard(
              product: cautionProduct,
              userProfile: const UserProfile(selectedAllergenIds: {'1'}),
            ),
          ),
        ),
      );

      expect(find.text('זהירות'), findsOneWidget);
      expect(find.byIcon(Icons.warning), findsOneWidget);
    });

    testWidgets('shows "בטוח" status when no allergens match', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductCard(
              product: safeProduct,
              userProfile: const UserProfile(selectedAllergenIds: {'1'}),
            ),
          ),
        ),
      );

      expect(find.text('בטוח'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('calls onTap when card is tapped', (tester) async {
      bool tapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductCard(
              product: safeProduct,
              userProfile: const UserProfile(selectedAllergenIds: {}),
              onTap: () => tapped = true,
            ),
          ),
        ),
      );

      await tester.tap(find.byType(Card));
      await tester.pump();

      expect(tapped, true);
    });

    testWidgets('calls onReport when report button is pressed', (tester) async {
      bool reported = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductCard(
              product: safeProduct,
              userProfile: const UserProfile(selectedAllergenIds: {}),
              onReport: () => reported = true,
            ),
          ),
        ),
      );

      await tester.tap(find.text('דווח בעיה'));
      await tester.pump();

      expect(reported, true);
    });

    testWidgets('displays contains allergens section', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductCard(
              product: avoidProduct,
              userProfile: const UserProfile(selectedAllergenIds: {}),
            ),
          ),
        ),
      );

      expect(find.text('מכיל:'), findsOneWidget);
      expect(find.text('גלוטן'), findsOneWidget);
    });

    testWidgets('displays may contain allergens section', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProductCard(
              product: cautionProduct,
              userProfile: const UserProfile(selectedAllergenIds: {}),
            ),
          ),
        ),
      );

      expect(find.text('עשוי להכיל:'), findsOneWidget);
      expect(find.text('גלוטן'), findsOneWidget);
    });

    testWidgets('avoid row shows the contextual text below the pill',
        (tester) async {
      await tester.pumpWidget(card(avoidProduct, {'1'}));
      final text = find.text('מכיל גלוטן');
      expect(text, findsOneWidget);
      expect(tester.widget<Text>(text).style!.color,
          AppColorsExt.light().avoidText);
      expect(tester.getTopLeft(text).dy,
          greaterThan(tester.getBottomLeft(find.text('להימנע')).dy));
    });

    testWidgets('caution row shows the contextual text', (tester) async {
      await tester.pumpWidget(card(cautionProduct, {'1'}));
      final text = find.text('חשש לגלוטן');
      expect(text, findsOneWidget);
      expect(tester.widget<Text>(text).style!.color,
          AppColorsExt.light().cautionText);
    });

    testWidgets('safe row shows the contextual text', (tester) async {
      await tester.pumpWidget(card(safeProduct, {'1'}));
      final text = find.text('בטוח לצריכה');
      expect(text, findsOneWidget);
      expect(tester.widget<Text>(text).style!.color,
          AppColorsExt.light().safeText);
      expect(find.text('בטוח'), findsOneWidget); // pill unchanged (DD-3)
    });

    testWidgets('image-less row shows the fastfood placeholder',
        (tester) async {
      await tester.pumpWidget(card(avoidProduct, {}));
      expect(find.byIcon(Icons.fastfood), findsOneWidget);
      expect(find.byIcon(Icons.shopping_basket), findsNothing);
      final icon = tester.widget<Icon>(find.byIcon(Icons.fastfood));
      expect(icon.size, 24);
      expect(icon.color, AppColorsExt.light().iconMuted);
      final fill = tester.widget<ColoredBox>(find
          .ancestor(
              of: find.byIcon(Icons.fastfood),
              matching: find.byType(ColoredBox))
          .first);
      final ctx = tester.element(find.byType(ProductCard));
      expect(fill.color, Theme.of(ctx).colorScheme.surfaceContainerHigh);
    });

    // #642: the brand ✓ came from brands.trust_score, not from a check of the
    // product, so it is gone. #500: a long brand stays one ellipsized line.
    group('brand line (#642)', () {
      const longBrand =
          'החברה המאוחדת לייצור ושיווק מוצרי מזון טבעיים ואורגניים בע״מ';
      const longBrandProduct = Product(
        id: 'prod-long-brand',
        nameHe: 'חטיף דגנים',
        brandNameHe: longBrand,
      );

      Widget rtlCard(Product p) => MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: ProductCard(
                  product: p,
                  userProfile: const UserProfile(selectedAllergenIds: {}),
                ),
              ),
            ),
          );

      testWidgets('no check mark next to the brand', (tester) async {
        await tester.pumpWidget(rtlCard(longBrandProduct));

        expect(find.text(longBrand), findsOneWidget);
        expect(find.byIcon(Icons.verified), findsNothing);
      });

      testWidgets('a long brand stays on one ellipsized line at 320 dp',
          (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(rtlCard(longBrandProduct));

        expect(tester.takeException(), isNull);
        final brand = find.text(longBrand);
        final text = tester.widget<Text>(brand);
        expect(text.maxLines, 1);
        expect(text.overflow, TextOverflow.ellipsis);
        expect(tester.getRect(brand).left, greaterThanOrEqualTo(0));
        expect(tester.getRect(brand).right, lessThanOrEqualTo(320));
      });

      testWidgets('a product without a brand renders no brand mark',
          (tester) async {
        await tester.pumpWidget(
          rtlCard(const Product(id: 'prod-no-brand', nameHe: 'מוצר ללא מותג')),
        );

        expect(tester.takeException(), isNull);
        expect(find.byIcon(Icons.verified), findsNothing);
      });
    });
  });

  group('ProductCard dark mode', () {
    final avoidProduct = Product(
      id: 'prod-dark-avoid',
      nameHe: 'לחם חיטה',
      brandNameHe: 'מאפה',
      isKosher: false,
      allergens: [
        ProductAllergen(
            allergenId: '1', allergenNameHe: 'גלוטן', severity: 'contains'),
      ],
    );

    final cautionProduct = Product(
      id: 'prod-dark-caution',
      nameHe: 'עוגיות',
      brandNameHe: 'בית אפייה',
      isKosher: true,
      allergens: [
        ProductAllergen(
            allergenId: '1', allergenNameHe: 'גלוטן', severity: 'may_contain'),
      ],
    );

    final safeProduct = Product(
      id: 'prod-dark-safe',
      nameHe: 'פסטו',
      brandNameHe: 'טרה',
      isKosher: true,
      allergens: [
        ProductAllergen(
            allergenId: '99',
            allergenNameHe: 'לא רלוונטי',
            severity: 'contains'),
      ],
      verified: true,
    );

    // Pumps a ProductCard using [buildDarkAppTheme] — exercises the
    // AppColorsExt.dark() token path that the light-mode tests never reach.
    Widget buildDark(Product product, UserProfile profile) => MaterialApp(
          theme: buildDarkAppTheme(),
          darkTheme: buildDarkAppTheme(),
          themeMode: ThemeMode.dark,
          home: Scaffold(
            body: ProductCard(product: product, userProfile: profile),
          ),
        );

    testWidgets('avoid status badge renders in dark mode with dark avoid color',
        (tester) async {
      await tester.pumpWidget(buildDark(
        avoidProduct,
        const UserProfile(selectedAllergenIds: {'1'}),
      ));

      // Status label renders.
      expect(find.text('להימנע'), findsOneWidget);

      // The dark AppColorsExt extension must be registered — verify the avoid
      // color token resolves to the dark palette value, not the light fallback.
      final BuildContext ctx = tester.element(find.byType(ProductCard));
      final AppColorsExt ext = Theme.of(ctx).extension<AppColorsExt>()!;
      expect(ext.avoid, equals(AppColorsExt.dark().avoid));
      expect(ext.avoid, isNotNull);
    });

    testWidgets(
        'caution status badge renders in dark mode with dark cautionText color',
        (tester) async {
      await tester.pumpWidget(buildDark(
        cautionProduct,
        const UserProfile(selectedAllergenIds: {'1'}),
      ));

      expect(find.text('זהירות'), findsOneWidget);

      final BuildContext ctx = tester.element(find.byType(ProductCard));
      final AppColorsExt ext = Theme.of(ctx).extension<AppColorsExt>()!;
      expect(ext.cautionText, equals(AppColorsExt.dark().cautionText));
      expect(ext.cautionText, isNotNull);
    });

    testWidgets('safe status badge renders in dark mode with dark safeText color',
        (tester) async {
      await tester.pumpWidget(buildDark(
        safeProduct,
        const UserProfile(selectedAllergenIds: {'1'}),
      ));

      expect(find.text('בטוח'), findsOneWidget);

      final BuildContext ctx = tester.element(find.byType(ProductCard));
      final AppColorsExt ext = Theme.of(ctx).extension<AppColorsExt>()!;
      expect(ext.safeText, equals(AppColorsExt.dark().safeText));
      expect(ext.safeText, isNotNull);
    });

    testWidgets('contextual text uses the dark caution token', (tester) async {
      await tester.pumpWidget(buildDark(
        cautionProduct,
        const UserProfile(selectedAllergenIds: {'1'}),
      ));
      expect(tester.widget<Text>(find.text('חשש לגלוטן')).style!.color,
          AppColorsExt.dark().cautionText);
    });
  });

  group('ProductCard unchecked (#640)', () {
    final unchecked = Product(
      id: 'prod-unchecked',
      nameHe: 'חלווה',
      brandNameHe: 'טרה',
      allergens: [
        ProductAllergen(
            allergenId: '99', allergenNameHe: 'לא רלוונטי', severity: 'contains'),
      ],
    );
    final uncheckedCaution = Product(
      id: 'prod-unchecked-caution',
      nameHe: 'עוגיות',
      allergens: [
        ProductAllergen(
            allergenId: '1', allergenNameHe: 'גלוטן', severity: 'may_contain'),
      ],
    );

    Widget rtl(Product p, Set<String> ids, {ThemeData? theme}) => MaterialApp(
          theme: theme,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ProductCard(
                product: p,
                userProfile: UserProfile(selectedAllergenIds: ids),
              ),
            ),
          ),
        );

    testWidgets('no match on an unverified product is grey, never "בטוח"',
        (tester) async {
      await tester.pumpWidget(rtl(unchecked, {'1'}));
      final colors = AppColorsExt.light();

      expect(find.text('לא נבדק'), findsOneWidget);
      expect(find.byIcon(Icons.help), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNothing);
      expect(find.textContaining('בטוח'), findsNothing);
      expect(tester.widget<Text>(find.text('לא נבדק')).style!.color,
          colors.uncheckedText);
      final line = find.text('המידע עוד לא אומת');
      expect(line, findsOneWidget);
      expect(tester.widget<Text>(line).style!.color, colors.uncheckedText);
    });

    testWidgets('an unverified product still warns (caution)', (tester) async {
      await tester.pumpWidget(rtl(uncheckedCaution, {'1'}));
      expect(find.text('זהירות'), findsOneWidget);
      expect(find.text('חשש לגלוטן'), findsOneWidget);
      expect(find.text('לא נבדק'), findsNothing);
    });

    testWidgets('the grey pill fits at 320 dp and 2x text without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: ProductCard(
              product: unchecked,
              userProfile: const UserProfile(selectedAllergenIds: {'1'}),
            ),
          ),
        ),
      ));

      expect(tester.takeException(), isNull);
      expect(find.text('לא נבדק'), findsOneWidget);
    });

    testWidgets('dark theme uses the dark unchecked token', (tester) async {
      await tester.pumpWidget(
          rtl(unchecked, {'1'}, theme: buildDarkAppTheme()));
      expect(tester.widget<Text>(find.text('לא נבדק')).style!.color,
          AppColorsExt.dark().uncheckedText);
    });
  });
}