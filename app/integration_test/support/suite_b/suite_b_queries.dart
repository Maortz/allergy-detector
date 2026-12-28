// Suite B (#433) search queries. Pure Dart (through e2e_fixture_data.dart), so
// the host-side manifest test can load it and pin every query against the
// fixture seed. Sibling suites never edit this file.
import '../fixtures/e2e_fixture_data.dart';

abstract final class SuiteBQueries {
  /// Matches exactly one Safe, one Caution and one Avoid fixture for the
  /// peanut + milk personas: `חלווה שומשום` (sesame only → Safe),
  /// `עוגיות שיבולת שועל` (may contain milk → Caution) and
  /// `טבלת שוקולד עם בוטנים` (contains peanut → Avoid). It also matches the
  /// base-seed `רוגלך שוקולד` (contains eggs, may contain dairy → Caution).
  static const String statusMix = 'שו';

  /// The fixtures [statusMix] matches, in Safe, Caution, Avoid order.
  static const List<FixtureProduct> statusMixFixtures = [
    E2eProducts.unselectedOnly,
    E2eProducts.mayContainMilk,
    E2eProducts.containsPeanutMayContainMilk,
  ];

  /// A Latin-only substring of the bidi fixture `חטיף Crunchy Bites בטעם BBQ`
  /// (search matches the name and the brand, #701; no other fixture or brand
  /// has these words).
  static const String latin = 'Crunchy Bites';

  /// A brand name, `E2eBrands.hebrewOnly` (#701): search matches the brand.
  static const String brand = 'מאפיית הכפר';

  /// The fixtures whose brand is [brand].
  static const List<FixtureProduct> brandFixtures = [
    E2eProducts.unselectedOnly,
    E2eProducts.noImage,
  ];

  /// A word of the product name with a word of the brand, in both orders
  /// (#701). Both match only `E2eProducts.noImage` (`קרקר מלוח`).
  static const List<String> nameAndBrand = ['קרקר הכפר', 'הכפר קרקר'];

  /// The `Northwind Snacks` brand in lower case (#701): search ignores case.
  static const String latinBrandLower = 'northwind';

  /// The fixtures whose brand is `Northwind Snacks`.
  static const List<FixtureProduct> latinBrandFixtures = [
    E2eProducts.containsPeanutMayContainMilk,
    E2eProducts.mixedBidi,
  ];
}
