import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/services/scan_history_service.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/widgets/product_card.dart';
import 'package:app/widgets/status_badge.dart';

/// #640: a product nobody has checked never says "בטוח" — not on the product
/// card (search results), the product page, or the StatusBadge used by the
/// home feed, the Scan tab's recent row and scan history.
void main() {
  final unverified = Product(
    id: 'p-unverified',
    nameHe: 'חלווה',
    brandNameHe: 'טרה',
    ingredients: 'טחינה, סוכר',
    isKosher: true,
    allergens: [
      ProductAllergen(
          allergenId: 'sesame', allergenNameHe: 'שומשום', severity: 'contains'),
    ],
  );
  const profiles = <String, UserProfile>{
    'no allergens selected': UserProfile(hasCompletedOnboarding: true),
    'non-matching allergens': UserProfile(
        selectedAllergenIds: {'peanut', 'milk'}, hasCompletedOnboarding: true),
  };
  final themes = <String, ThemeData Function()>{
    'light': buildAppTheme,
    'dark': buildDarkAppTheme,
  };

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget host(ThemeData theme, Widget child) => MaterialApp(
        theme: theme,
        home: Directionality(textDirection: TextDirection.rtl, child: child),
      );

  for (final MapEntry(key: who, value: profile) in profiles.entries) {
    for (final MapEntry(key: themeName, value: theme) in themes.entries) {
      testWidgets('$who, $themeName: product card', (tester) async {
        await tester.pumpWidget(host(
            theme(),
            Scaffold(
                body: ProductCard(product: unverified, userProfile: profile))));
        expect(find.text('לא נבדק'), findsOneWidget);
        expect(find.textContaining('בטוח'), findsNothing);
      });

      testWidgets('$who, $themeName: product page', (tester) async {
        await tester.pumpWidget(host(theme(),
            ProductDetailsScreen(product: unverified, userProfile: profile)));
        await tester.pump();
        expect(find.text('לא נבדק'), findsOneWidget);
        expect(find.textContaining('בטוח'), findsNothing);
      });

      testWidgets('$who, $themeName: recorded scan badge', (tester) async {
        await ScanHistoryService.record(unverified, profile);
        final entry = (await ScanHistoryService.recentScans()).single;
        final status = entry.statusFor(profile);
        await tester.pumpWidget(
            host(theme(), Scaffold(body: StatusBadge(status: status))));
        expect(status, AllergenStatus.unchecked);
        expect(find.text('לא נבדק'), findsOneWidget);
        expect(find.textContaining('בטוח'), findsNothing);
      });
    }
  }
}
