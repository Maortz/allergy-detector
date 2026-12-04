import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import 'camera_session_coordinator.dart';

/// Owns one [MobileScannerController] for a scanner screen and shares the
/// single physical camera with other scanners via [CameraSessionCoordinator]
/// (issue #420).
///
/// [initialize] claims the camera, which suspends (stops) the previous owner —
/// e.g. the Scan tab when Add Product is pushed on top of it. [dispose]
/// releases the claim, which resumes (restarts) the scanner below if its
/// camera was live before it was suspended.
///
/// Ordering in [dispose] is load-bearing: the controller is disposed **first**
/// and the claim released **second**. `MobileScannerController.dispose()`
/// takes the platform-session lock synchronously, so the resumed controller's
/// `start()` waits on it and the native `start` is sent after the native
/// `dispose`.
class ScannerService implements CameraSessionClient {
  ScannerService({
    CameraSessionCoordinator? coordinator,
    MobileScannerController Function()? controllerFactory,
  })  : _coordinator = coordinator ?? CameraSessionCoordinator.instance,
        _controllerFactory = controllerFactory ?? _defaultControllerFactory;

  final CameraSessionCoordinator _coordinator;
  final MobileScannerController Function() _controllerFactory;
  MobileScannerController? _controller;

  /// True while another scanner owns the camera.
  bool _suspended = false;

  /// Whether the camera was live (or starting) when suspended, so it should
  /// be restarted when the camera is handed back.
  bool _resumeOnRelease = false;

  static MobileScannerController _defaultControllerFactory() =>
      MobileScannerController(
        detectionSpeed: DetectionSpeed.normal,
        // On web, CameraFacing.back maps to getUserMedia facingMode:'environment',
        // which most laptop/desktop browsers lack — the request can fail or
        // silently fall back. Prefer the front camera on web for predictability;
        // native devices keep the rear camera for barcode scanning.
        facing: kIsWeb ? CameraFacing.front : CameraFacing.back,
        torchEnabled: false,
      );

  bool get isWeb => kIsWeb;

  MobileScannerController? get controller => _controller;

  /// Returns true when [errorCode] indicates the user denied camera permission.
  static bool isPermissionDenied(MobileScannerErrorCode errorCode) =>
      errorCode == MobileScannerErrorCode.permissionDenied;

  /// Whether the OS has *permanently* denied camera access (the user picked
  /// "don't ask again" / revoked it in Settings). In that state a fresh
  /// permission request is a no-op, so the UI must deep-link to system
  /// settings instead of re-prompting.
  ///
  /// Overridable so widget tests can drive both branches without a real OS
  /// permission backend.
  Future<bool> isCameraPermissionPermanentlyDenied() =>
      Permission.camera.isPermanentlyDenied;

  /// Opens the OS app-settings page so the user can grant camera access.
  /// Overridable in tests. Returns whether the settings page opened.
  Future<bool> openSettings() => openAppSettings();

  /// Initialises the [MobileScannerController] and claims the camera.
  ///
  /// Creates the controller on every platform, including web: mounting a
  /// [MobileScanner] with it triggers the browser's `getUserMedia`
  /// camera-permission prompt (issue #332). Callers that want a manual-only
  /// experience (e.g. [SearchScanScreen] on web) simply skip calling this.
  ///
  /// The body has no `await`, so the controller is set — and the previous
  /// camera owner suspended — synchronously, before this screen's
  /// [MobileScanner] mounts and starts.
  Future<void> initialize() async {
    _controller = _controllerFactory()..addListener(_enforceSuspension);
    _suspended = false;
    _coordinator.acquire(this);
    // Note: the controller starts automatically when a MobileScanner widget
    // mounts it (autoStart defaults to true).  Permission errors surface via
    // MobileScanner.errorBuilder — see SearchScanScreen._buildScannerSection.
  }

  /// Swaps in a fresh controller while keeping this scanner's camera claim, so
  /// a permission retry never hands the camera back to the scanner below.
  Future<void> restart() {
    _disposeController();
    return initialize();
  }

  @override
  Future<void> suspendCameraSession() async {
    _suspended = true;
    final controller = _controller;
    if (controller == null) return;
    final state = controller.value;
    // Only a session that was live (or about to be) is restarted on hand-back;
    // an idle/denied scanner must not be started (would re-prompt or time out).
    _resumeOnRelease = state.isRunning || state.isStarting;
    await controller.stop();
  }

  @override
  Future<void> resumeCameraSession() async {
    _suspended = false;
    final controller = _controller;
    if (controller == null || !_resumeOnRelease) return;
    _resumeOnRelease = false;
    try {
      await controller.start();
    } on MobileScannerException catch (e) {
      // Platform start errors land in controller.value.error (→ errorBuilder);
      // only lifecycle errors (disposed / not attached) are thrown here.
      debugPrint('ScannerService: camera resume failed: $e');
    }
  }

  /// Controller listener: a start that was in flight when we were suspended
  /// (stop() was a no-op then) is stopped the moment it lands.
  void _enforceSuspension() {
    final controller = _controller;
    if (!_suspended || controller == null || !controller.value.isRunning) {
      return;
    }
    _resumeOnRelease = true;
    unawaited(controller.stop());
  }

  void _disposeController() {
    final controller = _controller;
    _controller = null;
    _resumeOnRelease = false;
    if (controller == null) return;
    controller.removeListener(_enforceSuspension);
    unawaited(controller.dispose());
  }

  /// Disposes the controller, then releases the camera claim (in that order —
  /// see the class doc).
  void dispose() {
    _disposeController();
    _suspended = false;
    _coordinator.release(this);
  }
}
