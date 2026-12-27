import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/product.dart';
import '../utils/gtin.dart';

/// Looks a barcode up in the product catalog; resolves to null when unknown.
typedef BarcodeLookup = Future<Product?> Function(String barcode);

/// Detects that the add-product step-1 barcode already belongs to a product
/// (spec `add-product-step-1-barcode.md` §5 / §7.5, #507), so the wizard can
/// send the user to that product's details instead of creating a duplicate.
///
/// * Only valid product barcodes (`Gtin.canonical`, #679) are looked up, in
///   their canonical form, so partial input, QR text, mistyped numbers and
///   store codes never query the backend and never match a product whose
///   barcode is a prefix of what is being typed.
/// * Typed input is debounced ([defaultDebounce]) to avoid a query per
///   keystroke; scanned barcodes pass `immediate: true` and are looked up at
///   once.
/// * A response for a barcode that is no longer current (edited, cleared, or
///   the checker disposed) is ignored, through a generation counter.
/// * Lookup errors are silent (logged only): the step-4 submit-time `23505`
///   banner remains the fallback, so a failed lookup must not block the user.
/// * A barcode of a removed product (no product, but an archived row holds
///   it, #713) is reported through onRemoved, so the wizard can explain why
///   it cannot be added; a failed check is as silent as a failed lookup.
class DuplicateBarcodeChecker {
  DuplicateBarcodeChecker({
    required BarcodeLookup lookup,
    required void Function(Product product) onDuplicate,
    Future<bool> Function(String barcode)? isRemoved,
    void Function(String barcode)? onRemoved,
    Duration debounce = defaultDebounce,
  })  : _lookup = lookup,
        _onDuplicate = onDuplicate,
        _isRemoved = isRemoved,
        _onRemoved = onRemoved,
        _debounce = debounce;

  /// Pause after the last keystroke before a typed barcode is looked up.
  static const Duration defaultDebounce = Duration(milliseconds: 500);

  final BarcodeLookup _lookup;
  final void Function(Product product) _onDuplicate;

  /// Whether a barcode with no product belongs to a removed product (#713).
  final Future<bool> Function(String barcode)? _isRemoved;

  /// Receives the canonical barcode of a removed product (#713).
  final void Function(String barcode)? _onRemoved;
  final Duration _debounce;

  Timer? _timer;

  /// Bumped on every [check] and on [dispose]; a lookup only reports a match
  /// while its generation is still the current one.
  int _generation = 0;
  bool _disposed = false;

  /// Feeds the current barcode value. Typed input waits for the debounce;
  /// pass [immediate] for scans. Any earlier pending or in-flight lookup is
  /// superseded, even when [raw] itself is not a valid barcode (e.g. cleared).
  void check(String raw, {bool immediate = false}) {
    if (_disposed) return;
    _timer?.cancel();
    final generation = ++_generation; // invalidates any in-flight lookup
    final barcode = Gtin.canonical(raw);
    if (barcode == null) return;
    if (immediate) {
      unawaited(_run(barcode, generation));
    } else {
      _timer = Timer(_debounce, () => _run(barcode, generation));
    }
  }

  Future<void> _run(String barcode, int generation) async {
    Product? product;
    var removed = false;
    try {
      product = await _lookup(barcode);
      final isRemoved = _isRemoved;
      // A superseded barcode is not worth a second request.
      if (product == null &&
          isRemoved != null &&
          !_disposed &&
          generation == _generation) {
        removed = await isRemoved(barcode);
      }
    } catch (e, st) {
      // No barcode in the message: user input stays out of release logs.
      debugPrint('duplicate-barcode lookup failed: $e\n$st');
      return;
    }
    // Outside the try: a bug in the callback must surface, not be swallowed
    // as a lookup error.
    if (_disposed || generation != _generation) return;
    if (product != null) {
      _onDuplicate(product);
    } else if (removed) {
      _onRemoved?.call(barcode);
    }
  }

  /// Cancels any pending lookup and ignores in-flight responses.
  void dispose() {
    _disposed = true;
    _generation++;
    _timer?.cancel();
    _timer = null;
  }
}
