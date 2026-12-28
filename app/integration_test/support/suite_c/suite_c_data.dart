// Suite C (#434) test data. Pure Dart (only the pure fixture file), so the
// host-side manifest test can load it.
//
// Reserved for Suite C: products whose barcode starts with [SuiteCData.barcodePrefix]
// and brands whose name starts with [SuiteCData.brandPrefix]. `SuiteCDb.restore`
// deletes exactly those before every case.
import '../fixtures/e2e_fixture_data.dart';

abstract final class SuiteCData {
  /// `95204287`: inside the fixture prefix, but no fixture barcode uses it.
  static const String barcodePrefix = '${E2eBarcodes.reservedPrefix}7';

  static const String add01Barcode = '9520428700012';
  static const String add02Barcode = '9520428700029';

  /// What ADD-02 types into the step-1 barcode field: [add02Barcode] with
  /// letters and a dash mixed in. The field keeps digits only, so it must
  /// show exactly [add02Barcode]. The manifest test pins this, so changing
  /// [add02Barcode] without this fails on the host (#729).
  static const String add02TypedBarcode = '95a204b28-7c00029';

  static const String add03Barcode = '9520428700036';
  static const String add04Barcode = '9520428700043';
  static const String myr01Barcode = '9520428700050';

  /// ADD-06: a submission with both photos (#648).
  static const String add06Barcode = '9520428700067';

  static const List<String> barcodes = [
    add01Barcode,
    add02Barcode,
    add03Barcode,
    add04Barcode,
    myr01Barcode,
    add06Barcode,
  ];

  /// The product name a case types into the wizard.
  static String productName(String caseId) => 'מוצר בדיקה $caseId';

  static const String brandPrefix = 'E2E-C ';

  /// A Suite C brand name (deleted by restore).
  static String brandName(String tag) => '$brandPrefix$tag';

  /// The display name ADM-03 (avatar) stores before its relaunch (#564). No
  /// persona stores a name, and `E2eApp.launch` clears the prefs store, so no
  /// other case sees it.
  static const String adminDisplayName = 'רונית';

  /// The initial the brand-bar avatar shows for [adminDisplayName].
  static const String adminDisplayInitial = 'ר';

  static const String rejectionReason = 'רשימת הרכיבים באריזה שונה מהמידע שהוזן';

  /// supabase/seed.sql products (all unverified after a reset).
  static const List<String> baseProductIds = [
    'c0000000-0000-0000-0000-000000000001',
    'c0000000-0000-0000-0000-000000000002',
    'c0000000-0000-0000-0000-000000000003',
  ];

  /// Products restore resets to `verified = false`.
  static List<String> get unverifiedProductIds => [
        for (final p in E2eProducts.all)
          if (!p.verified) p.id,
        ...baseProductIds,
      ];

  /// Products restore resets to `verified = true`.
  static List<String> get verifiedProductIds => [
        for (final p in E2eProducts.all)
          if (p.verified) p.id,
      ];

  /// The `pending_reviews` row the seed writes for [r]. A copy of
  /// `tool/e2e_seed/seed_plan.dart` `pendingReviewRow` (`tool/` cannot be
  /// imported from `integration_test/`); the manifest test pins the parity.
  static Map<String, Object?> pendingReviewRow(FixturePendingReview r) => {
        'id': r.id,
        'product_id': r.productId,
        'contributor_id': r.contributorId,
        'allergen_reports': [
          for (final rep in r.reports)
            {'allergen_id': rep.allergenId, 'status': rep.status.wire},
        ],
        'contributor_note': r.contributorNote,
        'status': r.status.wire,
        'rejection_reason': r.rejectionReason,
        'reviewer_id': r.reviewerId,
        'created_at': r.createdAt,
        'reviewed_at': r.reviewedAt,
      };

  /// CMR-06 viewport sizes (logical px).
  static const double narrowWidth = 390, wideWidth = 1024, viewportHeight = 915;

  /// `nav-drawer-admin.md` lists six rows; the issue's "7 admin rows" is a
  /// miscount.
  static const int adminRowCount = 6;
}
