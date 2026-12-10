@Tags(<String>['golden'])
library;

import 'package:app/models/pending_review.dart';
import 'package:app/screens/community_review_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';

/// Community review: single column on phone, the two-column bento at wide
/// (≥ `AppBreakpoints.twoColumn`). Spec `community-review.md`, Stitch screen
/// `521b195cd91443849b0f983487ef5f9c`; empty queue (§7.3):
/// `76fc099b0447415991d17ff3f4e199a2`.
void main() {
  for (final variant in GoldenVariant.matrix) {
    goldenTest('community review ${variant.suffix}', (tester) async {
      await pumpGolden(
        tester,
        const CommunityReviewScreen(
          queue: GoldenFixtures.reviewQueue,
          pastContributions: GoldenFixtures.pastContributions,
        ),
        variant: variant,
      );
      await expectGolden('community_review', 'queue', variant);
    });
  }

  goldenCases('community_review', <GoldenCase>[
    GoldenCase(
      'empty',
      () => const CommunityReviewScreen(queue: <PendingReview>[]),
      variants: GoldenVariant.phoneThemes,
    ),
  ]);
}
