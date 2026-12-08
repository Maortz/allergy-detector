@Tags(<String>['golden'])
library;

import 'package:app/screens/community_review_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';

/// Community review: single column on phone, the two-column bento at wide
/// (≥ `AppBreakpoints.twoColumn`).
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
}
