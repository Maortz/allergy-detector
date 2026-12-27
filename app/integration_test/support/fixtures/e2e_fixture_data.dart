// Deterministic E2E fixture data (#428): the single source of truth for every
// brand, product, product allergen and pending review that
// `scripts/seed-e2e.dart` writes into the local Supabase stack, and for the
// names, barcodes and search strings the `test/` and `integration_test/`
// suites assert on.
//
// PURE DART, NO IMPORTS. The seed CLI imports this file by relative path and
// runs on the plain Dart VM, without Flutter, so it must not import anything
// (not even `dart:` libraries). A test pins this. The Flutter-side half
// (personas, prefs presets, app-model conversion) lives in `e2e_fixtures.dart`,
// which re-exports this file.
//
// Conventions:
// - Fixture UUIDs are `e2e00000-0000-4000-80KK-<12 hex>`, where KK is the
//   table code: 01 brand, 02 product, 03 pending review, 04 synthetic user.
//   The whole fixture range is [E2eIds.rangeLow] .. [E2eIds.rangeHigh]; the
//   seed purges and re-inserts everything in it.
// - Fixture barcodes are 13 digits: [E2eBarcodes.reservedPrefix], a 5-digit
//   serial and the GS1 check digit, so the app's barcode rule (#679) accepts
//   them. `952` is the GS1 prefix for examples, so no real product uses it.
//   [E2eBarcodes.unknown] is reserved and never seeded.
// - Every timestamp is a fixed UTC instant (ISO-8601 with `Z`), never `now()`.
// - The allergen catalog is NOT duplicated: fixtures reference the 14 ids from
//   supabase/seed.sql, and a test pins them against that file.

/// `product_allergens.severity`.
enum FixtureSeverity {
  contains('contains'),
  mayContain('may_contain');

  const FixtureSeverity(this.wire);

  /// The database value.
  final String wire;
}

/// The verdict a persona sees for a product (mirrors the app's
/// `AllergenStatus`; `unchecked` = no match on an unverified product, #640).
enum FixtureStatus { safe, caution, avoid, unchecked }

/// `pending_reviews.status`.
enum FixtureReviewStatus {
  pending,
  approved,
  rejected;

  /// The database value.
  String get wire => name;
}

/// `pending_reviews.allergen_reports[].status`.
enum FixtureReportStatus {
  contains('contains'),
  mayContain('may_contain'),
  absent('absent');

  const FixtureReportStatus(this.wire);

  /// The database value.
  final String wire;
}

/// A catalog allergen from supabase/seed.sql (referenced, never inserted).
final class FixtureAllergen {
  const FixtureAllergen({
    required this.id,
    required this.nameHe,
    required this.nameEn,
  });

  final String id;
  final String nameHe;
  final String nameEn;
}

/// A `brands` row.
final class FixtureBrand {
  const FixtureBrand({
    required this.key,
    required this.id,
    required this.nameHe,
    this.nameEn,
    required this.trustScore,
  });

  /// Stable handle used in test names and docs.
  final String key;
  final String id;
  final String nameHe;
  final String? nameEn;
  final double trustScore;
}

/// A `product_allergens` row (minus the product id).
final class FixtureAllergenLink {
  const FixtureAllergenLink.contains(this.allergenId)
      : severity = FixtureSeverity.contains;

  const FixtureAllergenLink.mayContain(this.allergenId)
      : severity = FixtureSeverity.mayContain;

  final String allergenId;
  final FixtureSeverity severity;
}

/// A `products` row plus its `product_allergens` links.
final class FixtureProduct {
  const FixtureProduct({
    required this.key,
    required this.id,
    required this.nameHe,
    required this.barcode,
    required this.expectedWithPeanutMilk,
    this.brandId,
    this.category,
    this.ingredients,
    this.imageUrl,
    this.isKosher = false,
    this.verified = false,
    this.allergens = const [],
  });

  /// Stable handle used in test names and docs.
  final String key;
  final String id;
  final String nameHe;
  final String barcode;

  /// The verdict for a user who selected [E2eAllergens.peanutMilkIds].
  final FixtureStatus expectedWithPeanutMilk;
  final String? brandId;
  final String? category;
  final String? ingredients;
  final String? imageUrl;
  final bool isKosher;
  final bool verified;
  final List<FixtureAllergenLink> allergens;
}

/// One entry of `pending_reviews.allergen_reports`.
final class FixtureAllergenReport {
  const FixtureAllergenReport(this.allergenId, this.status);

