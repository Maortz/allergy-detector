// Suite B (#433) screenshot ids. Pure Dart (through e2e_shot.dart), so the
// host-side manifest test can load it. Sibling suites never edit this file.
import '../harness/e2e_shot.dart';

abstract final class SuiteBShots {
  static const src01Results = E2eShot(
    id: 'SRC-01-results',
    screen: 'active-search-results',
    description: 'Series prefix: first rows, all Safe',
  );
  static const src01Scrolled = E2eShot(
    id: 'SRC-01-scrolled',
    screen: 'active-search-results',
    description: 'Scrolled to the last series row',
  );
  static const src01RowCopy = E2eShot(
    id: 'SRC-01-row-copy',
    screen: 'active-search-results',
    description: 'Row context text + DD-3 labels',
  );
  static const src02Latin = E2eShot(
    id: 'SRC-02-latin',
    screen: 'active-search-results',
    description: 'Latin query finds the bidi fixture',
  );
  static const src02Mixed = E2eShot(
    id: 'SRC-02-mixed',
    screen: 'active-search-results',
    description: 'Mixed Hebrew/Latin query',
  );
  static const src03Empty = E2eShot(
    id: 'SRC-03-empty',
    screen: 'active-search-results',
    description: 'Zero-result empty state',
  );
  static const src04DefaultFilter = E2eShot(
    id: 'SRC-04-default-filter',
    screen: 'active-search-results',
    description: 'Default filter hides Avoid',
  );
  static const src05ShowAll = E2eShot(
    id: 'SRC-05-show-all',
    screen: 'active-search-results',
    description: 'Show all: Safe, Caution, Avoid',
  );
  static const src06SafeOnly = E2eShot(
    id: 'SRC-06-safe-only',
    screen: 'active-search-results',
    description: 'Safe only',
  );
  static const src07Safe = E2eShot(
    id: 'SRC-07-safe',
    screen: 'product-details-safe',
    description: 'Safe pill, checked peanut + milk',
  );
  static const src08Caution = E2eShot(
    id: 'SRC-08-caution',
    screen: 'product-details-caution',
    description: 'Caution pill, amber milk chips',
  );
  static const src09Avoid = E2eShot(
    id: 'SRC-09-avoid',
    screen: 'product-details-avoid',
    description: 'Red banner, red detected chip',
  );
  static const src09Ingredients = E2eShot(
    id: 'SRC-09-ingredients',
    screen: 'product-details-avoid',
    description: 'Peanut highlighted in ingredients',
  );
  static const src10ContainsWins = E2eShot(
    id: 'SRC-10-contains-wins',
    screen: 'product-details-avoid',
    description: 'Contains peanut + may-contain milk is Avoid',
  );
  static const src11Unselected = E2eShot(
    id: 'SRC-11-unselected-safe',
    screen: 'product-details-safe',
    description: 'Sesame-only product is Safe',
  );
  static const src12Row = E2eShot(
    id: 'SRC-12-row',
    screen: 'active-search-results',
    description: 'No allergens selected: every-allergen row is Safe',
  );
  static const src12EveryAllergen = E2eShot(
    id: 'SRC-12-every-allergen-safe',
    screen: 'product-details-safe',
    description: 'No allergens selected: all Safe',
  );
  static const src13LongNameRow = E2eShot(
    id: 'SRC-13-long-name-row',
    screen: 'active-search-results',
    description: 'Long name inside its row',
  );
  static const src13LongName = E2eShot(
    id: 'SRC-13-long-name',
    screen: 'product-details-safe',
    description: 'Long name wraps on details',
  );
  static const src13NoBrand = E2eShot(
    id: 'SRC-13-no-brand',
    screen: 'product-details-safe',
    description: 'No brand line',
  );
  static const src13NoImage = E2eShot(
    id: 'SRC-13-no-image',
    screen: 'product-details-safe',
    description: 'Image placeholder',
  );
  static const src13RowPlaceholder = E2eShot(
    id: 'SRC-13-row-placeholder',
    screen: 'active-search-results',
    description: 'Row thumbnail placeholder',
  );
  static const src14Cached = E2eShot(
    id: 'SRC-14-cached',
    screen: 'active-search-results',
    description: 'Backend down: cached results',
  );
  static const src15Error = E2eShot(
    id: 'SRC-15-error',
    screen: 'active-search-results',
    description: 'Stale cache + backend down: error',
  );
  static const src15Recovered = E2eShot(
    id: 'SRC-15-recovered',
    screen: 'active-search-results',
    description: 'Retry after backend is back',
  );
  static const src16Unchecked = E2eShot(
    id: 'SRC-16-unchecked',
    screen: 'product-details-safe',
    description: 'Unverified product: grey "לא נבדק", no checked allergens',
  );
  static const src17Brand = E2eShot(
    id: 'SRC-17-brand',
    screen: 'active-search-results',
    description: 'Brand name lists its products (#701)',
  );
  static const src17NameAndBrand = E2eShot(
    id: 'SRC-17-name-and-brand',
    screen: 'active-search-results',
    description: 'Name word + brand word, any order (#701)',
  );
  static const src17LowerCase = E2eShot(
    id: 'SRC-17-lower-case',
    screen: 'active-search-results',
    description: 'Lower-case Latin brand (#701)',
  );
  static const src18Barcode = E2eShot(
    id: 'SRC-18-barcode',
    screen: 'active-search-results',
    description: 'Typed barcode lists its product (#701)',
  );
  static const src18Unknown = E2eShot(
    id: 'SRC-18-unknown-barcode',
    screen: 'active-search-results',
    description: 'Typed unknown barcode offers to add it (#701)',
  );
  static const scn01Recent = E2eShot(
    id: 'SCN-01-recent',
    screen: 'search-scan',
    description: 'Scanned product in recent-scan card',
  );
  static const scn01DetailsAvoid = E2eShot(
    id: 'SCN-01-details-avoid',
    screen: 'product-details-avoid',
    description: 'Scanned Avoid product details',
  );
  static const scn01RecentAvoid = E2eShot(
    id: 'SCN-01-recent-avoid',
    screen: 'search-scan',
    description: 'Recent-scan card shows Avoid',
  );
  static const scn02NotFound = E2eShot(
    id: 'SCN-02-not-found',
    screen: 'search-scan',
    description: 'Unknown barcode: not-found sheet (#643)',
  );
  static const scn03Denied = E2eShot(
    id: 'SCN-03-denied',
    screen: 'search-scan',
    description: 'Camera permission denied',
  );
  static const det01Native = E2eShot(
    id: 'DET-01-native-share',
    screen: 'product-details-safe',
    description: 'Native share requested (Android)',
  );
  static const det01Clipboard = E2eShot(
    id: 'DET-01-clipboard',
    screen: 'product-details-safe',
    description: 'Clipboard fallback toast (web)',
  );
  static const det02Back = E2eShot(
    id: 'DET-02-back',
    screen: 'active-search-results',
    description: 'Back keeps query + scroll',
  );

  /// Every Suite B shot, in case-table order.
  static const List<E2eShot> all = [
    src01Results,
    src01Scrolled,
    src01RowCopy,
    src02Latin,
    src02Mixed,
    src03Empty,
    src04DefaultFilter,
    src05ShowAll,
    src06SafeOnly,
    src07Safe,
    src08Caution,
    src09Avoid,
    src09Ingredients,
    src10ContainsWins,
    src11Unselected,
    src12Row,
    src12EveryAllergen,
    src13LongNameRow,
    src13LongName,
    src13NoBrand,
    src13NoImage,
    src13RowPlaceholder,
    src14Cached,
    src15Error,
    src15Recovered,
    src16Unchecked,
    src17Brand,
    src17NameAndBrand,
    src17LowerCase,
    src18Barcode,
    src18Unknown,
    scn01Recent,
    scn01DetailsAvoid,
    scn01RecentAvoid,
    scn02NotFound,
    scn03Denied,
    det01Native,
    det01Clipboard,
    det02Back,
  ];
}
