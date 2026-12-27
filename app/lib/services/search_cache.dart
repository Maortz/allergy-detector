import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/product.dart';

class SearchCache {
  // v2 (#515): each entry carries its own `saved_at`. v1 used one shared
  // timestamp per map, so saving any query revived every stale entry.
  static const _cacheKey = 'search_cache_v2';

  // --- Barcode-result cache (issue #81) ---
  //
  // Barcode scans resolve to a single product by exact barcode, so they cache
  // independently of the text-search results map (keyed by barcode string)
  // with a per-entry freshness timestamp (#515). Same SharedPreferences-backed,
  // TTL-bounded pattern as the text search above; reuses [_productToJson] /
  // [_productFromJson] for the payload shape.
  //
  // v3 (#495) drops v2 entries: the barcode lookup used to save products
  // without allergen severities, which rendered as Safe until the entry
  // expired. The text cache key is unchanged (search always saved severities).
  static const _barcodeCacheKey = 'search_cache_barcode_v3';

  static const _legacyKeys = [
    'search_cache',
    'search_cache_timestamp',
    'search_cache_barcode',
    'search_cache_barcode_timestamp',
    'search_cache_barcode_v2',
  ];
  static const _savedAtField = 'saved_at';
  static const _productsField = 'products';
  static const _productField = 'product';

  /// How long a cached result may stand in for the server.
  ///
  /// Text search and barcode scans both ask the server first and write its
  /// answer here (#678). A cached entry is read only when the server cannot
  /// be reached (an error, or for a scan no answer within
  /// `BarcodeLookup.defaultTimeout`), and only while it is younger than this
  /// threshold. An online scan therefore always shows the server's current
  /// data, so a correction takes the green away at once (community
  /// verification design §4.3, rule 4); 30 minutes bounds how old the offline
  /// fallback can be. The allergen status itself is never cached: it is
  /// recomputed at render time against the live profile
  /// (`UserProfile.verdictFor`).
  static const staleThreshold = Duration(minutes: 30);

  /// [now] is injectable for deterministic tests / E2E; defaults to
  /// `DateTime.now()`.
  static Future<void> save(
    String query,
    List<Product> products, {
    DateTime? now,
  }) async {
    final reference = now ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    await _writeEntry(
      prefs,
      _cacheKey,
      query.toLowerCase(),
      _productsField,
      products.map(_productToJson).toList(),
      reference,
    );
  }

  /// [now] is injectable for deterministic tests / E2E; defaults to
  /// `DateTime.now()`.
  static Future<List<Product>?> load(String query, {DateTime? now}) async {
    final reference = now ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final cached = _freshPayload(
      prefs,
      _cacheKey,
      query.toLowerCase(),
      _productsField,
      reference,
    );
    if (cached is! List) return null;

    return cached
        .map((json) => _productFromJson(json as Map<String, dynamic>))
        .toList();
  }

  /// True when no text-search entry is fresh (including an empty cache).
  ///
  /// [now] is injectable for deterministic tests / E2E; defaults to
  /// `DateTime.now()`.
  static Future<bool> isStale({DateTime? now}) async {
    final reference = now ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    return !_readStore(prefs, _cacheKey)
        .values
        .any((entry) => _isFresh(entry, reference));
  }

  /// Caches the [product] resolved for an exact [barcode] scan. Storing `null`
  /// is intentionally not supported — a "not found" result is cheap to re-query
  /// and we don't want to pin a miss past a later catalog insert.
  ///
  /// [now] is injectable for deterministic tests / E2E; defaults to
  /// `DateTime.now()`.
  static Future<void> saveBarcode(
    String barcode,
    Product product, {
    DateTime? now,
  }) async {
    final reference = now ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    await _writeEntry(
      prefs,
      _barcodeCacheKey,
      barcode,
      _productField,
      _productToJson(product),
      reference,
    );
  }

  /// Returns the cached product for [barcode], or `null` on a miss or once
  /// that entry has aged past [staleThreshold].
  ///
  /// The offline fallback of `BarcodeLookup` (#678); an online scan never
  /// reads it first.
  ///
  /// [now] is injectable for deterministic tests / E2E; defaults to
  /// `DateTime.now()`.
  static Future<Product?> loadBarcode(String barcode, {DateTime? now}) async {
    final reference = now ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final cached = _freshPayload(
      prefs,
      _barcodeCacheKey,
      barcode,
      _productField,
      reference,
    );
    if (cached is! Map<String, dynamic>) return null;
    return _productFromJson(cached);
  }

