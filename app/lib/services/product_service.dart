import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/product.dart';
import '../utils/gtin.dart';
import '../utils/search_query.dart';
import 'auth_service.dart';
import 'product_photo_url.dart';
import 'save_timeouts.dart';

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

/// Thrown by [ProductService.addProduct] when `add_product_with_allergens`
/// was sent but did not answer within its time limit (#703, PR #741
/// review): the product may have been saved. A plain [TimeoutException]
/// from [ProductService.addProduct] comes from the brand lookup or insert,
/// before the save was sent, so nothing was saved.
class AddProductNoAnswerException extends TimeoutException {
  AddProductNoAnswerException(Duration? duration)
      : super('add_product_with_allergens sent, no answer in time', duration);
}

/// The key `brands_name_he_unique_idx` compares brand names by: `btrim`
/// (spaces only, like Postgres) then `lower`. Two names with the same key are
/// the same brand (#505).
String normalizedBrandName(String nameHe) =>
    nameHe.replaceAll(RegExp(r'^ +| +$'), '').toLowerCase();

class ProductService {
  final SupabaseClient _client;
  final Future<void> Function() _ensureSession;
  final SaveTimeouts _timeouts;

  /// Builds the [AuthService] pre-flight from the same [client] used for the
  /// REST calls, so callers keep `ProductService(Supabase.instance.client)`;
  /// tests inject `ensureSession` / `timeouts` (#703).
  ProductService(
    SupabaseClient client, {
    Future<void> Function()? ensureSession,
    SaveTimeouts timeouts = const SaveTimeouts(),
  })  : _client = client,
        _ensureSession =
            ensureSession ?? (() => AuthService(client).ensureSession()),
        _timeouts = timeouts;

  /// The products the search field's [query] finds, one [page] of [limit]
  /// rows at a time (#701).
  ///
  /// A valid product barcode ([SearchQuery.parse]) is looked up like a scan
  /// ([searchProduct]: canonical form, merges followed): at most one product
  /// on page 0, nothing on later pages, and an in-store code sends no request
  /// and finds nothing. Any other text goes to the `search_products` RPC:
  /// every word must appear in the product name or its brand name, ignoring
  /// case, in any order; `%`, `_` and `\` are ordinary characters; archived
  /// products are hidden. Always returns a growable list.
  Future<List<Product>> searchProducts(String query, {int page = 0, int limit = 20}) async {
    switch (SearchQuery.parse(query)) {
      case BarcodeSearch(:final barcode, :final isInStore):
        if (page > 0 || isInStore) return <Product>[];
        final product = await searchProduct(barcode);
        return product == null ? <Product>[] : [product];
      case TextSearch(:final text):
        return _searchByText(text, page: page, limit: limit);
    }
  }

