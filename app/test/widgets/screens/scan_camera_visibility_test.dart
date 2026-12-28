// Issue #681: the Scan tab holds the camera only while it is the visible
// screen. Never pumpAndSettle here: the Scan laser repeats forever (CLAUDE.md).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/models/product.dart';
import 'package:app/screens/search_scan_screen.dart';
import 'package:app/services/camera_session_coordinator.dart';
import 'package:app/services/product_service.dart';
import 'package:app/services/scanner_service.dart';
import '../../helpers/fake_scanner_controller.dart';
import '../../helpers/test_fixtures.dart';

Widget _noOpMobileScannerBuilder(
  MobileScannerController controller,
  Widget Function(BuildContext, MobileScannerException) errorBuilder,
) =>
    const SizedBox.shrink();

/// Real ScannerService wiring, without an OS permission backend.
class _TestScannerService extends ScannerService {
  _TestScannerService({super.coordinator, super.controllerFactory});

  @override
  Future<bool> isCameraPermissionPermanentlyDenied() async => false;
}

/// Counts catalog lookups; every barcode is unknown.
class _CountingProductService extends ProductService {
  _CountingProductService()
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  int calls = 0;

  @override
  Future<Product?> searchProduct(String barcode) async {
    calls++;
    return null;
  }

  @override
  Future<bool> isRemovedBarcode(String barcode) async => false;
}

void main() {
  late CameraSessionCoordinator coordinator;
  late FakeScannerController controller;
  late int controllersMade;
  late ScannerService service;
  late GlobalKey<NavigatorState> navigatorKey;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    coordinator = CameraSessionCoordinator();
    controller = FakeScannerController();
    controllersMade = 0;
    service = _TestScannerService(
      coordinator: coordinator,
      controllerFactory: () {
        controllersMade++;
        return controller;
      },
    );
    navigatorKey = GlobalKey<NavigatorState>();
  });

  /// Pumping it again with another [active] keeps the screen's state, like a
  /// MainContainer tab change.
  Widget host({required bool active, ProductService? productService}) =>
      MaterialApp(
        navigatorKey: navigatorKey,
        home: Scaffold(
          body: SearchScanScreen(
            userProfile: TestFixtures.sampleProfile,
            allergens: TestFixtures.sampleAllergens,
            currentNavIndex: active ? 1 : 0,
            onNavIndexChanged: (_) {},
            isActive: active,
            scannerService: service,
            productService: productService,
            mobileScannerBuilder: _noOpMobileScannerBuilder,
          ),
        ),
      );

  /// Shows the Scan tab and simulates MobileScanner's autoStart, which the
  /// no-op builder never mounts.
  Future<void> showScanTab(WidgetTester tester) async {
    await tester.pumpWidget(host(active: true));
    await controller.start();
  }

  testWidgets('a hidden Scan tab creates no camera, so no permission is asked',
      (tester) async {
    await tester.pumpWidget(host(active: false));

    expect(controllersMade, 0);
    expect(coordinator.owner, isNull);
    expect(controller.startCalls, 0);
    expect(find.byKey(SearchScanScreen.viewfinderPlaceholderKey),
        findsOneWidget);
  });

  testWidgets('opening the Scan tab creates the camera', (tester) async {
    await tester.pumpWidget(host(active: false));
    await tester.pumpWidget(host(active: true));

    expect(controllersMade, 1);
    expect(coordinator.owner, same(service));
    expect(find.byKey(SearchScanScreen.viewfinderPlaceholderKey), findsNothing);
  });

  testWidgets('leaving the Scan tab stops the camera and coming back starts it',
      (tester) async {
    await showScanTab(tester);
    expect(controller.value.isRunning, isTrue);

    await tester.pumpWidget(host(active: false));
    expect(controller.value.isRunning, isFalse);

    await tester.pumpWidget(host(active: true));
    expect(controller.value.isRunning, isTrue);
    expect(controller.startCalls, 2);
    expect(controllersMade, 1);
  });

  testWidgets(
      'a screen pushed over the Scan tab stops the camera until it is popped',
      (tester) async {
    await showScanTab(tester);

    navigatorKey.currentState!.push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('details')),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.value.isRunning, isFalse);

    navigatorKey.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.value.isRunning, isTrue);
    expect(controller.startCalls, 2);
  });

  testWidgets(
      'returning from the background on another tab does not start the camera',
      (tester) async {
    await showScanTab(tester);
    await tester.pumpWidget(host(active: false));

    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
    }

    expect(controller.value.isRunning, isFalse);
    expect(controller.startCalls, 1);
  });

  testWidgets('a barcode is not handled while the Scan tab is hidden',
      (tester) async {
    final ps = _CountingProductService();
    // A valid GTIN (#679): an invalid one is dropped before the gate.
    const capture =
        BarcodeCapture(barcodes: [Barcode(rawValue: '7290000000688')]);
    await tester.pumpWidget(host(active: false, productService: ps));
    final state =
        tester.state<SearchScanScreenState>(find.byType(SearchScanScreen));

    // Returns at once when gated.
    await state.handleBarcodeScan(capture);
    await tester.pump();
    expect(ps.calls, 0);

    // Positive control: the gate, not the fake, dropped the first one.
    await tester.pumpWidget(host(active: true, productService: ps));
    unawaited(state.handleBarcodeScan(capture));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(ps.calls, 1);
  });

  testWidgets(
      'a denied camera is not started again when the Scan tab is shown again',
      (tester) async {
    await tester.pumpWidget(host(active: true));
    final state =
        tester.state<SearchScanScreenState>(find.byType(SearchScanScreen));

    // A failed first start.
    controller.value = controller.value.copyWith(
      isInitialized: true,
      error: const MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      ),
    );
    state.onScannerError(const MobileScannerException(
      errorCode: MobileScannerErrorCode.permissionDenied,
    ));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('גישה למצלמה נדחתה'), findsOneWidget);

    await tester.pumpWidget(host(active: false));
    await tester.pumpWidget(host(active: true));
    await tester.pump();

    expect(controller.startCalls, 0);
    expect(find.text('גישה למצלמה נדחתה'), findsOneWidget);
  });

  testWidgets(
      'retry on the denied card starts a fresh camera that is not stopped, '
      'even when its autoStart lands before the next frame', (tester) async {
    // restart() disposes the old controller, so each one must be new.
    final controllers = <FakeScannerController>[];
    service = _TestScannerService(
      coordinator: coordinator,
      controllerFactory: () {
        final made = FakeScannerController();
        controllers.add(made);
        return made;
      },
    );
    await tester.pumpWidget(host(active: true));
    final state =
        tester.state<SearchScanScreenState>(find.byType(SearchScanScreen));

    state.onScannerError(const MobileScannerException(
      errorCode: MobileScannerErrorCode.permissionDenied,
    ));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('גישה למצלמה נדחתה'), findsOneWidget);

    await tester.tap(find.text('נסה שוב'));
    // The fresh controller's autoStart wins the race against the post-frame
    // visibility sync.
    final fresh = controllers.last;
    expect(controllers, hasLength(2));
    await fresh.start();
    await tester.pump();
    await tester.pump();

    expect(find.text('גישה למצלמה נדחתה'), findsNothing);
    expect(fresh.stopCalls, 0);
    expect(fresh.startCalls, 1);
    expect(fresh.value.isRunning, isTrue);
  });
}
