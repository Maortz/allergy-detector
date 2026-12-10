@Tags(<String>['golden'])
library;

import 'package:app/screens/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Home dashboard non-happy states — spec `home-dashboard.md` §5 (empty feed:
/// Stitch `7ec4966cbb8847bc9d7da908eec05727`; loading:
/// `ba2c4baced9c4a3f9bec305480e393ba`). Separate from the pilot file because
/// its `setUp` seeds scan history for every test. Host: real `MainContainer`
/// (empty feed) / direct `HomeScreen` (loading).
void main() {
  setUp(goldenAppSetUp);

  goldenCases('home', <GoldenCase>[
    // divergence: #469 shell app bar lacks brand text + avatar (DD-8).
    // divergence: #472 greeting, hero card, quick-scan band (HD1-HD5).
    GoldenCase(
      'empty_feed',
      () => goldenMainContainer(GoldenFixtures.activeUser),
      variants: GoldenVariant.phoneThemes,
    ),
    // divergence: #472 greeting, hero card, quick-scan band (HD1-HD5).
    GoldenCase(
      'loading',
      () => Scaffold(
        body: HomeScreen(
          userProfile: GoldenFixtures.activeUser,
          allergens: GoldenFixtures.catalog,
          onProfileUpdated: (_) {},
          onScanTap: () {},
          currentNavIndex: 0,
          onNavIndexChanged: (_) {},
          isLoading: true,
        ),
      ),
      variants: GoldenVariant.phoneThemes,
      settle: false,
    ),
  ]);
}
