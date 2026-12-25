import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    // The favorite toggle reads/writes SharedPreferences on mount.
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'a catalog allergen with a UUID id shows its icon, not the fallback (#644)',
      (tester) async {
    const mustardId = 'a0000000-0000-0000-0000-000000000011';
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: ProductDetailsScreen(
          product: Product(
            id: 'p-mustard',
            nameHe: 'רוטב חרדל',
            allergens: [
              ProductAllergen(
                allergenId: mustardId,
                allergenNameHe: 'חרדל',
                severity: 'contains',
              ),
            ],
          ),
          userProfile: const UserProfile(
            selectedAllergenIds: {mustardId},
            hasCompletedOnboarding: true,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.filter_vintage), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber), findsNothing);
  });
}