  final String allergenId;
  final FixtureReportStatus status;
}

/// A `pending_reviews` row.
final class FixturePendingReview {
  const FixturePendingReview({
    required this.key,
    required this.id,
    required this.productId,
    required this.status,
    required this.createdAt,
    this.reports = const [],
    this.contributorNote,
    this.rejectionReason,
    this.reviewedAt,
    this.contributorId = E2eIds.contributor,
    this.reviewerId,
  });

  /// Stable handle used in test names and docs.
  final String key;
  final String id;
  final String productId;
  final FixtureReviewStatus status;
  final String createdAt;
  final List<FixtureAllergenReport> reports;
  final String? contributorNote;
  final String? rejectionReason;
  final String? reviewedAt;
  final String contributorId;
  final String? reviewerId;
}

abstract final class E2eIds {
  static const rangeLow = 'e2e00000-0000-4000-8000-000000000000';
  static const rangeHigh = 'e2e00000-0000-4000-80ff-ffffffffffff';

  /// Synthetic contributor/reviewer uids (no auth.users row; pending_reviews
  /// has no FK on them). My-reviews suites must PATCH contributor_id to the
  /// test's own anonymous uid.
  static const contributor = 'e2e00000-0000-4000-8004-000000000001';
  static const reviewer = 'e2e00000-0000-4000-8004-000000000002';
}

abstract final class E2eTimestamps {
  /// created_at of every fixture brand and product.
  static const catalog = '2026-01-01T00:00:00Z';
}

abstract final class E2eBarcodes {
  static const reservedPrefix = '9520428';

  /// Scan → product details (resolves to [E2eProducts.containsPeanut]).
  static const known = '9520428000037';

  /// Scan miss → add-product CTA. Reserved, never seeded; re-seeding deletes
  /// any product an earlier run created with it.
  static const unknown = '9520428999997';
}

/// [body] followed by its GS1 check digit (weights 3, 1, 3, ... from the
/// rightmost digit). Mirrors the app's `Gtin.checkDigit`, which this file
/// cannot import (it stays import-free); a test pins every fixture barcode
/// against `Gtin` (#679).
String _withCheckDigit(String body) {
  var sum = 0;
  for (var i = 0; i < body.length; i++) {
    final digit = body.codeUnitAt(body.length - 1 - i) - 0x30;
    sum += digit * (i.isEven ? 3 : 1);
  }
  return '$body${(10 - sum % 10) % 10}';
}

abstract final class E2eSearch {
  /// Shared by [E2eProducts.searchSeries] (list-scroll fixture).
  static const seriesPrefix = 'סדרת בדיקה';

  /// Returns zero products (pinned against fixtures + base seed).
  static const zeroResultQuery = 'אין-כזה-מוצר-e2e-zzz';
}

/// The base catalog from supabase/seed.sql — referenced, never re-inserted.
abstract final class E2eAllergens {
  static const peanutsId = 'a0000000-0000-0000-0000-000000000001';
  static const treeNutsId = 'a0000000-0000-0000-0000-000000000002';
  static const eggsId = 'a0000000-0000-0000-0000-000000000003';
  static const dairyId = 'a0000000-0000-0000-0000-000000000004';
  static const glutenId = 'a0000000-0000-0000-0000-000000000005';
  static const soyId = 'a0000000-0000-0000-0000-000000000006';
  static const sesameId = 'a0000000-0000-0000-0000-000000000007';
  static const fishId = 'a0000000-0000-0000-0000-000000000008';
  static const crustaceansId = 'a0000000-0000-0000-0000-000000000009';
  static const molluscsId = 'a0000000-0000-0000-0000-000000000010';
  static const mustardId = 'a0000000-0000-0000-0000-000000000011';
  static const celeryId = 'a0000000-0000-0000-0000-000000000012';
  static const lupinId = 'a0000000-0000-0000-0000-000000000013';
  static const sulphitesId = 'a0000000-0000-0000-0000-000000000014';

