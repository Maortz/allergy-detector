import 'package:flutter/foundation.dart';

import '../models/product.dart';

/// Looks up a product by id, as `ProductService.getById` does.
typedef ProductByIdLookup = Future<Product?> Function(String productId);

/// What a tap on a saved product (Favorites tab, "מוצרים שמורים") found.
///
/// Every tap must have a visible result (#693), so the lookup is reduced to
/// one of three outcomes the screens can show.
sealed class SavedProductLookupResult {
  const SavedProductLookupResult();
}

/// The product is in the catalog: open its details page.
final class SavedProductFound extends SavedProductLookupResult {
  const SavedProductFound(this.product);

  final Product product;
}

/// The lookup answered `null`: the product is no longer in the catalog.
final class SavedProductGone extends SavedProductLookupResult {
  const SavedProductGone();
}

/// The lookup failed (no connection, or any other error): try again later.
final class SavedProductUnavailable extends SavedProductLookupResult {
  const SavedProductUnavailable();
}

/// Runs [lookup] for [productId] and turns the answer into a
/// [SavedProductLookupResult] (#693).
///
/// Never throws: any error, including one [lookup] throws synchronously,
/// becomes [SavedProductUnavailable], so a tapped row can never stay stuck.
/// "Gone" ([SavedProductGone]) means [lookup] returned `null`.
Future<SavedProductLookupResult> lookUpSavedProduct(
  ProductByIdLookup lookup,
  String productId,
) async {
  final Product? product;
  try {
    product = await lookup(productId);
  } catch (e, st) {
    debugPrint('saved product lookup failed: $e\n$st');
    return const SavedProductUnavailable();
  }
  if (product == null) return const SavedProductGone();
  return SavedProductFound(product);
}
