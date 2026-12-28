import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/core/app_services.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/screens/help_tips_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/scan_instructions_screen.dart';
import 'package:app/screens/search_scan_screen.dart';
import 'package:app/screens/search_screen.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/models/recent_scan.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/services/barcode_lookup.dart';
import 'package:app/services/camera_session_coordinator.dart';
import 'package:app/services/product_service.dart';
import 'package:app/services/scan_history_service.dart';
import 'package:app/services/search_cache.dart';
import 'package:app/services/scanner_service.dart';
import 'package:app/theme/app_colors.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/utils/gtin.dart';
import 'package:app/widgets/barcode_not_found_sheet.dart';
import 'package:app/widgets/search_input.dart';
import '../../helpers/fake_scanner_controller.dart';
import '../../helpers/test_fixtures.dart';

/// Test double resolving a scripted barcode → product (or null) without a real
/// Supabase backend. Mirrors the [ProductService] fake used in
/// add_product_submit_test.dart.
class _FakeProductService extends ProductService {
  _FakeProductService({this.product, this.error, this.pending})
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  /// Mutable so a test can change what the server returns between scans
  /// (#678).
  Product? product;

  /// When non-null, [searchProduct] throws it (a failed lookup, #643).
  final Object? error;

  /// When non-null, [searchProduct] waits on it (a slow server, #678).
  final Completer<Product?>? pending;
  String? lastBarcode;
  int calls = 0;

  /// What [isRemovedBarcode] answers (#713).
  bool removed = false;

  /// When non-null, [isRemovedBarcode] throws it (#713).
  Object? removedError;
  final List<String> removedChecks = [];

  @override
  Future<bool> isRemovedBarcode(String barcode) async {
    removedChecks.add(barcode);
    final error = removedError;
    if (error != null) throw error;
    return removed;
  }

  @override
  Future<Product?> searchProduct(String barcode) async {
    calls++;
    lastBarcode = barcode;
    final pending = this.pending;
    if (pending != null) return pending.future;
    final error = this.error;
    if (error != null) throw error;
    return product;
  }

  /// The search overlay must not reach the network (#701).
  @override
  Future<List<Product>> searchProducts(
    String query, {
    int page = 0,
    int limit = 20,
  }) async =>
      <Product>[];
}

// A no-op [MobileScanner] replacement for tests: renders an empty box and
// never starts camera hardware.  The builder ignores both parameters; tests
// drive the denial path by calling `state.onScannerError()` directly.
Widget _noOpMobileScannerBuilder(
  MobileScannerController controller,
  Widget Function(BuildContext, MobileScannerException) errorBuilder,
) =>
    const SizedBox.shrink();

/// Test double that reports a scripted permanent-denial status and records
/// whether the settings deep-link was invoked — without a real OS permission
/// backend. [initialize]/[dispose] are inherited no-ops on non-web hosts; the
/// widget never mounts a real [MobileScanner] thanks to the no-op builder.
class _FakeScannerService extends ScannerService {
  _FakeScannerService({required this.permanentlyDenied});

  final bool permanentlyDenied;
  bool openSettingsCalled = false;

  @override
  Future<bool> isCameraPermissionPermanentlyDenied() async => permanentlyDenied;

  @override
  Future<bool> openSettings() async {
    openSettingsCalled = true;
    return true;
  }
}