  static const peanuts =
      FixtureAllergen(id: peanutsId, nameHe: 'בוטנים', nameEn: 'Peanuts');
  static const treeNuts =
      FixtureAllergen(id: treeNutsId, nameHe: 'אגוזים', nameEn: 'Tree Nuts');
  static const eggs = FixtureAllergen(id: eggsId, nameHe: 'ביצים', nameEn: 'Eggs');
  static const dairy = FixtureAllergen(id: dairyId, nameHe: 'חלב', nameEn: 'Dairy');
  static const gluten =
      FixtureAllergen(id: glutenId, nameHe: 'גלוטן', nameEn: 'Gluten');
  static const soy = FixtureAllergen(id: soyId, nameHe: 'סויה', nameEn: 'Soy');
  static const sesame =
      FixtureAllergen(id: sesameId, nameHe: 'שומשום', nameEn: 'Sesame');
  static const fish = FixtureAllergen(id: fishId, nameHe: 'דגים', nameEn: 'Fish');
  static const crustaceans = FixtureAllergen(
      id: crustaceansId, nameHe: 'סרטנאים', nameEn: 'Crustaceans');
  static const molluscs =
      FixtureAllergen(id: molluscsId, nameHe: 'רכיכות', nameEn: 'Molluscs');
  static const mustard =
      FixtureAllergen(id: mustardId, nameHe: 'חרדל', nameEn: 'Mustard');
  static const celery =
      FixtureAllergen(id: celeryId, nameHe: 'סלרי', nameEn: 'Celery');
  static const lupin =
      FixtureAllergen(id: lupinId, nameHe: 'תורמוס', nameEn: 'Lupin');
  static const sulphites =
      FixtureAllergen(id: sulphitesId, nameHe: 'סולפיטים', nameEn: 'Sulphites');

  static const all = [
    peanuts,
    treeNuts,
    eggs,
    dairy,
    gluten,
    soy,
    sesame,
    fish,
    crustaceans,
    molluscs,
    mustard,
    celery,
    lupin,
    sulphites,
  ];

  /// The allergen set every "peanut + milk" persona selects.
  static const peanutMilkIds = {peanutsId, dairyId};

  /// Throws [StateError] for an id outside the catalog.
  static FixtureAllergen byId(String id) {
    for (final a in all) {
      if (a.id == id) return a;
    }
    throw StateError('unknown fixture allergen id: $id');
  }
}

abstract final class E2eBrands {
  static const trustedId = 'e2e00000-0000-4000-8001-000000000001';
  static const unverifiedId = 'e2e00000-0000-4000-8001-000000000002';
  static const hebrewOnlyId = 'e2e00000-0000-4000-8001-000000000003';
  static const englishNameId = 'e2e00000-0000-4000-8001-000000000004';
  static const longNameId = 'e2e00000-0000-4000-8001-000000000005';

  /// Trusted brand: high trust_score (a DB column the app no longer shows, #642).
  static const trusted = FixtureBrand(
    key: 'trusted',
    id: trustedId,
    nameHe: 'מזון אמין',
    nameEn: 'Trusted Foods',
    trustScore: 0.95,
  );

  /// Unverified brand (low trust_score).
  static const unverified = FixtureBrand(
    key: 'unverified',
    id: unverifiedId,
    nameHe: 'מותג חדש',
    nameEn: 'New Brand',
    trustScore: 0.2,
  );

  /// Hebrew-only brand name (no English name).
  static const hebrewOnly = FixtureBrand(
    key: 'hebrewOnly',
    id: hebrewOnlyId,
    nameHe: 'מאפיית הכפר',
    trustScore: 0.6,
  );

  /// English (Latin-script) brand name inside the Hebrew UI.
  static const englishName = FixtureBrand(
    key: 'englishName',
    id: englishNameId,
    nameHe: 'Northwind Snacks',
    nameEn: 'Northwind Snacks',
    trustScore: 0.75,
  );

  /// Long brand name (truncation / wrapping).
  static const longName = FixtureBrand(
    key: 'longName',
    id: longNameId,
    nameHe: 'החברה המאוחדת לייצור ושיווק מוצרי מזון טבעיים ואורגניים בע״מ',
    nameEn: 'United Natural and Organic Food Manufacturing and Marketing Ltd.',
    trustScore: 0.5,
  );

  static const all = [trusted, unverified, hebrewOnly, englishName, longName];

  /// null for a null id; throws [StateError] for an unknown id.
  static FixtureBrand? byId(String? id) {
    if (id == null) return null;
    for (final b in all) {
      if (b.id == id) return b;
    }
    throw StateError('unknown fixture brand id: $id');
  }
}

abstract final class E2eProducts {
  /// AC: no allergens (verified product).
  static const noAllergens = FixtureProduct(
    key: 'noAllergens',
    id: 'e2e00000-0000-4000-8002-000000000001',
    nameHe: 'פריכיות אורז טבעיות',
    barcode: '9520428000013',
    brandId: E2eBrands.trustedId,
    category: 'חטיפים',
    ingredients: 'אורז מלא, מלח ים',
    isKosher: true,
    verified: true,
    expectedWithPeanutMilk: FixtureStatus.safe,
  );

