import 'package:flutter/foundation.dart';

import '../core/app_services.dart';

/// E2E-only fake (issue #430): delivers barcodes without a camera.
///
/// Reached in the app solely via `selectAppServices()` under
/// `--dart-define=E2E=true`. Scanner surfaces (Scan tab, Add-Product wizard)
/// attach a handler that feeds the same `_handleBarcodeScan` path as
/// `MobileScanner.onDetect`; only the most recently attached (top-most)
/// surface receives each barcode.
class BarcodeInjector implements InjectedBarcodeSource {
  final List<_Attachment> _attachments = [];

  /// Whether any scanner surface is currently attached.
  bool get hasListener => _attachments.isNotEmpty;

  @override
  VoidCallback attach(ValueChanged<String> onBarcode) {
    final attachment = _Attachment(onBarcode);
    _attachments.add(attachment);
    return () => _attachments.removeWhere((a) => identical(a, attachment));
  }

  /// Delivers [barcode] to the last attached handler (LIFO). Throws a
  /// [StateError] when no scanner surface is attached, so a mistimed injection
  /// fails loudly instead of being silently dropped.
  void inject(String barcode) {
    if (_attachments.isEmpty) {
      throw StateError(
        'BarcodeInjector.inject("$barcode"): no scanner surface is attached',
      );
    }
    _attachments.last.onBarcode(barcode);
  }
}

/// Identity-compared wrapper, so attaching the same closure twice yields two
/// independently detachable entries.
class _Attachment {
  _Attachment(this.onBarcode);
  final ValueChanged<String> onBarcode;
}
