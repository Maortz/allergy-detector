import 'dart:convert';

import 'package:app/models/allergen.dart';
import 'package:app/models/brand.dart';
import 'package:app/models/pending_review.dart';
import 'package:app/models/product.dart';
import 'package:app/models/review_queue_item.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/services/brand_service.dart';
import 'package:app/services/product_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/test_fixtures.dart';

/// Deterministic, network-free data for the UX-guideline suite (issue #438).
/// No network images: an `Image.network` failure would be reported as a
/// Flutter error and pollute the layout checks.
abstract final class UxFixtures {
  static const UserProfile profile = UserProfile(
    selectedAllergenIds: {'1', '2'},
    hasCompletedOnboarding: true,
  );

  static const UserProfile newUser = UserProfile();

  static const List<Allergen> allergens = TestFixtures.sampleAllergens;

  static const List<String> brandNames = <String>['תנובה', 'שטראוס'];

  static final Product safeProduct = Product(
    id: 'p-safe',
    nameHe: 'משקה סויה',
    brandNameHe: 'אלפרו',
    allergens: const [],
    verified: true,
  );

  static final Product cautionProduct = Product(
    id: 'p-caution',
    nameHe: 'שוקולד מריר',
    brandNameHe: 'פרלינה',
    allergens: [
      ProductAllergen(
        allergenId: '2',
        allergenNameHe: 'חלב',
        severity: 'may_contain',
      ),
    ],
    verified: true,
  );

  static final Product avoidProduct = Product(
    id: 'p-avoid',
    nameHe: 'עוגיות חמאה',
    brandNameHe: 'מאפיית השף',
    barcode: '7290000000001',
    allergens: [
      ProductAllergen(
        allergenId: '1',
        allergenNameHe: 'גלוטן',
        severity: 'contains',
      ),
    ],
  );

  static final PendingReview pendingReview = PendingReview(
    id: 'r1',
    productId: 'p1',
    productName: 'חטיף אנרגיה',
    brandName: 'נייצ׳ר',
    categoryLabel: 'חטיפים',
    allergenReports: [
      AllergenReport(
        allergen: allergens[0],
        status: AllergenReportStatus.contains,
      ),
      AllergenReport(
        allergen: allergens[1],
        status: AllergenReportStatus.mayContain,
      ),
    ],
    contributorNote: 'כתוב על האריזה',
  );

  static const ReviewQueueItem queueItem = ReviewQueueItem(
    id: 'q1',
    name: 'חטיף אנרגיה',
    categoryLabel: 'חטיפים',
    description: 'נא לאמת את רשימת האלרגנים',
    imageUrl: '',
    alertLabel: 'מכיל בוטנים',
  );

  /// Empty SharedPreferences store (scan history, favorites, caches).
  static Future<void> emptyPrefs() async =>
      SharedPreferences.setMockInitialValues(<String, Object>{});

  /// One saved favorite, for the favorites list variant.
  static Future<void> oneFavorite() async =>
      SharedPreferences.setMockInitialValues(<String, Object>{
        'favorite_products': jsonEncode([
          {
            'product_id': 'p-safe',
            'name_he': 'משקה סויה',
            'brand_name_he': 'אלפרו',
            'image_url': null,
            'added_at': '2026-01-14T10:00:00.000Z',
          },
        ]),
      });

  static Future<void> packageInfo() async => PackageInfo.setMockInitialValues(
    appName: 'app',
    packageName: 'com.example.app',
    version: '1.0.0',
    buildNumber: '1',
    buildSignature: '',
  );
}

SupabaseClient _offlineClient() => SupabaseClient(
  'http://localhost',
  'anon-key',
  authOptions: const AuthClientOptions(autoRefreshToken: false),
);

/// [ProductService] that never touches the network.
class UxFakeProductService extends ProductService {
  UxFakeProductService() : super(_offlineClient());

  @override
  Future<List<Product>> searchProducts(
    String query, {
    int page = 0,
    int limit = 20,
  }) async => const [];

  @override
  Future<Product?> searchProduct(String barcode) async => null;

  @override
  Future<bool> isRemovedBarcode(String barcode) async => false;
}

/// [BrandService] with two fixed brands (one verified).
class UxFakeBrandService extends BrandService {
  UxFakeBrandService() : super(_offlineClient());

  @override
  Future<List<Brand>> fetchBrands() async => const [
    Brand(id: 'b1', name: 'תנובה', isVerified: true),
    Brand(id: 'b2', name: 'שטראוס'),
  ];

  @override
  Future<void> updateVerification(String brandId, bool isVerified) async {}
}