  /// AC: may_contain milk only → Caution.
  static const mayContainMilk = FixtureProduct(
    key: 'mayContainMilk',
    id: 'e2e00000-0000-4000-8002-000000000002',
    nameHe: 'עוגיות שיבולת שועל',
    barcode: '9520428000020',
    brandId: E2eBrands.trustedId,
    category: 'מאפים',
    ingredients: 'שיבולת שועל, סוכר, שמן צמחי. עלול להכיל חלב.',
    isKosher: true,
    allergens: [FixtureAllergenLink.mayContain(E2eAllergens.dairyId)],
    verified: true,
    expectedWithPeanutMilk: FixtureStatus.caution,
  );

  /// AC: contains peanut → Avoid; also the [E2eBarcodes.known] scan target.
  static const containsPeanut = FixtureProduct(
    key: 'containsPeanut',
    id: 'e2e00000-0000-4000-8002-000000000003',
    nameHe: 'חטיף תירס בוטנים',
    barcode: '9520428000037',
    brandId: E2eBrands.unverifiedId,
    category: 'חטיפים',
    allergens: [FixtureAllergenLink.contains(E2eAllergens.peanutsId)],
    verified: true,
    expectedWithPeanutMilk: FixtureStatus.avoid,
  );

  /// AC: contains peanut + may_contain milk → Avoid (contains wins).
  static const containsPeanutMayContainMilk = FixtureProduct(
    key: 'containsPeanutMayContainMilk',
    id: 'e2e00000-0000-4000-8002-000000000004',
    nameHe: 'טבלת שוקולד עם בוטנים',
    barcode: '9520428000044',
    brandId: E2eBrands.englishNameId,
    category: 'ממתקים',
    ingredients: 'סוכר, חמאת קקאו, בוטנים (12%). עלול להכיל חלב.',
    isKosher: true,
    allergens: [
      FixtureAllergenLink.contains(E2eAllergens.peanutsId),
      FixtureAllergenLink.mayContain(E2eAllergens.dairyId),
    ],
    verified: true,
    expectedWithPeanutMilk: FixtureStatus.avoid,
  );

  /// AC: only allergens the peanut+milk persona did not select → Safe.
  static const unselectedOnly = FixtureProduct(
    key: 'unselectedOnly',
    id: 'e2e00000-0000-4000-8002-000000000005',
    nameHe: 'חלווה שומשום',
    barcode: '9520428000051',
    brandId: E2eBrands.hebrewOnlyId,
    category: 'ממתקים',
    ingredients: 'טחינה גולמית, סוכר, תמצית וניל',
    isKosher: true,
    allergens: [FixtureAllergenLink.contains(E2eAllergens.sesameId)],
    verified: true,
    expectedWithPeanutMilk: FixtureStatus.safe,
  );

  /// AC: contains every catalog allergen (chip overflow).
  static const everyAllergen = FixtureProduct(
    key: 'everyAllergen',
    id: 'e2e00000-0000-4000-8002-000000000006',
    nameHe: 'מאפה מסיבה מכל הבא ליד',
    barcode: '9520428000068',
    brandId: E2eBrands.longNameId,
    category: 'מאפים',
    ingredients:
        'קמח חיטה, חמאה, ביצים, בוטנים, אגוזים, סויה, שומשום, דגים, סרטנאים, רכיכות, חרדל, סלרי, תורמוס, סולפיטים',
    allergens: [
      FixtureAllergenLink.contains(E2eAllergens.crustaceansId),
      FixtureAllergenLink.contains(E2eAllergens.molluscsId),
      FixtureAllergenLink.contains(E2eAllergens.mustardId),
      FixtureAllergenLink.contains(E2eAllergens.celeryId),
      FixtureAllergenLink.contains(E2eAllergens.lupinId),
      FixtureAllergenLink.contains(E2eAllergens.sulphitesId),
      FixtureAllergenLink.contains(E2eAllergens.peanutsId),
      FixtureAllergenLink.contains(E2eAllergens.treeNutsId),
      FixtureAllergenLink.contains(E2eAllergens.eggsId),
      FixtureAllergenLink.contains(E2eAllergens.dairyId),
      FixtureAllergenLink.contains(E2eAllergens.glutenId),
      FixtureAllergenLink.contains(E2eAllergens.soyId),
      FixtureAllergenLink.contains(E2eAllergens.sesameId),
      FixtureAllergenLink.contains(E2eAllergens.fishId),
    ],
    verified: true,
    expectedWithPeanutMilk: FixtureStatus.avoid,
  );

