@Tags(<String>['golden'])
library;

import 'package:app/models/user_profile.dart';
import 'package:app/screens/onboarding_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';

/// Onboarding step 1, allergen selection, with 0 and 2 allergens selected.
void main() {
  const states = <String, UserProfile>{
    'none_selected': GoldenFixtures.newUser,
    'two_selected': GoldenFixtures.twoSelected,
  };

  // divergence: #468 hero band renders black (1x1 placeholder asset).
  for (final MapEntry(key: state, value: profile) in states.entries) {
    for (final variant in GoldenVariant.matrix) {
      goldenTest('onboarding $state ${variant.suffix}', (tester) async {
        await pumpGolden(
          tester,
          OnboardingScreen(
            allergens: GoldenFixtures.catalog,
            userProfile: profile,
            onProfileUpdated: (_) {},
          ),
          variant: variant,
        );
        await expectGolden('onboarding', state, variant);
      });
    }
  }
}
