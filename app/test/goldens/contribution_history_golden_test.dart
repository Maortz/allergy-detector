@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:app/models/user_contribution.dart';
import 'package:app/screens/contribution_history_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fakes.dart';
import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Contribution history — spec `settings-profile.md` §4.3; Stitch screen
/// `dbad30d71d9b4366966a1c28cc33664e`. Host: direct.
void main() {
  setUp(goldenAppSetUp);

  goldenCases('contribution_history', <GoldenCase>[
    // divergence: #484 app-bar title not AppTypography.titleMedium.
    GoldenCase(
      'populated',
      () => ContributionHistoryScreen(
        loadContributions: () async => GoldenFixtures.contributions,
      ),
    ),
    GoldenCase(
      'loading',
      () => ContributionHistoryScreen(
        loadContributions: neverCompletes<List<ProductContribution>>,
      ),
      variants: GoldenVariant.phoneThemes,
      settle: false,
    ),
    GoldenCase(
      'empty',
      () => ContributionHistoryScreen(
        loadContributions: () async => const <ProductContribution>[],
      ),
      variants: GoldenVariant.phoneThemes,
    ),
    GoldenCase(
      'error',
      () => ContributionHistoryScreen(
        loadContributions: () => Future<List<ProductContribution>>.error(
          const SocketException('offline'),
        ),
      ),
      variants: GoldenVariant.phoneThemes,
    ),
  ]);
}
