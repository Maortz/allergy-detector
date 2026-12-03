// Screen-level regression for #420: the Scan tab's camera must be live again
// after Add Product is pushed on top of it and popped.
//
// Never pumpAndSettle here — SearchScanScreen's laser AnimationController
// repeats forever (CLAUDE.md).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/search_scan_screen.dart';
import 'package:app/services/camera_session_coordinator.dart';
import 'package:app/services/scanner_service.dart';
import '../../helpers/fake_scanner_controller.dart';
import '../../helpers/test_fixtures.dart';

Widget _noOpMobileScannerBuilder(
  MobileScannerController controller,
  Widget Function(BuildContext, MobileScannerException) errorBuilder,
) =>
    const SizedBox.shrink();

/// Real ScannerService wiring, but no OS permission backend.
class _TestScannerService extends ScannerService {
  _TestScannerService({super.coordinator, super.controllerFactory});

  @override
  Future<bool> isCameraPermissionPermanentlyDenied() async => false;
}

void main() {
  late CameraSessionCoordinator coordinator;
  late FakeScannerController scanController;
  late GlobalKey<NavigatorState> navigatorKey;

  setUp(() {
    coordinator = CameraSessionCoordinator();
    scanController = FakeScannerController();
    navigatorKey = GlobalKey<NavigatorState>();
  });

  Future<void> pumpScanTab(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigatorKey,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      home: Scaffold(
        body: SearchScanScreen(
          userProfile: TestFixtures.sampleProfile,
          allergens: TestFixtures.sampleAllergens,
          currentNavIndex: 1,
          onNavIndexChanged: (_) {},
          scannerService: _TestScannerService(
            coordinator: coordinator,
            controllerFactory: () => scanController,
          ),
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    ));
    // The no-op builder never mounts MobileScanner, so simulate its autoStart.
    await scanController.start();
  }

  Future<void> pushAddProduct(
    WidgetTester tester,
    MobileScannerController Function() controllerFactory,
  ) async {
    navigatorKey.currentState!.push(MaterialPageRoute<void>(
      builder: (_) => AddProductWizard(
        allergens: TestFixtures.sampleAllergens,
        scannerService: _TestScannerService(
          coordinator: coordinator,
          controllerFactory: controllerFactory,
        ),
        mobileScannerBuilder: _noOpMobileScannerBuilder,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('Scan tab camera is live again after returning from Add Product '
      '(#420)', (tester) async {
    await pumpScanTab(tester);
    expect(scanController.value.isRunning, isTrue);

    final addController = FakeScannerController();
    await pushAddProduct(tester, () => addController);
    expect(scanController.value.isRunning, isFalse,
        reason: 'Scan tab must release the camera while Add Product owns it');
    await addController.start(); // Add Product's MobileScanner autoStart

    navigatorKey.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    expect(addController.disposed, isTrue);
    expect(scanController.value.isRunning, isTrue,
        reason: 'Scan tab must restart its camera once Add Product is gone');
    expect(scanController.startCalls, 2);
  });

  testWidgets('retrying camera permission in Add Product does not hand the '
      'camera back to the Scan tab', (tester) async {
    await pumpScanTab(tester);
    await pushAddProduct(tester, FakeScannerController.new);
    expect(scanController.startCalls, 1);

    final state = tester.state<AddProductWizardState>(
      find.byType(AddProductWizard),
    );
    state.onScannerError(
      const MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('נסה שוב'), findsOneWidget);

    await tester.ensureVisible(find.text('נסה שוב'));
    await tester.tap(find.text('נסה שוב'));
    await tester.pump();

    expect(find.text('גישה למצלמה נדחתה'), findsNothing);
    expect(scanController.startCalls, 1,
        reason: 'retry must swap the controller without releasing the camera');
    expect(scanController.value.isRunning, isFalse);
  });
}
