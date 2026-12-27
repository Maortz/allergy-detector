import 'allergen.dart';
import 'product.dart';
import 'user_profile.dart';

/// A persisted record of a product the user resolved via scan/search.
///
/// Unlike the presentation-only [RecentScan] / `RecentActivity` view models
/// (which carry a pre-formatted Hebrew `time` string), this is the durable
/// shape persisted by `ScanHistoryService`: it keeps the product identity and
/// a real [scannedAt] timestamp so the relative-time label can be recomputed
/// on every read.
///
/// The entry keeps what the verdict needs (the product's [allergens] with
/// their severity and its [verified] check state), never the verdict itself,
/// so the verdict is always computed for the current profile by [statusFor]
/// (#641). An entry saved by an older version has no allergen data and reads
/// as an unverified product with no allergens: unchecked, never safe.
class ScanHistoryEntry {
  final String productId;
  final String nameHe;
  final String? brandNameHe;
  final String? imageUrl;

  /// The product's allergens as they were when the entry was saved or last
  /// refreshed from the server.
  final List<ProductAllergen> allergens;

  /// Whether the product had passed a check when the entry was saved or last
  /// refreshed (`Product.verified`).
  final bool verified;
  final DateTime scannedAt;

  const ScanHistoryEntry({
    required this.productId,
    required this.nameHe,
    this.brandNameHe,
    this.imageUrl,
    this.allergens = const [],
    this.verified = false,
    required this.scannedAt,
  });

  /// Snapshot of [product] for history, resolved at [scannedAt].
  factory ScanHistoryEntry.fromProduct(
    Product product, {
    required DateTime scannedAt,
  }) =>
      ScanHistoryEntry(
        productId: product.id,
        nameHe: product.nameHe,
        brandNameHe: product.brandNameHe,
        imageUrl: product.imageUrl,
        allergens: product.allergens,
        verified: product.verified,
        scannedAt: scannedAt,
      );

  /// This entry with the newest server data for its product (#641): same
  /// [productId] and [scannedAt]; name, brand, image, allergens and check
  /// state from [product].
  ScanHistoryEntry refreshedFrom(Product product) => ScanHistoryEntry(
        productId: productId,
        nameHe: product.nameHe,
        brandNameHe: product.brandNameHe,
        imageUrl: product.imageUrl,
        allergens: product.allergens,
        verified: product.verified,
        scannedAt: scannedAt,
      );

  /// This entry pointing at [target], the product an admin merged this
  /// entry's product into (#656): the target's data, same [scannedAt].
  ScanHistoryEntry redirectedTo(Product target) =>
      ScanHistoryEntry.fromProduct(target, scannedAt: scannedAt);

  /// The saved product data as a [Product], for [UserProfile.statusFor].
  Product toProduct() => Product(
        id: productId,
        nameHe: nameHe,
        brandNameHe: brandNameHe,
        imageUrl: imageUrl,
        allergens: allergens,
        verified: verified,
      );

  /// The verdict for [profile] from the saved product data. Delegates to
  /// [UserProfile.statusFor] (`UserProfile.verdictFor`, the only place that
  /// decides a verdict, #640).
  AllergenStatus statusFor(UserProfile profile) =>
      profile.statusFor(toProduct());

  /// Hebrew relative-time label for [scannedAt] relative to [now]
  /// (defaults to `DateTime.now()`). RTL-first copy, e.g. "לפני שעתיים".
  String relativeTime([DateTime? now]) {
    final reference = now ?? DateTime.now();
    final diff = reference.difference(scannedAt);

    if (diff.inMinutes < 1) return 'זה עתה';
    if (diff.inMinutes < 60) {
      final m = diff.inMinutes;
      return m == 1 ? 'לפני דקה' : 'לפני $m דקות';
    }
    if (diff.inHours < 24) {
      final h = diff.inHours;
      if (h == 1) return 'לפני שעה';
      if (h == 2) return 'לפני שעתיים';
      return 'לפני $h שעות';
    }
    final d = diff.inDays;
    if (d == 1) return 'אתמול';
    if (d == 2) return 'שלשום';
    if (d < 7) return 'לפני $d ימים';
    final w = d ~/ 7;
    if (w == 1) return 'לפני שבוע';
    if (w == 2) return 'לפני שבועיים';
    return 'לפני $w שבועות';
  }

  Map<String, dynamic> toJson() => {
        'product_id': productId,
        'name_he': nameHe,
        'brand_name_he': brandNameHe,
        'image_url': imageUrl,
        'allergens': [
          for (final a in allergens)
            {
              'allergen_id': a.allergenId,
              'allergen_name_he': a.allergenNameHe,
              'severity': a.severity,
            },
        ],
        'verified': verified,
        'scanned_at': scannedAt.toUtc().toIso8601String(),
      };

  /// Reads a stored entry. A stored `status` (entries saved before #641) is
  /// ignored. When `allergens` is absent or not a list, the entry has no
  /// allergens and is not verified, so it reads as unchecked rather than safe
  /// (fail-safe for legacy or corrupt data).
  factory ScanHistoryEntry.fromJson(Map<String, dynamic> json) {
    final rawAllergens = json['allergens'];
    final hasAllergenData = rawAllergens is List;
    return ScanHistoryEntry(
      productId: json['product_id'] as String,
      nameHe: json['name_he'] as String,
      brandNameHe: json['brand_name_he'] as String?,
      imageUrl: json['image_url'] as String?,
      allergens: hasAllergenData
          ? [
              for (final a in rawAllergens)
                ProductAllergen(
                  allergenId: (a as Map<String, dynamic>)['allergen_id']
                      as String,
                  allergenNameHe: a['allergen_name_he'] as String? ?? '',
                  severity: a['severity'] as String,
                ),
            ]
          : const [],
      verified: hasAllergenData && (json['verified'] as bool? ?? false),
      scannedAt: DateTime.parse(json['scanned_at'] as String),
    );
  }
}
