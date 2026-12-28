import 'dart:async';

import '../core/app_keys.dart';
import '../core/app_services.dart';
import '../core/app_services_scope.dart';
import '../services/scanner_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/allergen.dart';
import '../models/recent_scan.dart';
import '../models/user_profile.dart';
import '../services/barcode_lookup.dart';
import '../services/product_service.dart';
import '../services/scan_history_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../utils/gtin.dart';
import '../widgets/barcode_not_found_sheet.dart';
import '../widgets/e2e_target.dart';
import '../widgets/search_input.dart';
import '../widgets/state_view.dart';
import '../widgets/status_badge.dart';
import 'help_tips_screen.dart';
import 'product_details.dart';
import 'scan_instructions_screen.dart';
import 'search_screen.dart';

class SearchScanScreen extends StatefulWidget {
  final UserProfile userProfile;
  final List<Allergen> allergens;
  final int currentNavIndex;
  final ValueChanged<int> onNavIndexChanged;
  final ProductService? productService;

  /// Optional scanner service override.  Used in tests to inject a
  /// pre-configured [ScannerService] (e.g. one whose [errorBuilder] fires
  /// a permission-denied error) without relying on fake camera hardware.
  final ScannerService? scannerService;

  /// Optional factory that wraps the [MobileScanner] widget.
  ///
  /// In production this is `null` and the default [MobileScanner] is used.
  /// Tests inject a no-op builder to avoid the real camera initialisation
  /// (which would cause the controller to attempt a platform-channel call
  /// in the CI environment).
  @visibleForTesting
  final Widget Function(
    MobileScannerController controller,
    Widget Function(BuildContext, MobileScannerException) errorBuilder,
  )? mobileScannerBuilder;

  /// Recently-scanned products to render under "נסרק לאחרונה", supplied by the
  /// host from real [ScanHistoryService] data. `null` (still loading) or empty
  /// renders the §7.4 empty-state — there is no mock fallback (issue #322).
  final List<RecentScan>? recentScans;

  /// Invoked after a scan is recorded to scan history so the host can refresh
  /// the recently-scanned feed (issue #322).
  final VoidCallback? onScanRecorded;

  final ValueChanged<UserProfile>? onProfileUpdated;

  /// Opens the add-product wizard for a barcode the catalog lacks (#643,
  /// search-scan.md §7.9). Null hides the sheet's "הוספת המוצר" action. The
  /// future completes when the wizard route closes; the scan stays busy until
  /// then, so a detection while the wizard is closing cannot start a second
  /// lookup of the same barcode (the camera is stopped under the wizard).
  final Future<void> Function(String barcode)? onAddProduct;

  /// Whether the Scan tab is the selected bottom-nav tab (#681). The camera
  /// runs only while this is true, no route covers the screen and access was
  /// not denied; barcodes are dropped otherwise. Defaults to true for hosts
  /// that show the screen on its own.
  final bool isActive;

  /// Height of the full-bleed camera viewfinder (search-scan.md §2 "~320 pt",
  /// SS5). Fixed, so wide screens keep the sections below in view (#470).
  static const double viewfinderHeight = 320;

  /// The camera viewfinder box.
  static const Key viewfinderKey = ValueKey<String>('searchScan.viewfinder');

  /// The dark placeholder painted while no camera feed exists.
  static const Key viewfinderPlaceholderKey =
      ValueKey<String>('searchScan.viewfinderPlaceholder');

  /// SnackBar shown when a scan falls back to the saved entry (#678,
  /// search-scan.md §7.10).
  static const String savedDataNotice =
      'מצב לא מקוון - מוצג מידע שמור שייתכן שאינו עדכני';

  /// Extra line on the camera-denied card: the barcode can still be typed in
  /// the search field (#701, search-scan.md §5).
  static const String typeBarcodeHint =
      'אפשר גם להקליד את מספר הברקוד בשדה החיפוש.';

  const SearchScanScreen({
    super.key,
    required this.userProfile,
    required this.allergens,
    required this.currentNavIndex,
    required this.onNavIndexChanged,
    this.productService,
    this.onProfileUpdated,
    this.scannerService,
    this.mobileScannerBuilder,
    this.recentScans,
    this.onScanRecorded,
    this.onAddProduct,
    this.isActive = true,
  });

  @override
  State<SearchScanScreen> createState() => SearchScanScreenState();
}

