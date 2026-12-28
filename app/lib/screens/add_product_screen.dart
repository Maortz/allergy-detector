import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/app_keys.dart';
import '../core/app_services.dart';
import '../core/app_services_scope.dart';
import '../models/add_product_origin.dart';
import '../models/allergen.dart';
import '../models/allergen_declaration.dart';
import '../models/product.dart';
import '../models/user_profile.dart';
import '../services/add_product_save_controller.dart';
import '../services/duplicate_barcode_checker.dart';
import '../services/feedback_service.dart';
import '../services/product_photo_service.dart';
import '../services/product_photo_uploads.dart';
import '../services/product_service.dart';
import '../services/report_image_bytes.dart';
import '../services/scanner_service.dart';
import '../widgets/add_product_save_status.dart';
import '../widgets/allergen_card.dart';
import '../widgets/allergen_declaration_summary.dart';
import '../widgets/allergen_categories.dart';
import '../widgets/e2e_target.dart';
import '../widgets/photo_upload_card.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../utils/app_dialogs.dart';
import '../utils/app_toast.dart';
import '../utils/grid_layout.dart';
import '../utils/gtin.dart';
import '../utils/photo_pick.dart';
import '../utils/text_scale.dart';
import 'add_product_success_screen.dart';
import 'product_details.dart';
import 'product_report_route.dart';

/// Upper bound on the step-1 scanner card height. Without it the 16:9 viewport
/// stretches to the full container width on wide (web/tablet) layouts and
/// balloons to ~675px tall (issue #332). Phone widths fall well under this cap,
/// so the clamp is a no-op there.
const double _kScannerCardMaxHeight = 200;

class AddProductWizard extends StatefulWidget {
  final List<Allergen> allergens;
  final List<String> brands;

  /// Invoked when the user taps retry on the empty-catalog error state (steps
  /// 3/4). The catalog is owned by [AppShell]; if no handler is wired the retry
  /// button is hidden and the error message stands on its own.
  final VoidCallback? onRetryCatalog;

  /// Injected for tests; defaults to a Supabase-backed [ProductService].
  final ProductService? productService;

  /// Uploads the step-2 photos on the summary's submit (spec §7.3, #648). Null
  /// means a [ProductPhotoService] on `Supabase.instance`, built only when a
  /// photo is uploaded; tests inject a fake.
  final ProductPhotoUploader? photoUploader;

  /// Wired by the host; returns to the tab the flow started from ([origin]);
  /// the name predates #643. If null, falls back to a single
  /// `Navigator.maybePop()` which lands the user wherever the wizard was
  /// pushed from — fine for a screen that pushed the wizard directly,
  /// but spec-incorrect for any deep-link/external entry.
  final VoidCallback? onReturnToCommunity;

  /// Optional scanner-service override. Tests inject a pre-configured service so
  /// the camera path is exercised without real hardware; production passes null
  /// and a fresh [ScannerService] is created in [State.initState].
  final ScannerService? scannerService;

  /// Stores product reports from the duplicate-barcode redirect (§7.5): the
  /// toast's "דווח על טעות" action and the details screen it opens. Injected
  /// for tests; null uses a Supabase-backed [FeedbackService] (see
  /// `productReportRoute`).
  final FeedbackService? feedbackService;

  /// The signed-in user's profile, forwarded to [AddProductSuccessScreen] so
  /// its DD-8 brand-bar avatar shows the user's initial or photo (#550). Null
  /// keeps the person-icon fallback.
  final UserProfile? profile;

  /// Barcode the Scan tab could not find (#643): shown in the step-1 field.
  /// Not looked up again (the scan just did), and not counted as unsaved
  /// input until the user edits it.
  final String? initialBarcode;

  /// Where the wizard was opened from; forwarded to the success screen, whose
  /// CTA and active tab follow it (#643).
  final AddProductOrigin origin;

  /// Optional factory wrapping the [MobileScanner] widget. In production this is
  /// null and the real [MobileScanner] is mounted; tests inject a no-op builder
  /// to avoid platform-channel camera init in the test VM.
  @visibleForTesting
  final Widget Function(
    MobileScannerController controller,
    Widget Function(BuildContext, MobileScannerException) errorBuilder,
  )? mobileScannerBuilder;

  const AddProductWizard({
    super.key,
    required this.allergens,
    this.brands = const [],
    this.onRetryCatalog,
    this.productService,
    this.photoUploader,
    this.onReturnToCommunity,
    this.scannerService,
    this.feedbackService,
    this.profile,
    this.initialBarcode,
    this.origin = AddProductOrigin.community,
    this.mobileScannerBuilder,
  });

  @override
  State<AddProductWizard> createState() => AddProductWizardState();
}

class AddProductWizardState extends State<AddProductWizard> {
  static const int _totalSteps = 4;

  /// The summary before sending, after step 4 (#687). Not a numbered step:
  /// the app-bar subtitle reads [summarySubtitle] and the progress bar stays
  /// full.
  static const int summaryStep = 5;

  /// App-bar subtitle on the summary, instead of "שלב N מתוך 4" (#687).
  static const String summarySubtitle = 'סיכום ואישור';

  /// The summary's heading (#687).
  static const String summaryHeading = 'האם הרשימה תואמת לתווית?';

  /// The summary's intro under the heading (#687).
  static const String summaryIntro =
      'כך יישמר המוצר. השוו כל אלרגן לרשימת הרכיבים ולתיבת האלרגנים שעל האריזה.';

  /// The summary's required label-comparison checkbox (#687).
  static const String summaryConfirmLabel =
      'השוויתי את הרשימה לתווית שעל האריזה, והיא נכונה';

  /// Tooltip / semantics label of the app-bar ✕ that exits the wizard (#473).
  static const String wizardCloseTooltip = 'יציאה מהוספת מוצר';

  /// Toast shown when the step-1 barcode already exists (spec §7.5, #507).
  static const String duplicateBarcodeToast =
      'המוצר כבר קיים במאגר. הנה הפרטים שלו.';

  /// Action on the duplicate-barcode toast; opens the report form (§7.5).
  static const String reportMistakeLabel = 'דווח על טעות';

  /// Step-1 barcode error when the barcode belongs to a removed product
  /// (#713). Also the summary's submit guard (#687).
  static const String removedBarcodeError =
      'המוצר עם הברקוד הזה הוסר מהמאגר, ולכן אי אפשר להוסיף אותו שוב.';

  /// Sentinel dropdown value for the "add a new vendor" entry — kept distinct
  /// from any real brand name and from the null placeholder (#266).
  static const String _addVendorSentinel = '__add_new_vendor__';

  /// Step-2 front photo tile (#648).
  static const String frontPhotoLabel = 'חזית המוצר';
  static const String frontPhotoHint = 'ודאו שהלוגו והשם ברורים';

  /// Step-2 label photo tile: the evidence every check compares against
  /// (community-verification design D6 / 4.4, #648).
  static const String labelPhotoLabel = 'רשימת רכיבים ותיבת אלרגנים';
  static const String labelPhotoHint =
      'צלמו מקרוב ובחדות את רשימת הרכיבים יחד עם תיבת האלרגנים';

  /// Step-2 note on what stays unchecked (#648).
  static const String uncheckedNote =
      'מוצר בלי ברקוד או בלי תמונה של התווית יישאר במצב "לא נבדק".';

  /// Summary banner when a photo upload failed on submit (#648).
  static const String photoUploadFailedMessage =
      'העלאת תמונה נכשלה, והמוצר עוד לא נשלח. אפשר לנסות שוב או לשלוח בלי התמונה שנכשלה.';

  /// Summary banner when a picked photo is not a supported image (#648).
  static const String photoUnsupportedMessage =
      'סוג התמונה אינו נתמך, והמוצר עוד לא נשלח. אפשר לבחור תמונה אחרת בשלב 2 או לשלוח בלי התמונה.';

  /// The summary photo banner's actions (#648).
  static const String retryPhotosLabel = 'נסה שוב';
  static const String sendWithoutPhotoLabel = 'שליחה בלי התמונה';

