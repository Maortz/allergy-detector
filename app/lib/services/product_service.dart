import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/product.dart';
import 'auth_service.dart';

/// Thrown by [ProductService.addProduct] when no Supabase session can be
/// established before the submit (PR #623 review, issue #175).
///
/// The `add_product_with_allergens` RPC attributes the queued review row to
/// the caller's `auth.uid()` (#506) and rejects a call without one, so the
/// submit is aborted before any write. [cause] is the error
/// [AuthService.ensureSession] threw (a gotrue/network error or an
/// [AuthSessionException]).
class AddProductSessionException implements Exception {
  const AddProductSessionException(this.cause);

  final Object cause;

  @override
  String toString() => 'AddProductSessionException: no session ($cause)';
}

class ProductService {
  final SupabaseClient _client;
  final AuthService _authService;

  /// Builds the [AuthService] pre-flight from the same [client] used for the
  /// REST calls, so callers keep constructing
  /// `ProductService(Supabase.instance.client)` unchanged.
  ProductService(SupabaseClient client)
      : _client = client,
        _authService = AuthService(client);

  Future<List<Product>> searchProducts(String query, {int page = 0, int limit = 20}) async {
    var productQuery = _client
        .from('products')
        .select('*, brands(name_he, trust_score)')
        .eq('is_archived', false);
    if (query.trim().isNotEmpty) {
      productQuery = productQuery.like('name_he', '%$query%');
    }

    final productResponse = await productQuery
        .range(page * limit, (page + 1) * limit - 1)
        // postgrest's order() defaults to descending; results list א→ת (#514).
        // name_he has ties, so the primary key keeps LIMIT/OFFSET pages
        // from repeating or skipping same-named products (#522).
        .order('name_he', ascending: true)
        .order('id', ascending: true);

    if (productResponse.isEmpty) return [];

    final productIds = productResponse.map((p) => p['id'] as String).toList();

    final allergenResponse = await _client
        .from('product_allergens')
        .select('product_id, allergen_id, severity, allergens(name_he)')
        .filter('product_id', 'in', '(${productIds.join(",")})');

    final allergenByProduct = <String, List<ProductAllergen>>{};
    for (final pa in allergenResponse) {
      final productId = pa['product_id'] as String;
      allergenByProduct.putIfAbsent(productId, () => []);
      allergenByProduct[productId]!.add(ProductAllergen.fromJson(pa));
    }

    return productResponse
        .map((map) => Product.fromJson(
              map,
              allergens: allergenByProduct[map['id'] as String] ?? const [],
            ))
        .toList();
  }

  Future<Product> addProduct({
    required String nameHe,
    String? brandName,
    String? barcode,
    String? ingredients,
    bool isKosher = false,
    List<String> containAllergenIds = const [],
    List<String> mayContainAllergenIds = const [],
    String? imageUrl,
  }) async {
    // Pre-flight the session (issue #175) before any write: the RPC below
    // attributes the queued review row to auth.uid() (#506), and the startup
    // anonymous sign-in may have failed (e.g. the app launched offline). A
    // no-op when a session exists; a retry otherwise. If it still fails,
    // abort with a typed error before the brand insert or the RPC.
    try {
      await _authService.ensureSession();
    } catch (e) {
      throw AddProductSessionException(e);
    }

    String? brandId;

    if (brandName != null && brandName.isNotEmpty) {
      final brandResponse =
          await _brandByName(_client.from('brands').select('id'), brandName);

      if (brandResponse != null) {
        brandId = brandResponse['id'] as String;
      } else {
        final newBrand = await _client
            .from('brands')
            .insert({
              'name_he': brandName,
              // RLS lets a non-admin insert only unverified brands: the 0.5
              // default trust score, is_verified false, nothing else (#505).
              'trust_score': 0.5,
              'is_verified': false,
            })
            .select()
            .single();
        brandId = newBrand['id'] as String;
      }
    }

    // Insert the product and its allergen rows atomically via a Postgres
    // function (issue #45). A function body is one implicit transaction, so the
    // product and all product_allergens rows commit together — no more
    // client-side "insert product, then delete it if the allergen insert fails"
    // rollback dance, and no orphaned-product window if the process dies
    // mid-call. The same call queues the product for community review: one
    // `pending_reviews` row whose contributor_id is the session's auth.uid()
    // and whose allergen_reports are these picks (#506). The RPC rejects a
    // call without a session (42501), hence the pre-flight above.
    final rows = await _client.rpc(
      'add_product_with_allergens',
      params: {
        'p_name_he': nameHe,
        'p_barcode': barcode,
        'p_brand_id': brandId,
        'p_ingredients': ingredients,
        'p_is_kosher': isKosher,
        'p_image_url': imageUrl,
        'contain_ids': containAllergenIds,
        'may_contain_ids': mayContainAllergenIds,
      },
    ) as List<dynamic>;

    final product = rows.first as Map<String, dynamic>;

    return Product(
      id: product['id'] as String,
      nameHe: product['name_he'] as String,
      barcode: product['barcode'] as String?,
      brandId: product['brand_id'] as String?,
      brandNameHe: product['brand_name_he'] as String?,
      brandTrustScore: (product['brand_trust_score'] as num?)?.toDouble(),
      imageUrl: product['image_url'] as String?,
      ingredients: product['ingredients'] as String?,
      isKosher: product['is_kosher'] as bool? ?? false,
      isArchived: product['is_archived'] as bool? ?? false,
      allergens: [],
    );
  }