/// Public state class so tests can obtain a reference via
/// `tester.state<SearchScanScreenState>(find.byType(SearchScanScreen))`
/// and drive [onScannerError] directly without real camera hardware.
class SearchScanScreenState extends State<SearchScanScreen>
    with SingleTickerProviderStateMixin {
  ScannerService? _scannerService;

  /// Injected in tests; null in production until first use. Resolved lazily
  /// via [_resolvedProductService] so [initState] never touches
  /// `Supabase.instance.client` — that throws when Supabase is uninitialised
  /// (e.g. in widget tests mounting this screen or any [MainContainer]).
  ProductService? _productService;
  bool _scanBusy = false;

  /// The wanted state last applied to [_scannerService], so a rebuild that
  /// changes nothing does not start or stop it again.
  bool? _lastCameraWanted;

  /// Catalog → barcode-cache resolution (#678); a failed lookup with no saved
  /// entry throws.
  late final BarcodeLookup _barcodeLookup;

  ProductService get _resolvedProductService =>
      _productService ??= ProductService(Supabase.instance.client);

  /// Set to true when the OS reports camera permission was denied.
  /// Routed here via [MobileScanner.errorBuilder] so the real denial path
  /// is always reachable in production (unlike a flag set only in initialize).
  ///
  /// Private: tests assert against the rendered UI (the ground truth) rather
  /// than reading internal state. They drive the path via [onScannerError].
  bool _cameraDenied = false;

  /// Set when the OS reports camera permission is *permanently* denied
  /// (the user chose "don't ask again" or revoked it in Settings). In that
  /// state a retry that re-requests permission is a no-op, so the denied UI
  /// offers an "open settings" deep-link instead of a plain retry.
  bool _cameraPermanentlyDenied = false;

  late AnimationController _laserController;
  late Animation<double> _laserAnimation;

  /// Inset of the laser sweep from the viewfinder edges.
  static const double _laserInset = 20;

  /// Real host-fed recent scans (issue #322). `null` (loading) or empty renders
  /// the §7.4 empty-state — there is no mock fallback.
  List<RecentScan> get _recentScans => widget.recentScans ?? const [];

  final List<String> _safetyTips = [
    'סרוק את הברקוד על האריזה לקבלת מידע מדויק',
    'בדוק את רשימת המרכיבים בזהירות',
    'שמור על רשימת האלרגנים שלך מעודכנת',
  ];

  /// App-wide services (issue #430): camera gate, frozen animations, injected
  /// barcodes and the clock. Production fallback when no scope is mounted.
  late final AppServices _services;

  /// Detaches this screen from [AppServices.injectedBarcodes] (E2E only).
  VoidCallback? _detachInjectedBarcodes;

  @override
  void initState() {
    super.initState();
    _services = AppServicesScope.of(context);
    _productService = widget.productService;
    // The closure keeps the Supabase client lazy (see _productService).
    _barcodeLookup = BarcodeLookup(
      fetch: (code) => _resolvedProductService.searchProduct(code),
      isRemoved: (code) => _resolvedProductService.isRemovedBarcode(code),
    );

    _laserController = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    );
    if (!_services.freezeAnimations) _laserController.repeat(reverse: true);

    _laserAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _laserController, curve: Curves.easeInOut),
    );

    _detachInjectedBarcodes =
        _services.injectedBarcodes?.attach(_onInjectedBarcode);
  }

  /// E2E barcode injection: same path as `MobileScanner.onDetect`.
  void _onInjectedBarcode(String barcode) => unawaited(
    _handleBarcodeScan(BarcodeCapture(barcodes: [Barcode(rawValue: barcode)])),
  );

  @override
  void dispose() {
    _detachInjectedBarcodes?.call();
    _laserController.dispose();
    _scannerService?.dispose();
    super.dispose();
  }

  /// Also re-runs when a route is pushed over or popped off this screen,
  /// through `ModalRoute.isCurrentOf`.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncCamera();
  }

  @override
  void didUpdateWidget(SearchScanScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) _syncCamera();
  }

  /// Applies [_cameraWanted] to the scanner (#681). Creates the scanner the
  /// first time the camera is wanted, so no [MobileScanner] (hence no
  /// permission dialog and no camera indicator) exists before the Scan tab is
  /// shown. From then on starts/stops it through [ScannerService.setVisible]
  /// after the frame: a stop notifies listeners, which must not happen during
  /// build.
  void _syncCamera() {
    // Read first: once the tab is active, ModalRoute.isCurrentOf (read through
    // _cameraWanted) subscribes this State to route changes. A hidden tab
    // skips the read and subscribes on its first active sync, which is enough:
    // a route change under a hidden tab does not matter.
    final wanted = _cameraWanted;
    if (kIsWeb || !_services.cameraEnabled) return;
    final service = _scannerService;
    if (service == null) {
      if (!wanted) return;
      // MobileScanner's autoStart starts the new controller on mount.
      _scannerService = (widget.scannerService ?? ScannerService())
        ..initialize();
      _lastCameraWanted = true;
      return;
    }
    if (wanted == _lastCameraWanted) return;
    _lastCameraWanted = wanted;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _lastCameraWanted == wanted) {
        unawaited(service.setVisible(wanted));
      }
    });
  }

  /// Opens the search overlay. It shares this screen's [ProductService] and
  /// `onAddProduct`: a typed unknown barcode opens the same wizard as the
  /// scan's not-found sheet (#701). It also shares the removed check, so a
  /// typed removed product's barcode is not offered for adding (#745).
  void _openSearch() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SearchScreenContent(
          userProfile: widget.userProfile,
          allergens: widget.allergens,
          onProfileUpdated: widget.onProfileUpdated ?? (_) {},
          productService: widget.productService,
          isRemovedBarcode: (code) =>
              _resolvedProductService.isRemovedBarcode(code),
          onAddProduct: widget.onAddProduct,
        ),
      ),
    );
  }

  /// Test seam: drives the barcode-scan flow exactly as
  /// [MobileScanner.onDetect] would in production, so tests can exercise the
  /// scan → product-details → history-record path without real camera
  /// hardware. Tests obtain the state via
  /// `tester.state<SearchScanScreenState>(...)` and call this directly. The
  /// future completes only after a pushed details route pops or the
  /// not-found sheet closes.
  @visibleForTesting
  Future<void> handleBarcodeScan(BarcodeCapture capture) =>
      _handleBarcodeScan(capture);

  Future<void> _handleBarcodeScan(BarcodeCapture capture) async {
    final barcode = ScannerService.retailBarcodeOf(capture);
    if (barcode == null || _scanBusy || !_isOnScreen) return;
    final now = _services.clock.now();
    setState(() => _scanBusy = true);
    try {
      // A shop's in-store code names no product (#679): it is not looked up,
      // and the sheet explains why without offering to add it.
      if (Gtin.isInStore(barcode)) {
        await showBarcodeNotFoundSheet(
          context,
          barcode: barcode,
          canAddProduct: false,
          message: BarcodeProblem.inStore.message,
        );
        return;
      }
      // Server first; the barcode cache answers only when the server fails or
      // is slow (#678). A failed lookup with no saved entry throws into the
      // catch below, never into the not-found branch (#643).
      final result = await _barcodeLookup.lookup(barcode, now: now);
      if (!mounted) return;
      switch (result) {
        case BarcodeFound(:final product, :final fromCache):
          // Resolving a scanned barcode to its details is a "scan" event for
          // history purposes (#134) — mirrors the search → details path in
          // SearchScreenContent.
          await ScanHistoryService.record(
            product,
            widget.userProfile,
            now: now,
          );
          if (!mounted) return;
          widget.onScanRecorded?.call();
          if (fromCache) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text(SearchScanScreen.savedDataNotice)),
            );
          }
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ProductDetailsScreen(
                product: product,
                userProfile: widget.userProfile,
                allergenCatalog: widget.allergens,
              ),
            ),
          );
        case BarcodeRemoved():
          // The barcode is taken by a removed product (#713): adding it
          // again would only fail on the unique barcode at the last step.
          await showBarcodeNotFoundSheet(
            context,
            barcode: barcode,
            canAddProduct: false,
            heading: BarcodeNotFoundSheet.removedTitle,
            message: BarcodeNotFoundSheet.removedBody,
          );
        case BarcodeNotFound():
          await _offerToAddProduct(barcode);
      }
    } catch (e, st) {
      debugPrint('barcode scan ($barcode) failed: $e\n$st');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('שגיאה בחיפוש מוצר')),
        );
      }
    } finally {
      if (mounted) setState(() => _scanBusy = false);
    }
  }

  /// Whether this screen's route is the top one. Detections are dropped while
  /// anything covers the Scan tab, because the camera is stopped only after
  /// the frame and a stop can lag; also, the add-product wizard swaps itself
  /// for its success screen with `pushReplacement`, which completes the
  /// awaited wizard route early (#643).
  bool get _isTopRoute => ModalRoute.isCurrentOf(context) ?? true;

  /// The Scan tab is selected and no route covers it (#681).
  bool get _isOnScreen => widget.isActive && _isTopRoute;

  bool get _cameraWanted => _isOnScreen && !_cameraDenied;

  /// Not-found sheet for [barcode] (#643, search-scan.md §7.9). Awaited by
  /// [_handleBarcodeScan], so [_scanBusy] keeps repeat detections of the same
  /// barcode out while the sheet and then the add-product wizard are open.
  Future<void> _offerToAddProduct(String barcode) async {
    final onAddProduct = widget.onAddProduct;
    final action = await showBarcodeNotFoundSheet(
      context,
      barcode: barcode,
      canAddProduct: onAddProduct != null,
    );
    if (!mounted) return;
    if (action == BarcodeNotFoundAction.addProduct) {
      await onAddProduct?.call(barcode);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: SingleChildScrollView(
          // Vertical padding only: the viewfinder is full-bleed (SS5); every
          // other section applies the horizontal gutter via [_padded].
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _padded(_buildSearchSection()),
              const SizedBox(height: AppSpacing.md),
              _buildScannerSection(),
              const SizedBox(height: AppSpacing.lg),
              _padded(_buildRecentScansSection()),
              const SizedBox(height: AppSpacing.lg),
              _padded(_buildInfoCardsSection()),
              const SizedBox(height: 100),
            ],
          ),
        ),
      ),
    );
  }

  /// Applies the screen's horizontal gutter to a non-full-bleed section.
  static Widget _padded(Widget child) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: child,
      );

  Widget _buildSearchSection() {
    return E2ETarget(
      id: AppKeys.scanSearchEntry,
      child: SearchInput(
        hintText: SearchInput.productSearchHint,
        readOnly: true,
        onTap: _openSearch,
      ),
    );
  }

  /// SS4 torch button: delegates to [ScannerService.toggleTorch].
  void _toggleTorch() {
    final service = _scannerService;
    if (service != null) unawaited(service.toggleTorch());
  }

  /// SS4 gallery button: reads a barcode from a picked photo and runs it
  /// through the same lookup as a camera scan.
  Future<void> _scanFromGallery() async {
    final service = _scannerService;
    if (service == null || _scanBusy) return;
    final result = await service.scanFromGallery();
    if (!mounted) return;
    switch (result) {
      case GalleryScanFound(:final barcode):
        await _handleBarcodeScan(
          BarcodeCapture(barcodes: [Barcode(rawValue: barcode)]),
        );
      case GalleryScanNoBarcode():
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('לא נמצא ברקוד בתמונה')),
        );
      case GalleryScanFailed():
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('לא ניתן לפתוח את הגלריה')),
        );
      case GalleryScanCancelled():
        break;
    }
  }

  /// Called by [MobileScanner.errorBuilder] for every camera error.
  ///
  /// Routes [MobileScannerErrorCode.permissionDenied] errors into
  /// [_cameraDenied] so the real denial path is always reachable in production.
  /// Exposed (non-private) so tests can invoke it directly via
  /// `tester.state<SearchScanScreenState>(find.byType(SearchScanScreen))`.
  ///
  /// The state mutation is deferred to the next frame via
  /// [WidgetsBinding.addPostFrameCallback]: `errorBuilder` runs *during*
  /// MobileScanner's build, and calling [setState] synchronously from there
  /// throws "setState() called during build".
  @visibleForTesting
  void onScannerError(MobileScannerException error) {
    if (ScannerService.isPermissionDenied(error.errorCode) && !_cameraDenied) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_cameraDenied) {
          setState(() {
            _cameraDenied = true;
            // The viewfinder (and its laser) is replaced by the denied UI;
            // stop the animation so it doesn't burn CPU off-screen.
            _laserController.stop();
          });
          _syncCamera();
          // Resolve whether the denial is permanent so the CTA can deep-link
          // to system settings instead of re-prompting (which is a no-op once
          // the user picked "don't ask again"). Async — the denied UI renders
          // immediately with the retry CTA and upgrades once this resolves.
          _resolvePermanentDenial();
        }
      });
    }
  }

  /// Queries the OS for whether camera permission is permanently denied and
  /// updates the denied UI's CTA accordingly. Failures are swallowed — the UI
  /// simply keeps the plain retry CTA.
  Future<void> _resolvePermanentDenial() async {
    final service = _scannerService;
    if (service == null) return;
    final permanent = await service.isCameraPermissionPermanentlyDenied();
    if (mounted && _cameraDenied && permanent != _cameraPermanentlyDenied) {
      setState(() => _cameraPermanentlyDenied = permanent);
    }
  }

  /// Deep-links to the OS app-settings page so the user can grant camera
  /// access. Wired to the "פתח הגדרות" CTA shown when permission is
  /// permanently denied.
  Future<void> _openCameraSettings() async {
    await _scannerService?.openSettings();
  }

  /// Clears the denied state and swaps in a fresh scanner controller (keeping
  /// this screen's camera claim, #420) so the next frame re-mounts a fresh
  /// [MobileScanner]. Wired to the "נסה שוב" button on the permission-denied
  /// UI — lets a user who has since granted permission in OS settings recover
  /// without dismounting the screen.
  void _retryCameraPermission() {
    if (kIsWeb) return;
    _scannerService?.restart();
    setState(() {
      _cameraDenied = false;
      _cameraPermanentlyDenied = false;
      // Viewfinder is back — resume the scanning laser animation.
      _laserController.repeat(reverse: true);
    });
    _syncCamera();
  }

  Widget _buildScannerSection() {
    if (kIsWeb) {
      return _padded(_buildManualBarcodeEntry());
    }

    if (_cameraDenied) {
      return _padded(_buildCameraPermissionDenied());
    }

    final controller = _scannerService?.controller;
    final appColors = context.colors;

    // Full-bleed, fixed-height viewfinder (search-scan.md §2/§4.1, SS5). The
    // fixed height keeps the sections below in view on wide screens, and
    // StackFit.expand makes the placeholder fill the box so it paints (#470).
    return SizedBox(
      key: SearchScanScreen.viewfinderKey,
      width: double.infinity,
      height: SearchScanScreen.viewfinderHeight,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (controller != null)
              widget.mobileScannerBuilder != null
                  ? widget.mobileScannerBuilder!(
                      controller,
                      (ctx, error) {
                        onScannerError(error);
                        return _buildCameraError();
                      },
                    )
                  : MobileScanner(
                      controller: controller,
                      onDetect: _handleBarcodeScan,
                      errorBuilder: (context, error) {
                        onScannerError(error);
                        return _buildCameraError();
                      },
                      placeholderBuilder: (_) => ColoredBox(
                        color: appColors.cameraSurfaceUnavailable,
                      ),
                    )
            else
              // No camera (E2E / goldens): the dark camera surface, the same
              // in both themes, so the page never shows through.
              ColoredBox(
                key: SearchScanScreen.viewfinderPlaceholderKey,
                color: appColors.cameraSurfaceUnavailable,
                child: Center(
                  child: Icon(
                    Icons.qr_code_scanner,
                    size: 64,
                    color: appColors.iconMuted,
                  ),
                ),
              ),
            _buildCornerAccents(),
            AnimatedBuilder(
              animation: _laserAnimation,
              builder: (context, child) {
                return Positioned(
                  top: _laserInset +
                      _laserAnimation.value *
                          (SearchScanScreen.viewfinderHeight - 2 * _laserInset),
                  left: _laserInset,
                  right: _laserInset,
                  child: Container(
                    height: 2,
                    decoration: BoxDecoration(
                      color: appColors.scanFrame,
                      boxShadow: [
                        BoxShadow(
                          color: appColors.scanFrame.withValues(alpha: 0.8),
                          blurRadius: 8,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            // SS3 instruction pill + SS4 gallery/torch buttons, painted over
            // the feed, the frame and the laser.
            Positioned(
              left: 0,
              right: 0,
              bottom: AppSpacing.md,
              child: _ViewfinderControls(
                controller: controller,
                onGallery: () => unawaited(_scanFromGallery()),
                onTorch: _toggleTorch,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Shown inside the viewfinder when [MobileScanner] reports a non-permission
  /// error (generic / unsupported).  For the permission-denied case the whole
  /// section switches to [_buildCameraPermissionDenied] instead.
  Widget _buildCameraError() {
    final appColors = context.colors;
    return ColoredBox(
      color: appColors.cameraSurfaceUnavailable,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error_outline,
              color: appColors.onViewfinder,
              size: 48,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'שגיאת מצלמה',
              style: AppTypography.bodyMd.copyWith(
                color: appColors.onViewfinder,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Full-section replacement shown when the OS has denied camera permission.
  Widget _buildCameraPermissionDenied() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.no_photography_outlined,
            size: 64,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'גישה למצלמה נדחתה',
            style: AppTypography.h3.copyWith(color: colorScheme.onSurface),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'כדי לסרוק ברקודים יש לאפשר גישה למצלמה בהגדרות המכשיר.',
            style: AppTypography.bodyMd.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            SearchScanScreen.typeBarcodeHint,
            style: AppTypography.bodyMd.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.md),
          // When the OS permanently denied access, a retry would silently
          // re-prompt with no effect — deep-link to system settings instead.
          if (_cameraPermanentlyDenied)
            OutlinedButton.icon(
              onPressed: _openCameraSettings,
              icon: const Icon(Icons.settings),
              label: const Text('פתח הגדרות'),
            )
          else
            OutlinedButton.icon(
              onPressed: _retryCameraPermission,
              icon: const Icon(Icons.refresh),
              label: const Text('נסה שוב'),
            ),
        ],
      ),
    );
  }

  Widget _buildManualBarcodeEntry() {
    return ManualBarcodeEntry(
      onSubmitted: (barcode) => unawaited(
        _handleBarcodeScan(
          BarcodeCapture(barcodes: [Barcode(rawValue: barcode)]),
        ),
      ),
    );
  }

  Widget _buildCornerAccents() {
    const cornerSize = 32.0;
    const strokeWidth = 4.0;
    final scanFrameColor = context.colors.scanFrame;

    return Stack(
      children: [
        Positioned(
          top: 12,
          left: 12,
          child: _buildCorner(scanFrameColor, cornerSize, strokeWidth,
              topLeft: true),
        ),
        Positioned(
          top: 12,
          right: 12,
          child: _buildCorner(scanFrameColor, cornerSize, strokeWidth,
              topRight: true),
        ),
        Positioned(
          bottom: 12,
          left: 12,
          child: _buildCorner(scanFrameColor, cornerSize, strokeWidth,
              bottomLeft: true),
        ),
        Positioned(
          bottom: 12,
          right: 12,
          child: _buildCorner(scanFrameColor, cornerSize, strokeWidth,
              bottomRight: true),
        ),
      ],
    );
  }

  Widget _buildCorner(
    Color color,
    double size,
    double strokeWidth, {
    bool topLeft = false,
    bool topRight = false,
    bool bottomLeft = false,
    bool bottomRight = false,
  }) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _CornerPainter(
          color: color,
          strokeWidth: strokeWidth,
          topLeft: topLeft,
          topRight: topRight,
          bottomLeft: bottomLeft,
          bottomRight: bottomRight,
        ),
      ),
    );
  }

  Widget _buildRecentScansSection() {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.history,
              color: colorScheme.primary,
              size: 20,
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              'נסרק לאחרונה',
              style: AppTypography.h3.copyWith(color: colorScheme.onSurface),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        // Per spec §7.4 (search-scan.md) the section is NOT hidden when empty —
        // the drawn empty-state (Stitch bc36d27a) is rendered instead.
        if (_recentScans.isEmpty)
          const StateView(
            icon: Icons.history,
            title: 'אין סריקות אחרונות',
            message: 'מוצרים שתסרוק יופיעו כאן.',
          )
        else
          ..._recentScans.map((scan) => Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: _RecentScanCard(scan: scan),
              )),
      ],
    );
  }

  /// SS7: "טיפ בטיחות" (rotating tip) and "סריקה מהירה" side by side, both
  /// tappable (search-scan.md §4.4, §7.3, §7.5).
  Widget _buildInfoCardsSection() {
    final tip = _safetyTips[_services.clock.now().day % _safetyTips.length];
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _InfoCard(
              icon: Icons.lightbulb_outline,
              title: 'טיפ בטיחות',
              body: tip,
              onTap: () => _openInfo(const HelpTipsScreen()),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: _InfoCard(
              icon: Icons.qr_code_scanner,
              title: 'סריקה מהירה',
              body: 'החזק את הטלפון במרחק 15 ס״מ',
              onTap: () => _openInfo(const ScanInstructionsScreen()),
            ),
          ),
        ],
      ),
    );
  }

  void _openInfo(Widget screen) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => screen),
    );
  }
}