  /// Summary banner when a save request passed its time limit (#703). The
  /// save may have committed, and a retry sends the same request id, so it
  /// says that a change made now does not reach an already saved product.
  static const String weakConnectionMessage =
      'החיבור חלש ולא התקבלה תשובה מהשרת. ייתכן שהמוצר כבר נשמר: ניסיון חוזר לא ישמור אותו פעמיים, וגם לא יעדכן אותו בשינויים שתעשה עכשיו. הפרטים והתמונות נשארו כאן.';

  /// Summary photo banner when a photo upload passed its time limit (#703).
  static const String photoTimeoutMessage =
      'החיבור חלש והעלאת התמונה לא הסתיימה בזמן, והמוצר עוד לא נשלח. אפשר לנסות שוב או לשלוח בלי התמונה.';

  /// Summary banner after the user stopped waiting for the save (#703). Like
  /// [weakConnectionMessage], it says that a change made now does not reach
  /// an already saved product.
  static const String stoppedWaitingMessage =
      'הפסקנו לחכות לתשובה. ייתכן שהמוצר כבר נשמר: ניסיון חוזר לא ישמור אותו פעמיים, וגם לא יעדכן אותו בשינויים שתעשה עכשיו. הפרטים והתמונות נשארו כאן.';

  /// Summary banner after the user stopped waiting while the photos were
  /// still uploading (PR #741 review). No save request was sent in that
  /// phase, so unlike [stoppedWaitingMessage] it says the product was not
  /// sent, in the style of [photoTimeoutMessage].
  static const String stoppedWaitingForPhotosMessage =
      'הפסקנו לחכות להעלאת התמונות, והמוצר עוד לא נשלח. הפרטים והתמונות נשארו כאן, ואפשר לנסות שוב.';

  /// Summary banner when a request before the save (the brand lookup or
  /// insert) passed its time limit (PR #741 review). The product was not
  /// sent, so unlike [weakConnectionMessage] a retry applies any change.
  static const String notSentTimeoutMessage =
      'החיבור חלש ולא התקבלה תשובה מהשרת, והמוצר עוד לא נשלח. הפרטים והתמונות נשארו כאן, ואפשר לנסות שוב.';

  /// Summary banner after the user stopped waiting before the save request
  /// was sent (the brand lookup was still running, PR #741 review).
  static const String stoppedWaitingNotSentMessage =
      'הפסקנו לחכות לתשובה, והמוצר עוד לא נשלח. הפרטים והתמונות נשארו כאן, ואפשר לנסות שוב.';

  /// The picked photos, their uploaded paths and upload errors (#648).
  final ProductPhotoUploads _photos = ProductPhotoUploads();
  final ImagePicker _imagePicker = ImagePicker();
  late final ProductPhotoUploader _photoUploader =
      widget.photoUploader ?? ProductPhotoService(Supabase.instance.client);
  late final ProductService _productService =
      widget.productService ?? ProductService(Supabase.instance.client);

  /// The save's phase, its stop-waiting offer and the request id every attempt of this wizard sends (#703).
  final AddProductSaveController _save = AddProductSaveController();

  /// Looks the step-1 barcode up so a known product redirects to its details
  /// instead of being added twice (spec §5 / §7.5, #507).
  late final DuplicateBarcodeChecker _duplicateChecker;

  /// Set once the wizard has redirected to an existing product, so a second
  /// match during the route transition cannot push another details route.
  bool _redirectedToExisting = false;

  /// A duplicate that matched while another route (the D-1 exit dialog, the
  /// add-brand dialog, the brand dropdown) covered the wizard. Redirecting
  /// then would replace that overlay instead of the wizard, so the redirect
  /// waits until the wizard is the current route again
  /// ([didChangeDependencies]). Cleared whenever the barcode changes.
  Product? _deferredDuplicate;

  /// Local, mutable copy of the injected vendor list so a vendor created inline
  /// (#266) immediately appears in the dropdown.
  late List<String> _brands;

  int _currentStep = 1;

  /// The wizard body's scroll view, shared by every step. [_goToStep] resets
  /// it so a step never opens at the previous step's offset (PR #740 review).
  final _bodyScrollController = ScrollController();

  final _nameController = TextEditingController();
  final _barcodeController = TextEditingController();
  final FocusNode _barcodeFocus = FocusNode();

  /// True while the barcode field holds a scanned or pre-filled value (not
  /// typed), so its error shows at once instead of after the field loses
  /// focus (#679). Typing clears it.
  bool _barcodeFromScan = false;

  /// Canonical barcode the step-1 check reported as belonging to a removed
  /// product (#713). The error is derived from it, so editing the field
  /// clears it and re-entering the same number shows it again at once.
  String? _removedBarcode;

  final _imageUrlController = TextEditingController();
  final _ingredientsUrlController = TextEditingController();
  String? _selectedBrand;
  /// The step-3 / step-4 allergen marks, one per allergen (#687).
  AllergenDeclaration _declaration = const AllergenDeclaration.empty();

  /// The summary's "compared with the label" checkbox (#687). Cleared on
  /// every step change, so a confirmation always belongs to the list on
  /// screen.
  bool _labelConfirmed = false;

  /// True once the user has tried to leave step 1 with invalid input. Inline
  /// validation errors (spec §7.6) stay hidden until then, so a pristine form
  /// doesn't open with red error copy on first paint. Once shown, a field's
  /// error clears reactively as soon as that field becomes valid.
  bool _step1Submitted = false;

  /// Step-1 required fields per spec §7.6: product name (non-empty after trim)
  /// and brand (a selection). Barcode stays optional (manual-entry path), but
  /// a non-empty one must be a valid, non-in-store product barcode (#679).
  bool get _nameValid => _nameController.text.trim().isNotEmpty;
  bool get _brandValid => _selectedBrand != null;
  BarcodeProblem? get _barcodeProblem =>
      Gtin.problemForAdding(_barcodeController.text);
  bool get _barcodeRemoved =>
      _removedBarcode != null &&
      Gtin.canonical(_barcodeController.text) == _removedBarcode;
  bool get _barcodeValid => _barcodeProblem == null && !_barcodeRemoved;
  bool get _step1Valid => _nameValid && _brandValid && _barcodeValid;

  /// The barcode field's error (#679): shown right after a scan or for a
  /// pre-filled value, and for typed input only once the field loses focus,
  /// so a number is not flagged while it is still being typed. A removed
  /// product's barcode (#713) shows regardless of focus: it is a server
  /// answer after the debounce, not half-typed input.
  String? get _barcodeErrorText {
    final problem = _barcodeProblem;
    if (problem != null) {
      if (_barcodeFromScan || !_barcodeFocus.hasFocus) return problem.message;
      return null;
    }
    if (_barcodeRemoved) return removedBarcodeError;
    return null;
  }

  bool _isSubmitting = false;
  String? _submitError;

  /// Whether the summary's send actions are enabled: "סיום ושליחה" and the
  /// photo banner's "נסה שוב" / "שליחה בלי התמונה" (#687). A failed photo
  /// keeps its banner after the user steps back and returns, but the step
  /// change cleared the label confirmation, so the actions wait for it again
  /// (PR #740 review).
  bool get _canSubmit => !_isSubmitting && _labelConfirmed;

  /// Summary photo banner copy while a photo's last upload has failed (#648).
  /// Derived from [_photos] rather than stored, so a photo retried, replaced
  /// or skipped on step 2 clears it (PR #697 review). Hidden while a submit
  /// is in flight. Exclusive with [_submitError]: a save is only attempted
  /// once every photo uploaded.
  String? get _photoError {
    if (_isSubmitting) return null;
    final failed = _photos.failedSlots;
    if (failed.isEmpty) return null;
    bool anyFailedWith<T>() => failed.any((slot) => _photos.error(slot) is T);
    if (anyFailedWith<UnsupportedReportImageException>()) {
      return photoUnsupportedMessage;
    }
    if (anyFailedWith<TimeoutException>()) return photoTimeoutMessage;
    return photoUploadFailedMessage;
  }

