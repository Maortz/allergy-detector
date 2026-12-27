import 'package:supabase_flutter/supabase_flutter.dart';

import '../fixtures/e2e_fixture_data.dart';
import '../harness/e2e_db.dart';
import 'suite_c_data.dart';

/// A product row as Suite C asserts it. Each allergen pair is
/// `(allergenId, severity)`.
typedef SuiteCProduct = ({
  String id,
  String? brandId,
  Set<(String, String)> allergens,
});

/// A `pending_reviews` row as Suite C asserts it. Each report pair is
/// `(allergenId, status)`.
typedef SuiteCReview = ({
  String status,
  Set<(String, String)> reports,
});

/// Suite C's DB restore and typed queries (#434), over the service-role
/// harness client ([E2eDb]). Harness code only.
final class SuiteCDb {
  SuiteCDb(this._db);

  final E2eDb _db;

  SupabaseClient get _c => _db.client;

  /// Restores the DB state every Suite C case starts from, which makes the
  /// cases order-independent (AC 2) without a `db reset`. A reset would also
  /// wipe other suites' state and take about a minute per case.
  ///
  /// The order matters because of the foreign keys:
  /// 1. delete Suite C products (reserved barcode prefix); `product_allergens`
  ///    and their `pending_reviews` cascade;
  /// 2. delete Suite C brands (reserved name prefix), after step 1 because
  ///    `products.brand_id` has no cascade;
  /// 3. re-upsert the fixture `pending_reviews` rows;
  /// 4. reset the base-seed reviews to pending;
  /// 5. reset `verified = false` on the unverified fixture and base products;
  /// 6. reset `verified = true` on the verified fixture products;
  /// 7. demote the app's anonymous user ([uid]).
  Future<void> restore(String uid) async {
    await _c.from('products').delete().like('barcode', '${SuiteCData.barcodePrefix}%');
    await _c.from('brands').delete().like('name_he', '${SuiteCData.brandPrefix}%');
    await _c.from('pending_reviews').upsert(
      [for (final r in E2ePendingReviews.all) SuiteCData.pendingReviewRow(r)],
    );
    await _c.from('pending_reviews').update({
      'status': 'pending',
      'rejection_reason': null,
      'reviewer_id': null,
      'reviewed_at': null,
    }).inFilter('id', E2eBaseSeed.pendingReviewIds);
    await _c
        .from('products')
        .update({'verified': false}).inFilter('id', SuiteCData.unverifiedProductIds);
    await _c
        .from('products')
        .update({'verified': true}).inFilter('id', SuiteCData.verifiedProductIds);
    await _db.setAdmin(uid, isAdmin: false);
  }

  /// The product with [barcode] and its allergen links, or null.
  Future<SuiteCProduct?> productByBarcode(String barcode) async {
    final row = await _c
        .from('products')
        .select('id, brand_id, product_allergens(allergen_id, severity)')
        .eq('barcode', barcode)
        .maybeSingle();
    if (row == null) return null;
    final links = (row['product_allergens'] as List?) ?? const [];
    return (
      id: row['id'] as String,
      brandId: row['brand_id'] as String?,
      allergens: {
        for (final l in links.cast<Map<String, dynamic>>())
          (l['allergen_id'] as String, l['severity'] as String),
      },
    );
  }

  Future<int> productsWithBarcode(String barcode) =>
      _c.from('products').count(CountOption.exact).eq('barcode', barcode);

  Future<int> productCount() => _c.from('products').count(CountOption.exact);

  /// "אומתו בהצלחה" on the Community hub: checked, not archived (#650).
  Future<int> checkedProductCount() => _c
      .from('products')
      .count(CountOption.exact)
      .eq('status', 'checked')
      .eq('is_archived', false);

  /// "מוצרים נוספו" on the Community hub: all active products (#650).
  Future<int> activeProductCount() => _c
      .from('products')
      .count(CountOption.exact)
      .eq('is_archived', false);

  Future<int> reviewCount(String status) =>
      _c.from('pending_reviews').count(CountOption.exact).eq('status', status);

  Future<({String status, String? reason})> review(String id) async {
    final row = await _c
        .from('pending_reviews')
        .select('status, rejection_reason')
        .eq('id', id)
        .single();
    return (status: row['status'] as String, reason: row['rejection_reason'] as String?);
  }

  Future<bool> isVerified(String productId) async {
    final row =
        await _c.from('products').select('verified').eq('id', productId).single();
    return row['verified'] as bool;
  }

  /// The `pending_reviews` rows of [productId]. Each report pair is
  /// `(allergen_id, status)` from `allergen_reports`.
  Future<List<SuiteCReview>> reviewsForProduct(String productId) async {
    final rows = await _c
        .from('pending_reviews')
        .select('status, allergen_reports')
        .eq('product_id', productId);
    return [
      for (final row in rows)
        (
          status: row['status'] as String,
          reports: {
            for (final r in (row['allergen_reports'] as List).cast<Map<String, dynamic>>())
              (r['allergen_id'] as String, r['status'] as String),
          },
        ),
    ];
  }

  /// The brand's verified flag, or null when there is no such brand.
  ///
  /// Reads `is_verified`, the admin trust flag of `admin-trusted-brands.md`
  /// §6.1 (added by migration `20261218000000_add_brands_admin_columns.sql`,
  /// #503). It is separate from `trust_score`.
  Future<bool?> brandVerified(String nameHe) async {
    final row = await _c
        .from('brands')
        .select('is_verified')
        .eq('name_he', nameHe)
        .maybeSingle();
    return row?['is_verified'] as bool?;
  }

  /// The brand's trust score, or null when there is no such brand.
  Future<double?> brandTrustScore(String nameHe) async {
    final row = await _c
        .from('brands')
        .select('trust_score')
        .eq('name_he', nameHe)
        .maybeSingle();
    return (row?['trust_score'] as num?)?.toDouble();
  }

  /// The stored photo references of the product with [barcode] (#648), or
  /// null when there is no such product.
  Future<({String? imageUrl, String? labelPhotoPath})?> productPhotos(
    String barcode,
  ) async {
    final row = await _c
        .from('products')
        .select('image_url, label_photo_path')
        .eq('barcode', barcode)
        .maybeSingle();
    if (row == null) return null;
    return (
      imageUrl: row['image_url'] as String?,
      labelPhotoPath: row['label_photo_path'] as String?,
    );
  }

  /// Removes the product-photos objects the product with [barcode] links to
  /// (#648). The service role may delete them; clients may not.
  Future<void> removeProductPhotos(String barcode) async {
    final photos = await productPhotos(barcode);
    if (photos == null) return;
    final paths = [?photos.imageUrl, ?photos.labelPhotoPath];
    if (paths.isEmpty) return;
    await _c.storage.from('product-photos').remove(paths);
  }
}