/// Manual barcode entry shown on web (no camera). Extracted as a named,
/// [visibleForTesting] widget so its digit-only restriction and width
/// constraint (issue #323) are unit-testable without faking `kIsWeb`.
@visibleForTesting
class ManualBarcodeEntry extends StatefulWidget {
  /// Called with the canonical form (`Gtin.canonical`) of a valid entered
  /// barcode when the user submits the field (#679). An invalid number shows
  /// an error under the field instead; a blank one does nothing.
  final ValueChanged<String> onSubmitted;

  /// Max width of the input, keeping it consistent with other form fields
  /// instead of stretching full-width on wide web viewports (issue #323).
  static const double maxFieldWidth = 320;

  /// The entry card (keyboard icon + field) below the heading.
  static const Key cardKey = ValueKey<String>('searchScan.manualEntryCard');

  const ManualBarcodeEntry({super.key, required this.onSubmitted});

  @override
  State<ManualBarcodeEntry> createState() => _ManualBarcodeEntryState();
}

class _ManualBarcodeEntryState extends State<ManualBarcodeEntry> {
  /// The error under the field, set when an invalid number is submitted and
  /// cleared on the next edit or a valid submit (#679).
  String? _error;

  void _submit(String value) {
    if (value.trim().isEmpty) return;
    final code = Gtin.canonical(value);
    if (code == null) {
      setState(() => _error = BarcodeProblem.invalid.message);
      return;
    }
    setState(() => _error = null);
    widget.onSubmitted(code);
  }

