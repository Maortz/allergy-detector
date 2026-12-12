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
  /// (search matches `name_he` only, and no fixture has a Latin-only name).
  static const String latin = 'Crunchy Bites';
}
