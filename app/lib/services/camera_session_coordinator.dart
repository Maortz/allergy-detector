import 'dart:async';

import 'package:flutter/foundation.dart';

/// Something that holds (or wants) the device camera and can give it up and
/// take it back on request.
abstract interface class CameraSessionClient {
  /// Another claimant is taking the camera: release the platform session
  /// (e.g. stop the scanner controller).
  Future<void> suspendCameraSession();

  /// The camera has been handed back: restart the session if it was live
  /// before it was suspended.
  Future<void> resumeCameraSession();
}

/// Arbitrates the single physical camera between scanner screens (#420).
///
/// The device has one camera, but the Scan tab (kept alive in
/// `MainContainer`'s `IndexedStack`) and the Add Product wizard pushed on top
/// of it each own a `MobileScannerController`. When the wizard is popped its
/// controller disposal tears down the native session, while the Scan tab's
/// controller still believes it is running — leaving a blank viewfinder.
///
/// The coordinator keeps a stack of claimants that mirrors the navigator: the
/// newest claimant owns the camera and the previous owner is suspended; when
/// the owner releases its claim the claimant below it is resumed.
class CameraSessionCoordinator {
  CameraSessionCoordinator();

  /// Process-wide default used by `ScannerService`. Tests construct their own
  /// coordinator instead.
  static final CameraSessionCoordinator instance = CameraSessionCoordinator();

  final List<CameraSessionClient> _claims = [];

  /// The claimant currently holding the camera, if any.
  CameraSessionClient? get owner => _claims.isEmpty ? null : _claims.last;

  @visibleForTesting
  int get claimCount => _claims.length;

  /// Makes [client] the camera owner, suspending the previous owner.
  void acquire(CameraSessionClient client) {
    final previous = owner;
    if (identical(previous, client)) return;
    _claims
      ..remove(client)
      ..add(client);
    if (previous != null) unawaited(previous.suspendCameraSession());
  }

  /// Drops [client]'s claim. If it was the owner, the claimant below it (if
  /// any) is resumed; releasing a non-owner resumes nobody.
  void release(CameraSessionClient client) {
    final wasOwner = identical(owner, client);
    if (!_claims.remove(client)) return;
    final next = owner;
    if (wasOwner && next != null) unawaited(next.resumeCameraSession());
  }
}
