// Suite C (#434) screenshot ids. Pure Dart (through e2e_shot.dart), so the
// host-side manifest test can load it. Sibling suites add their own
// `support/suite_<x>/` list and never edit this one.
import '../harness/e2e_shot.dart';

abstract final class SuiteCShots {
  // --- Add product ----------------------------------------------------------
  static const add01Step1 = E2eShot(
    id: 'ADD-01-step-1',
    screen: 'add-product-step-1-barcode',
    description: 'Step 1 filled: barcode, name, brand',
  );
  static const add01Step4 = E2eShot(
    id: 'ADD-01-step-4',
    screen: 'add-product-step-4-may-contain',
    description: 'Step 4: peanut locked (contains), milk may-contain selected',
  );
  static const add01Summary = E2eShot(
    id: 'ADD-01-summary',
    screen: 'add-product-step-4-may-contain',
    description: 'Summary before sending: peanut contains, milk may contain, '
        'the rest not on the label; submit disabled until confirmed (#687)',
  );
  static const add01Success = E2eShot(
    id: 'ADD-01-success',
    screen: 'add-product-success',
    description: 'Success screen with the pending-approval label',
  );
  static const add01BrandList = E2eShot(
    id: 'ADD-01-brand-list',
    screen: 'add-product-step-1-barcode',
    description: 'Step 1 brand menu open: catalog brands listed',
  );
  static const add01NewBrand = E2eShot(
    id: 'ADD-01-new-brand',
    screen: 'add-product-step-1-barcode',
    description: 'Step 1 after adding a brand that is not in the catalog',
  );
  static const add02Pristine = E2eShot(
    id: 'ADD-02-pristine',
    screen: 'add-product-step-1-barcode',
    description: 'Step 1 pristine: Continue disabled, no errors',
  );
  static const add02Errors = E2eShot(
    id: 'ADD-02-errors',
    screen: 'add-product-step-1-barcode',
    description: 'Step 1 name and brand errors shown',
  );
  static const add03Step1Kept = E2eShot(
    id: 'ADD-03-step-1-kept',
    screen: 'add-product-step-1-barcode',
    description: 'Back to step 1: barcode, name, brand kept',
  );
  static const add03Step4Kept = E2eShot(
    id: 'ADD-03-step-4-kept',
    screen: 'add-product-step-4-may-contain',
    description: 'Forward to step 4 again: selections kept',
  );
  static const add04OfflineError = E2eShot(
    id: 'ADD-04-offline-error',
    screen: 'add-product-step-4-may-contain',
    description: 'Backend down at submit: inline offline error, still on the summary',
  );
  static const add04RetrySuccess = E2eShot(
    id: 'ADD-04-retry-success',
    screen: 'add-product-success',
    description: 'Retry after the backend is back: success',
  );
  static const add05DuplicateError = E2eShot(
    id: 'ADD-05-duplicate-error',
    screen: 'add-product-step-4-may-contain',
    description: 'Existing barcode at submit: duplicate error, no new row',
  );
  static const add05Redirect = E2eShot(
    id: 'ADD-05-redirect',
    screen: 'product-details-avoid',
    description: 'Known barcode in step 1 redirects to its details (spec §7.5)',
  );
  static const add06Photos = E2eShot(
    id: 'ADD-06-photos',
    screen: 'add-product-step-2-photos',
    description: 'Step 2 with both photos picked: hints and the unchecked note',
  );

