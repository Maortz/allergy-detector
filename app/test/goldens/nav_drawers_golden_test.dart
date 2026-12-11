@Tags(<String>['golden'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Navigation drawers — specs `nav-drawer-user.md` (Stitch screen
/// `6e8f8bcbe71548b0a7f1bf6920de7343`) and `nav-drawer-admin.md` (Stitch
/// screen `b4224114bb2e4ff6a2cca1db65a401f6`), DD-14 footer. Host: real
/// `MainContainer`; the user profile opens `drawer`, the admin opens
/// `endDrawer`.
void main() {
  setUp(goldenAppSetUp);

  goldenCases('drawer_user', <GoldenCase>[
    // divergence: #469 shell app bar lacks brand text + avatar (DD-8).
    GoldenCase(
      'open',
      () => goldenMainContainer(GoldenFixtures.activeUser),
      arrange: openMainDrawer,
    ),
  ]);
  goldenCases('drawer_admin', <GoldenCase>[
    // divergence: #480 admin drawer opens from the left edge under RTL.
    // divergence: #469 shell app bar lacks brand text + avatar (DD-8).
    GoldenCase(
      'open',
      () => goldenMainContainer(GoldenFixtures.adminUser),
      arrange: openMainDrawer,
    ),
  ]);
}
