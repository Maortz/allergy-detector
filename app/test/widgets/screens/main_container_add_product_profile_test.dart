import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/screens/main_container.dart';

/// Issue #550: the add-product entry point in [MainContainer] hands the
/// signed-in profile to the wizard, which forwards it to the success screen's
/// DD-8 avatar (that hop is pinned in `add_product_submit_test.dart`).
// Never pumpAndSettle here: the Scan tab's laser animation repeats forever.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Community "add product" opens the wizard with the user profile',
      (tester) async {
    const profile = UserProfile(
      hasCompletedOnboarding: true,
      displayName: 'דניאל',
    );
    await tester.pumpWidget(MaterialApp(
      home: MainContainer(
        userProfile: profile,
        allergens: const [],
        onProfileUpdated: (_) {},
      ),
    ));

    final community = tester.widget<CommunityScreen>(
        find.byType(CommunityScreen, skipOffstage: false));
    community.onAddProductTap!();
    await _settle(tester);

    final wizard = tester.widget<AddProductWizard>(find.byType(AddProductWizard));
    expect(wizard.profile, same(profile));
  });
}
