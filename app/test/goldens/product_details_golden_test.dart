@Tags(<String>['golden'])
library;

import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/screens/product_details.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';

/// Product details in each verdict state (`product-details-safe.md`,
/// `product-details-caution.md`, `product-details-avoid.md`), including the
/// #640 unchecked state (spec `product-details-safe.md` §5 "Unchecked state").
void main() {
  setUp(() {
    // The favorite toggle reads SharedPreferences on mount.
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  final products = <AllergenStatus, Product>{
    AllergenStatus.safe: GoldenFixtures.safeProduct,
    AllergenStatus.caution: GoldenFixtures.cautionProduct,
    AllergenStatus.avoid: GoldenFixtures.avoidProduct,
    AllergenStatus.unchecked: GoldenFixtures.uncheckedProduct,
  };

  for (final MapEntry(key: status, value: product) in products.entries) {
    test('fixture ${product.id} resolves to ${status.name}', () {
      expect(GoldenFixtures.activeUser.statusFor(product), status);
    });

    for (final variant in GoldenVariant.matrix) {
      goldenTest('product details ${status.name} ${variant.suffix}',
          (tester) async {
        await pumpGolden(
          tester,
          ProductDetailsScreen(
            product: product,
            userProfile: GoldenFixtures.activeUser,
            allergenCatalog: GoldenFixtures.catalog,
          ),
          variant: variant,
        );
        await expectGolden('product_details', status.name, variant);
      });
    }
  }
}