  /// The one `brands` row [query] finds for [nameHe], or null. `name_he` has
  /// no unique constraint and any signed-in client may insert a brand (#505),
  /// so a name can exist more than once; a plain `.maybeSingle()` would then
  /// throw (406, "Results contain 2 rows") for every user (PR #622 review).
  /// The verified row wins, then the oldest; `id` makes the pick stable.
  Future<Map<String, dynamic>?> _brandByName(
    PostgrestFilterBuilder<List<Map<String, dynamic>>> query,
    String nameHe,
  ) =>
      query
          .eq('name_he', nameHe)
          .order('is_verified', ascending: false)
          .order('created_at', ascending: true)
          .order('id', ascending: true)
          .limit(1)
          .maybeSingle();

  /// Inserts a new vendor/brand by Hebrew name and returns the stored name.
  /// Mirrors the brand auto-create already performed inside [addProduct] so the
  /// add-product wizard can create a vendor inline (#266). Reuses an existing
  /// brand with the same [nameHe] instead of inserting a duplicate row, since
  /// there is no DB-level unique constraint on `name_he`. A new brand is stored
  /// unverified (`is_verified = false`), the only kind RLS lets a non-admin
  /// insert; an admin approves it in the admin brands screen (#505).
  Future<String> addBrand(String nameHe) async {
    final existing =
        await _brandByName(_client.from('brands').select('name_he'), nameHe);
    if (existing != null) return existing['name_he'] as String;

    final row = await _client
        .from('brands')
        // RLS lets a non-admin insert only unverified brands: the 0.5 default
        // trust score, is_verified false, nothing else (#505).
        .insert({'name_he': nameHe, 'trust_score': 0.5, 'is_verified': false})
        .select('name_he')
        .single();
    return row['name_he'] as String;
  }

  Future<void> archiveProduct(String productId) async {
    await _client
        .from('products')
        .update({'is_archived': true})
        .eq('id', productId);
  }

  Future<Product?> searchProduct(String barcode) async {
    final response = await _client
        .from('products')
        .select('*, brands(name_he, trust_score)')
        .eq('barcode', barcode)
        .maybeSingle();
    
    if (response == null) return null;
    
    final allergenResponse = await _client
        .from('product_allergens')
        .select('product_id, allergen_id, severity, allergens(name_he, emoji)')
        .eq('product_id', response['id']);
    
    final allergens = allergenResponse.map(ProductAllergen.fromJson).toList();

    return Product.fromJson(
      response,
      allergens: allergens,
      allergenIds: [for (final a in allergens) a.allergenId],
    );
  }

  /// Fetches a single product by its id with its full allergen list, or `null`
  /// if it no longer exists. Used to re-resolve a persisted favorite (which
  /// stores only an identity snapshot) into a full [Product] for the details
  /// screen.
  Future<Product?> getById(String id) async {
    final response = await _client
        .from('products')
        .select('*, brands(name_he, trust_score)')
        .eq('id', id)
        .maybeSingle();

    if (response == null) return null;

    final allergenResponse = await _client
        .from('product_allergens')
        .select('allergen_id, severity, allergens(name_he)')
        .eq('product_id', id);

    final allergens = allergenResponse.map(ProductAllergen.fromJson).toList();

    return Product.fromJson(response, allergens: allergens);
  }

  Future<void> updateProductAllergens(
    String productId,
    List<String> containAllergenIds,
    List<String> mayContainAllergenIds,
  ) async {
    await _client.from('product_allergens').delete().eq('product_id', productId);
    
    for (final id in containAllergenIds) {
      await _client.from('product_allergens').insert({
        'product_id': productId,
        'allergen_id': id,
        'severity': 'contains',
      });
    }
    
    for (final id in mayContainAllergenIds) {
      await _client.from('product_allergens').insert({
        'product_id': productId,
        'allergen_id': id,
        'severity': 'may_contain',
      });
    }
  }
}
