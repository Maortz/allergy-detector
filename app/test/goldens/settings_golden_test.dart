@Tags(<String>['golden'])
library;

import 'package:app/models/user_profile.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Settings & profile — spec `settings-profile.md` (§5.7 loading), Stitch
/// screen `3a2bc2f1aac1444886d44def38b72bc4`. Admin row per §4 (TB entry). The
/// appearance section renders because `onThemeModeChanged` is wired, as in
/// production. Host: direct.
void main() {
  setUp(goldenAppSetUp);

  Widget settings(UserProfile profile, {bool isLoading = false}) =>
      SettingsScreen(
        userProfile: profile,
        allergens: GoldenFixtures.catalog,
        onProfileUpdated: (_) {},
        currentNavIndex: 0,
        onNavIndexChanged: (_) {},
        onContactTap: () {},
        onAdminBrandsTap: () {},
        themeMode: ThemeMode.system,
        onThemeModeChanged: (_) {},
        isLoading: isLoading,
      );

  goldenCases('settings', <GoldenCase>[
    // divergence: #477 centred title (DD-15).
    // divergence: #478 no brand bar, avatar badge, gap under name (ST1).
    GoldenCase('populated', () => settings(GoldenFixtures.activeUser)),
    // divergence: #478 admin row "נהל מותגים" belongs in the admin drawer (ST8).
    GoldenCase(
      'admin',
      () => settings(GoldenFixtures.adminUser),
      variants: GoldenVariant.phoneThemes,
      // The admin row sits below the phone fold: scroll it into frame.
      arrange: (t) async {
        await t.ensureVisible(find.text('נהל מותגים'));
        await settleGolden(t);
      },
    ),
    GoldenCase(
      'loading',
      () => settings(GoldenFixtures.activeUser, isLoading: true),
      variants: GoldenVariant.phoneThemes,
      settle: false,
    ),
  ]);
}
