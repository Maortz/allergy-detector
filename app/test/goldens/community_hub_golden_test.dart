@Tags(<String>['golden'])
library;

import 'package:app/models/pending_review.dart';
import 'package:app/screens/community_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Community Hub — spec `community-hub.md` (§5.2 loading, §5.3 error), Stitch
/// screen `a8c9931205604870a6ecee4456c6e808` (loading:
/// `9412dcbd08c34571b1b8c582e477546c`; error:
/// `a881dbbdc8834027ad02131e782c120a`). Host: direct in a `Scaffold`
/// (MainContainer cannot inject queue/stats without Supabase; tab chrome is
/// covered by the home/search_scan/favorites goldens).
void main() {
  setUp(goldenAppSetUp);

  Widget hub({
    bool isLoading = false,
    bool hasError = false,
    List<PendingReview> queue = GoldenFixtures.reviewQueue,
    int? verified = 128,
    int? added = 37,
  }) =>
      Scaffold(
        body: CommunityScreen(
          currentNavIndex: 2,
          onNavIndexChanged: (_) {},
          isLoading: isLoading,
          hasError: hasError,
          onRetry: () {},
          pendingReviews: queue,
          allergens: GoldenFixtures.catalog,
          verifiedCount: verified,
          addedCount: added,
          onAddProductTap: () {},
          onStartReview: () {},
        ),
      );

  goldenCases('community_hub', <GoldenCase>[
    // divergence: #475 insight cards missing, hero has no photo (all states).
    GoldenCase('populated', hub),
    GoldenCase(
      'loading',
      () => hub(isLoading: true, verified: null, added: null),
      variants: GoldenVariant.phoneThemes,
      settle: false,
    ),
    GoldenCase(
      'error',
      () => hub(hasError: true, verified: null, added: null),
      variants: GoldenVariant.phoneThemes,
    ),
    GoldenCase(
      'queue_empty',
      () => hub(queue: const <PendingReview>[]),
      variants: GoldenVariant.phoneThemes,
    ),
  ]);
}
