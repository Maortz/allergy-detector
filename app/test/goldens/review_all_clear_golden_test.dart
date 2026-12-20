@Tags(<String>['golden'])
library;

import 'package:app/screens/review_all_clear_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Review All Clear — spec `review-all-clear.md`, Stitch screen
/// `3c43a140383248dfa16bbd286c79f4f2`. Host: direct.
void main() {
  setUp(goldenAppSetUp);

  goldenCases('review_all_clear', <GoldenCase>[
    GoldenCase(
      'default',
      () => ReviewAllClearScreen(
        totalPointsEarned: 30,
        productsScanned: 3,
        onReturnHome: () {},
        profile: GoldenFixtures.activeUser,
      ),
    ),
  ]);
}
