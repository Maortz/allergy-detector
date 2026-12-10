@Tags(<String>['golden'])
library;

import 'dart:async';

import 'package:app/core/app_keys.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/admin_brands_screen.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/utils/app_dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fakes.dart';
import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Dialogs — `_dialogs.md` D-1 (Stitch screen
/// `e04e8b6554954cf9b29b2e956db95e38`), D-2
/// (`3def9aa18ff44e559b62e77153fc58f1`), D-3
/// (`4e652f2ece7f466aad8fee02d16baec2`), "Visual conventions (all dialogs)".
/// Each dialog is opened through the real path the user takes.
void main() {
  setUp(goldenAppSetUp);

  goldenCases('dialog_wizard_exit', <GoldenCase>[
    // divergence: #483 inline dialog bypasses showWizardExitDialog (D-1 copy/styling).
    GoldenCase(
      'open',
      () => AddProductWizard(
        allergens: GoldenFixtures.catalog,
        brands: GoldenFixtures.brandNames,
        productService: GoldenProductService(),
      ),
      arrange: (t) async {
        await t.enterText(
          find.byKey(const ValueKey<String>(AppKeys.wizardName)),
          'חטיף אורז מלא',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await settleGolden(t);
        await t.tap(find.byType(BackButton));
        await settleGolden(t);
      },
    ),
  ]);
  goldenCases('dialog_logout', <GoldenCase>[
    // divergence: #482 title off AppTypography, grey background, left-aligned actions.
    GoldenCase(
      'open',
      () => SettingsScreen(
        userProfile: GoldenFixtures.activeUser,
        allergens: GoldenFixtures.catalog,
        onProfileUpdated: (_) {},
        currentNavIndex: 0,
        onNavIndexChanged: (_) {},
      ),
      arrange: (t) async {
        await t.ensureVisible(find.text('התנתק מהחשבון'));
        await t.pumpAndSettle();
        await t.tap(find.text('התנתק מהחשבון'));
        await settleGolden(t);
      },
    ),
  ]);
  goldenCases('dialog_brand_delete', <GoldenCase>[
    // divergence: #482 title off AppTypography, grey background, left-aligned actions.
    GoldenCase(
      'open',
      () => AdminBrandsScreen.testable(
        brandService: GoldenBrandService(brands: GoldenFixtures.brands),
      ),
      arrange: (t) async {
        unawaited(showBrandDeleteDialog(t.element(find.byType(AdminBrandsScreen))));
        await settleGolden(t);
      },
    ),
  ]);
}
