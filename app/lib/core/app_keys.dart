/// Stable widget ids for E2E suites (issue #430).
///
/// Each id is used both as a `ValueKey<String>` and as a
/// `Semantics.identifier` via `E2ETarget`, so widget tests
/// (`find.byKey(ValueKey(AppKeys.x))`) and platform drivers (accessibility id
/// / web DOM identifier) address the same element. Pure Dart: no Flutter
/// import. Changing a value breaks E2E suites — treat ids as a public API.
abstract final class AppKeys {
  // ── Bottom navigation ──────────────────────────────────────────────────────
  static const String navHome = 'nav.home';
  static const String navScan = 'nav.scan';
  static const String navCommunity = 'nav.community';
  static const String navFavorites = 'nav.favorites';
  static const String navMenu = 'nav.menu';

  // ── Drawers ────────────────────────────────────────────────────────────────
  static String userDrawerRow(String destination) =>
      'drawer.user.$destination';
  static String adminDrawerRow(String destination) =>
      'drawer.admin.$destination';

  // ── Account sign-in (#647) ─────────────────────────────────────────────────
  static const String settingsSignIn = 'settings.signIn';
  static const String signInEmail = 'signIn.email';
  static const String signInSendCode = 'signIn.sendCode';
  static const String signInCode = 'signIn.code';
  static const String signInVerify = 'signIn.verify';
  static const String signInResend = 'signIn.resend';

  // ── Account deletion (#654) ────────────────────────────────────────────────
  static const String settingsDeleteAccount = 'settings.deleteAccount';
  static const String deleteAccountClearProfile = 'deleteAccount.clearProfile';
  static const String deleteAccountConfirm = 'deleteAccount.confirm';

  // ── Onboarding ─────────────────────────────────────────────────────────────
  static String onboardingAllergen(String allergenId) =>
      'onboarding.allergen.$allergenId';
  static const String onboardingContinue = 'onboarding.continue';
  static const String onboardingFinish = 'onboarding.finish';

  // ── Scan / search ──────────────────────────────────────────────────────────
  static const String scanSearchEntry = 'scan.searchEntry';
  static const String scanManualBarcode = 'scan.manualBarcode';
  static const String scanNotFoundAddProduct = 'scan.notFound.addProduct';
  static const String scanNotFoundScanAgain = 'scan.notFound.scanAgain';
  static const String searchField = 'search.field';
  static String searchResultRow(String productId) =>
      'search.result.$productId';
  static const String searchBarcodeNotFound = 'search.barcodeNotFound';

  // ── Product details ────────────────────────────────────────────────────────
  /// [status] is an `AllergenStatus.name` (`safe` / `caution` / `avoid` / `unchecked`).
  static String productStatus(String status) => 'product.status.$status';
  static const String productFavorite = 'product.favorite';
  static const String productReport = 'product.report';

  // ── Add-product wizard ─────────────────────────────────────────────────────
  /// [step] 1..4, or 5 for the summary before sending (#687).
  static String wizardStep(int step) => 'wizard.step.$step';
  static const String wizardBarcode = 'wizard.barcode';
  static const String wizardName = 'wizard.name';
  static const String wizardBrand = 'wizard.brand';
  static const String wizardContinue = 'wizard.continue';
  static const String wizardBack = 'wizard.back';
  static const String wizardSubmit = 'wizard.submit';
  static const String wizardPhotoFront = 'wizard.photo.front';
  static const String wizardPhotoLabel = 'wizard.photo.label';
  static const String wizardRetryPhotos = 'wizard.photos.retry';
  static const String wizardSendWithoutPhoto = 'wizard.photos.sendWithout';
  static String wizardContainsAllergen(String id) => 'wizard.contains.$id';
  static String wizardMayContainAllergen(String id) => 'wizard.mayContain.$id';

  /// The summary's label-comparison checkbox (#687).
  static const String wizardConfirmLabel = 'wizard.summary.confirm';

  /// A summary group; [mark] is an `AllergenMark.name` (#687).
  static String wizardSummaryGroup(String mark) => 'wizard.summary.$mark';

  /// A summary group's "שינוי" link; [mark] is an `AllergenMark.name` (#687).
  static String wizardSummaryEdit(String mark) => 'wizard.summary.$mark.edit';

  // ── Community review ───────────────────────────────────────────────────────
  static const String reviewApprove = 'review.approve';
  static const String reviewReject = 'review.reject';

  // ── Feedback ───────────────────────────────────────────────────────────────
  static const String feedbackSubmit = 'feedback.submit';
  static const String aiFeedbackInput = 'aiFeedback.input';
  static const String aiFeedbackSend = 'aiFeedback.send';
  static const String aiFeedbackCreateIssue = 'aiFeedback.createIssue';
}
