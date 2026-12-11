@Tags(<String>['golden'])
library;

import 'package:app/screens/review_next_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Review Next item — spec `review-next-item.md` (§5.2 loading), Stitch screen
/// `2d3d5126490f4c5496fc194b35a865a7` (loading:
/// `3005fabe856f432a84d011a2ec58779e`). Host: direct.
void main() {
  setUp(goldenAppSetUp);

  Widget next({bool isLoading = false}) => ReviewNextScreen(
        pointsEarned: 10,
        newWeeklyRank: 3,
        nextItem: GoldenFixtures.nextQueueItem,
        isLoading: isLoading,
        onCheckNow: () {},
        onSkip: () {},
        onGoHome: () {},
      );

  goldenCases('review_next', <GoldenCase>[
    // divergence: #476 brand bar centred, no menu or avatar.
    GoldenCase('populated', next),
    GoldenCase(
      'loading',
      () => next(isLoading: true),
      variants: GoldenVariant.phoneThemes,
      settle: false,
    ),
  ]);
}
