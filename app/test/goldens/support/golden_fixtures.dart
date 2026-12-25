import 'package:app/models/allergen.dart';
import 'package:app/models/brand.dart';
import 'package:app/models/pending_review.dart';
import 'package:app/models/product.dart';
import 'package:app/models/review_queue_item.dart';
import 'package:app/models/user_contribution.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/services/favorites_service.dart';
import 'package:app/services/scan_history_service.dart';
import 'package:package_info_plus/package_info_plus.dart';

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
  static const Allergen crustaceans =
      Allergen(id: 'a-crustaceans', nameHe: 'סרטנאים', nameEn: 'Crustaceans');
  static const Allergen molluscs =
      Allergen(id: 'a-molluscs', nameHe: 'רכיכות', nameEn: 'Molluscs');
  static const Allergen mustard =
      Allergen(id: 'a-mustard', nameHe: 'חרדל', nameEn: 'Mustard');
  static const Allergen celery =
      Allergen(id: 'a-celery', nameHe: 'סלרי', nameEn: 'Celery');
  static const Allergen lupin =
      Allergen(id: 'a-lupin', nameHe: 'תורמוס', nameEn: 'Lupin');
  static const Allergen sulphites =
      Allergen(id: 'a-sulphites', nameHe: 'סולפיטים', nameEn: 'Sulphites');

  static const List<Allergen> catalog = <Allergen>[
    gluten,
    milk,
    eggs,
    peanuts,
    treeNuts,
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
    ingredients: 'אורז מלא (98%), מלח ים, שמן חמניות',
    isKosher: true,
    allergens: <ProductAllergen>[
      ProductAllergen(
        allergenId: 'a-soy',
        allergenNameHe: 'סויה',
        severity: 'may_contain',
      ),
    ],
    verified: true,
  );

  static final Product cautionProduct = Product(
    id: 'p-caution',
    nameHe: 'שוקולד מריר 70% Lindt Excellence עם שקדים קלויים',
    barcode: '7290000000028',
    brandNameHe: 'Lindt',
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
    verified: true,
  );

  static final Product avoidProduct = Product(
    id: 'p-avoid',
    nameHe: 'עוגיות חמאה Butter Cookies במילוי קרם בוטנים וטחינה',
    barcode: '7290000000035',
    brandNameHe: 'מאפיית השף',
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
    verified: true,
  );

  /// Nobody has checked it (`verified` false) and none of [activeUser]'s
  /// allergens match: grey "לא נבדק", never green (#640).
  static final Product uncheckedProduct = Product(
    id: 'p-unchecked',
    nameHe: 'משקה סויה Alpro Soya ללא תוספת סוכר',
    barcode: '7290000000042',
    brandNameHe: 'Alpro',
    ingredients: 'מים, פולי סויה (8%), סידן, מלח ים',
    allergens: <ProductAllergen>[
      ProductAllergen(
        allergenId: 'a-soy',
        allergenNameHe: 'סויה',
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

  // ---- Rollout fixtures (issue #437). Relative to `goldenNow`
  // (2026-01-15 09:00 UTC); no images.

  /// Admin: opens the admin drawer and shows the settings admin row.
  static const UserProfile adminUser = UserProfile(
    selectedAllergenIds: <String>{
      'a-gluten',
      'a-milk',
      'a-peanuts',
      'a-tree-nuts',
      'a-sesame',
    },
    hasCompletedOnboarding: true,
    displayName: 'נועה לוי-אברהמי',
    productFilterLevel: ProductFilterLevel.showAll,
    isAdmin: true,
  );

  /// Brand suggestions for the add-product wizard.
  static const List<String> brandNames = <String>[
    'תנובה',
    'Strauss שטראוס',
    'מאפיית השף',
  ];

  /// Manage Trusted Brands list: verified + unverified, a long name, bidi.
  static final List<Brand> brands = <Brand>[
    Brand(
      id: 'b-1',
      name: 'תנובה',
      isVerified: true,
      lastUpdated: DateTime.utc(2026, 1, 13, 9),
    ),
    const Brand(id: 'b-2', name: 'Strauss שטראוס', isVerified: true),
    const Brand(id: 'b-3', name: 'מאפיית השף', isVerified: false),
    const Brand(
      id: 'b-4',
      name: 'החברה המאוחדת לייצור ושיווק מוצרי מזון טבעיים בע״מ',
      isVerified: false,
    ),
    Brand(
      id: 'b-5',
      name: 'Natural Choice',
      isVerified: true,
      lastUpdated: DateTime.utc(2026, 1, 15, 7),
    ),
  ];

  /// The next review-queue item shown on Review Next.
  static const ReviewQueueItem nextQueueItem = ReviewQueueItem(
    id: 'q-1',
    name: 'חטיף חלבון Protein Bar בטעם שוקולד',
    categoryLabel: 'חטיפים',
    description: 'נא לאמת את רשימת האלרגנים מול האריזה',
    imageUrl: '',
    alertLabel: 'מכיל בוטנים',
  );

  /// My reviews: a rejection with a reason, a confirmation, a rejection.
  static final List<MyReview> myReviews = <MyReview>[
    MyReview(
      id: 'mr-1',
      productId: 'p-mr-1',
      productName: 'משקה שיבולת שועל Oatly Barista',
      brandName: 'Oatly',
      vote: ReviewVote.reject,
      reason: 'כתוב "עלול להכיל אגוזים" בתחתית האריזה.',
      votedAt: DateTime.utc(2026, 1, 15, 7),
    ),
    MyReview(
      id: 'mr-2',
      productId: 'p-mr-2',
      productName: 'יוגורט יווני 5%',
      brandName: 'תנובה',
      vote: ReviewVote.confirm,
      votedAt: DateTime.utc(2026, 1, 14, 9),
    ),
    MyReview(
      id: 'mr-3',
      productId: 'p-mr-3',
      productName: 'טחינה גולמית',
      vote: ReviewVote.reject,
      reason: 'הרכיבים לא תואמים לאריזה',
      votedAt: DateTime.utc(2026, 1, 12, 9),
    ),
  ];

  /// Contribution history: waiting (label photo + one confirmation missing),
  /// approved, rejected correction, superseded correction.
  static final List<ProductContribution> contributions =
      <ProductContribution>[
    ProductContribution(
      id: 'pc-1',
      productId: 'p-pc-1',
      productName: 'גרנולה Crunchy Nuts עם שקדים',
      brandName: 'Natural Choice',
      status: ContributionStatus.pending,
      hasLabelPhoto: false,
      trustedConfirmations: 1,
      submittedAt: DateTime.utc(2026, 1, 15, 6),
    ),
    ProductContribution(
      id: 'pc-2',
      productId: 'p-pc-2',
      productName: 'חומוס אסלי',
      brandName: 'צבר',
      status: ContributionStatus.approved,
      trustedConfirmations: 2,
      submittedAt: DateTime.utc(2026, 1, 13, 9),
    ),
    ProductContribution(
      id: 'pc-3',
      productId: 'p-pc-3',
      kind: ContributionKind.edit,
      productName: 'עוגיות שוקולד צ׳יפס',
      status: ContributionStatus.rejected,
      submittedAt: DateTime.utc(2026, 1, 10, 9),
    ),
    ProductContribution(
      id: 'pc-4',
      productId: 'p-pc-4',
      kind: ContributionKind.edit,
      productName: 'פתיתים אפויים',
      brandName: 'אסם',
      status: ContributionStatus.superseded,
      submittedAt: DateTime.utc(2026, 1, 8, 9),
    ),
  ];

  /// Favorites tab list: avoid, caution, safe (newest first).
  static Future<void> seedFavorites(DateTime now) async {
    await FavoritesService.add(
      safeProduct,
      now: now.subtract(const Duration(days: 2)),
    );
    await FavoritesService.add(
      cautionProduct,
      now: now.subtract(const Duration(days: 1)),
    );
    await FavoritesService.add(
      avoidProduct,
      now: now.subtract(const Duration(hours: 1)),
    );
  }

  /// Drawer version footer ("v1.0.0").
  static Future<void> mockPackageInfo() async =>
      PackageInfo.setMockInitialValues(
        appName: 'app',
        packageName: 'com.example.app',
        version: '1.0.0',
        buildNumber: '1',
        buildSignature: '',
      );
}
