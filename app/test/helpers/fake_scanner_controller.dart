import 'package:mobile_scanner/mobile_scanner.dart';

/// [MobileScannerController] double for tests: tracks start/stop/dispose and
/// flips [value] like the real controller, but never talks to the camera
/// platform channel (the inherited dispose is a native no-op because no
/// texture was ever created).
class FakeScannerController extends MobileScannerController {
  FakeScannerController() : super(autoStart: false);

  int startCalls = 0;
  int stopCalls = 0;
  bool disposed = false;

  /// Simulates a start that is still waiting on the platform
  /// (`MobileScanner` autoStart in flight).
  void beginStart() => value = value.copyWith(isStarting: true);

  /// Simulates the platform finishing a start.
  void completeStart() => value = value.copyWith(
        isInitialized: true,
        isStarting: false,
        isRunning: true,
      );

  @override
  Future<void> start({
    CameraFacing? cameraDirection,
    CameraLensType? cameraLensType,
  }) async {
    startCalls++;
    completeStart();
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    // Mirrors the real controller: stopping a non-running camera is a no-op.
    if (!value.isRunning) return;
    value = value.copyWith(isRunning: false);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await super.dispose();
  }
}