  /// Barcode scanner. Null until [initState] completes; after initialisation
  /// the controller is non-null on every platform, including web. The live
  /// viewport renders only while its [ScannerService.controller] is non-null
  /// and the camera is not denied.
  ScannerService? _scannerService;

  /// App-wide services (issue #430): camera gate and injected barcodes.
  late final AppServices _services;

  /// Detaches this wizard from [AppServices.injectedBarcodes] (E2E only).
  VoidCallback? _detachInjectedBarcodes;

  /// Set when the OS reports camera permission was denied. Routed here via
  /// [MobileScanner.errorBuilder] so the degraded card is shown.
  bool _cameraDenied = false;

  /// Set when the OS reports camera permission is *permanently* denied (the
  /// user picked "don't ask again" / revoked it in Settings). In that state a
  /// fresh permission request is a no-op, so the denied card deep-links to
  /// system settings instead of offering a retry that silently does nothing.
  bool _cameraPermanentlyDenied = false;

  /// Jumps the wizard to [step] without walking the form (tests only).
  @visibleForTesting
  void goToStepForTest(int step) => _goToStep(step);

  /// Puts [photo] in [slot] as a pick would, without the platform picker
  /// (tests only). Nothing uploads until submit.
  @visibleForTesting
  void selectPhotoForTest(ProductPhotoSlot slot, XFile photo) =>
      setState(() => _photos.select(slot, photo));

  /// The wizard's photo state (tests only).
  @visibleForTesting
  ProductPhotoUploads get photosForTest => _photos;

  @visibleForTesting
  Set<String> get containsAllergenIds => _declaration.contains;

  @visibleForTesting
  Set<String> get mayContainAllergenIds => _declaration.mayContain;

