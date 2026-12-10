import 'package:app/models/allergen.dart';
import 'package:app/models/pending_review.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/services/scan_history_service.dart';

/// Deterministic, realistic data for golden tests (issue #436): a long Hebrew
/// user name, mixed Hebrew/Latin (bidi) product names, many allergens and no
/// network images. Host-side stand-in for the seed fixture manifest (#428).
abstract final class GoldenFixtures {
  static const Allergen gluten =
      Allergen(id: 'a-gluten', nameHe: 'גלוטן', nameEn: 'Gluten');
  static const Allergen milk =
      Allergen(id: 'a-milk', nameHe: 'חלב', nameEn: 'Milk');
  static const Allergen eggs =
      Allergen(id: 'a-eggs', nameHe: 'ביצים', nameEn: 'Eggs');
  static const Allergen peanuts =
      Allergen(id: 'a-peanuts', nameHe: 'בוטנים', nameEn: 'Peanuts');
  static const Allergen treeNuts =
      Allergen(id: 'a-tree-nuts', nameHe: 'אגוזי עץ', nameEn: 'Tree nuts');
  static const Allergen soy =
      Allergen(id: 'a-soy', nameHe: 'סויה', nameEn: 'Soy');
  static const Allergen sesame =
      Allergen(id: 'a-sesame', nameHe: 'שומשום', nameEn: 'Sesame');
  static const Allergen fish =
      Allergen(id: 'a-fish', nameHe: 'דגים', nameEn: 'Fish');

  static const List<Allergen> catalog = <Allergen>[
    gluten,
    milk,
    eggs,
    peanuts,
    treeNuts,
    soy,
    sesame,
    fish,
  ];

  /// Onboarding starts with nothing selected.
  static const UserProfile newUser = UserProfile();

  /// Onboarding with two allergens already toggled on.
  static const UserProfile twoSelected = UserProfile(
    selectedAllergenIds: <String>{'a-gluten', 'a-peanuts'},
  );

  /// Active user: long Hebrew name, five monitored allergens, every status
  /// visible on the home feed.
  static const UserProfile activeUser = UserProfile(
    selectedAllergenIds: <String>{
      'a-gluten',
      'a-milk',
      'a-peanuts',
      'a-tree-nuts',
      'a-sesame',
    },
    hasCompletedOnboarding: true,
    displayName: 'אביגיל בן-דוד כהן',
    productFilterLevel: ProductFilterLevel.showAll,
  );

  static final Product safeProduct = Product(
    id: 'p-safe',
    nameHe: 'חטיף אורז מלא Organic Rice Cakes בטעם מלח ים',
    barcode: '7290000000011',
    brandNameHe: 'Natural Choice',
    brandTrustScore: 0.92,
    ingredients: 'אורז מלא (98%), מלח ים, שמן חמניות',
    isKosher: true,
    allergens: <ProductAllergen>[
      ProductAllergen(
        allergenId: 'a-soy',
        allergenNameHe: 'סויה',
        severity: 'may_contain',
      ),
    ],
  );

  static final Product cautionProduct = Product(
    id: 'p-caution',
    nameHe: 'שוקולד מריר 70% Lindt Excellence עם שקדים קלויים',
    barcode: '7290000000028',
    brandNameHe: 'Lindt',
    brandTrustScore: 0.81,
    ingredients: 'מסת קקאו, סוכר, שקדים (8%), חמאת קקאו, תמצית וניל',
    isKosher: true,
    allergens: <ProductAllergen>[
      ProductAllergen(
        allergenId: 'a-milk',
        allergenNameHe: 'חלב',
        severity: 'may_contain',
      ),
      ProductAllergen(
        allergenId: 'a-peanuts',
        allergenNameHe: 'בוטנים',
        severity: 'may_contain',
      ),
    ],
  );

  static final Product avoidProduct = Product(
    id: 'p-avoid',
    nameHe: 'עוגיות חמאה Butter Cookies במילוי קרם בוטנים וטחינה',
    barcode: '7290000000035',
    brandNameHe: 'מאפיית השף',
    brandTrustScore: 0.64,
    ingredients: 'קמח חיטה, חמאה (20%), סוכר, חמאת בוטנים, טחינה, ביצים',
    allergens: <ProductAllergen>[
      ProductAllergen(
        allergenId: 'a-gluten',
        allergenNameHe: 'גלוטן',
        severity: 'contains',
      ),
      ProductAllergen(
        allergenId: 'a-milk',
        allergenNameHe: 'חלב',
        severity: 'contains',
      ),
      ProductAllergen(
        allergenId: 'a-peanuts',
        allergenNameHe: 'בוטנים',
        severity: 'contains',
      ),
      ProductAllergen(
        allergenId: 'a-sesame',
        allergenNameHe: 'שומשום',
        severity: 'contains',
      ),
      ProductAllergen(
        allergenId: 'a-eggs',
        allergenNameHe: 'ביצים',
        severity: 'contains',
      ),
    ],
  );

  /// Seeds the home feed: avoid (newest), caution, safe — 20 min, 3 h and
  /// 1 day before [now].
  static Future<void> seedScanHistory(DateTime now) async {
    await ScanHistoryService.record(
      safeProduct,
      activeUser,
      now: now.subtract(const Duration(days: 1)),
    );
    await ScanHistoryService.record(
      cautionProduct,
      activeUser,
      now: now.subtract(const Duration(hours: 3)),
    );
    await ScanHistoryService.record(
      avoidProduct,
      activeUser,
      now: now.subtract(const Duration(minutes: 20)),
    );
  }

  static const PendingReview pendingReview = PendingReview(
    id: 'r-1',
    productId: 'p-review',
    productName: 'משקה שיבולת שועל Oatly Barista ללא תוספת סוכר',
    brandName: 'Oatly',
    categoryLabel: 'חלב ומשקאות',
    contributorNote:
        'צילמתי את רשימת הרכיבים בסניף. כתוב "עלול להכיל אגוזים" בתחתית האריזה.',
    allergenReports: <AllergenReport>[
      AllergenReport(allergen: gluten, status: AllergenReportStatus.contains),
      AllergenReport(
        allergen: treeNuts,
        status: AllergenReportStatus.mayContain,
      ),
      AllergenReport(allergen: milk, status: AllergenReportStatus.absent),
      AllergenReport(allergen: soy, status: AllergenReportStatus.absent),
    ],
  );

  static const List<PendingReview> reviewQueue = <PendingReview>[
    pendingReview,
    PendingReview(
      id: 'r-2',
      productId: 'p-review-2',
      productName: 'חומוס אסלי',
      brandName: 'צבר',
      categoryLabel: 'ממרחים',
    ),
  ];

  static const List<PastContribution> pastContributions = <PastContribution>[
    PastContribution(
      productId: 'p-c1',
      productName: 'יוגורט יווני 5%',
      outcome: ContributionOutcome.approved,
    ),
    PastContribution(
      productId: 'p-c2',
      productName: 'גרנולה Crunchy Nuts',
      outcome: ContributionOutcome.pending,
    ),
    PastContribution(
      productId: 'p-c3',
      productName: 'טחינה גולמית',
      outcome: ContributionOutcome.rejected,
    ),
  ];
}
