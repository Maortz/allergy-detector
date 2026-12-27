import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import '../utils/gtin.dart';
import 'camera_session_coordinator.dart';

/// Outcome of [ScannerService.scanFromGallery] (search-scan.md §2, SS4).
sealed class GalleryScanResult {
  const GalleryScanResult();
}

/// The user closed the picker, or there is no camera session.
final class GalleryScanCancelled extends GalleryScanResult {
  const GalleryScanCancelled();
}

/// The picker itself failed (e.g. photo access denied), so the user must be
/// told rather than left with a button that does nothing.
final class GalleryScanFailed extends GalleryScanResult {
  const GalleryScanFailed();
}

/// The picked image holds no readable barcode, or this device cannot analyse
/// images (e.g. the iOS Simulator).
final class GalleryScanNoBarcode extends GalleryScanResult {
  const GalleryScanNoBarcode();
}

/// A barcode was read from the picked image.
final class GalleryScanFound extends GalleryScanResult {
  const GalleryScanFound(this.barcode);

  final String barcode;
}

/// Owns one [MobileScannerController] for a scanner screen and shares the
/// single physical camera with other scanners via [CameraSessionCoordinator]
/// (issue #420).
///
/// [initialize] claims the camera, which suspends (stops) the previous owner —
/// e.g. the Scan tab when Add Product is pushed on top of it. [dispose]
/// releases the claim, which resumes (restarts) the scanner below if its
/// camera was live before it was suspended.
///
/// The owning screen reports its visibility through [setVisible], so the
/// camera runs only while that screen is on screen (#681).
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
    Future<String?> Function()? pickGalleryImage,
  })  : _coordinator = coordinator ?? CameraSessionCoordinator.instance,
        _controllerFactory = controllerFactory ?? defaultControllerFactory,
        _pickGalleryImage = pickGalleryImage ?? _defaultPickGalleryImage;

  final CameraSessionCoordinator _coordinator;
  final MobileScannerController Function() _controllerFactory;

  /// Returns the file path of a gallery photo, or null when cancelled.
  /// Injectable so tests never open the platform picker.
  final Future<String?> Function() _pickGalleryImage;

  static Future<String?> _defaultPickGalleryImage() async =>
      (await ImagePicker().pickImage(source: ImageSource.gallery))?.path;
  MobileScannerController? _controller;

  /// True while another scanner owns the camera.
  bool _suspended = false;

  /// Whether the camera was live (or starting) when suspended, so it should
  /// be restarted when the camera is handed back.
  bool _resumeOnRelease = false;

  /// Whether the screen that owns this scanner is visible (#681). Starts true
  /// so a scanner that never calls [setVisible] (Add Product) behaves as
  /// before.
  bool _visible = true;

  /// Retail product formats (#679): QR codes and other symbologies are never
  /// read.
  static const List<BarcodeFormat> retailFormats = [
    BarcodeFormat.ean13,
    BarcodeFormat.ean8,
    BarcodeFormat.upcA,
    BarcodeFormat.upcE,
  ];

  /// The canonical form (`Gtin.canonical`) of the first barcode in [capture]
  /// that is a valid product barcode, or null when none is (#679). A frame
  /// can hold a QR code or a misread number next to the barcode, so every
  /// barcode is checked in order. An 8-digit UPC-E is first expanded to its
  /// UPC-A, whose check digit it carries; a value that cannot be expanded is
  /// validated as is.
  static String? retailBarcodeOf(BarcodeCapture capture) {
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null) continue;
      final value = barcode.format == BarcodeFormat.upcE
          ? Gtin.expandUpcE(raw.trim()) ?? raw
          : raw;
      final code = Gtin.canonical(value);
      if (code != null) return code;
    }
    return null;
  }

  @visibleForTesting
  static MobileScannerController defaultControllerFactory() =>
      MobileScannerController(
        formats: retailFormats,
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

  /// Toggles the live camera's torch (search-scan.md §5 "Flash toggled on").
  /// A no-op without a controller; controller errors (not attached yet,
  /// disposed) are logged, never surfaced to the button.
  Future<void> toggleTorch() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.toggleTorch();
    } on MobileScannerException catch (e) {
      debugPrint('ScannerService: torch toggle failed: $e');
    }
  }

  /// Lets the user pick a gallery photo and reads a barcode from it
  /// (search-scan.md §2 gallery button, SS4). Never throws: picker and
  /// analysis failures map to [GalleryScanFailed] / [GalleryScanNoBarcode].
  Future<GalleryScanResult> scanFromGallery() async {
    final controller = _controller;
    if (controller == null) return const GalleryScanCancelled();
    final String? path;
    try {
      path = await _pickGalleryImage();
    } on PlatformException catch (e) {
      debugPrint('ScannerService: gallery pick failed: $e');
      return const GalleryScanFailed();
    }
    if (path == null) return const GalleryScanCancelled();
    try {
      final capture =
          await controller.analyzeImage(path, formats: retailFormats);
      final barcode = capture == null ? null : retailBarcodeOf(capture);
      return barcode == null
          ? const GalleryScanNoBarcode()
          : GalleryScanFound(barcode);
    } on MobileScannerBarcodeException catch (e) {
      debugPrint('ScannerService: gallery image analysis failed: $e');
      return const GalleryScanNoBarcode();
    } on UnsupportedError catch (e) {
      debugPrint('ScannerService: gallery image analysis unsupported: $e');
      return const GalleryScanNoBarcode();
    }
  }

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
  ///
  /// A caller asking for a fresh controller wants its camera live, so this
  /// also marks the scanner visible: a [restart] after a hidden spell (the
  /// denied card's retry, #681) is never stopped by [_enforceCameraState]
  /// when the autoStart lands before the owner's [setVisible] call.
  Future<void> initialize() async {
    _visible = true;
    _controller = _controllerFactory()..addListener(_enforceCameraState);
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

  /// Reports whether the screen that owns this scanner is visible (#681).
  ///
  /// `false` stops the camera and keeps it stopped on hand-back. `true`
  /// restarts a camera that has been started before
  /// (`controller.value.isInitialized`), never a never-started one: that
  /// first start is `MobileScanner`'s autoStart. While another scanner owns
  /// the camera it starts nothing and only sets whether the coordinator's
  /// resume restarts it. A scanner that never calls this behaves as before.
  Future<void> setVisible(bool visible) async {
    _visible = visible;
    final controller = _controller;
    if (controller == null) return;
    final state = controller.value;
    if (_suspended) {
      // Another scanner owns the camera: only decide whether the hand-back
      // restarts this one (#420 ordering is kept).
      _resumeOnRelease = visible && state.isInitialized;
      return;
    }
    if (!visible) {
      await controller.stop();
      return;
    }
    // The first start belongs to MobileScanner's autoStart: a controller no
    // MobileScanner has started yet is left alone.
    if (!state.isInitialized || state.isRunning || state.isStarting) return;
    try {
      await controller.start();
    } on MobileScannerException catch (e) {
      debugPrint('ScannerService: camera start failed: $e');
    }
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

  /// Controller listener: a start that was in flight when this scanner was
  /// suspended or hidden (stop() was a no-op then) is stopped the moment it
  /// lands.
  void _enforceCameraState() {
    final controller = _controller;
    if (controller == null || !controller.value.isRunning) return;
    if (_suspended) {
      _resumeOnRelease = _visible;
      unawaited(controller.stop());
    } else if (!_visible) {
      unawaited(controller.stop());
    }
  }

  void _disposeController() {
    final controller = _controller;
    _controller = null;
    _resumeOnRelease = false;
    if (controller == null) return;
    controller.removeListener(_enforceCameraState);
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