  void _onChanged(String _) {
    if (_error != null) setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'הכנס ברקוד',
          style: AppTypography.h3.copyWith(color: colorScheme.onSurface),
        ),
        const SizedBox(height: AppSpacing.sm),
        // Full width, at least the viewfinder's height (#585). A 1:1 square
        // grew with the viewport and, on wide web, pushed "נסרק לאחרונה"
        // below the fold (the web twin of #470). A min height, not a fixed
        // one, so large text scales grow the card instead of overflowing.
        ConstrainedBox(
          key: ManualBarcodeEntry.cardKey,
          constraints: const BoxConstraints(
            minWidth: double.infinity,
            minHeight: SearchScanScreen.viewfinderHeight,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colorScheme.outline),
            ),
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.keyboard,
                  size: 48,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: AppSpacing.md),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: ManualBarcodeEntry.maxFieldWidth,
                  ),
                  child: E2ETarget(
                    id: AppKeys.scanManualBarcode,
                    child: TextField(
                      decoration: InputDecoration(
                        labelText: 'הכנס ברקוד',
                        hintText: '72900...',
                        border: const OutlineInputBorder(),
                        errorText: _error,
                        errorMaxLines: 3,
                        errorStyle: AppTypography.labelSmRegular.copyWith(
                          color: context.colors.avoid,
                        ),
                      ),
                      keyboardType: TextInputType.number,
                      // On web `keyboardType` is only a hint; the formatter
                      // is what actually blocks letters/symbols (issue #323).
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      textInputAction: TextInputAction.search,
                      onChanged: _onChanged,
                      onSubmitted: _submit,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RecentScanCard extends StatelessWidget {
  final RecentScan scan;

  const _RecentScanCard({required this.scan});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.shopping_basket,
              // outlineVariant is the nearest token to the original
              // Colors.grey[400], preserving the light mid-grey look.
              color: colorScheme.outlineVariant,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  scan.name,
                  style: AppTypography.labelBold.copyWith(
                    color: colorScheme.onSurface,
                  ),
                ),
                Text(
                  scan.brand,
                  style: AppTypography.labelSm.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              StatusBadge(status: scan.status),
              const SizedBox(height: AppSpacing.xs),
              Text(
                scan.time,
                style: AppTypography.labelSm.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// SS3 instruction pill and SS4 gallery/torch buttons, drawn inside the
/// viewfinder near its bottom edge (search-scan.md §2, §4.1). Stateless: the
/// actions are the screen's, the camera logic is [ScannerService]'s.
class _ViewfinderControls extends StatelessWidget {
  const _ViewfinderControls({
    required this.controller,
    required this.onGallery,
    required this.onTorch,
  });

  /// Live controller (drives the torch icon), or null when no camera exists.
  final MobileScannerController? controller;
  final VoidCallback onGallery;
  final VoidCallback onTorch;

  @override
  Widget build(BuildContext context) {
    final appColors = context.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: appColors.viewfinderScrim,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.pillH,
              vertical: AppSpacing.chipV,
            ),
            child: Text(
              'יש ליישר את הברקוד בתוך המסגרת',
              textAlign: TextAlign.center,
              style: AppTypography.bodyXs.copyWith(
                color: appColors.onViewfinder,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // RTL: the first child is on the right, so torch right, gallery left
        // (search-scan.md §2).
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildTorchButton(),
            const SizedBox(width: AppSpacing.md),
            _ViewfinderButton(
              icon: Icons.photo_library,
              tooltip: 'סריקה מתמונה',
              onPressed: onGallery,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTorchButton() {
    final controller = this.controller;
    if (controller == null) {
      return _ViewfinderButton(
        icon: Icons.flash_on,
        tooltip: 'הדלקת פנס',
        onPressed: onTorch,
      );
    }
    return _TorchButton(controller: controller, onPressed: onTorch);
  }
}

/// SS4 torch button whose icon follows the controller's `torchState`.
///
/// Not a [ValueListenableBuilder]: the controller changes its value
/// synchronously inside `stop()`, which runs during another screen's
/// `initState` when that screen claims the camera (#420). Rebuilding then
/// would be a setState during build, so this rebuilds only when the torch
/// state really changes, and after the frame when notified mid-build.
class _TorchButton extends StatefulWidget {
  const _TorchButton({required this.controller, required this.onPressed});

  final MobileScannerController controller;
  final VoidCallback onPressed;

  @override
  State<_TorchButton> createState() => _TorchButtonState();
}

class _TorchButtonState extends State<_TorchButton> {
  late bool _torchOn;

  bool get _controllerTorchOn =>
      widget.controller.value.torchState == TorchState.on;

  @override
  void initState() {
    super.initState();
    _torchOn = _controllerTorchOn;
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(_TorchButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _torchOn = _controllerTorchOn;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (_controllerTorchOn == _torchOn) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _torchOn = _controllerTorchOn);
      });
      return;
    }
    setState(() => _torchOn = _controllerTorchOn);
  }

  @override
  Widget build(BuildContext context) {
    return _ViewfinderButton(
      icon: _torchOn ? Icons.flash_off : Icons.flash_on,
      tooltip: _torchOn ? 'כיבוי פנס' : 'הדלקת פנס',
      onPressed: widget.onPressed,
    );
  }
}

/// 40 pt translucent circle button over the viewfinder (48 dp tap target).
class _ViewfinderButton extends StatelessWidget {
  const _ViewfinderButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final appColors = context.colors;
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      iconSize: 24,
      icon: Icon(icon),
      style: IconButton.styleFrom(
        backgroundColor: appColors.viewfinderControl,
        foregroundColor: appColors.onViewfinder,
      ),
    );
  }
}

/// One SS7 info card: icon tile, heading and body, tappable. Keeps the
/// pre-#470 safety-tip styling (primaryContainer tint, primary icon tile).
class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String body;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(12);
    return Material(
      color: colorScheme.primaryContainer.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: colorScheme.primaryContainer),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: colorScheme.onPrimary, size: 20),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                title,
                style: AppTypography.labelBold.copyWith(
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                body,
                style: AppTypography.bodySm.copyWith(
                  color: colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CornerPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final bool topLeft;
  final bool topRight;
  final bool bottomLeft;
  final bool bottomRight;

  _CornerPainter({
    required this.color,
    required this.strokeWidth,
    this.topLeft = false,
    this.topRight = false,
    this.bottomLeft = false,
    this.bottomRight = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final path = Path();

    if (topLeft) {
      path.moveTo(0, size.height);
      path.lineTo(0, 0);
      path.lineTo(size.width, 0);
    } else if (topRight) {
      path.moveTo(0, 0);
      path.lineTo(size.width, 0);
      path.lineTo(size.width, size.height);
    } else if (bottomLeft) {
      path.moveTo(0, 0);
      path.lineTo(0, size.height);
      path.lineTo(size.width, size.height);
    } else if (bottomRight) {
      path.moveTo(0, size.height);
      path.lineTo(size.width, size.height);
      path.lineTo(size.width, 0);
    }

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}