  @override
  void initState() {
    super.initState();
    _services = AppServicesScope.of(context);
    _brands = List<String>.from(widget.brands);
    // Setting `text` does not fire `onChanged`, so no duplicate lookup runs.
    final initial = widget.initialBarcode;
    if (initial != null && initial.isNotEmpty) {
      _barcodeController.text = initial;
      _barcodeFromScan = true;
    }
    _barcodeFocus.addListener(_onBarcodeFocusChanged);
    // The closure keeps `_productService` lazy: a wizard that never sees a
    // GTIN-shaped barcode never touches `Supabase.instance`.
    _duplicateChecker = DuplicateBarcodeChecker(
      lookup: (code) => _productService.searchProduct(code),
      isRemoved: (code) => _productService.isRemovedBarcode(code),
      onDuplicate: _redirectToExistingProduct,
      onRemoved: _showRemovedBarcode,
    );
    // Initialise the scanner on every platform. On web mounting the
    // [MobileScanner] viewport triggers the browser's camera-permission prompt
    // (issue #332); a denial routes through [onScannerError] to the recovery
    // card while the manual barcode field stays usable. E2E runs (issue #430)
    // disable the camera and inject barcodes instead.
    if (_services.cameraEnabled) {
      _scannerService = widget.scannerService ?? ScannerService();
      _scannerService!.initialize();
    }
    _detachInjectedBarcodes = _services.injectedBarcodes?.attach(
      (code) => _handleBarcodeScan(
        BarcodeCapture(barcodes: [Barcode(rawValue: code)]),
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Subscribes to the route's isCurrent, so closing an overlay re-runs this
    // and a deferred duplicate redirect (#507) can fire.
    final isCurrent = ModalRoute.isCurrentOf(context) ?? false;
    final deferred = _deferredDuplicate;
    if (isCurrent && deferred != null) {
      _deferredDuplicate = null;
      // Navigating during build is not allowed; redirect after this frame.
      // [_redirectToExistingProduct] re-checks every guard at that point.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _redirectToExistingProduct(deferred),
      );
    }
  }

  @override
  void didUpdateWidget(AddProductWizard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.brands, widget.brands)) {
      _brands = List<String>.from(widget.brands);
    }
  }

  @override
  void dispose() {
    _bodyScrollController.dispose();
    _nameController.dispose();
    _save.dispose();
    _duplicateChecker.dispose();
    _barcodeController.dispose();
    _barcodeFocus
      ..removeListener(_onBarcodeFocusChanged)
      ..dispose();
    _imageUrlController.dispose();
    _ingredientsUrlController.dispose();
    _detachInjectedBarcodes?.call();
    _scannerService?.dispose();
    super.dispose();
  }

  /// Rebuilds so the barcode error appears once the field loses focus (#679).
  void _onBarcodeFocusChanged() {
    if (mounted) setState(() {});
  }

  /// Routes camera errors surfaced by [MobileScanner.errorBuilder]. A
  /// permission denial flips [_cameraDenied] so the card degrades to the
  /// placeholder. The state mutation is deferred to the next frame because
  /// `errorBuilder` runs during [MobileScanner]'s build, and a synchronous
  /// `setState` there throws "setState() called during build".
  @visibleForTesting
  void onScannerError(MobileScannerException error) {
    if (ScannerService.isPermissionDenied(error.errorCode) && !_cameraDenied) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_cameraDenied) {
          setState(() => _cameraDenied = true);
          // Resolve whether the denial is permanent so the CTA can deep-link to
          // system settings instead of re-prompting (a no-op once the user
          // picked "don't ask again"). Async — the denied card renders
          // immediately with the retry CTA and upgrades once this resolves.
          _resolvePermanentDenial();
        }
      });
    }
  }

  /// Queries the OS for whether camera permission is permanently denied and
  /// updates the denied card's CTA accordingly. Failures are swallowed — the
  /// card simply keeps the plain retry CTA.
  Future<void> _resolvePermanentDenial() async {
    // The browser has no "don't ask again" deep-link to system settings, so the
    // recovery card stays on its plain retry CTA on web.
    if (kIsWeb) return;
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
  /// card — lets a user who has since granted permission in OS settings
  /// recover without leaving the wizard.
  void _retryCameraPermission() {
    _scannerService?.restart();
    setState(() {
      _cameraDenied = false;
      _cameraPermanentlyDenied = false;
    });
  }

  /// Test seam mirroring [MobileScanner.onDetect].
  @visibleForTesting
  void handleBarcodeScan(BarcodeCapture capture) => _handleBarcodeScan(capture);

  /// Applies a scanned barcode to the manual barcode field (issue #265 AC:
  /// "User can scan a barcode to pre-fill the product barcode field").
  void _handleBarcodeScan(BarcodeCapture capture) {
    // Only a valid product barcode reaches the field (#679): a QR code, a
    // wrong check digit or a wrong length is ignored, and a UPC-A is shown in
    // its 13-digit form.
    final barcode = ScannerService.retailBarcodeOf(capture);
    if (barcode == null) return;
    // The same barcode fires across several consecutive frames while it stays
    // in view; skip the redundant setState once the field already holds it.
    if (_barcodeController.text == barcode) return;
    setState(() {
      _barcodeController.text = barcode;
      _barcodeFromScan = true;
    });
    // Scans (and E2E-injected barcodes) skip the typing debounce (§7.5).
    _checkDuplicate(barcode, immediate: true);
  }

  /// Feeds the step-1 barcode to the §7.5 duplicate lookup. A new value
  /// supersedes any redirect still waiting for an overlay to close.
  void _checkDuplicate(String barcode, {bool immediate = false}) {
    _deferredDuplicate = null;
    _duplicateChecker.check(barcode, immediate: immediate);
  }

  /// Spec §5 "Product already in DB" / §7.5 (#507): the step-1 barcode belongs
  /// to an existing product, so the wizard is replaced by that product's
  /// details with an info toast whose "דווח על טעות" action opens the report
  /// form. `pushReplacement` bypasses the wizard's [PopScope], so no exit
  /// dialog appears. Runs at most once, and only while still on step 1 (a
  /// later redirect would throw away the user's step 2-4 input).
  ///
  /// `pushReplacement` replaces the topmost route, so while an overlay covers
  /// the wizard the redirect is deferred to [_deferredDuplicate] and retried
  /// once the wizard is current again. If the overlay ends the wizard (D-1
  /// "צא") the redirect is dropped; the summary's `23505` banner stays the
  /// fallback.
  void _redirectToExistingProduct(Product product) {
    if (!mounted || _redirectedToExisting || _currentStep != 1) return;
    if (!(ModalRoute.isCurrentOf(context) ?? false)) {
      _deferredDuplicate = product;
      return;
    }
    _redirectedToExisting = true;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    navigator.pushReplacement(
      MaterialPageRoute(
        builder: (_) => ProductDetailsScreen(
          product: product,
          userProfile: widget.profile ?? const UserProfile(),
          allergenCatalog: widget.allergens,
          feedbackService: widget.feedbackService,
        ),
      ),
    );
    final feedbackService = widget.feedbackService;
    AppToast.info(
      context,
      duplicateBarcodeToast,
      messenger: messenger,
      action: SnackBarAction(
        label: reportMistakeLabel,
        // Same stored report as ProductDetailsScreen's report row (#509).
        onPressed: () => navigator.push(
          productReportRoute(product, feedbackService: feedbackService),
        ),
      ),
    );
  }

  /// The step-1 barcode belongs to a removed product (spec §5 "Barcode of a
  /// removed product", #713): the field shows why it cannot be added.
  void _showRemovedBarcode(String barcode) {
    if (!mounted) return;
    setState(() => _removedBarcode = barcode);
  }

  /// Moves to [step] (1..4 or [summaryStep]) and clears the summary's label
  /// confirmation (#687), so it is always given for the list on screen.
  ///
  /// The new step opens scrolled to its top (PR #740 review): every step
  /// shares one body scroll view, and the CTAs that change step sit at the
  /// bottom, so the offset would otherwise carry over and hide the start of
  /// the next step, e.g. the summary's heading and its "nothing marked" note.
  void _goToStep(int step) {
    if (_bodyScrollController.hasClients) _bodyScrollController.jumpTo(0);
    setState(() {
      _currentStep = step;
      _labelConfirmed = false;
    });
  }

  void _nextStep() {
    if (_currentStep < summaryStep) {
      _goToStep(_currentStep + 1);
    }
  }

  /// Step-2 skip handler (spec §7.4 / S2-9): "דילוג והזנה ידנית" discards any
  /// photos the user added and advances to step 3 with both photo fields null —
  /// distinct from "המשך", which keeps the selected photos. Photos are optional
  /// (§2), so neither control is gated (#330).
  void _skipPhotos() {
    setState(_photos.clear);
    _nextStep();
  }

  /// Step-1 Continue handler (spec §7.6). The Continue button is disabled
  /// (`onPressed: null`) until [_step1Valid], so this only ever runs once the
  /// required fields (product name + brand) are valid; it advances to step 2.
  void _continueFromStep1() => _nextStep();

  void _prevStep() {
    if (_currentStep > 1) {
      _goToStep(_currentStep - 1);
    }
  }

  /// True once the user has entered anything worth losing — used to gate the
  /// exit-confirmation prompt when leaving the wizard from step 1 (issue #328).
  bool get _hasUnsavedData =>
      _nameController.text.trim().isNotEmpty ||
      // An untouched pre-filled barcode (#643) is not the user's input.
      _barcodeController.text.trim() != (widget.initialBarcode ?? '').trim() ||
      _selectedBrand != null ||
      !_declaration.isEmpty ||
      _photos.hasPhotos;

  /// Handles the system back gesture (issue #328; the app bar has no back
  /// arrow since #473 — its ✕ calls [_maybeExitWizard] directly). On any
  /// step past the first it walks back one step (preserving entered data)
  /// rather than tearing down the whole wizard route; on step 1 it exits the
  /// wizard, prompting for confirmation first if data would be lost.
  ///
  /// Ignored while a submit is in flight (#554), like the disabled footer
  /// "חזרה" and app-bar ✕: stepping back can't cancel the write, and a
  /// failure's error banner is only built on the summary (#687).
  Future<void> _onBackPressed() async {
    if (_isSubmitting) return;
    if (_currentStep > 1) {
      _prevStep();
      return;
    }
    await _maybeExitWizard();
  }

  /// Exits the wizard (system back on step 1, or the app-bar ✕ on any step,
  /// #473). If the form is dirty, confirms first with the shared D-1 dialog
  /// (`showWizardExitDialog`, `_dialogs.md` D-1) so an accidental tap doesn't
  /// silently discard the user's input (AC#3).
  Future<void> _maybeExitWizard() async {
    if (_hasUnsavedData && !await showWizardExitDialog(context)) return;
    if (!mounted) return;
    // Direct pop bypasses the PopScope guard (it only gates system/AppBar
    // maybePop), so there's no re-prompt loop.
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  Future<void> _submit() async {
    // Nothing is sent before the label comparison is confirmed; the button
    // is disabled too (#687).
    if (!_labelConfirmed) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _submitError = 'יש להזין שם מוצר (שלב 1)');
      return;
    }
    final barcodeProblem = _barcodeProblem;
    if (barcodeProblem != null) {
      setState(() => _submitError = barcodeProblem.message);
      return;
    }
    if (_barcodeRemoved) {
      setState(() => _submitError = removedBarcodeError);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submitError = null;
    });

    // Upload the step-2 photos first (spec §7.3, #648), front then label. An
    // uploaded photo keeps its path, so a retry after a failed save does not
    // upload it again. A failure keeps all input and saves nothing. Checked
    // with hasPhotos so a submit without photos never builds the uploader.
    if (_photos.hasPhotos) {
      final failed = await _save.run(
        AddProductSavePhase.uploadingPhotos,
        _photos.uploadPending(_photoUploader),
      );
      if (!mounted) return;
      if (failed.isNotEmpty) {
        for (final slot in failed) {
          debugPrint('${slot.name} photo upload failed: ${_photos.error(slot)}');
        }
        // The banner copy is derived from the failed slots ([_photoError]).
        _save.end();
        setState(() => _isSubmitting = false);
        return;
      }
    }

    try {
      final service = _productService;
      final pendingSave = service.addProduct(
        nameHe: name,
        brandName: _selectedBrand,
        // Canonical (#679): a UPC-A is sent in its 13-digit form; an empty
        // barcode is null.
        barcode: Gtin.canonical(_barcodeController.text),
        containAllergenIds: _declaration.contains.toList(),
        mayContainAllergenIds: _declaration.mayContain.toList(),
        imageUrl: _photos.uploadedPath(ProductPhotoSlot.front),
        labelPhotoPath: _photos.uploadedPath(ProductPhotoSlot.label),
        // Same id on every attempt of this wizard (#703): a retry after a lost answer returns the product the first attempt saved.
        requestId: _save.requestId,
        // Tells "הפסקת המתנה" whether the save may have reached the server.
        onSaveSent: _save.saveSentReporter(),
      );
      await _save.run(AddProductSavePhase.saving, pendingSave);

      if (!mounted) return;
      _save.end();
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (ctx) => AddProductSuccessScreen(
            profile: widget.profile,
            origin: widget.origin,
            onReturnToCommunity: widget.onReturnToCommunity ??
                () => Navigator.of(ctx).maybePop(),
          ),
        ),
      );
    } catch (e, st) {
      debugPrint('addProduct failed: $e\n$st');
      if (!mounted) return;
      _save.end();
      setState(() {
        _isSubmitting = false;
        _submitError = _friendlySubmitError(e);
      });
    }
  }

  /// Branches the user-facing copy on common failure modes — the most
  /// frequent once the live `products` table is wired (duplicate barcode,
  /// connectivity drops). Falls back to a generic retry copy otherwise.
  String _friendlySubmitError(Object error) {
    // The save was sent and passed its time limit (#703): it may have
    // committed, and the request id makes a retry safe.
    if (error is AddProductNoAnswerException) return weakConnectionMessage;
    // A request before the save (brand lookup/insert) passed its time limit:
    // nothing was saved (PR #741 review).
    if (error is TimeoutException) return notSentTimeoutMessage;
    // The server refused the barcode (#679): BC001 invalid, BC002 in-store.
    if (error is PostgrestException) {
      final problem = BarcodeProblem.fromServerCode(error.code);
      if (problem != null) return problem.message;
    }
    if (error is PostgrestException && error.code == '23505') {
      return 'מוצר עם הברקוד הזה כבר קיים';
    }
    // No session (PR #623 review): the pre-flight sign-in failed, or the RPC
    // refused a call without one (42501). Nothing was saved.
    if (error is AddProductSessionException ||
        (error is PostgrestException && error.code == '42501')) {
      return 'לא הצלחנו להתחבר לשרת, ולכן המוצר לא נשמר. בדוק את החיבור ונסה שוב.';
    }
    final msg = error.toString().toLowerCase();
    if (msg.contains('socketexception') ||
        msg.contains('connection') ||
        msg.contains('network') ||
        msg.contains('timeout')) {
      return 'אין חיבור לאינטרנט. בדוק את החיבור ונסה שוב.';
    }
    return 'אירעה שגיאה בשמירת המוצר. נסה שוב.';
  }

  /// "שליחה בלי התמונה" on the summary photo banner (#648): drops the photos
  /// whose upload failed and submits again with the rest. Without the label
  /// confirmation it does nothing, so no photo is dropped by a send that
  /// [_submit] would refuse (#687).
  Future<void> _sendWithoutFailedPhotos() async {
    if (!_labelConfirmed) return;
    setState(_photos.dropFailed);
    await _submit();
  }

  /// "הפסקת המתנה" (#703): the save may still finish on the server, so its
  /// late answer is dropped ([AddProductSaveController.stopWaiting]) and the
  /// wizard unlocks with every input and photo; a retry sends the same
  /// request id and cannot save the product twice (nor change one the first
  /// attempt saved, which [stoppedWaitingMessage] says). Stopped before the
  /// save request was sent (while the photos upload, or during the brand
  /// lookup), the banner says the product was not sent
  /// ([stoppedWaitingForPhotosMessage], [stoppedWaitingNotSentMessage]).
  void _stopWaiting() {
    // Read before stopWaiting(), which resets the phase and saveSent.
    final message = switch (_save.phase) {
      AddProductSavePhase.uploadingPhotos => stoppedWaitingForPhotosMessage,
      AddProductSavePhase.saving when !_save.saveSent =>
        stoppedWaitingNotSentMessage,
      AddProductSavePhase.saving ||
      AddProductSavePhase.idle =>
        stoppedWaitingMessage,
    };
    _save.stopWaiting();
    setState(() {
      _isSubmitting = false;
      _submitError = message;
    });
  }

  /// Picks a photo for [slot] from the camera or the gallery (spec §7.6: the
  /// source sheet; gallery only on web), downscaled to the slot's size (#648).
  /// Nothing uploads until submit.
  /// A failed pick (a refused camera, #698) is told by `pickPhoto` and changes nothing.
  Future<void> _pickPhoto(ProductPhotoSlot slot) async {
    final file = await pickPhoto(
      context,
      picker: _imagePicker,
      maxDimension: slot.maxDimension,
      imageQuality: ProductPhotoSlot.imageQuality,
    );
    if (file == null || !mounted) return;
    setState(() => _photos.select(slot, file));
  }

  /// The step-2 tile's retry (spec §5): uploads [slot]'s photo again. A result
  /// for a photo replaced or cleared meanwhile is discarded (#351).
  Future<void> _retryPhoto(ProductPhotoSlot slot) async {
    await _photos.uploadSlot(slot, _photoUploader);
    final error = _photos.error(slot);
    if (error != null) debugPrint('${slot.name} photo upload failed: $error');
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return PopScope(
      // Only let the route pop directly when we're on step 1 with nothing to
      // lose. Otherwise intercept (system back / predictive back) and route it
      // through the step-back / confirm-exit logic (#328).
      canPop: _currentStep == 1 && !_hasUnsavedData,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _onBackPressed();
      },
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: colorScheme.surface,
          // Wizard chrome (`_components-glossary.md#wizard-chrome`, DD-5,
          // #473): "הוספת מוצר חדש" in titleSm/onSurface with the step
          // subtitle below it, right-aligned (DD-15), and an RTL-trailing ✕
          // that exits the wizard. Stepping back is the footer "חזרה" button
          // or system back (#328), so there is no leading back arrow.
          appBar: AppBar(
            automaticallyImplyLeading: false,
            centerTitle: false,
            title: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'הוספת מוצר חדש',
                  style: AppTypography.titleSm
                      .copyWith(color: colorScheme.onSurface),
                ),
                Text(
                  _currentStep == summaryStep
                      ? summarySubtitle
                      : 'שלב $_currentStep מתוך $_totalSteps',
                  // Glossary #6B7280 grey: `outline` is the closest token.
                  style: AppTypography.labelSmRegular
                      .copyWith(color: colorScheme.outline),
                ),
              ],
            ),
            backgroundColor: colorScheme.surfaceContainerLowest,
            elevation: 0,
            actions: [
              IconButton(
                icon: const Icon(Icons.close),
                tooltip: wizardCloseTooltip,
                color: colorScheme.onSurfaceVariant,
                // Disabled while a submit is in flight, like the footer
                // buttons: exiting can't cancel the write.
                onPressed: _isSubmitting ? null : _maybeExitWizard,
              ),
            ],
          ),
        body: SafeArea(
          child: Column(
            children: [
              _WizardProgress(
                // The summary (#687) shows the full bar, like step 4.
                currentStep:
                    _currentStep > _totalSteps ? _totalSteps : _currentStep,
                totalSteps: _totalSteps,
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _bodyScrollController,
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: E2ETarget(
                    id: AppKeys.wizardStep(_currentStep),
                    child: _buildStep(),
                  ),
                ),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }

  Widget _buildStep() {
    switch (_currentStep) {
      case 1:
        return _buildStep1();
      case 2:
        return _buildStep2();
      case 3:
        return _buildStep3();
      case 4:
        return _buildStep4();
      case summaryStep:
        return _buildSummary();
      default:
        return _buildStep1();
    }
  }

  /// Step-1 scanner card with a tri-state body (any platform, including web):
  /// the live camera viewport when permission is granted and the controller is
  /// ready → [_CameraPermissionDenied] when the OS/browser denied access →
  /// [_CameraUnavailablePlaceholder] before the controller is ready. The manual
  /// barcode field below stays functional in every state (spec §6 / §7.8 #8).
  Widget _buildScannerCard() {
    final controller = _scannerService?.controller;
    // A denied camera degrades to a recovery card. On native a *permanent*
    // denial swaps the retry CTA for a system-settings deep-link (AC#3); the
    // browser has no such deep-link, so web always keeps the plain retry. The
    // manual barcode field below stays usable in either state (issue #332).
    if (_cameraDenied) {
      return _CameraPermissionDenied(
        permanentlyDenied: !kIsWeb && _cameraPermanentlyDenied,
        onOpenSettings: _openCameraSettings,
        onRetry: _retryCameraPermission,
      );
    }
    if (controller == null) {
      return const _CameraUnavailablePlaceholder();
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: _kScannerCardMaxHeight),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: widget.mobileScannerBuilder != null
              ? widget.mobileScannerBuilder!(
                  controller,
                  (ctx, error) {
                    onScannerError(error);
                    return const _CameraUnavailablePlaceholder();
                  },
                )
              : MobileScanner(
                  controller: controller,
                  onDetect: _handleBarcodeScan,
                  errorBuilder: (context, error) {
                    onScannerError(error);
                    return const _CameraUnavailablePlaceholder();
                  },
                  placeholderBuilder: (_) =>
                      const _CameraUnavailablePlaceholder(),
                ),
        ),
      ),
    );
  }

  /// Opens the inline "add new vendor" dialog (#266). On a successful create the
  /// new vendor is appended to [_brands] and auto-selected; on failure an inline
  /// error is shown inside the dialog and the form is left intact (no data loss).
  Future<void> _openAddVendorDialog() async {
    final created = await showDialog<String>(
      context: context,
      builder: (_) => _AddVendorDialog(onCreate: _productService.addBrand),
    );
    if (!mounted || created == null) return;
    setState(() {
      if (!_brands.contains(created)) _brands.add(created);
      _selectedBrand = created;
      _step1Submitted = true;
    });
  }

  Widget _buildStep1() {
    final colorScheme = Theme.of(context).colorScheme;
    final appColors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'סריקת ברקוד',
          style: AppTypography.h3.copyWith(color: colorScheme.onSurface),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'כוון את המצלמה אל הברקוד שעל גבי אריזת המוצר',
          style: AppTypography.bodySm.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        _buildScannerCard(),
        const SizedBox(height: AppSpacing.lg),
        E2ETarget(
          id: AppKeys.wizardBarcode,
          child: TextFormField(
            controller: _barcodeController,
            focusNode: _barcodeFocus,
            // Barcodes are numeric; on web `keyboardType` is only a hint, so
            // the formatter is what actually blocks letters/symbols (#329).
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            // Rebuild so PopScope.canPop re-evaluates `_hasUnsavedData`;
            // without this, a stale `canPop: true` lets the system/predictive
            // back gesture skip the confirm dialog when only the barcode field
            // is filled. A typed barcode also drives the §7.5 duplicate
            // lookup (debounced).
            onChanged: (value) {
              // Typed input shows its error only once the field loses focus.
              setState(() => _barcodeFromScan = false);
              _checkDuplicate(value);
            },
            decoration: InputDecoration(
              labelText: 'מספר ברקוד (ידני)',
              border: const OutlineInputBorder(),
              errorText: _barcodeErrorText,
              errorMaxLines: 3,
              errorStyle: AppTypography.labelSmRegular.copyWith(
                color: appColors.avoid,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        E2ETarget(
          id: AppKeys.wizardName,
          child: TextFormField(
            controller: _nameController,
            // Rebuild on every keystroke so the inline error clears and the
            // Continue button re-enables as soon as the field becomes valid.
            onChanged: (_) => setState(() => _step1Submitted = true),
            decoration: InputDecoration(
              labelText: 'שם המוצר',
              border: const OutlineInputBorder(),
              // Spec §7.6 — error copy below the empty required field, 12 pt
              // Inter Regular #DC2626 (context.colors.avoid).
              errorText:
                  _step1Submitted && !_nameValid ? 'נא למלא שם מוצר' : null,
              errorStyle: AppTypography.labelSmRegular.copyWith(
                color: appColors.avoid,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        E2ETarget(
          id: AppKeys.wizardBrand,
          child: DropdownButtonFormField<String>(
            initialValue: _selectedBrand,
            // Lay the hint / selected brand out at the field's width instead of
            // its intrinsic one, so large text scales wrap inside the field
            // rather than overflow it (#454).
            isExpanded: true,
            // Bundled Inter instead of the Material default family, which the
            // host renders with wide gaps between words (#473).
            style: AppTypography.bodyMd
                .copyWith(color: Theme.of(context).colorScheme.onSurface),
            decoration: InputDecoration(
              labelText: 'מותג / יצרן',
              border: const OutlineInputBorder(),
              errorText:
                  _step1Submitted && !_brandValid ? 'נא לבחור מותג' : null,
              errorStyle: AppTypography.labelSmRegular.copyWith(
                color: appColors.avoid,
              ),
            ),
            items: [
              const DropdownMenuItem(
                value: null,
                child: Text('בחר מותג מהרשימה'),
              ),
              ..._brands.map((brand) => DropdownMenuItem(
                value: brand,
                child: Text(brand),
              )),
              const DropdownMenuItem(
                value: _addVendorSentinel,
                child: Text('➕ הוסף מותג חדש'),
              ),
            ],
            onChanged: (val) {
              if (val == _addVendorSentinel) {
                _openAddVendorDialog();
                return;
              }
              setState(() {
                _selectedBrand = val;
                _step1Submitted = true;
              });
            },
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        E2ETarget(
          id: AppKeys.wizardContinue,
          child: ElevatedButton.icon(
            // Spec §7.6 / issue AC #2 — the Continue button stays disabled
            // (onPressed: null → greyed out, no tap feedback) until both
            // required fields are valid. The name field and brand dropdown
            // each setState on change, so the button re-enables reactively the
            // moment the form becomes valid.
            onPressed: _step1Valid ? _continueFromStep1 : null,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              backgroundColor: colorScheme.primary,
              foregroundColor: colorScheme.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.chevron_right, size: 20),
            label: const Text('המשך'),
          ),
        ),
      ],
    );
  }

  Widget _buildStep2() {
    final colorScheme = Theme.of(context).colorScheme;
    final appColors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // S2-4 — stacked full-width tiles (not side-by-side Row). Each opens
        // the camera or the gallery (§7.6); photos upload on submit (§7.3).
        E2ETarget(
          id: AppKeys.wizardPhotoFront,
          child: PhotoUploadCard(
            onTap: () => _pickPhoto(ProductPhotoSlot.front),
            label: frontPhotoLabel,
            hint: frontPhotoHint,
            imagePath: _photos.photo(ProductPhotoSlot.front)?.path,
            isError: _photos.failed(ProductPhotoSlot.front),
            onRetry: () => _retryPhoto(ProductPhotoSlot.front),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        // The label photo: ingredient list and allergen box (design 4.4).
        E2ETarget(
          id: AppKeys.wizardPhotoLabel,
          child: PhotoUploadCard(
            onTap: () => _pickPhoto(ProductPhotoSlot.label),
            label: labelPhotoLabel,
            hint: labelPhotoHint,
            icon: Icons.receipt_long,
            imagePath: _photos.photo(ProductPhotoSlot.label)?.path,
            isError: _photos.failed(ProductPhotoSlot.label),
            onRetry: () => _retryPhoto(ProductPhotoSlot.label),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        // What stays "לא נבדק" (#648): neutral grey, not a warning.
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: appColors.uncheckedBackground,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline,
                size: 16,
                color: appColors.uncheckedText,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  uncheckedNote,
                  style: AppTypography.bodySm.copyWith(
                    color: appColors.uncheckedText,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        // S2-5 — tip card: #EBF4FF light-blue tint, verbatim text from spec §2
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: appColors.primaryTint,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.lightbulb, color: colorScheme.primary, size: 16),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'כדאי לצלם במקום עם תאורה טובה ולהימנע מהשתקפויות של אור ישיר על האריזה. זה יעזור לנו לנתח את המידע בצורה מדויקת יותר.',
                  style: AppTypography.bodySm.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        // S2-8 — footer: "חזרה" outlined (back) + "המשך" primary (continue)
        Row(
          children: [
            Expanded(
              child: E2ETarget(
                id: AppKeys.wizardBack,
                child: OutlinedButton(
                  onPressed: _prevStep,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    side: BorderSide(color: colorScheme.primary, width: 1.5),
                    foregroundColor: colorScheme.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('חזרה'),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: E2ETarget(
                id: AppKeys.wizardContinue,
                child: ElevatedButton.icon(
                  onPressed: _nextStep,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.chevron_right, size: 18),
                  label: const Text('המשך'),
                ),
              ),
            ),
          ],
        ),
        // S2-9 — skip text link below the footer row
        const SizedBox(height: AppSpacing.sm),
        TextButton(
          onPressed: _skipPhotos,
          child: Text(
            'דילוג והזנה ידנית',
            style: AppTypography.bodySm.copyWith(color: colorScheme.primary),
          ),
        ),
      ],
    );
  }

  Widget _buildStep3() {
    final colorScheme = Theme.of(context).colorScheme;
    final appColors = context.colors;
    if (widget.allergens.isEmpty) {
      return _buildEmptyCatalog();
    }
    final groups = groupAllergensByCategory(widget.allergens);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // S3-3 — section heading + sub-instruction (mirrors step 4 pattern)
        Text(
          'מהם האלרגנים במוצר?',
          textAlign: TextAlign.right,
          style: AppTypography.titleStrong.copyWith(
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'סמן את כל המרכיבים שמופיעים ברשימת הרכיבים',
          textAlign: TextAlign.right,
          style: AppTypography.bodyXs.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // S3-4 — grouped sub-sections (same groupAllergensByCategory as step 4)
        for (final category in kAllergenCategoryOrder)
          if ((groups[category] ?? const []).isNotEmpty) ...[
            Text(
              allergenCategoryTitle(category),
              textAlign: TextAlign.right,
              style: AppTypography.labelBold.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            _buildStep3Grid(groups[category]!),
            const SizedBox(height: AppSpacing.lg),
          ],

        // S3-8 — info note: blue #EBF4FF bg + info icon (not red errorContainer)
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: appColors.primaryTint,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info, color: colorScheme.primary, size: 16),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'סמן בדיוק את האלרגנים המצוינים ברשימת הרכיבים של המוצר',
                  style: AppTypography.bodySm.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xl),

        // S3-9 — two-button footer: "חזרה" outlined + "המשך" primary w/ forward chevron (chevron_right, renders left in RTL)
        Row(
          children: [
            Expanded(
              child: E2ETarget(
                id: AppKeys.wizardBack,
                child: OutlinedButton(
                  onPressed: _prevStep,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    side: BorderSide(color: colorScheme.primary, width: 1.5),
                    foregroundColor: colorScheme.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('חזרה'),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: E2ETarget(
                id: AppKeys.wizardContinue,
                child: ElevatedButton.icon(
                  onPressed: _nextStep,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.chevron_right, size: 18),
                  label: const Text('המשך'),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Step-3 allergen grid: 2 columns, DD-13 chip style (bordered+badge via AllergenCard).
  /// No locked state (step 3 is the "contains" step; step 4 locks step-3 picks).
  Widget _buildStep3Grid(List<Allergen> allergens) {
    return LayoutBuilder(
      builder: (context, constraints) => GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        // Phones keep 2 columns; wide layouts add columns so tiles don't
        // stretch (#473).
        crossAxisCount: wizardAllergenGridColumns(constraints.maxWidth),
        mainAxisSpacing: AppSpacing.sm,
        crossAxisSpacing: AppSpacing.sm,
        childAspectRatio: allergenTileAspectRatio(1.6, textScaleOf(context)),
        children: allergens.map((allergen) {
          final isSelected = _declaration.contains.contains(allergen.id);
          return E2ETarget(
            id: AppKeys.wizardContainsAllergen(allergen.id),
            child: AllergenCard(
              allergen: allergen,
              isSelected: isSelected,
              onTap: () {
                setState(() {
                  // Marking "contains" clears a step-4 "may contain" mark:
                  // one group per allergen (#687).
                  _declaration = _declaration.toggleContains(allergen.id);
                  _submitError = null;
                });
              },
            ),
          );
        }).toList(),
      ),
    );
  }

  // Step 4 — "May Contain". Spec: add-product-step-4-may-contain.md §7.9
  // (covers S4-1..S4-6, S4-9). Step 4 does not send: "המשך" continues to the
  // summary before sending (§7.10, #687), which holds the submit.
  Widget _buildStep4() {
    final colorScheme = Theme.of(context).colorScheme;
    if (widget.allergens.isEmpty) {
      return _buildEmptyCatalog();
    }
    final groups = groupAllergensByCategory(widget.allergens);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // S4-3 — section heading + sub-instruction.
        Text(
          'האם יש חשש לעקבות?',
          textAlign: TextAlign.right,
          style: AppTypography.titleStrong.copyWith(
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          "סמן אלרגנים המצוינים תחת 'עלול להכיל' או 'בסביבת עבודה'",
          textAlign: TextAlign.right,
          style: AppTypography.bodyXs.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),

        // S4-4 — grouped sub-sections (full catalog, step-3 picks locked).
        for (final category in kAllergenCategoryOrder)
          if ((groups[category] ?? const []).isNotEmpty) ...[
            Text(
              allergenCategoryTitle(category),
              textAlign: TextAlign.right,
              style: AppTypography.labelBold.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            _buildStep4Grid(groups[category]!),
            const SizedBox(height: AppSpacing.lg),
          ],

        // S4-9 — two-button footer: "חזרה" outlined + "המשך" primary, which
        // opens the summary before sending (#687).
        Row(
          children: [
            Expanded(
              child: E2ETarget(
                id: AppKeys.wizardBack,
                child: OutlinedButton(
                  onPressed: _prevStep,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    side: BorderSide(color: colorScheme.primary, width: 1.5),
                    foregroundColor: colorScheme.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('חזרה'),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: E2ETarget(
                id: AppKeys.wizardContinue,
                child: ElevatedButton.icon(
                  onPressed: _nextStep,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.chevron_right, size: 18),
                  label: const Text('המשך'),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// The summary before sending (spec step-4 §7.10, #687): every catalog
  /// allergen under "מכיל" / "עלול להכיל" / "לא מופיע בתווית", a required
  /// label confirmation, and the submit with its loading / error / photo
  /// banners. An empty catalog shows the catalog error and no submit, never
  /// "contains none".
  Widget _buildSummary() {
    final colorScheme = Theme.of(context).colorScheme;
    if (widget.allergens.isEmpty) return _buildEmptyCatalog();
    final groups = groupAllergensByCategory(widget.allergens);
    final ordered = [
      for (final category in kAllergenCategoryOrder) ...?groups[category],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          summaryHeading,
          textAlign: TextAlign.right,
          style: AppTypography.titleStrong.copyWith(
            color: colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          summaryIntro,
          textAlign: TextAlign.right,
          style: AppTypography.bodyXs.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AllergenDeclarationSummary(
          declaration: _declaration,
          catalog: ordered,
          onEditContains: _isSubmitting ? null : () => _goToStep(3),
          onEditMayContain: _isSubmitting ? null : () => _goToStep(4),
        ),
        const SizedBox(height: AppSpacing.md),
        E2ETarget(
          id: AppKeys.wizardConfirmLabel,
          child: CheckboxListTile(
            value: _labelConfirmed,
            onChanged: _isSubmitting
                ? null
                : (value) => setState(() => _labelConfirmed = value ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            title: Text(
              summaryConfirmLabel,
              style: AppTypography.bodyMd.copyWith(color: colorScheme.onSurface),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        if (_photoError case final photoError?) ...[
          _buildPhotoError(photoError),
          const SizedBox(height: AppSpacing.md),
        ] else if (_submitError != null) ...[
          _buildSubmitError(_submitError!),
          const SizedBox(height: AppSpacing.md),
        ] else if (_isSubmitting) ...[
          // What the save is doing, and after a while "הפסקת המתנה" (#703).
          ListenableBuilder(
            listenable: _save,
            builder: (context, _) => AddProductSaveStatus(
              phase: _save.phase,
              onStopWaiting: _save.canStopWaiting ? _stopWaiting : null,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],

        // Footer: "חזרה" outlined (to step 4) + "סיום ושליחה" primary (S4-8)
        // with the S4-11 loading state.
        Row(
          children: [
            Expanded(
              child: E2ETarget(
                id: AppKeys.wizardBack,
                child: OutlinedButton(
                  onPressed: _isSubmitting ? null : _prevStep,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    side: BorderSide(color: colorScheme.primary, width: 1.5),
                    foregroundColor: colorScheme.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('חזרה'),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: E2ETarget(
                id: AppKeys.wizardSubmit,
                child: ElevatedButton.icon(
                  // S4-10/S4-11 — submit wiring (#13): persists the product and
                  // navigates to the success screen; shows a spinner while in
                  // flight. Disabled until the label comparison is confirmed
                  // (#687).
                  onPressed: _canSubmit ? _submit : null,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                    // §4: Inter SemiBold 14 pt, one line (#473).
                    textStyle: AppTypography.labelBold,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: _isSubmitting
                      ? SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colorScheme.onPrimary,
                          ),
                        )
                      : const Icon(Icons.send, size: 18),
                  // labelBold keeps it on one line at 1.0x; at large text
                  // scales it wraps rather than shrinking (#454).
                  label: const Text('סיום ושליחה'),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Shown on steps 3/4 when the allergen catalog failed to load (e.g. Supabase
  /// 5xx, RLS denial, unseeded env). Renders an error state with optional retry
  /// instead of an empty grid — and crucially omits the advance/save button so
  /// the user can't submit an empty allergen set that looks like a deliberate
  /// choice.
  Widget _buildEmptyCatalog() {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.error_outline,
            size: 48,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'טעינת רשימת האלרגנים נכשלה. נסה שוב.',
            textAlign: TextAlign.center,
            style: AppTypography.bodyMd.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (widget.onRetryCatalog != null) ...[
            const SizedBox(height: AppSpacing.lg),
            ElevatedButton(
              onPressed: widget.onRetryCatalog,
              child: const Text('נסה שוב'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSubmitError(String message) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline,
              color: colorScheme.onErrorContainer, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: AppTypography.bodySm
                  .copyWith(color: colorScheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }

  /// Summary banner after a failed photo upload on submit (#648): like the
  /// submit error, plus "נסה שוב" (upload again, then save) and "שליחה בלי
  /// התמונה" (drop the failed photo, then save).
  Widget _buildPhotoError(String message) {
    final colorScheme = Theme.of(context).colorScheme;
    final buttonStyle = TextButton.styleFrom(
      foregroundColor: colorScheme.onErrorContainer,
    );
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline,
                  color: colorScheme.onErrorContainer, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  style: AppTypography.bodySm
                      .copyWith(color: colorScheme.onErrorContainer),
                ),
              ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: AppSpacing.sm,
            children: [
              E2ETarget(
                id: AppKeys.wizardRetryPhotos,
                child: TextButton(
                  onPressed: _canSubmit ? _submit : null,
                  style: buttonStyle,
                  child: const Text(retryPhotosLabel),
                ),
              ),
              E2ETarget(
                id: AppKeys.wizardSendWithoutPhoto,
                child: TextButton(
                  onPressed: _canSubmit ? _sendWithoutFailedPhotos : null,
                  style: buttonStyle,
                  child: const Text(sendWithoutPhotoLabel),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Step-4 grid: 2 columns, with allergens already chosen as "contains"
  /// (step 3) rendered as locked chips per spec §7.2.
  Widget _buildStep4Grid(List<Allergen> allergens) {
    return LayoutBuilder(
      builder: (context, constraints) => GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        // Phones keep 2 columns; wide layouts add columns so tiles don't
        // stretch (#473).
        crossAxisCount: wizardAllergenGridColumns(constraints.maxWidth),
        mainAxisSpacing: AppSpacing.sm,
        crossAxisSpacing: AppSpacing.sm,
        childAspectRatio: allergenTileAspectRatio(1.6, textScaleOf(context)),
        children: allergens.map((allergen) {
          final isLocked = _declaration.contains.contains(allergen.id);
          final isSelected = _declaration.mayContain.contains(allergen.id);
          return E2ETarget(
            id: AppKeys.wizardMayContainAllergen(allergen.id),
            child: AllergenCard(
              allergen: allergen,
              isSelected: isSelected,
              locked: isLocked,
              onTap: isLocked
                  ? null
                  : () {
                      setState(() {
                        _declaration =
                            _declaration.toggleMayContain(allergen.id);
                      });
                    },
            ),
          );
        }).toList(),
      ),
    );
  }

}

/// S4-1 / S4-2 — canonical wizard chrome: linear progress bar with the
/// right-aligned "X% הושלם" label ("שלב N מתוך 4" is the app-bar subtitle since
/// #473). Step 4 uses "הושלם" (singular) per spec; the summary before sending
/// (#687) shows the full bar with "הושלם" too.
class _WizardProgress extends StatelessWidget {
  final int currentStep;
  final int totalSteps;

  const _WizardProgress({
    required this.currentStep,
    required this.totalSteps,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final progress = currentStep / totalSteps;
    final percent = (progress * 100).round();
    // Spec: step 4 uses "הושלם" (singular); earlier steps use "הושלמו" (plural).
    final percentLabel =
        currentStep == totalSteps ? '$percent% הושלם' : '$percent% הושלמו';

    return Container(
      color: colorScheme.surface,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // "שלב N מתוך 4" moved to the app-bar subtitle (#473); the row
          // keeps the percent label.
          Text(
            percentLabel,
            style: AppTypography.labelSmBold.copyWith(
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              backgroundColor: colorScheme.outlineVariant,
              valueColor: AlwaysStoppedAnimation<Color>(colorScheme.primary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Degraded scanner card for step 1 when the camera is unavailable (web,
/// emulator, or denied permission). Per add-product-step-1-barcode.md §7.8 #8
/// (S1-14): a 16:9 dark-slate viewport with a muted `no_photography` glyph and
/// the "המצלמה לא זמינה" label. The manual barcode field below stays functional,
/// so the user can still submit by typing/pasting the barcode.
class _CameraUnavailablePlaceholder extends StatelessWidget {
  const _CameraUnavailablePlaceholder();

  @override
  Widget build(BuildContext context) {
    final appColors = context.colors;
    // Cap the height so a 16:9 box stretched to the full container width on
    // wide (web) layouts doesn't balloon to ~675px tall (issue #332). On phone
    // widths the natural 16:9 height stays well under this cap, so the clamp is
    // a no-op there.
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: _kScannerCardMaxHeight),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: appColors.cameraSurfaceUnavailable,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.no_photography,
                  size: 48,
                  color: appColors.iconMuted,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'המצלמה לא זמינה',
                  style: AppTypography.bodySm.copyWith(
                    color: appColors.iconMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Recovery card shown when the OS denies camera permission. A recoverable
/// denial offers a "נסה שוב" retry; a *permanent* denial (the user picked
/// "don't ask again") swaps it for a "פתח הגדרות" deep-link to system settings,
/// since a re-prompt would be a silent no-op (issue #265 AC#3). The manual
/// barcode field below the card stays functional in either state.
class _CameraPermissionDenied extends StatelessWidget {
  final bool permanentlyDenied;
  final Future<void> Function() onOpenSettings;
  final VoidCallback onRetry;

  const _CameraPermissionDenied({
    required this.permanentlyDenied,
    required this.onOpenSettings,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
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
            size: 48,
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
          const SizedBox(height: AppSpacing.md),
          if (permanentlyDenied)
            OutlinedButton.icon(
              onPressed: onOpenSettings,
              icon: const Icon(Icons.settings),
              label: const Text('פתח הגדרות'),
            )
          else
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('נסה שוב'),
            ),
        ],
      ),
    );
  }
}

/// Inline "add new vendor" dialog (#266). Collects a vendor name, calls
/// [onCreate] (which persists to the `brands` table) and pops the created name
/// on success. On failure it stays open with an inline error so the user does
/// not lose what they typed.
class _AddVendorDialog extends StatefulWidget {
  final Future<String> Function(String nameHe) onCreate;

  const _AddVendorDialog({required this.onCreate});

  @override
  State<_AddVendorDialog> createState() => _AddVendorDialogState();
}

class _AddVendorDialogState extends State<_AddVendorDialog> {
  final _controller = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'נא להזין שם מותג');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final created = await widget.onCreate(name);
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } catch (e) {
      debugPrint('addBrand failed: $e');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'לא ניתן להוסיף מותג, נסו שוב';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('הוספת מותג חדש'),
        content: TextField(
          controller: _controller,
          autofocus: true,
          enabled: !_saving,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(
            labelText: 'שם המותג',
            border: const OutlineInputBorder(),
            errorText: _error,
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('ביטול'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('שמירה'),
          ),
        ],
      ),
    );
  }
}
