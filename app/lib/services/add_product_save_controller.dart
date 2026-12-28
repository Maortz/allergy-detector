import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

/// What the add-product save is doing (#703).
enum AddProductSavePhase {
  /// No save is running.
  idle,

  /// The step-2 photos are uploading.
  uploadingPhotos,

  /// `add_product_with_allergens` (and its brand lookup) is running.
  saving,
}

/// The add-product wizard's save state (#703): the request id, the phase, the
/// "הפסקת המתנה" offer and the dropping of late answers.
///
/// It is not a widget, so its timing and its dropping of late answers are
/// tested without pumping the wizard, and the wizard's own edits stay small.
///
/// [requestId] is made once per wizard and sent with every save attempt as
/// `p_request_id`: `add_product_with_allergens` claims it in
/// `product_submissions`, so a retry after a lost answer returns the product
/// the first attempt saved instead of saving it twice. That product keeps the
/// first attempt's details: a change made before the retry does not reach
/// it, which the wizard's retry banners say.
///
/// [run] wraps each step of an attempt. After [stopWaiting] or [dispose], the
/// futures [run] returned for the dropped attempt never complete, by design:
/// the wizard's `_submit` simply never resumes, so a late answer neither
/// opens a screen nor calls `setState`. Their errors are consumed, so they
/// never surface as unhandled.
class AddProductSaveController extends ChangeNotifier {
  AddProductSaveController({
    String? requestId,
    this.stopWaitingAfter = defaultStopWaitingAfter,
  }) : requestId = requestId ?? newRequestId(Random.secure());

  /// How long a save runs before the user may stop waiting: a healthy save
  /// with photos takes 2-5 s on 4G, so 8 s means "clearly stuck".
  static const Duration defaultStopWaitingAfter = Duration(seconds: 8);

  /// A random RFC 4122 version-4 uuid, lower-case.
  @visibleForTesting
  static String newRequestId(Random random) {
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')]
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }

  /// The id every attempt of this wizard sends as `p_request_id`.
  final String requestId;

  /// How long an attempt runs before [canStopWaiting] turns true.
  final Duration stopWaitingAfter;

  AddProductSavePhase _phase = AddProductSavePhase.idle;
  bool _canStopWaiting = false;
  bool _saveSent = false;
  int _attempt = 0;
  Timer? _timer;
  bool _disposed = false;

  /// What the current attempt is doing.
  AddProductSavePhase get phase => _phase;

  /// Whether the current attempt has run for [stopWaitingAfter].
  bool get canStopWaiting => _canStopWaiting;

  /// Whether the current attempt has sent `add_product_with_allergens`, so
  /// the product may be saved even without an answer (PR #741 review). The
  /// [AddProductSavePhase.saving] phase starts with the brand lookup, which
  /// saves no product, so the phase alone cannot tell.
  bool get saveSent => _saveSent;

  /// A callback that sets [saveSent] for the current attempt, for
  /// `ProductService.addProduct`'s `onSaveSent`. Called after the attempt was
  /// dropped ([stopWaiting]) or the controller disposed, it does nothing, so
  /// a late call cannot mark a retry as sent.
  void Function() saveSentReporter() {
    final attempt = _attempt;
    return () {
      if (_disposed || attempt != _attempt) return;
      _saveSent = true;
    };
  }

  /// Runs [work] as [phase] of the current attempt, starting an attempt (and
  /// its stop-waiting timer) when none is running. The returned future
  /// completes with [work]'s value or error only while the attempt is still
  /// current; a dropped result never completes it.
  Future<T> run<T>(AddProductSavePhase phase, Future<T> work) {
    assert(phase != AddProductSavePhase.idle);
    final result = Completer<T>();
    final attempt = _attempt;
    bool current() => !_disposed && attempt == _attempt;
    work.then(
      (value) {
        if (current()) result.complete(value);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (current()) result.completeError(error, stackTrace);
      },
    );
    if (_disposed) return result.future;

    var changed = false;
    if (_phase == AddProductSavePhase.idle) {
      _timer?.cancel();
      _timer = Timer(stopWaitingAfter, () {
        if (_disposed || _canStopWaiting) return;
        _canStopWaiting = true;
        notifyListeners();
      });
    }
    if (_phase != phase) {
      _phase = phase;
      changed = true;
    }
    if (changed) notifyListeners();
    return result.future;
  }

  /// The attempt is over: no phase, no stop-waiting offer, not sent.
  void end() {
    if (_disposed) return;
    _timer?.cancel();
    _timer = null;
    _saveSent = false;
    final changed = _phase != AddProductSavePhase.idle || _canStopWaiting;
    _phase = AddProductSavePhase.idle;
    _canStopWaiting = false;
    if (changed) notifyListeners();
  }

  /// Stops waiting for the current attempt: its pending results are dropped,
  /// then it ends like [end]. A no-op when idle.
  void stopWaiting() {
    if (_disposed || _phase == AddProductSavePhase.idle) return;
    _attempt++;
    end();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
