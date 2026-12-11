@Tags(<String>['golden'])
library;

import 'package:app/models/allergen.dart';
import 'package:app/screens/allergen_management_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Allergen management — spec `allergen-management.md`, Stitch screen
/// `ae91775d0e3d44698b83c6444ca59490`; the catalog error is the #256
/// `StateView`. Host: direct.
void main() {
  setUp(goldenAppSetUp);

  Widget manage(List<Allergen> allergens) => AllergenManagementScreen(
        allergens: allergens,
        userProfile: GoldenFixtures.activeUser,
        onProfileUpdated: (_) {},
      );

  goldenCases('allergen_management', <GoldenCase>[
    // divergence: #477 centred title (DD-15).
    GoldenCase('populated', () => manage(GoldenFixtures.catalog)),
    GoldenCase(
      'catalog_error',
      () => manage(const <Allergen>[]),
      variants: GoldenVariant.phoneThemes,
    ),
  ]);
}