  /// AC: no brand.
  static const noBrand = FixtureProduct(
    key: 'noBrand',
    id: 'e2e00000-0000-4000-8002-000000000007',
    nameHe: 'לחם כפרי פרוס',
    barcode: '9520428000075',
    category: 'לחמים',
    ingredients: 'קמח מלא, מים, שמרים, מלח',
    isKosher: true,
    verified: true,
    expectedWithPeanutMilk: FixtureStatus.safe,
  );

  /// AC: no image (the designated placeholder fixture).
  static const noImage = FixtureProduct(
    key: 'noImage',
    id: 'e2e00000-0000-4000-8002-000000000008',
    nameHe: 'קרקר מלוח',
    barcode: '9520428000082',
    brandId: E2eBrands.hebrewOnlyId,
    category: 'קרקרים',
    isKosher: true,
    verified: true,
    expectedWithPeanutMilk: FixtureStatus.safe,
  );

  /// AC: long Hebrew name (truncation / wrapping).
  static const longHebrewName = FixtureProduct(
    key: 'longHebrewName',
    id: 'e2e00000-0000-4000-8002-000000000009',
    nameHe:
        'חטיף דגנים מלאים בציפוי קקאו עם חתיכות פירות יער מיובשים וצימוקים מתוקים במיוחד לארוחת עשר בבית הספר',
    barcode: '9520428000099',
    brandId: E2eBrands.longNameId,
    category: 'חטיפים',
    isKosher: true,
    verified: true,
    expectedWithPeanutMilk: FixtureStatus.safe,
  );

  /// AC: mixed Hebrew/Latin (bidi) name.
  static const mixedBidi = FixtureProduct(
    key: 'mixedBidi',
    id: 'e2e00000-0000-4000-8002-000000000010',
    nameHe: 'חטיף Crunchy Bites בטעם BBQ',
    barcode: '9520428000105',
    brandId: E2eBrands.englishNameId,
    category: 'חטיפים',
    verified: true,
    expectedWithPeanutMilk: FixtureStatus.safe,
  );

  /// AC: ingredients text that names a contained, selected allergen
  /// (ingredient highlighting).
  static const ingredientsHighlight = FixtureProduct(
    key: 'ingredientsHighlight',
    id: 'e2e00000-0000-4000-8002-000000000011',
    nameHe: 'ממרח בוטנים טבעי',
    barcode: '9520428000112',
    brandId: E2eBrands.unverifiedId,
    category: 'ממרחים',
    ingredients: 'בוטנים קלויים (100%), מלח ים',
    isKosher: true,
    allergens: [FixtureAllergenLink.contains(E2eAllergens.peanutsId)],
    verified: true,
    expectedWithPeanutMilk: FixtureStatus.avoid,
  );

  /// AC: unverified product: grey 'לא נבדק' for any persona it does not warn
  /// (#640). Contrast with [noAllergens], which is verified.
  static const unverified = FixtureProduct(
    key: 'unverified',
    id: 'e2e00000-0000-4000-8002-000000000012',
    nameHe: 'יוגורט סויה בטעם וניל',
    barcode: '9520428000129',
    brandId: E2eBrands.unverifiedId,
    category: 'קירור',
    ingredients: 'משקה סויה, סוכר, תרביות חיות',
    isKosher: true,
    allergens: [FixtureAllergenLink.contains(E2eAllergens.soyId)],
    expectedWithPeanutMilk: FixtureStatus.unchecked,
  );

  /// AC: >= 12 products sharing [E2eSearch.seriesPrefix] (list scroll).
  static final List<FixtureProduct> searchSeries = List.unmodifiable(
    List.generate(12, (i) {
      final n = 13 + i;
      final ordinal = (i + 1).toString().padLeft(2, '0');
      return FixtureProduct(
        key: 'series$ordinal',
        id: 'e2e00000-0000-4000-8002-${n.toString().padLeft(12, '0')}',
        nameHe: '${E2eSearch.seriesPrefix} $ordinal',
        barcode: _withCheckDigit(
          '${E2eBarcodes.reservedPrefix}${n.toString().padLeft(5, '0')}',
        ),
        brandId: E2eBrands.trustedId,
        category: 'חטיפים',
        isKosher: true,
        verified: true,
        expectedWithPeanutMilk: FixtureStatus.safe,
      );
    }),
  );

