@Tags(<String>['golden'])
library;

import 'package:app/screens/scan_history_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Scan history — spec `nav-drawer-user.md` §3 row 2; Stitch screen
/// `354525c044af4399a12c43659148d1a8` (empty:
/// `3964f61e988142e1b09dc7afb5dbd5fb`). Host: direct.
void main() {
  setUp(goldenAppSetUp);

  goldenCases('scan_history', <GoldenCase>[
    // divergence: #378 richer art chrome (V-Art ⚠ in tracker).
    GoldenCase(
      'populated',
      () => const ScanHistoryScreen(userProfile: GoldenFixtures.activeUser),
      prepare: () => GoldenFixtures.seedScanHistory(goldenNow),
    ),
    GoldenCase(
      'empty',
      () => const ScanHistoryScreen(userProfile: GoldenFixtures.activeUser),
      variants: GoldenVariant.phoneThemes,
    ),
  ]);
}
