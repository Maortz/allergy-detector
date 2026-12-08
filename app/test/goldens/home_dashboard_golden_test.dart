@Tags(<String>['golden'])
library;

import 'package:app/screens/main_container.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';

/// Home dashboard (`home-dashboard.md`) inside the real [MainContainer]
/// chrome. The Scan tab's `SearchScanScreen` is mounted (IndexedStack) — its
/// laser is frozen by the harness's E2E services, so settling never hangs.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    PackageInfo.setMockInitialValues(
      appName: 'app',
      packageName: 'com.example.app',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    await GoldenFixtures.seedScanHistory(goldenNow);
  });

  Widget home() => MainContainer(
        userProfile: GoldenFixtures.activeUser,
        allergens: GoldenFixtures.catalog,
        onProfileUpdated: (_) {},
      );

  // No LTR smoke variant yet: MainContainer and HomeScreen force RTL via their
  // own Directionality, so an LTR render is byte-identical to RTL and would be
  // false coverage. Tracked in #458.
  for (final variant in GoldenVariant.matrix) {
    goldenTest('home dashboard ${variant.suffix}', (tester) async {
      await pumpGolden(tester, home(), variant: variant);
      await expectGolden('home', 'populated', variant);
    });
  }
}
