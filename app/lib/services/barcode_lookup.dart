import '../models/product.dart';
import 'search_cache.dart';

/// Outcome of resolving a scanned barcode against the catalog (#643).
sealed class BarcodeLookupResult {
  const BarcodeLookupResult();
}

/// The barcode resolved to [product], from the barcode cache or the catalog.
final class BarcodeFound extends BarcodeLookupResult {
  const BarcodeFound(this.product);

  final Product product;
}

/// The catalog has no product for [barcode].
///
/// Only a completed lookup yields this; a failed one throws, so a network or
/// server error is never reported as a missing product.
final class BarcodeNotFound extends BarcodeLookupResult {
  const BarcodeNotFound(this.barcode);

  final String barcode;
}

/// Resolves a scanned barcode: the barcode cache first, then the catalog.
///
/// Errors from [fetch] propagate to the caller unchanged.
class BarcodeLookup {
  const BarcodeLookup({required Future<Product?> Function(String barcode) fetch})
      : _fetch = fetch;

  final Future<Product?> Function(String barcode) _fetch;

  /// Serves [barcode] from the cache; on a miss asks the catalog and caches a
  /// hit so a repeat scan skips the round-trip (issue #81). A "not found" is
  /// left uncached on purpose.
  Future<BarcodeLookupResult> lookup(
    String barcode, {
    required DateTime now,
  }) async {
    final cached = await SearchCache.loadBarcode(barcode, now: now);
    if (cached != null) return BarcodeFound(cached);

    final product = await _fetch(barcode);
    if (product == null) return BarcodeNotFound(barcode);

    await SearchCache.saveBarcode(barcode, product, now: now);
    return BarcodeFound(product);
  }
}
