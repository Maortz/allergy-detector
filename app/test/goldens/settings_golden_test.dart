@Tags(<String>['golden'])
library;

import 'package:app/models/user_profile.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/services/account_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_account_auth.dart';
import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// The signed-in account's address. Kept here so `golden_fixtures.dart`,
/// edited by several open PRs, is untouched.
const _signedInEmail = 'dana@example.com';

/// Settings & profile — spec `settings-profile.md` (§5.7 loading), Stitch
/// screen `3a2bc2f1aac1444886d44def38b72bc4`. Brand bar per §3 row 1 (#478).
/// The isAdmin-gated admin row is kept per §4.3 (#184, #478). The
/// appearance section renders because `onThemeModeChanged` is wired, as in
/// production. The account card (settings-profile §4.5, #647) renders for a
/// guest, as in production; `signed_in` shows a registered account.
/// Host: direct.
void main() {
  setUp(goldenAppSetUp);

  Widget settings(
    UserProfile profile, {
    bool isLoading = false,
    AccountAuth? account,
  }) =>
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
        account: account ?? FakeAccountAuth(),
      );

  goldenCases('settings', <GoldenCase>[
    GoldenCase('populated', () => settings(GoldenFixtures.activeUser)),
    // Admin row "נהל מותגים" kept on Settings (§4.3, #184, #478).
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
      'signed_in',
      () => settings(
        GoldenFixtures.activeUser,
        account: FakeAccountAuth(registeredEmail: _signedInEmail),
      ),
      variants: GoldenVariant.phoneThemes,
    ),
    GoldenCase(
      'loading',
      () => settings(GoldenFixtures.activeUser, isLoading: true),
      variants: GoldenVariant.phoneThemes,
      settle: false,
    ),
  ]);
}
