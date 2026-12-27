import 'dart:async';

import '../models/product.dart';
import 'search_cache.dart';

/// Outcome of resolving a scanned barcode against the catalog (#643).
sealed class BarcodeLookupResult {
  const BarcodeLookupResult();
}

/// The barcode resolved to [product], from the catalog or, offline, the
/// barcode cache.
final class BarcodeFound extends BarcodeLookupResult {
  const BarcodeFound(this.product, {this.fromCache = false});

  final Product product;

  /// True when the server could not be reached and the saved entry stood in;
  /// the data may be out of date (#678).
  final bool fromCache;
}

/// The catalog has no product for [barcode].
///
/// Only a completed lookup yields this; a failed one throws, so a network or
/// server error is never reported as a missing product. A saved entry for the
/// barcode is removed from the cache (#678).
final class BarcodeNotFound extends BarcodeLookupResult {
  const BarcodeNotFound(this.barcode);

  final String barcode;
}

/// [barcode] belongs to a removed product (#713): the catalog no longer
/// returns it, and it cannot be added again (`products.barcode` is unique).
/// The saved entry for the barcode is removed from the cache.
final class BarcodeRemoved extends BarcodeLookupResult {
  const BarcodeRemoved(this.barcode);

  final String barcode;
}

/// Resolves a scanned barcode: the catalog first, the barcode cache only when
/// the catalog cannot be reached (#678).
///
/// An [Error] from [fetch] (a bug) propagates unchanged; it is never hidden
/// by saved data.
class BarcodeLookup {
  const BarcodeLookup({
    required Future<Product?> Function(String barcode) fetch,
    required Future<bool> Function(String barcode) isRemoved,
    this.timeout = defaultTimeout,
  })  : _fetch = fetch,
        _isRemoved = isRemoved;

  /// How long a scan waits for the server before the offline rule applies.
  static const Duration defaultTimeout = Duration(seconds: 5);

  final Future<Product?> Function(String barcode) _fetch;

  /// Whether a barcode with no product belongs to a removed product (#713).
  final Future<bool> Function(String barcode) _isRemoved;

  /// How long [lookup] waits for the server, across both of its requests;
  /// [defaultTimeout] by default.
  final Duration timeout;

  /// Asks the catalog for [barcode], waiting at most [timeout] in all (#678).
  ///
  /// A product replaces the saved entry and is returned. No product removes
  /// the saved entry and yields [BarcodeRemoved] when the removed check says
  /// the barcode belongs to a removed product, [BarcodeNotFound] otherwise; a
  /// failed removed check, or one that does not answer within what is left
  /// of [timeout], throws. An [Exception] (offline, a server error or a
  /// [TimeoutException]) from the catalog request falls back to a saved entry
  /// younger than [SearchCache.staleThreshold], marked
  /// [BarcodeFound.fromCache]; with none, the exception is rethrown.
  Future<BarcodeLookupResult> lookup(
    String barcode, {
    required DateTime now,
  }) async {
    // One deadline for both requests, so a slow server holds a scan for at
    // most [timeout], not once per request (PR #737 review).
    final stopwatch = Stopwatch()..start();
    final Product? product;
    try {
      product = await _fetch(barcode).timeout(timeout);
    } on Exception {
      // Offline, a server error or no answer in time (TimeoutException).
      final cached = await SearchCache.loadBarcode(barcode, now: now);
      if (cached == null) rethrow;
      return BarcodeFound(cached, fromCache: true);
    }
    if (product == null) {
      await SearchCache.removeBarcode(barcode);
      // Outside the cache fallback: the server already said "no live
      // product", so a failed check throws, never serves the cache.
      final left = timeout - stopwatch.elapsed;
      if (left <= Duration.zero) {
        throw TimeoutException('No time left for the removed check', timeout);
      }
      if (await _isRemoved(barcode).timeout(left)) {
        return BarcodeRemoved(barcode);
      }
      return BarcodeNotFound(barcode);
    }
    await SearchCache.saveBarcode(barcode, product, now: now);
    return BarcodeFound(product);
  }
}
