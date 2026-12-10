@Tags(<String>['golden'])
library;

import 'package:app/screens/onboarding_step_2_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Onboarding step 2 (notifications) — spec
/// `onboarding-step-2-notifications.md`, Stitch screen
/// `7142e1d9c3444da28cbe9ad1d182e210`. Host: direct.
void main() {
  setUp(goldenAppSetUp);

  goldenCases('onboarding_step2', <GoldenCase>[
    GoldenCase(
      'default',
      () => OnboardingStep2Screen(
        userProfile: GoldenFixtures.twoSelected,
        onProfileUpdated: (_) {},
      ),
    ),
  ]);
}