  // --- Community review -----------------------------------------------------
  static const cmr01Stats = E2eShot(
    id: 'CMR-01-stats',
    screen: 'community-hub',
    description: 'Hub stat cards and pending count match the database',
  );
  static const cmr02ReviewFirst = E2eShot(
    id: 'CMR-02-review-first',
    screen: 'community-review',
    description: 'First item of the review queue',
  );
  static const cmr02ReviewNext = E2eShot(
    id: 'CMR-02-review-next',
    screen: 'review-next-item',
    description: 'After the first approval: next-item interstitial',
  );
  static const cmr02AllClear = E2eShot(
    id: 'CMR-02-all-clear',
    screen: 'review-all-clear',
    description: 'Queue exhausted: All Clear',
  );
  static const cmr02Home = E2eShot(
    id: 'CMR-02-home',
    screen: 'home-dashboard',
    description: 'All Clear → back home lands on the Home tab',
  );
  static const cmr03ReasonRequired = E2eShot(
    id: 'CMR-03-reason-required',
    screen: 'community-review',
    description: 'Reject without a reason: reason-required error',
  );
  static const cmr03RejectedNext = E2eShot(
    id: 'CMR-03-rejected-next',
    screen: 'review-next-item',
    description: 'Rejected with a reason: next-item interstitial',
  );
  static const cmr04SingleSession = E2eShot(
    id: 'CMR-04-single-session',
    screen: 'community-review',
    description: 'Fast double tap on start: exactly one review session',
  );
  static const cmr05ErrorToast = E2eShot(
    id: 'CMR-05-error-toast',
    screen: 'community-hub',
    description: 'Backend down at start: error toast, CTA re-enabled',
  );
  static const cmr05Retry = E2eShot(
    id: 'CMR-05-retry',
    screen: 'community-review',
    description: 'Backend back: retry opens the review',
  );
  static const cmr06CommunityNarrow = E2eShot(
    id: 'CMR-06-community-narrow',
    screen: 'community-hub',
    description: 'Hub at 390 px: one column',
  );
  static const cmr06CommunityWide = E2eShot(
    id: 'CMR-06-community-wide',
    screen: 'community-hub',
    description: 'Hub at 1024 px: two columns, help card on the right',
  );
  static const cmr06ReviewWide = E2eShot(
    id: 'CMR-06-review-wide',
    screen: 'community-review',
    description: 'Review at 1024 px: decision column on the right',
  );
  static const cmr06ReviewNarrow = E2eShot(
    id: 'CMR-06-review-narrow',
    screen: 'community-review',
    description: 'Review at 390 px: product card above the decision',
  );

  // --- My contributions -----------------------------------------------------
  static const myr01ContributionHistory = E2eShot(
    id: 'MYR-01-contribution-history',
    screen: 'settings-profile',
    description: 'Contribution history (entry point: Settings): the submitted '
        'product is waiting and says what it needs',
  );

  // --- Admin ----------------------------------------------------------------
  static const adm01UserDrawer = E2eShot(
    id: 'ADM-01-user-drawer',
    screen: 'nav-drawer-user',
    description: 'Non-admin: user drawer, no admin rows',
  );
  static const adm01Settings = E2eShot(
    id: 'ADM-01-settings',
    screen: 'settings-profile',
    description: 'Non-admin: settings without the brand-management row',
  );
  static const adm01Denied = E2eShot(
    id: 'ADM-01-denied',
    screen: 'admin-trusted-brands',
    description: 'Non-admin on the admin brands screen: TB11 denied view',
  );
  static const adm02AdminDrawer = E2eShot(
    id: 'ADM-02-admin-drawer',
    screen: 'nav-drawer-admin',
    description: 'Promoted uid after relaunch: admin drawer, six rows',
  );
  static const adm03Search = E2eShot(
    id: 'ADM-03-search',
    screen: 'admin-trusted-brands',
    description: 'Admin brands: search filters the list',
  );
  static const adm03Added = E2eShot(
    id: 'ADM-03-added',
    screen: 'admin-trusted-brands',
    description: 'Admin brands: new brand saved',
  );
  static const adm03Toggled = E2eShot(
    id: 'ADM-03-toggled',
    screen: 'admin-trusted-brands',
    description: 'Admin brands: verified switch toggled',
  );
  static const adm03Avatar = E2eShot(
    id: 'ADM-03-avatar',
    screen: 'admin-trusted-brands',
    description: 'Admin brands opened from the drawer: brand-bar avatar shows '
        "the admin's initial (#564)",
  );
  static const adm04EditRejected = E2eShot(
    id: 'ADM-04-edit-rejected',
    screen: 'admin-trusted-brands',
    description: 'Demoted mid-session: brand edit shows an error, never success',
  );

  static const List<E2eShot> all = [
    add01Step1,
    add01Step4,
    add01Summary,
    add01Success,
    add01BrandList,
    add01NewBrand,
    add02Pristine,
    add02Errors,
    add03Step1Kept,
    add03Step4Kept,
    add04OfflineError,
    add04RetrySuccess,
    add05DuplicateError,
    add05Redirect,
    add06Photos,
    cmr01Stats,
    cmr02ReviewFirst,
    cmr02ReviewNext,
    cmr02AllClear,
    cmr02Home,
    cmr03ReasonRequired,
    cmr03RejectedNext,
    cmr04SingleSession,
    cmr05ErrorToast,
    cmr05Retry,
    cmr06CommunityNarrow,
    cmr06CommunityWide,
    cmr06ReviewWide,
    cmr06ReviewNarrow,
    myr01ContributionHistory,
    adm01UserDrawer,
    adm01Settings,
    adm01Denied,
    adm02AdminDrawer,
    adm03Search,
    adm03Added,
    adm03Toggled,
    adm03Avatar,
    adm04EditRejected,
  ];
}
