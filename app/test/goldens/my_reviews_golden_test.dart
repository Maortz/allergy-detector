@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:app/models/user_contribution.dart';
import 'package:app/screens/my_reviews_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fakes.dart';
import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// My reviews — spec `nav-drawer-user.md` §3 row 4; Stitch screen
/// `f746f3e2e1f64b88be971a69ed947327`. Host: direct.
void main() {
  setUp(goldenAppSetUp);

  goldenCases('my_reviews', <GoldenCase>[
    // divergence: #484 app-bar title not AppTypography.titleMedium.
    GoldenCase(
      'populated',
      () => MyReviewsScreen(loadReviews: () async => GoldenFixtures.myReviews),
    ),
    GoldenCase(
      'loading',
      () => MyReviewsScreen(loadReviews: neverCompletes<List<MyReview>>),
      variants: GoldenVariant.phoneThemes,
      settle: false,
    ),
    GoldenCase(
      'empty',
      () => MyReviewsScreen(loadReviews: () async => const <MyReview>[]),
      variants: GoldenVariant.phoneThemes,
    ),
    GoldenCase(
      'error',
      () => MyReviewsScreen(
        loadReviews: () =>
            Future<List<MyReview>>.error(const SocketException('offline')),
      ),
      variants: GoldenVariant.phoneThemes,
    ),
  ]);
}