  /// Drops the cached entry for [barcode]; a no-op when there is none.
  ///
  /// The catalog no longer returns the product, so the offline fallback must
  /// not bring it back (#678). Other barcodes' entries are left untouched.
  static Future<void> removeBarcode(String barcode) async {
    final prefs = await SharedPreferences.getInstance();
    final store = _readStore(prefs, _barcodeCacheKey);
    if (store.remove(barcode) == null) return;
    await prefs.setString(_barcodeCacheKey, jsonEncode(store));
  }

  /// Clears every cached search/barcode result and their freshness timestamps.
  /// Used by the app-preferences "clear search cache" action (issue #188); the
  /// next search/scan re-queries Supabase from scratch.
  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_cacheKey);
    await prefs.remove(_barcodeCacheKey);
    for (final key in _legacyKeys) {
      await prefs.remove(key);
    }
  }

  /// Decodes the store under [key]; `{}` when it is absent, not JSON, or not a
  /// JSON object.
  static Map<String, dynamic> _readStore(SharedPreferences prefs, String key) {
    final raw = prefs.getString(key);
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : {};
    } on FormatException {
      return {};
    }
  }

  static DateTime? _savedAt(Object? entry) {
    if (entry is! Map) return null;
    final savedAt = entry[_savedAtField];
    return savedAt is String ? DateTime.tryParse(savedAt) : null;
  }

  /// Fresh when `saved_at` is within [staleThreshold] of [reference] in either
  /// direction. An entry saved while the device clock ran ahead would otherwise
  /// stay fresh for the whole skew once the clock is corrected; a small skew
  /// (e.g. an NTP correction) still hits.
  static bool _isFresh(Object? entry, DateTime reference) {
    final savedAt = _savedAt(entry);
    return savedAt != null &&
        reference.difference(savedAt).abs() <= staleThreshold;
  }

  /// Stores [payload] under [entryKey] with its own `saved_at`, pruning entries
  /// that are already stale and dropping the legacy v1 keys.
  static Future<void> _writeEntry(
    SharedPreferences prefs,
    String storeKey,
    String entryKey,
    String payloadField,
    Object payload,
    DateTime reference,
  ) async {
    final store = _readStore(prefs, storeKey)
      ..removeWhere((_, entry) => !_isFresh(entry, reference))
      ..[entryKey] = {
        _savedAtField: reference.toUtc().toIso8601String(),
        payloadField: payload,
      };
    await prefs.setString(storeKey, jsonEncode(store));
    for (final key in _legacyKeys) {
      await prefs.remove(key);
    }
  }

  /// The [payloadField] of the entry under [entryKey], or `null` when the
  /// entry is absent or no longer fresh.
  static Object? _freshPayload(
    SharedPreferences prefs,
    String storeKey,
    String entryKey,
    String payloadField,
    DateTime reference,
  ) {
    final entry = _readStore(prefs, storeKey)[entryKey];
    if (!_isFresh(entry, reference)) return null;
    return (entry as Map)[payloadField];
  }

  static Map<String, dynamic> _productToJson(Product p) => {
        'id': p.id,
        'name_he': p.nameHe,
        'barcode': p.barcode,
        'brand_id': p.brandId,
        'brand_name_he': p.brandNameHe,
        'image_url': p.imageUrl,
        'ingredients': p.ingredients,
        'is_kosher': p.isKosher,
        'is_archived': p.isArchived,
        'verified': p.verified,
        'is_discontinued': p.isDiscontinued,
        'allergen_ids': p.allergenIds,
        'allergens': p.allergens
            .map((a) => {
                  'allergen_id': a.allergenId,
                  'allergen_name_he': a.allergenNameHe,
                  'severity': a.severity,
                })
            .toList(),
      };

  static Product _productFromJson(Map<String, dynamic> json) => Product(
        id: json['id'] as String,
        nameHe: json['name_he'] as String,
        barcode: json['barcode'] as String?,
        brandId: json['brand_id'] as String?,
        brandNameHe: json['brand_name_he'] as String?,
        imageUrl: json['image_url'] as String?,
        ingredients: json['ingredients'] as String?,
        isKosher: json['is_kosher'] as bool? ?? false,
        isArchived: json['is_archived'] as bool? ?? false,
        // An entry written before #640 has no verified: it loads as not
        // checked (fail-safe).
        verified: json['verified'] as bool? ?? false,
        isDiscontinued: json['is_discontinued'] as bool? ?? false,
        allergenIds:
            (json['allergen_ids'] as List?)?.cast<String>().toList(),
        allergens: (json['allergens'] as List?)
                ?.map((a) {
                  final m = a as Map;
                  return ProductAllergen(
                    allergenId: m['allergen_id'] as String,
                    allergenNameHe: m['allergen_name_he'] as String,
                    severity: m['severity'] as String,
                  );
                })
                .toList() ??
            [],
      );
}
