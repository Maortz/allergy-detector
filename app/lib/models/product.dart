import '../services/product_photo_url.dart';

class Product {
  final String id;
  final String nameHe;
  final String? barcode;
  final String? brandId;
  final String? brandNameHe;
  final String? imageUrl;
  final String? ingredients;
  final bool isKosher;
  final List<ProductAllergen> allergens;
  final bool isArchived;
  final List<String>? allergenIds;

  /// `products.verified` — true only after the community checked the product.
  /// `false` (also when the column is absent) means "not checked", which can
  /// never render Safe (#640, `UserProfile.verdictFor`).
  final bool verified;

  /// `products.is_discontinued`: the manufacturer stopped making it. It is
  /// still found, and the product page says so (#656).
  final bool isDiscontinued;

  /// `products.merged_into`: an admin merged this duplicate into that
  /// product, so lookups lead to it (#656). Null for a product that was not
  /// merged.
  final String? mergedIntoId;

  const Product({
    required this.id,
    required this.nameHe,
    this.barcode,
    this.brandId,
    this.brandNameHe,
    this.imageUrl,
    this.ingredients,
    this.isKosher = false,
    this.allergens = const [],
    this.isArchived = false,
    this.allergenIds,
    this.verified = false,
    this.isDiscontinued = false,
    this.mergedIntoId,
  });

  /// Maps a `products` row as `select('*, brands(name_he)')`
  /// returns it. Every `ProductService` lookup (search, barcode, by id) builds
  /// its [Product] here so their field mapping cannot drift apart (#520).
  ///
  /// Allergens live in the separate `product_allergens` table, so the caller
  /// passes what it fetched: [allergens] (with severities) and/or the legacy
  /// [allergenIds].
  ///
  /// An archived (removed or merged) product is never treated as checked, so
  /// no stale stored green can survive (#656).
  factory Product.fromJson(
    Map<String, dynamic> json, {
    List<ProductAllergen> allergens = const [],
    List<String>? allergenIds,
  }) {
    final isArchived = json['is_archived'] as bool? ?? false;
    return Product(
      id: json['id'] as String,
      nameHe: json['name_he'] as String,
      barcode: json['barcode'] as String?,
      brandId: json['brand_id'] as String?,
      brandNameHe: json['brands']?['name_he'] as String?,
      imageUrl: resolveProductImageUrl(json['image_url'] as String?),
      ingredients: json['ingredients'] as String?,
      isKosher: json['is_kosher'] as bool? ?? false,
      isArchived: isArchived,
      allergens: allergens,
      allergenIds: allergenIds,
      verified: (json['verified'] as bool? ?? false) && !isArchived,
      isDiscontinued: json['is_discontinued'] as bool? ?? false,
      mergedIntoId: json['merged_into'] as String?,
    );
  }

  List<ProductAllergen> get containsAllergens => allergens
      .where((a) => a.severityLevel == AllergenSeverity.contains)
      .toList();

  List<ProductAllergen> get mayContainAllergens => allergens
      .where((a) => a.severityLevel == AllergenSeverity.mayContain)
      .toList();
}

/// Severity of an allergen's presence in a product.
///
/// Maps the raw DB `severity` string fail-safe: any unrecognised value
/// (typo, `trace`, a future severity, …) resolves to [contains] — the
/// strongest warning — so an unknown severity is never silently treated as
/// safe. See issue #105.
enum AllergenSeverity {
  contains('contains'),
  mayContain('may_contain');

  const AllergenSeverity(this.wireValue);

  /// The raw string stored in / sent to the DB `product_allergens.severity`.
  final String wireValue;

  /// Parses a raw DB severity string, defaulting unknown values to [contains].
  static AllergenSeverity fromWire(String? value) {
    return AllergenSeverity.values.firstWhere(
      (s) => s.wireValue == value,
      orElse: () => AllergenSeverity.contains,
    );
  }
}

class ProductAllergen {
  final String allergenId;
  final String allergenNameHe;

  /// Raw severity string as stored in the DB. Prefer [severityLevel] for any
  /// safety logic — it resolves unknown values fail-safe to "contains".
  final String severity;

  ProductAllergen({
    required this.allergenId,
    required this.allergenNameHe,
    required this.severity,
  });

  /// Hebrew fallback name for a row whose `allergens` join is null (a deleted
  /// catalog allergen, or one hidden by RLS). The allergen still counts.
  static const String unknownNameHe = 'לא ידוע';

  /// Maps one `product_allergens` row, as selected with
  /// `allergen_id, severity, allergens(name_he …)`. Every `ProductService`
  /// lookup uses this mapper, so the barcode path cannot drop severities
  /// again (#495). The severity string is kept raw; [severityLevel] resolves
  /// it fail-safe (#105). Other keys (`product_id`, `allergens.emoji`) are
  /// ignored.
  factory ProductAllergen.fromJson(Map<String, dynamic> row) {
    final allergenData = row['allergens'] as Map<String, dynamic>?;
    return ProductAllergen(
      allergenId: row['allergen_id'] as String,
      allergenNameHe: allergenData?['name_he'] as String? ?? unknownNameHe,
      severity: row['severity'] as String,
    );
  }

  /// Lazily-parsed, cached severity. Computed once on first access to avoid
  /// re-running [AllergenSeverity.fromWire]'s linear enum scan on every call —
  /// [severityLevel] is read repeatedly per allergen per frame in hot paths
  /// (e.g. rendering long search-results lists). See issue #113.
  late final AllergenSeverity _severityLevel = AllergenSeverity.fromWire(
    severity,
  );

  /// The fail-safe parsed severity. Unknown raw values resolve to
  /// [AllergenSeverity.contains] so they are never treated as safe (#105).
  AllergenSeverity get severityLevel => _severityLevel;
}
