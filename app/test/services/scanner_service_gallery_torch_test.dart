import 'package:app/services/camera_session_coordinator.dart';
import 'package:app/services/scanner_service.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../helpers/fake_scanner_controller.dart';

/// Issue #470 (search-scan SS4): the viewfinder's torch and gallery buttons
/// delegate to [ScannerService]; the widget holds no camera logic.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeScannerController controller;
  setUp(() => controller = FakeScannerController());

  ScannerService serviceWith({Future<String?> Function()? pick}) =>
      ScannerService(
        coordinator: CameraSessionCoordinator(),
        controllerFactory: () => controller,
        pickGalleryImage: pick ?? () async => null,
      );

  group('toggleTorch', () {
    test('is a no-op before initialize (no controller)', () async {
      await serviceWith().toggleTorch();
      expect(controller.toggleTorchCalls, 0);
    });

    test('forwards to the controller', () async {
      final service = serviceWith();
      await service.initialize();
      await service.toggleTorch();
      expect(controller.toggleTorchCalls, 1);
    });

    test('swallows controller errors (e.g. not attached yet)', () async {
      controller.toggleTorchError = const MobileScannerException(
        errorCode: MobileScannerErrorCode.controllerUninitialized,
      );
      final service = serviceWith();
      await service.initialize();
      await expectLater(service.toggleTorch(), completes);
      expect(controller.toggleTorchCalls, 1);
    });
  });

  group('scanFromGallery', () {
    test('without a camera session it never opens the picker', () async {
      var picks = 0;
      final service = serviceWith(pick: () async {
        picks++;
        return 'gallery/barcode.jpg';
      });
      expect(await service.scanFromGallery(), isA<GalleryScanCancelled>());
      expect(picks, 0);
    });

    test('a cancelled pick is GalleryScanCancelled', () async {
      final service = serviceWith(pick: () async => null);
      await service.initialize();
      expect(await service.scanFromGallery(), isA<GalleryScanCancelled>());
      expect(controller.analyzedPath, isNull);
    });

    test('reads the barcode from the picked image', () async {
      controller.analyzeResult = const BarcodeCapture(
        barcodes: [Barcode(rawValue: '7290000000015')],
      );
      final service = serviceWith(pick: () async => 'gallery/barcode.jpg');
      await service.initialize();

      final result = await service.scanFromGallery();

      expect(
        result,
        isA<GalleryScanFound>()
            .having((r) => r.barcode, 'barcode', '7290000000015'),
      );
      expect(controller.analyzedPath, 'gallery/barcode.jpg');
    });

    test('an image without a barcode is GalleryScanNoBarcode', () async {
      final service = serviceWith(pick: () async => 'gallery/barcode.jpg');
      await service.initialize();
      expect(await service.scanFromGallery(), isA<GalleryScanNoBarcode>());
    });

    test('an unsupported analysis is GalleryScanNoBarcode, not a crash',
        () async {
      controller.analyzeError = UnsupportedError('no image analysis');
      final service = serviceWith(pick: () async => 'gallery/barcode.jpg');
      await service.initialize();
      expect(await service.scanFromGallery(), isA<GalleryScanNoBarcode>());
    });

    test('a picker PlatformException is GalleryScanFailed, not a crash',
        () async {
      final service = serviceWith(
        pick: () async =>
            throw PlatformException(code: 'photo_access_denied'),
      );
      await service.initialize();
      expect(await service.scanFromGallery(), isA<GalleryScanFailed>());
      expect(controller.analyzedPath, isNull);
    });

    test('a failed barcode analysis is GalleryScanNoBarcode, not a crash',
        () async {
      controller.analyzeError = const MobileScannerBarcodeException('x');
      final service = serviceWith(pick: () async => 'gallery/barcode.jpg');
      await service.initialize();
      expect(await service.scanFromGallery(), isA<GalleryScanNoBarcode>());
      expect(controller.analyzedPath, 'gallery/barcode.jpg');
    });
  });
}