  /// One page of the `search_products` RPC for the trimmed [text] (#701).
  Future<List<Product>> _searchByText(
    String text, {
    required int page,
    required int limit,
  }) async {
    // The function hides archived rows and matches every word of the text in
    // the product name + brand name (#701); PostgREST embeds the brand and
    // pages its setof products result.
    final productResponse = await _client
        .rpc('search_products', params: {'p_query': text})
        .select('*, brands(name_he)')
        // postgrest's order() defaults to descending; results list א→ת (#514).
        // name_he has ties, so the primary key keeps LIMIT/OFFSET pages
        // from repeating or skipping same-named products (#522).
        .order('name_he', ascending: true)
        .order('id', ascending: true)
        .range(page * limit, (page + 1) * limit - 1);

    if (productResponse.isEmpty) return <Product>[];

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
    String? labelPhotoPath,
    String? requestId,
    void Function()? onSaveSent,
  }) async {
    // Every request below has a time limit (#703): a request past it throws
    // a TimeoutException, and the request id makes a retry safe. Only the
    // RPC's own timeout is an [AddProductNoAnswerException] (the product may
    // be saved); [onSaveSent] runs right before the RPC is sent, so a caller
    // that stops waiting knows whether the save may have reached the server
    // (PR #741 review).
    //
    // Pre-flight the session (issue #175) before any write: the RPC below
    // attributes the queued review row to auth.uid() (#506), and the startup
    // anonymous sign-in may have failed (e.g. the app launched offline). A
    // no-op when a session exists; a retry otherwise. If it still fails,
    // abort with a typed error before the brand insert or the RPC.
    try {
      await _ensureSession();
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
        final newBrand = await _insertBrandOrReuse(brandName);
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
    onSaveSent?.call();
    final Future<dynamic> pendingRows = _client.rpc(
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
        // The uploaded label photo's object path in product-photos (#648);
        // the database checks the caller uploaded it.
        'p_label_photo_path': labelPhotoPath,
        // The wizard's request id (#703): a retry after a lost answer returns the product the first attempt saved.
        'p_request_id': requestId,
      },
    );
    final List<dynamic> rows;
    try {
      rows = await pendingRows.timeout(_timeouts.request) as List<dynamic>;
    } on TimeoutException catch (e, st) {
      Error.throwWithStackTrace(AddProductNoAnswerException(e.duration), st);
    }

    final product = rows.first as Map<String, dynamic>;

    return Product(
      id: product['id'] as String,
      nameHe: product['name_he'] as String,
      barcode: product['barcode'] as String?,
      brandId: product['brand_id'] as String?,
      brandNameHe: product['brand_name_he'] as String?,
      imageUrl: resolveProductImageUrl(product['image_url'] as String?),
      ingredients: product['ingredients'] as String?,
      isKosher: product['is_kosher'] as bool? ?? false,
      isArchived: product['is_archived'] as bool? ?? false,
      allergens: [],
      // A new product is never checked (#640). The RPC row does not return
      // `verified`, so it is set here rather than read.
      verified: false,
    );
  }

  /// The one `brands` row [query] finds for [nameHe], or null. The unique
  /// index (#505) keeps new duplicates out, but a database that has not
  /// applied it yet (or an older stack) can still hold two rows of one name,
  /// and a plain `.maybeSingle()` would then throw (406, "Results contain 2
  /// rows") for every user (PR #622 review). The verified row wins, then the
  /// oldest; `id` makes the pick stable.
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
          .maybeSingle()
          .timeout(_timeouts.request);

  /// Inserts a new vendor/brand by Hebrew name and returns the stored name.
  /// Mirrors the brand auto-create already performed inside [addProduct] so the
  /// add-product wizard can create a vendor inline (#266). Reuses an existing
  /// brand with the same [nameHe] instead of inserting a duplicate row: the
  /// exact-name lookup first, then, when the insert hits the unique index on
  /// `lower(btrim(name_he))` (another case or padding, or a concurrent
  /// insert), the row that index matched. A new brand is stored unverified
  /// (`is_verified = false`), the only kind RLS lets a non-admin insert; an
  /// admin approves it in the admin brands screen (#505).
  Future<String> addBrand(String nameHe) async {
    final existing =
        await _brandByName(_client.from('brands').select('name_he'), nameHe);
    if (existing != null) return existing['name_he'] as String;

    final row = await _insertBrandOrReuse(nameHe);
    return row['name_he'] as String;
  }

  /// Inserts a new unverified brand and returns its `id` and `name_he`.
  /// `brands.name_he` is unique on `lower(btrim(name_he))`
  /// (`brands_name_he_unique_idx`, #505), so the insert fails with `23505`
  /// when the name exists, also with another case or padding spaces, or when a
  /// concurrent client inserted it first. That is not an error here: the
  /// existing row is the brand, so it is returned instead.
  Future<Map<String, dynamic>> _insertBrandOrReuse(String nameHe) async {
    try {
      return await _client
          .from('brands')
          // RLS lets a non-admin insert only unverified brands: the 0.5
          // default trust score, is_verified false, nothing else (#505).
          .insert({'name_he': nameHe, 'trust_score': 0.5, 'is_verified': false})
          .select('id, name_he')
          .single()
          .timeout(_timeouts.request);
    } on PostgrestException catch (e) {
      if (e.code != _uniqueViolation) rethrow;
      final existing = await _brandByNormalizedName(nameHe);
      if (existing == null) rethrow;
      return existing;
    }
  }

  /// The brand whose name equals [nameHe] after `btrim` + `lower`, the way
  /// `brands_name_he_unique_idx` compares, or null. Same pick as
  /// [_brandByName] when several rows qualify. The server can only match the
  /// case-insensitive `ilike` pattern; the padding-tolerant comparison is
  /// done here, on the (few) rows that contain the name.
  Future<Map<String, dynamic>?> _brandByNormalizedName(String nameHe) async {
    final key = normalizedBrandName(nameHe);
    final rows = await _client
        .from('brands')
        .select('id, name_he')
        .ilike('name_he', '%${_escapeLike(nameHe.trim())}%')
        .order('is_verified', ascending: false)
        .order('created_at', ascending: true)
        .order('id', ascending: true)
        .limit(50)
        .timeout(_timeouts.request);
    for (final row in rows) {
      if (normalizedBrandName(row['name_he'] as String) == key) return row;
    }
    return null;
  }

  /// Escapes the `LIKE` wildcards in [value], so a brand name that contains
  /// `%` or `_` matches literally.
  static String _escapeLike(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');

  /// Postgres `unique_violation`.
  static const _uniqueViolation = '23505';

  Future<void> archiveProduct(String productId) async {
    await _client
        .from('products')
        .update({'is_archived': true})
        .eq('id', productId);
  }

  /// The product with [barcode], or `null`. A removed product (archived, not
  /// merged) is not found by barcode; a merged one leads to the product it
  /// was merged into, via [getById] (#656), unless that product was removed
  /// too: a removed product is never found by barcode.
  Future<Product?> searchProduct(String barcode) async {
    // Product barcodes are stored canonical (#679), so a UPC-A and its
    // leading-zero form find one row; anything else names no product and
    // sends no request.
    final code = Gtin.canonical(barcode);
    if (code == null) return null;
    final response = await _client
        .from('products')
        .select('*, brands(name_he)')
        .eq('barcode', code)
        .maybeSingle();

    if (response == null) return null;
    if (response['is_archived'] == true) {
      final target = response['merged_into'] as String?;
      if (target == null) return null;
      final product = await getById(target);
      return product == null || product.isArchived ? null : product;
    }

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

  /// Whether [barcode] belongs to a removed product (#713): a `products` row
  /// holds it and is archived. [searchProduct] returns null for such a
  /// barcode (#656), yet `products.barcode` is unique and the removed row
  /// keeps it, so the barcode can never be added again. Callers ask this only
  /// after [searchProduct] found nothing. An invalid barcode sends no request
  /// and is never removed.
  Future<bool> isRemovedBarcode(String barcode) async {
    final code = Gtin.canonical(barcode);
    if (code == null) return false;
    final row = await _client
        .from('products')
        .select('is_archived')
        .eq('barcode', code)
        .maybeSingle();
    return row?['is_archived'] == true;
  }

  /// How many `merged_into` links [getById] follows. The server repoints
  /// merges so there are no chains (#656); this only bounds a bad row.
  static const _maxMergeHops = 3;

  /// The `products` row with [id] (with its brand name), or `null`.
  Future<Map<String, dynamic>?> _productRow(String id) => _client
      .from('products')
      .select('*, brands(name_he)')
      .eq('id', id)
      .maybeSingle();

  /// Fetches a single product by its id with its full allergen list, or `null`
  /// if it no longer exists. Used to re-resolve a persisted favorite (which
  /// stores only an identity snapshot) into a full [Product] for the details
  /// screen.
  ///
  /// A merged product leads to the product it was merged into (at most
  /// [_maxMergeHops] links; a missing target keeps the last row found). A
  /// removed product is returned as it is: archived, so never checked, and
  /// the product page says it was removed (#656).
  Future<Product?> getById(String id) async {
    final first = await _productRow(id);
    if (first == null) return null;

    var row = first;
    for (var hops = 0; hops < _maxMergeHops; hops++) {
      final target = row['merged_into'] as String?;
      if (target == null) break;
      final next = await _productRow(target);
      if (next == null) break;
      row = next;
    }

    final allergenResponse = await _client
        .from('product_allergens')
        .select('allergen_id, severity, allergens(name_he)')
        .eq('product_id', row['id'] as String);

    final allergens = allergenResponse.map(ProductAllergen.fromJson).toList();

    return Product.fromJson(row, allergens: allergens);
  }

  /// A `products.id` (uuid) as PostgREST accepts it in an `in` filter.
  static final _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// Fetches the products with [ids] and their allergens in **one** request,
  /// for the scan-history refresh (#641): the allergens are embedded in the
  /// products query instead of a second query on `product_allergens`.
  ///
  /// Ids that are not uuids are skipped: `products.id` is a uuid, and a single
  /// non-uuid in a PostgREST `in` filter fails the whole request (22P02). No
  /// valid id → `const []` without a request. Duplicate ids are sent once.
  /// Products the server does not return (deleted, hidden by RLS) are simply
  /// absent; the result has no order guarantee. Scan history is capped at 50
  /// entries, so the URL stays short.
  ///
  /// The products some returned rows were merged into (`merged_into`, #656)
  /// are fetched too, in one extra request, so the caller can replace a
  /// merged entry by its target.
  Future<List<Product>> getByIds(List<String> ids) async {
    final valid = ids.where(_uuid.hasMatch).toSet().toList();
    if (valid.isEmpty) return const [];

    final rows = await _productsWithAllergens(valid);
    final returned = {for (final row in rows) row['id'] as String};
    final targets = {
      for (final row in rows)
        if (row['merged_into'] case final String target
            when _uuid.hasMatch(target) && !returned.contains(target))
          target,
    }.toList();
    if (targets.isNotEmpty) {
      rows.addAll(await _productsWithAllergens(targets));
    }

    return [
      for (final row in rows)
        Product.fromJson(
          row,
          allergens: [
            for (final pa in row['product_allergens'] as List? ?? const [])
              ProductAllergen.fromJson(pa as Map<String, dynamic>),
          ],
        ),
    ];
  }

  /// The `products` rows with [ids], brand name and allergens embedded.
  Future<List<Map<String, dynamic>>> _productsWithAllergens(
    List<String> ids,
  ) async {
    final rows = await _client
        .from('products')
        .select(
          '*, brands(name_he), '
          'product_allergens(allergen_id, severity, allergens(name_he))',
        )
        .inFilter('id', ids);
    return [...rows];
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