  static final List<FixtureProduct> all = List.unmodifiable([
    noAllergens,
    mayContainMilk,
    containsPeanut,
    containsPeanutMayContainMilk,
    unselectedOnly,
    everyAllergen,
    noBrand,
    noImage,
    longHebrewName,
    mixedBidi,
    ingredientsHighlight,
    unverified,
    ...searchSeries,
  ]);
}

abstract final class E2ePendingReviews {
  /// AC: pending review #1 (oldest pending → first in the admin queue).
  static final pendingFirst = FixturePendingReview(
    key: 'pendingFirst',
    id: 'e2e00000-0000-4000-8003-000000000001',
    productId: E2eProducts.unverified.id,
    status: FixtureReviewStatus.pending,
    createdAt: '2026-01-02T08:00:00Z',
    reports: const [
      FixtureAllergenReport(E2eAllergens.soyId, FixtureReportStatus.contains),
      FixtureAllergenReport(E2eAllergens.dairyId, FixtureReportStatus.absent),
    ],
    contributorNote: 'צילמתי את רשימת הרכיבים בסניף.',
  );

  /// AC: pending review #2 (no contributor note).
  static final pendingSecond = FixturePendingReview(
    key: 'pendingSecond',
    id: 'e2e00000-0000-4000-8003-000000000002',
    productId: E2eProducts.unselectedOnly.id,
    status: FixtureReviewStatus.pending,
    createdAt: '2026-01-02T09:00:00Z',
    reports: const [
      FixtureAllergenReport(E2eAllergens.sesameId, FixtureReportStatus.contains),
    ],
  );

  /// AC: pending review #3 (may_contain + absent reports).
  static final pendingThird = FixturePendingReview(
    key: 'pendingThird',
    id: 'e2e00000-0000-4000-8003-000000000003',
    productId: E2eProducts.longHebrewName.id,
    status: FixtureReviewStatus.pending,
    createdAt: '2026-01-02T10:00:00Z',
    reports: const [
      FixtureAllergenReport(
          E2eAllergens.glutenId, FixtureReportStatus.mayContain),
      FixtureAllergenReport(E2eAllergens.treeNutsId, FixtureReportStatus.absent),
    ],
    contributorNote: 'המידע מעודכן לאריזה החדשה.',
  );

  /// AC: an approved review (history / my-reviews).
  static final approved = FixturePendingReview(
    key: 'approved',
    id: 'e2e00000-0000-4000-8003-000000000004',
    productId: E2eProducts.noAllergens.id,
    status: FixtureReviewStatus.approved,
    createdAt: '2026-01-01T12:00:00Z',
    reviewedAt: '2026-01-01T18:00:00Z',
    reviewerId: E2eIds.reviewer,
  );

  /// AC: a rejected review with a reason (history / my-reviews).
  static final rejected = FixturePendingReview(
    key: 'rejected',
    id: 'e2e00000-0000-4000-8003-000000000005',
    productId: E2eProducts.noBrand.id,
    status: FixtureReviewStatus.rejected,
    createdAt: '2026-01-01T13:00:00Z',
    reports: const [
      FixtureAllergenReport(E2eAllergens.glutenId, FixtureReportStatus.contains),
    ],
    rejectionReason: 'המידע אינו תואם לאריזה',
    reviewedAt: '2026-01-01T19:00:00Z',
    reviewerId: E2eIds.reviewer,
  );

  static final List<FixturePendingReview> all = List.unmodifiable(
    [pendingFirst, pendingSecond, pendingThird, approved, rejected],
  );

  /// The admin queue orders by created_at ascending, and the base-seed
  /// reviews get `now()` at reset, so these are always the first three.
  static final List<FixturePendingReview> pendingInQueueOrder =
      List.unmodifiable([pendingFirst, pendingSecond, pendingThird]);
}

/// Facts about supabase/seed.sql the suites meet but this seed never writes.
abstract final class E2eBaseSeed {
  static const pendingReviewIds = [
    'e0000000-0000-0000-0000-000000000001',
    'e0000000-0000-0000-0000-000000000002',
  ];
  static const productNames = ['חטיף בוטנים', 'רוגלך שוקולד', 'קרקר גלוטן פרי'];

  /// Valid only right after `supabase db reset` (base reviews are not
  /// re-seeded by seed-e2e).
  static const pendingQueueLengthAfterReset = 5;
}
