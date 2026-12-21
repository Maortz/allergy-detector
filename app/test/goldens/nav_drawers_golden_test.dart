@Tags(<String>['golden'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Navigation drawers — specs `nav-drawer-user.md` (Stitch screen
/// `6e8f8bcbe71548b0a7f1bf6920de7343`) and `nav-drawer-admin.md` (Stitch
/// screen `b4224114bb2e4ff6a2cca1db65a401f6`), DD-14 footer. Host: real
/// `MainContainer`; the user and the admin profile both open `drawer`, from
/// the RTL right edge (#480).
void main() {
  setUp(goldenAppSetUp);

  goldenCases('drawer_user', <GoldenCase>[
    GoldenCase(
      'open',
      () => goldenMainContainer(GoldenFixtures.activeUser),
      arrange: openMainDrawer,
    ),
  ]);
  goldenCases('drawer_admin', <GoldenCase>[
    GoldenCase(
      'open',
      () => goldenMainContainer(GoldenFixtures.adminUser),
      arrange: openMainDrawer,
    ),
  ]);
}
