import 'dart:async';

import '../models/product.dart';
import '../utils/search_query.dart';
import 'barcode_lookup.dart';

/// Whether a typed search is the barcode of a removed product (#745).
///
/// The search overlay's counterpart of the Scan tab's removed check in
/// [BarcodeLookup] (#713): a removed product no longer appears in the
/// catalog, and its barcode cannot be added again because `products.barcode`
/// is unique, so the overlay must not offer "הוספת המוצר" for it.
class RemovedBarcodeCheck {
  const RemovedBarcodeCheck({
    required Future<bool> Function(String barcode) isRemoved,
    this.timeout = defaultTimeout,
  }) : _isRemoved = isRemoved;

  /// How long [check] waits for the server: the Scan tab's
  /// [BarcodeLookup.defaultTimeout].
  static const Duration defaultTimeout = BarcodeLookup.defaultTimeout;

  final Future<bool> Function(String barcode) _isRemoved;

  /// How long [check] waits for an answer; [defaultTimeout] by default.
  final Duration timeout;

  /// Whether [query], whose search returned [results], is the barcode of a
  /// removed product.
  ///
  /// Only an empty [results] for a valid barcode that is not an in-store code
  /// is checked, with the canonical barcode ([BarcodeSearch.barcode]); any
  /// other query answers false without a request. A failed check, or one with
  /// no answer within [timeout] ([TimeoutException]), throws: it must never be
  /// taken as "not removed".
  Future<bool> check(String query, List<Product> results) async {
    if (results.isNotEmpty) return false;
    return switch (SearchQuery.parse(query)) {
      BarcodeSearch(:final barcode, isInStore: false) =>
        await _isRemoved(barcode).timeout(timeout),
      _ => false,
    };
  }
}
