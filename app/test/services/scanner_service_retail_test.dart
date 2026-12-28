import 'package:app/services/camera_session_coordinator.dart';
import 'package:app/services/scanner_service.dart';
import 'package:app/utils/gtin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../helpers/fake_scanner_controller.dart';

/// Issue #679: the scanner reads only retail product barcodes and hands on
/// the canonical form of the first valid one.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const qr = Barcode(
    rawValue: 'https://example.com/promo?id=1',
    format: BarcodeFormat.qrCode,
  );

  String? read(List<Barcode> barcodes) =>
      ScannerService.retailBarcodeOf(BarcodeCapture(barcodes: barcodes));

  group('retailBarcodeOf', () {
    test('returns the canonical form of a valid EAN-13', () {
      expect(read(const [Barcode(rawValue: '7290000066318')]), '7290000066318');
    });

    test('a QR code is ignored', () {
      expect(read(const [qr]), isNull);
    });

    test('a wrong check digit or length is ignored', () {
      expect(read(const [Barcode(rawValue: '7290000066319')]), isNull);
      expect(read(const [Barcode(rawValue: '123')]), isNull);
      expect(read(const [Barcode()]), isNull);
    });

    test('the first valid barcode of the capture wins', () {
      expect(
        read(const [
          qr,
          Barcode(rawValue: '7290000066319'),
          Barcode(rawValue: '96385074'),
          Barcode(rawValue: '7290000066318'),
        ]),
        '96385074',
      );
    });

    test('a UPC-A is returned in its 13-digit form', () {
      expect(
        read(const [
          Barcode(rawValue: '042100005264', format: BarcodeFormat.upcA),
        ]),
        '0042100005264',
      );
    });

    test('an 8-digit UPC-E is expanded to its UPC-A', () {
      expect(
        read(const [
          Barcode(rawValue: '04252614', format: BarcodeFormat.upcE),
        ]),
        '0042100005264',
      );
      expect(
        read(const [
          Barcode(rawValue: '04252614', format: BarcodeFormat.ean8),
        ]),
        isNull,
      );
    });

    test('an in-store code is still a valid barcode', () {
      expect(read(const [Barcode(rawValue: '2900000123458')]), '2900000123458');
    });

    test('an 8-digit store code read as EAN-8 stays 8 digits and is '
        'in-store; a UPC-E is not (#700)', () {
      final store = read(const [
        Barcode(rawValue: '20000004', format: BarcodeFormat.ean8),
      ]);
      expect(store, '20000004');
      expect(Gtin.isInStore(store!), isTrue);

      final upcE = read(const [
        Barcode(rawValue: '04252614', format: BarcodeFormat.upcE),
      ]);
      expect(upcE, '0042100005264');
      expect(Gtin.isInStore(upcE!), isFalse);
      expect(Gtin.problemForAdding(upcE), isNull);
    });

    test('a zero-padded RCN-8 read as EAN-13 is its 8 digits and in-store '
        '(#732)', () {
      final store = read(const [
        Barcode(rawValue: '0000020000004', format: BarcodeFormat.ean13),
      ]);
      expect(store, '20000004');
      expect(Gtin.isInStore(store!), isTrue);
    });
  });

  test('the camera reads only retail product formats', () {
    expect(
      ScannerService.retailFormats,
      const [
        BarcodeFormat.ean13,
        BarcodeFormat.ean8,
        BarcodeFormat.upcA,
        BarcodeFormat.upcE,
      ],
    );
    // Never started, so never disposed.
    expect(
      ScannerService.defaultControllerFactory().formats,
      ScannerService.retailFormats,
    );
  });

  group('scanFromGallery', () {
    late FakeScannerController controller;
    setUp(() => controller = FakeScannerController());

    ScannerService serviceWith() => ScannerService(
          coordinator: CameraSessionCoordinator(),
          controllerFactory: () => controller,
          pickGalleryImage: () async => 'gallery/barcode.jpg',
        );

    test(
        'a gallery image is analysed for retail formats only and yields the '
        'first valid code', () async {
      controller.analyzeResult = const BarcodeCapture(
        barcodes: [qr, Barcode(rawValue: '042100005264')],
      );
      final service = serviceWith();
      await service.initialize();

      final result = await service.scanFromGallery();

      expect(
        result,
        isA<GalleryScanFound>()
            .having((r) => r.barcode, 'barcode', '0042100005264'),
      );
      expect(controller.analyzedFormats, ScannerService.retailFormats);
    });

    test('a gallery image with only a QR code is GalleryScanNoBarcode',
        () async {
      controller.analyzeResult = const BarcodeCapture(barcodes: [qr]);
      final service = serviceWith();
      await service.initialize();

      expect(await service.scanFromGallery(), isA<GalleryScanNoBarcode>());
    });
  });
}