void main() {
  group('SearchScanScreen Widget Tests', () {
    late UserProfile testProfile;
    late List<Allergen> testAllergens;

    setUp(() {
      testProfile = TestFixtures.sampleProfile;
      testAllergens = TestFixtures.sampleAllergens;
    });

    Widget createWidgetUnderTest({
      int navIndex = 0,
      ValueChanged<int>? onNavIndexChanged,
      List<RecentScan>? recentScans,
      ScannerService? scannerService,
      ProductService? productService,
      ThemeData? theme,
      AppServices? services,
      Future<void> Function(String barcode)? onAddProduct,
    }) {
      final app = MaterialApp(
        theme: theme,
        home: Scaffold(
          body: SearchScanScreen(
            userProfile: testProfile,
            allergens: testAllergens,
            currentNavIndex: navIndex,
            onNavIndexChanged: onNavIndexChanged ?? (_) {},
            mobileScannerBuilder: _noOpMobileScannerBuilder,
            recentScans: recentScans,
            scannerService: scannerService,
            productService: productService,
            onAddProduct: onAddProduct,
          ),
        ),
      );
      // E2EAppServices has no camera (controller == null → placeholder) and
      // freezes the laser.
      return services == null
          ? app
          : AppServicesScope(services: services, child: app);
    }

    // Sheet open/close animation; never pumpAndSettle here (laser).
    Future<void> pumpSheet(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('displays search input with Hebrew hint', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text(SearchInput.productSearchHint), findsOneWidget);
    });

    testWidgets('shows the full-bleed viewfinder without a heading (SS5)',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.byKey(SearchScanScreen.viewfinderKey), findsOneWidget);
      expect(find.text('סריקת ברקוד'), findsNothing);
      // A live controller exists, so the camera-off placeholder is not drawn.
      expect(
        find.byKey(SearchScanScreen.viewfinderPlaceholderKey),
        findsNothing,
      );
    });

    testWidgets('displays recent scans section with Hebrew text',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest(recentScans: const [
        RecentScan(
          name: 'חלב שולו 5%',
          brand: 'שולו',
          time: 'לפני שעה',
          status: AllergenStatus.safe,
        ),
      ]));

      expect(find.text('נסרק לאחרונה'), findsOneWidget);
      expect(find.text('חלב שולו 5%'), findsOneWidget);
      expect(find.text('שולו'), findsOneWidget);
    });

    testWidgets('renders empty-state (no mock) when recentScans is null (#322)',
        (tester) async {
      // The hardcoded `_sampleRecentScans` debug fallback is gone — a null
      // (still-loading) list must render the §7.4 empty-state, not mock rows,
      // even in debug builds.
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text('נסרק לאחרונה'), findsOneWidget);
      expect(find.text('אין סריקות אחרונות'), findsOneWidget);
      expect(find.text('חלב שולו 5%'), findsNothing);
      expect(find.text('לחם מחמצת'), findsNothing);
    });

    testWidgets('draws recent-scans empty state when list is empty (spec §7.4)',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest(recentScans: const []));

      // Section heading still renders — the section is NOT hidden (spec §7.4).
      expect(find.text('נסרק לאחרונה'), findsOneWidget);

      // The drawn empty-state (Stitch bc36d27a) appears instead of sample rows.
      expect(find.text('אין סריקות אחרונות'), findsOneWidget);
      expect(find.text('מוצרים שתסרוק יופיעו כאן.'), findsOneWidget);
      expect(find.text('חלב שולו 5%'), findsNothing);
      expect(find.text('לחם מחמצת'), findsNothing);

      // Surrounding sections still render.
      expect(find.byKey(SearchScanScreen.viewfinderKey), findsOneWidget);
      expect(find.text('טיפ בטיחות'), findsOneWidget);
    });

    testWidgets('displays safety tip section with Hebrew text', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text('טיפ בטיחות'), findsOneWidget);
    });

    testWidgets('search input is read-only (taps open the search screen)',
        (tester) async {
      // #135 made the inline SearchInput read-only: tapping it pushes the
      // dedicated SearchScreenContent rather than accepting typed text here.
      await tester.pumpWidget(createWidgetUnderTest());

      final searchField = find.byType(TextField);
      expect(searchField, findsOneWidget);

      final textField = tester.widget<TextField>(searchField);
      expect(textField.readOnly, isTrue);
      // A read-only field has a tap handler that drives navigation.
      expect(textField.onTap, isNotNull);

      // Confirm it does not capture typed text inline anymore.
      await tester.enterText(searchField, 'חלב');
      await tester.pump();
      expect(find.text('חלב'), findsNothing);
    });

    // -------------------------------------------------------------------
    // Viewfinder layout (issue #470: items 1-2, SS5)
    // -------------------------------------------------------------------

    group('viewfinder layout (#470)', () {
      testWidgets('camera-off placeholder fills and paints the viewfinder',
          (tester) async {
        await tester.pumpWidget(
          createWidgetUnderTest(services: E2EAppServices()),
        );

        final viewfinder = find.byKey(SearchScanScreen.viewfinderKey);
        final placeholder =
            find.byKey(SearchScanScreen.viewfinderPlaceholderKey);
        expect(placeholder, findsOneWidget);
        // Before #470 the placeholder was a childless ColoredBox in a loose
        // Stack: it laid out at 0x0 and never painted.
        expect(tester.getSize(placeholder).isEmpty, isFalse);
        expect(tester.getSize(placeholder), tester.getSize(viewfinder));
      });

      testWidgets('placeholder is the dark camera surface in the dark theme',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest(
          services: E2EAppServices(),
          theme: buildDarkAppTheme(),
        ));

        final box = tester.widget<ColoredBox>(
          find.byKey(SearchScanScreen.viewfinderPlaceholderKey),
        );
        expect(box.color, AppColorsExt.dark().cameraSurfaceUnavailable);
      });

      testWidgets('phone: full-bleed 320 dp viewfinder, no heading (SS5)',
          (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          createWidgetUnderTest(services: E2EAppServices()),
        );

        expect(
          tester.getSize(find.byKey(SearchScanScreen.viewfinderKey)),
          const Size(390, SearchScanScreen.viewfinderHeight),
        );
        expect(find.text('סריקת ברקוד'), findsNothing);
      });

      testWidgets(
          'wide: viewfinder stays 320 dp and the sections below stay in view',
          (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(createWidgetUnderTest(
          services: E2EAppServices(),
          recentScans: const [],
        ));

        expect(tester.takeException(), isNull);
        final size =
            tester.getSize(find.byKey(SearchScanScreen.viewfinderKey));
        expect(size.height, SearchScanScreen.viewfinderHeight);
        expect(size.width, 1024);
        // Before #470 the 1:1 viewfinder was ~990 dp tall here and pushed
        // the recently-scanned section below the 768 dp fold.
        expect(
          tester.getBottomLeft(find.text('נסרק לאחרונה')).dy,
          lessThan(768),
        );
        expect(
          tester.getBottomLeft(find.text('אין סריקות אחרונות')).dy,
          lessThan(768),
        );
      });
    });

    // -------------------------------------------------------------------
    // Viewfinder controls (issue #470: SS3 pill, SS4 gallery + torch)
    // -------------------------------------------------------------------

    group('viewfinder controls (SS3/SS4)', () {
      setUp(() => SharedPreferences.setMockInitialValues({}));

      late FakeScannerController controller;

      ScannerService controlsService({Future<String?> Function()? pick}) {
        controller = FakeScannerController();
        return ScannerService(
          coordinator: CameraSessionCoordinator(),
          controllerFactory: () => controller,
          pickGalleryImage: pick ?? () async => 'gallery/barcode.jpg',
        );
      }

      testWidgets('instruction pill sits inside the viewfinder (SS3)',
          (tester) async {
        await tester.pumpWidget(
          createWidgetUnderTest(scannerService: controlsService()),
        );

        final pill = find.text('יש ליישר את הברקוד בתוך המסגרת');
        expect(
          find.descendant(
            of: find.byKey(SearchScanScreen.viewfinderKey),
            matching: pill,
          ),
          findsOneWidget,
        );
        expect(find.text('הצמד את הברקוד למצלמה'), findsNothing);
      });

      testWidgets('pill also shows over the camera-off placeholder',
          (tester) async {
        await tester.pumpWidget(
          createWidgetUnderTest(services: E2EAppServices()),
        );

        expect(find.text('יש ליישר את הברקוד בתוך המסגרת'), findsOneWidget);
      });

      testWidgets('torch button toggles the torch and flips its icon (SS4)',
          (tester) async {
        await tester.pumpWidget(
          createWidgetUnderTest(scannerService: controlsService()),
        );

        await tester.tap(find.byTooltip('הדלקת פנס'));
        await tester.pump();
        expect(controller.toggleTorchCalls, 1);

        // The platform reports the torch on → the button offers "off".
        controller.value =
            controller.value.copyWith(torchState: TorchState.on);
        await tester.pump();
        expect(find.byTooltip('כיבוי פנס'), findsOneWidget);
        expect(find.byIcon(Icons.flash_off), findsOneWidget);
      });

      testWidgets('a gallery barcode runs the scan lookup (SS4)',
          (tester) async {
        final productService = _FakeProductService(product: null);
        await tester.pumpWidget(createWidgetUnderTest(
          scannerService: controlsService(),
          productService: productService,
        ));
        controller.analyzeResult = const BarcodeCapture(
          barcodes: [Barcode(rawValue: '7290000000015')],
        );

        await tester.tap(find.byTooltip('סריקה מתמונה'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(controller.analyzedPath, 'gallery/barcode.jpg');
        expect(productService.lastBarcode, '7290000000015');
        expect(find.byType(BarcodeNotFoundSheet), findsOneWidget);
        expect(find.text('7290000000015'), findsOneWidget);
      });

      testWidgets('a gallery image without a barcode shows a toast (SS4)',
          (tester) async {
        await tester.pumpWidget(
          createWidgetUnderTest(scannerService: controlsService()),
        );

        await tester.tap(find.byTooltip('סריקה מתמונה'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('לא נמצא ברקוד בתמונה'), findsOneWidget);
      });

      testWidgets('a failed gallery picker shows a toast (SS4)',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest(
          scannerService: controlsService(
            pick: () async =>
                throw PlatformException(code: 'photo_access_denied'),
          ),
        ));

        await tester.tap(find.byTooltip('סריקה מתמונה'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('לא ניתן לפתוח את הגלריה'), findsOneWidget);
        expect(controller.analyzedPath, isNull);
      });

      testWidgets('a cancelled gallery pick shows no toast (SS4)',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest(
          scannerService: controlsService(pick: () async => null),
        ));

        await tester.tap(find.byTooltip('סריקה מתמונה'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(SnackBar), findsNothing);
      });
    });

    // -------------------------------------------------------------------
    // Info cards (issue #470: SS7, spec §7.3/§7.5)
    // -------------------------------------------------------------------

    group('info cards (SS7)', () {
      testWidgets('safety-tip and quick-scan cards sit side by side',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest());

        expect(find.text('טיפ בטיחות'), findsOneWidget);
        expect(find.text('סריקה מהירה'), findsOneWidget);
        expect(find.text('החזק את הטלפון במרחק 15 ס״מ'), findsOneWidget);
        // One row; under RTL the safety tip is the right-hand card.
        final tip = tester.getTopRight(find.text('טיפ בטיחות'));
        final quick = tester.getTopRight(find.text('סריקה מהירה'));
        expect(tip.dy, quick.dy);
        expect(tip.dx, greaterThan(quick.dx));
      });

      testWidgets('safety-tip card opens HelpTipsScreen (§7.3)',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest());

        await tester.ensureVisible(find.text('טיפ בטיחות'));
        await tester.pump();
        await tester.tap(find.text('טיפ בטיחות'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(HelpTipsScreen), findsOneWidget);
      });

      testWidgets('quick-scan card opens ScanInstructionsScreen (§7.3)',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest());

        await tester.ensureVisible(find.text('סריקה מהירה'));
        await tester.pump();
        await tester.tap(find.text('סריקה מהירה'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(ScanInstructionsScreen), findsOneWidget);
      });
    });

    // -------------------------------------------------------------------
    // Camera-permission-denied path (issue #52)
    // -------------------------------------------------------------------

    testWidgets(
        'onScannerError with permissionDenied replaces viewfinder with '
        'permission-denied UI', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      // Verify normal scanner section is visible before the error.
      expect(find.byKey(SearchScanScreen.viewfinderKey), findsOneWidget);
      expect(find.text('גישה למצלמה נדחתה'), findsNothing);

      // Simulate the real denial path: obtain the state and call
      // onScannerError exactly as MobileScanner.errorBuilder would in prod.
      final state = tester.state<SearchScanScreenState>(
        find.byType(SearchScanScreen),
      );
      state.onScannerError(
        const MobileScannerException(
          errorCode: MobileScannerErrorCode.permissionDenied,
        ),
      );
      // Two pumps: the setState is deferred to a post-frame callback (mirrors
      // production, where errorBuilder runs during MobileScanner's build).
      await tester.pump();
      await tester.pump();

      // The scanner section must now show the permission-denied widget.
      expect(find.text('גישה למצלמה נדחתה'), findsOneWidget);
      expect(find.text('כדי לסרוק ברקודים יש לאפשר גישה למצלמה בהגדרות המכשיר.'),
          findsOneWidget);
      // #701: the barcode can still be typed in the search field.
      expect(find.text(SearchScanScreen.typeBarcodeHint), findsOneWidget);
      // Normal scanner heading is gone.
      expect(find.byKey(SearchScanScreen.viewfinderKey), findsNothing);
    });

    testWidgets('onScannerError with non-permission error keeps the viewfinder',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      final state = tester.state<SearchScanScreenState>(
        find.byType(SearchScanScreen),
      );
      state.onScannerError(
        const MobileScannerException(
          errorCode: MobileScannerErrorCode.genericError,
        ),
      );
      await tester.pump();
      await tester.pump();

      // Generic errors do not switch to the permission-denied screen.
      // The rendered UI is the ground truth (no internal-state read needed).
      expect(find.text('גישה למצלמה נדחתה'), findsNothing);
      expect(find.byKey(SearchScanScreen.viewfinderKey), findsOneWidget);
    });

    testWidgets('onScannerError is idempotent — calling twice stays denied',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      final state = tester.state<SearchScanScreenState>(
        find.byType(SearchScanScreen),
      );
      const err = MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      );

      state.onScannerError(err);
      await tester.pump();
      await tester.pump();
      expect(find.text('גישה למצלמה נדחתה'), findsOneWidget);

      // Second call must not throw or double-setState.
      state.onScannerError(err);
      await tester.pump();
      await tester.pump();
      expect(find.text('גישה למצלמה נדחתה'), findsOneWidget);
    });

    testWidgets('retry button clears the denied state and restores viewfinder',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      final state = tester.state<SearchScanScreenState>(
        find.byType(SearchScanScreen),
      );
      state.onScannerError(
        const MobileScannerException(
          errorCode: MobileScannerErrorCode.permissionDenied,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('גישה למצלמה נדחתה'), findsOneWidget);

      // Tapping "נסה שוב" re-initialises the scanner and clears the denied UI.
      await tester.tap(find.text('נסה שוב'));
      await tester.pump();

      expect(find.text('גישה למצלמה נדחתה'), findsNothing);
      expect(find.byKey(SearchScanScreen.viewfinderKey), findsOneWidget);
    });

    // -------------------------------------------------------------------
    // Permanent-denial deep-link to system settings (issue #48)
    // -------------------------------------------------------------------

    testWidgets(
        'permanent denial swaps retry CTA for an "open settings" deep-link',
        (tester) async {
      final fake = _FakeScannerService(permanentlyDenied: true);
      await tester.pumpWidget(createWidgetUnderTest(scannerService: fake));

      final state = tester.state<SearchScanScreenState>(
        find.byType(SearchScanScreen),
      );
      state.onScannerError(
        const MobileScannerException(
          errorCode: MobileScannerErrorCode.permissionDenied,
        ),
      );
      // Pumps: deferred setState (denied UI) + the async permanent-denial
      // resolution that upgrades the CTA.
      await tester.pump();
      await tester.pump();
      await tester.pump();

      // Permanent denial → "open settings", NOT the plain retry.
      expect(find.text('פתח הגדרות'), findsOneWidget);
      expect(find.text('נסה שוב'), findsNothing);

      await tester.tap(find.text('פתח הגדרות'));
      await tester.pump();

      expect(fake.openSettingsCalled, isTrue);
      // Deep-linking out does not dismiss the denied UI.
      expect(find.text('גישה למצלמה נדחתה'), findsOneWidget);
    });

    testWidgets('non-permanent denial keeps the plain retry CTA',
        (tester) async {
      final fake = _FakeScannerService(permanentlyDenied: false);
      await tester.pumpWidget(createWidgetUnderTest(scannerService: fake));

      final state = tester.state<SearchScanScreenState>(
        find.byType(SearchScanScreen),
      );
      state.onScannerError(
        const MobileScannerException(
          errorCode: MobileScannerErrorCode.permissionDenied,
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();

      // Recoverable denial → retry stays; no settings deep-link.
      expect(find.text('נסה שוב'), findsOneWidget);
      expect(find.text('פתח הגדרות'), findsNothing);
      expect(fake.openSettingsCalled, isFalse);
    });

    // -------------------------------------------------------------------
    // Barcode-scan → scan-history recording (issue #134)
    // -------------------------------------------------------------------

    group('barcode scan records history', () {
      setUp(() => SharedPreferences.setMockInitialValues({}));

      testWidgets('a successful barcode scan records a history entry',
          (tester) async {
        final product = TestFixtures.sampleProduct;
        final productService = _FakeProductService(product: product);
        // The fixture product's own barcode is not a valid GTIN (#679); the
        // fake returns the product for any lookup.
        const scanned = '7290123456782';

        await tester.pumpWidget(
          createWidgetUnderTest(productService: productService),
        );

        // History starts empty.
        expect(await ScanHistoryService.recentScans(), isEmpty);

        final state = tester.state<SearchScanScreenState>(
          find.byType(SearchScanScreen),
        );
        // Fire-and-forget: handleBarcodeScan's future only completes once the
        // pushed ProductDetailsScreen is popped, so we drive frames instead of
        // awaiting it. NB: never pumpAndSettle here — the laser
        // AnimationController repeats forever and would time out (see CLAUDE.md).
        unawaited(
          state.handleBarcodeScan(
            const BarcodeCapture(
              barcodes: [Barcode(rawValue: scanned)],
            ),
          ),
        );
        // Let searchProduct resolve, the navigation run, and the (un-awaited)
        // ScanHistoryService.record write flush to mock SharedPreferences.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // The scanned product is now recorded in history, computed against the
        // active profile (mirrors the search → details path).
        final history = await ScanHistoryService.recentScans();
        expect(history, hasLength(1));
        expect(history.single.productId, product.id);
        expect(history.single.statusFor(testProfile), testProfile.statusFor(product));
        expect(productService.lastBarcode, scanned);
      });

      testWidgets('a barcode that resolves to no product records nothing',
          (tester) async {
        final productService = _FakeProductService(product: null);

        await tester.pumpWidget(
          createWidgetUnderTest(productService: productService),
        );

        final state = tester.state<SearchScanScreenState>(
          find.byType(SearchScanScreen),
        );
        // The future waits for the not-found sheet, so drive frames instead.
        unawaited(state.handleBarcodeScan(
          const BarcodeCapture(
            barcodes: [Barcode(rawValue: '7290000000091')],
          ),
        ));
        await pumpSheet(tester);

        // Not found opens the #643 sheet and records nothing.
        expect(find.byType(BarcodeNotFoundSheet), findsOneWidget);
        expect(await ScanHistoryService.recentScans(), isEmpty);
      });
    });

    group('barcode not found (#643)', () {
      setUp(() => SharedPreferences.setMockInitialValues({}));

      const unknown = '7290000000091';
      BarcodeCapture capture(String code) =>
          BarcodeCapture(barcodes: [Barcode(rawValue: code)]);
      // skipOffstage: a pushed wizard route leaves the Scan screen offstage.
      SearchScanScreenState stateOf(WidgetTester tester) =>
          tester.state<SearchScanScreenState>(
            find.byType(SearchScanScreen, skipOffstage: false),
          );

      testWidgets('not found shows the sheet with the barcode, not a SnackBar',
          (tester) async {
        final service = _FakeProductService();
        await tester.pumpWidget(createWidgetUnderTest(
          productService: service,
          onAddProduct: (_) async {},
        ));

        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);

        expect(find.byType(BarcodeNotFoundSheet), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.title), findsOneWidget);
        expect(find.text(unknown), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.scanAgainLabel), findsOneWidget);
        expect(service.removedChecks, [unknown]);
        expect(find.byType(SnackBar), findsNothing);
      });

      testWidgets(
          'a QR code or a mistyped number is ignored: no lookup, no sheet '
          '(#679)', (tester) async {
        final service = _FakeProductService();
        await tester.pumpWidget(createWidgetUnderTest(
          productService: service,
          onAddProduct: (_) async {},
        ));

        await stateOf(tester)
            .handleBarcodeScan(capture('https://example.com/promo?id=1'));
        await stateOf(tester).handleBarcodeScan(capture('7290000066319'));
        await pumpSheet(tester);

        expect(service.calls, 0);
        expect(find.byType(BarcodeNotFoundSheet), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
      });

      testWidgets('a UPC-A is looked up in its 13-digit form (#679)',
          (tester) async {
        final service = _FakeProductService();
        await tester.pumpWidget(createWidgetUnderTest(
          productService: service,
          onAddProduct: (_) async {},
        ));

        unawaited(stateOf(tester).handleBarcodeScan(capture('042100005264')));
        await pumpSheet(tester);

        expect(service.lastBarcode, '0042100005264');
        expect(find.text('0042100005264'), findsOneWidget);
      });

      testWidgets(
          'a removed product\'s barcode opens the removed sheet without the '
          'add action (#713)', (tester) async {
        final service = _FakeProductService()..removed = true;
        var added = 0;
        await tester.pumpWidget(createWidgetUnderTest(
          productService: service,
          onAddProduct: (_) async => added++,
        ));

        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);

        expect(service.removedChecks, [unknown]);
        expect(find.text(BarcodeNotFoundSheet.removedTitle), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.removedBody), findsOneWidget);
        expect(find.text(unknown), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.title), findsNothing);
        expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);

        await tester.tap(find.text(BarcodeNotFoundSheet.scanAgainLabel));
        await pumpSheet(tester);
        expect(find.byType(BarcodeNotFoundSheet), findsNothing);
        expect(added, 0);
      });

      testWidgets(
          'a failed removed check shows the lookup error, not the not-found '
          'sheet (#713)', (tester) async {
        final service = _FakeProductService()
          ..removedError = Exception('offline');
        await tester.pumpWidget(createWidgetUnderTest(
          productService: service,
          onAddProduct: (_) async {},
        ));

        await stateOf(tester).handleBarcodeScan(capture(unknown));
        await pumpSheet(tester);

        expect(find.byType(BarcodeNotFoundSheet), findsNothing);
        expect(find.text('שגיאה בחיפוש מוצר'), findsOneWidget);
      });

      testWidgets(
          'an in-store code is not looked up and the sheet explains it '
          'without the add action (#679)', (tester) async {
        final service = _FakeProductService();
        await tester.pumpWidget(createWidgetUnderTest(
          productService: service,
          onAddProduct: (_) async {},
        ));

        // Completes only when the sheet closes, like the other sheet tests.
        unawaited(stateOf(tester).handleBarcodeScan(capture('2900000123458')));
        await pumpSheet(tester);

        expect(service.calls, 0);
        expect(find.text(BarcodeProblem.inStore.message), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);
        expect(find.text(BarcodeNotFoundSheet.scanAgainLabel), findsOneWidget);

        await tester.tap(find.text(BarcodeNotFoundSheet.scanAgainLabel));
        await pumpSheet(tester);

        unawaited(stateOf(tester).handleBarcodeScan(capture('7290000000091')));
        await pumpSheet(tester);
        expect(service.calls, 1);
      });

      testWidgets('add product hands the barcode to onAddProduct',
          (tester) async {
        String? added;
        await tester.pumpWidget(createWidgetUnderTest(
          productService: _FakeProductService(),
          onAddProduct: (code) async {
            added = code;
          },
        ));

        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);
        await tester.tap(find.text(BarcodeNotFoundSheet.addProductLabel));
        await pumpSheet(tester);

        expect(added, unknown);
        expect(find.byType(BarcodeNotFoundSheet), findsNothing);
      });

      testWidgets('scan again closes the sheet and the next scan runs',
          (tester) async {
        final service = _FakeProductService();
        String? added;
        await tester.pumpWidget(createWidgetUnderTest(
          productService: service,
          onAddProduct: (code) async {
            added = code;
          },
        ));

        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);
        await tester.tap(find.text(BarcodeNotFoundSheet.scanAgainLabel));
        await pumpSheet(tester);

        expect(find.byType(BarcodeNotFoundSheet), findsNothing);
        expect(added, isNull);

        unawaited(stateOf(tester).handleBarcodeScan(capture('7290000000107')));
        await pumpSheet(tester);
        expect(service.calls, 2);
        expect(service.lastBarcode, '7290000000107');
        expect(find.byType(BarcodeNotFoundSheet), findsOneWidget);
      });

      testWidgets('repeat detections while the sheet is open open no second '
          'sheet', (tester) async {
        final service = _FakeProductService();
        await tester.pumpWidget(createWidgetUnderTest(
          productService: service,
          onAddProduct: (_) async {},
        ));

        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);
        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);

        expect(service.calls, 1);
        expect(find.byType(BarcodeNotFoundSheet), findsOneWidget);
      });

      // Stand-in for MainContainer._navigateToAddProduct: pushes a "wizard"
      // route over the Scan screen and returns its future.
      Future<void> pushWizard(BuildContext context) =>
          Navigator.of(context).push<void>(MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('wizard')),
          ));

      testWidgets('the scan stays busy until the add-product wizard closes',
          (tester) async {
        final service = _FakeProductService();
        late BuildContext scanContext;
        await tester.pumpWidget(createWidgetUnderTest(
          productService: service,
          onAddProduct: (_) => pushWizard(scanContext),
        ));
        scanContext = tester.element(find.byType(SearchScanScreen));

        var firstScanDone = false;
        unawaited(stateOf(tester)
            .handleBarcodeScan(capture(unknown))
            .whenComplete(() => firstScanDone = true));
        await pumpSheet(tester);
        await tester.tap(find.text(BarcodeNotFoundSheet.addProductLabel));
        await pumpSheet(tester);
        expect(find.text('wizard'), findsOneWidget);
        expect(firstScanDone, isFalse);

        // The camera keeps detecting the same barcode under the wizard.
        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);
        expect(service.calls, 1);
        expect(find.byType(BarcodeNotFoundSheet), findsNothing);

        Navigator.of(tester.element(find.text('wizard'))).pop();
        await pumpSheet(tester);
        expect(firstScanDone, isTrue);

        // Back on Scan, scanning works again.
        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);
        expect(service.calls, 2);
        expect(find.byType(BarcodeNotFoundSheet), findsOneWidget);
      });

      testWidgets('no scan runs while a route that replaced the wizard covers '
          'the Scan screen', (tester) async {
        final service = _FakeProductService();
        late BuildContext scanContext;
        await tester.pumpWidget(createWidgetUnderTest(
          productService: service,
          onAddProduct: (_) => pushWizard(scanContext),
        ));
        scanContext = tester.element(find.byType(SearchScanScreen));

        var firstScanDone = false;
        unawaited(stateOf(tester)
            .handleBarcodeScan(capture(unknown))
            .whenComplete(() => firstScanDone = true));
        await pumpSheet(tester);
        await tester.tap(find.text(BarcodeNotFoundSheet.addProductLabel));
        await pumpSheet(tester);

        // The wizard swaps itself for its success screen, as
        // AddProductWizard does; that completes the wizard route's future.
        unawaited(Navigator.of(tester.element(find.text('wizard')))
            .pushReplacement(MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('success')),
        )));
        await pumpSheet(tester);
        expect(find.text('success'), findsOneWidget);
        expect(firstScanDone, isTrue);

        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);
        expect(service.calls, 1);
        expect(find.byType(BarcodeNotFoundSheet), findsNothing);

        Navigator.of(tester.element(find.text('success'))).pop();
        await pumpSheet(tester);
        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);
        expect(service.calls, 2);
        expect(find.byType(BarcodeNotFoundSheet), findsOneWidget);
      });

      testWidgets('without onAddProduct the sheet offers only scan again',
          (tester) async {
        await tester.pumpWidget(
          createWidgetUnderTest(productService: _FakeProductService()),
        );

        unawaited(stateOf(tester).handleBarcodeScan(capture(unknown)));
        await pumpSheet(tester);

        expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);
        expect(find.text(BarcodeNotFoundSheet.scanAgainLabel), findsOneWidget);
      });

      testWidgets('a failed lookup keeps the error SnackBar and shows no sheet',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest(
          productService: _FakeProductService(error: Exception('offline')),
          onAddProduct: (_) async {},
        ));

        // The error path opens nothing, so this future completes.
        await stateOf(tester).handleBarcodeScan(capture(unknown));
        await tester.pump();

        expect(find.text('שגיאה בחיפוש מוצר'), findsOneWidget);
        expect(find.byType(BarcodeNotFoundSheet), findsNothing);
        expect(find.text(BarcodeNotFoundSheet.title), findsNothing);
      });
    });

    group('every scan asks the server (#678)', () {
      setUp(() => SharedPreferences.setMockInitialValues({}));

      // A valid GTIN-13: invalid codes are ignored before any lookup (#679).
      const code = '7290000000671';
      const safeText = 'ללא אלרגנים עבורך';
      const avoidText = 'הימנע – מכיל אלרגנים';
      BarcodeCapture capture() =>
          const BarcodeCapture(barcodes: [Barcode(rawValue: code)]);
      SearchScanScreenState stateOf(WidgetTester tester) =>
          tester.state<SearchScanScreenState>(
            find.byType(SearchScanScreen, skipOffstage: false),
          );
      // Lookup, history write, route push and SnackBar entrance.
      Future<void> pumpRoute(WidgetTester tester) async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      // Checked, no allergen of the profile (gluten '1', milk '2').
      final checked = Product(
          id: 'p-678', nameHe: 'חטיף', barcode: code, verified: true);
      // The issue's step 2 with the test profile's allergen: gluten
      // `contains`, no longer checked.
      final corrected = Product(
        id: 'p-678',
        nameHe: 'חטיף',
        barcode: code,
        allergens: [
          ProductAllergen(
              allergenId: '1', allergenNameHe: 'גלוטן', severity: 'contains'),
        ],
      );

      testWidgets('a rescan within 30 minutes shows the corrected verdict',
          (tester) async {
        final service = _FakeProductService(product: checked);
        await tester.pumpWidget(
          createWidgetUnderTest(productService: service),
        );

        unawaited(stateOf(tester).handleBarcodeScan(capture()));
        await pumpRoute(tester);
        expect(find.text(safeText), findsOneWidget);

        Navigator.of(tester.element(find.byType(ProductDetailsScreen))).pop();
        await pumpRoute(tester);

        service.product = corrected;
        unawaited(stateOf(tester).handleBarcodeScan(capture()));
        await pumpRoute(tester);

        expect(service.calls, 2);
        expect(find.text(avoidText), findsOneWidget);
        expect(find.text(safeText), findsNothing);
        expect(find.text(SearchScanScreen.savedDataNotice), findsNothing);
      });

      testWidgets('offline, the saved entry opens with the saved-data notice',
          (tester) async {
        await SearchCache.saveBarcode(code, checked);
        final service = _FakeProductService(error: Exception('offline'));
        await tester.pumpWidget(
          createWidgetUnderTest(productService: service),
        );

        unawaited(stateOf(tester).handleBarcodeScan(capture()));
        await pumpRoute(tester);

        expect(find.byType(ProductDetailsScreen), findsOneWidget);
        // The SnackBar can be built in more than one root Scaffold.
        expect(find.text(SearchScanScreen.savedDataNotice), findsWidgets);
        expect(find.text('שגיאה בחיפוש מוצר'), findsNothing);
      });

      testWidgets('a slow server falls back to the saved entry after the '
          'timeout', (tester) async {
        await SearchCache.saveBarcode(code, checked);
        final service = _FakeProductService(pending: Completer<Product?>());
        await tester.pumpWidget(
          createWidgetUnderTest(productService: service),
        );

        unawaited(stateOf(tester).handleBarcodeScan(capture()));
        await tester.pump();
        expect(find.byType(ProductDetailsScreen), findsNothing);

        await tester.pump(BarcodeLookup.defaultTimeout);
        await pumpRoute(tester);

        expect(find.byType(ProductDetailsScreen), findsOneWidget);
        expect(find.text(SearchScanScreen.savedDataNotice), findsWidgets);
      });

      testWidgets('a slow server with nothing saved shows the error SnackBar',
          (tester) async {
        final service = _FakeProductService(pending: Completer<Product?>());
        await tester.pumpWidget(
          createWidgetUnderTest(productService: service),
        );

        unawaited(stateOf(tester).handleBarcodeScan(capture()));
        await tester.pump(BarcodeLookup.defaultTimeout);
        await pumpRoute(tester);

        expect(find.text('שגיאה בחיפוש מוצר'), findsOneWidget);
        expect(find.byType(BarcodeNotFoundSheet), findsNothing);
        expect(find.byType(ProductDetailsScreen), findsNothing);
      });

      testWidgets('a barcode the server dropped opens the not-found sheet',
          (tester) async {
        await SearchCache.saveBarcode(code, checked);
        final service = _FakeProductService();
        await tester.pumpWidget(
          createWidgetUnderTest(productService: service),
        );

        unawaited(stateOf(tester).handleBarcodeScan(capture()));
        await pumpRoute(tester);

        expect(find.byType(BarcodeNotFoundSheet), findsOneWidget);
        expect(await SearchCache.loadBarcode(code), isNull);
      });

      testWidgets('consecutive frames of one barcode cause one lookup',
          (tester) async {
        final service = _FakeProductService(product: checked);
        await tester.pumpWidget(
          createWidgetUnderTest(productService: service),
        );

        unawaited(stateOf(tester).handleBarcodeScan(capture()));
        unawaited(stateOf(tester).handleBarcodeScan(capture()));
        await pumpRoute(tester);

        expect(service.calls, 1);
        expect(find.byType(ProductDetailsScreen), findsOneWidget);
      });
    });

    testWidgets('renders under the dark theme without exception (#292)',
        (tester) async {
      // No pumpAndSettle — the laser AnimationController repeats forever (see
      // CLAUDE.md). A single pumpWidget renders the first frame, enough to
      // prove the dark-theme migration paints without throwing.
      await tester.pumpWidget(
        createWidgetUnderTest(theme: buildDarkAppTheme()),
      );

      expect(tester.takeException(), isNull);
      expect(find.text(SearchInput.productSearchHint), findsOneWidget);
      expect(find.text('טיפ בטיחות'), findsOneWidget);
    });

    testWidgets('the search overlay gets onAddProduct and the product service '
        '(#701)', (tester) async {
      final service = _FakeProductService();
      Future<void> onAdd(String b) async {}
      await tester.pumpWidget(createWidgetUnderTest(
        productService: service,
        onAddProduct: onAdd,
        services: E2EAppServices(),
      ));

      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final overlay = tester.widget<SearchScreenContent>(
        find.byType(SearchScreenContent),
      );
      expect(overlay.onAddProduct, same(onAdd));
      expect(overlay.productService, same(service));
    });
  });
}
