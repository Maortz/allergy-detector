import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/screens/about_screen.dart';
import 'package:app/screens/active_discussion_screen.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/add_product_success_screen.dart';
import 'package:app/screens/admin_brands_screen.dart';
import 'package:app/screens/admin_destination_screen.dart';
import 'package:app/screens/admin_navigation_drawer.dart';
import 'package:app/screens/ai_feedback_screen.dart';
import 'package:app/screens/allergen_management_screen.dart';
import 'package:app/screens/app_preferences_screen.dart';
import 'package:app/screens/community_review_screen.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/screens/contact_screen.dart';
import 'package:app/screens/contribution_history_screen.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/favorites_screen.dart';
import 'package:app/screens/feedback_screen.dart';
import 'package:app/screens/feedback_success_screen.dart';
import 'package:app/screens/help_center_screen.dart';
import 'package:app/screens/help_tips_screen.dart';
import 'package:app/screens/home_screen.dart';
import 'package:app/screens/my_reviews_screen.dart';
import 'package:app/screens/onboarding_screen.dart';
import 'package:app/screens/onboarding_step_2_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/review_all_clear_screen.dart';
import 'package:app/screens/review_next_screen.dart';
import 'package:app/screens/saved_products_screen.dart';
import 'package:app/screens/scan_history_screen.dart';
import 'package:app/screens/scan_instructions_screen.dart';
import 'package:app/screens/search_scan_screen.dart';
import 'package:app/screens/search_screen.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/screens/sign_in_screen.dart';
import 'package:app/screens/weekly_tip_screen.dart';
import 'package:app/utils/app_dialogs.dart';
import 'package:app/utils/photo_source_picker.dart';
import 'package:app/widgets/admin_brand_form_sheet.dart';
import 'package:app/widgets/profile_edit_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_account_auth.dart';
import '../helpers/ux_guidelines.dart';
import 'ux_fixtures.dart';
import 'ux_known_issues.dart';

/// Issue #438: UX/a11y guideline checks for every implemented screen in
/// `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`.
///
/// Out of scope here: per-screen state variants (loading / error / empty),
/// which the golden rollout (#437) covers.
void main() {
  for (final screen in _screens) {
    uxGuidelineTests(screen);
  }
}

BuildContext _host(WidgetTester tester) =>
    tester.element(find.byKey(uxHostKey));

/// Opens an overlay (dialog / sheet) from the host. Its future only completes
/// when the overlay closes, so it must not be awaited.
UxArrange _open(void Function(BuildContext context) show) => (tester) async {
  show(_host(tester));
};

UxArrange _wizardStep(int step) => (tester) async {
  tester
      .state<AddProductWizardState>(find.byType(AddProductWizard))
      .goToStepForTest(step);
};

/// The summary (#687) with milk "contains" and eggs "may contain", so the
/// red and amber pills are checked too.
UxArrange _wizardSummaryMarked() => (tester) async {
  final state = tester.state<AddProductWizardState>(find.byType(AddProductWizard));
  state.goToStepForTest(3);
  await tester.pump();
  final milk = find.byKey(ValueKey<String>(AppKeys.wizardContainsAllergen('2')));
  await tester.ensureVisible(milk);
  await tester.pump();
  await tester.tap(milk);
  state.goToStepForTest(4);
  await tester.pump();
  final eggs = find.byKey(ValueKey<String>(AppKeys.wizardMayContainAllergen('3')));
  await tester.ensureVisible(eggs);
  await tester.pump();
  await tester.tap(eggs);
  state.goToStepForTest(AddProductWizardState.summaryStep);
};

Widget _overlayHost() => const Scaffold(body: SizedBox.expand());

Widget _wizard() => AddProductWizard(
  allergens: UxFixtures.allergens,
  brands: UxFixtures.brandNames,
  productService: UxFakeProductService(),
);

final List<UxScreen> _screens = <UxScreen>[
  // ---- §1 Primary screens ------------------------------------------------
  UxScreen(
    'home-dashboard',
    () => Scaffold(
      body: HomeScreen(
        userProfile: UxFixtures.profile,
        allergens: UxFixtures.allergens,
        onProfileUpdated: (_) {},
        onScanTap: () {},
        currentNavIndex: 0,
        onNavIndexChanged: (_) {},
        recentActivity: const [
          RecentActivity(
            name: 'חלב 3%',
            brand: 'תנובה',
            time: 'לפני שעתיים',
            status: AllergenStatus.safe,
          ),
        ],
      ),
    ),
  ),
  UxScreen(
    'search-scan',
    () => Scaffold(
      body: SearchScanScreen(
        userProfile: UxFixtures.profile,
        allergens: UxFixtures.allergens,
        currentNavIndex: 1,
        onNavIndexChanged: (_) {},
        productService: UxFakeProductService(),
      ),
    ),
    setUp: UxFixtures.emptyPrefs,
    skips: const [uxContrastArtefact],
  ),
  UxScreen(
    'active-search-results',
    () => Scaffold(
      body: SearchScreenContent(
        userProfile: UxFixtures.profile,
        allergens: UxFixtures.allergens,
        onProfileUpdated: (_) {},
        productService: UxFakeProductService(),
        isRemovedBarcode: (_) async => false,
      ),
    ),
    setUp: UxFixtures.emptyPrefs,
  ),
  UxScreen(
    'product-details-safe',
    () => ProductDetailsScreen(
      product: UxFixtures.safeProduct,
      userProfile: UxFixtures.profile,
      allergenCatalog: UxFixtures.allergens,
      onReport: () {},
    ),
    setUp: UxFixtures.emptyPrefs,
    skips: const [uxContrastArtefact],
  ),
  UxScreen(
    'product-details-caution',
    () => ProductDetailsScreen(
      product: UxFixtures.cautionProduct,
      userProfile: UxFixtures.profile,
      allergenCatalog: UxFixtures.allergens,
      onReport: () {},
    ),
    setUp: UxFixtures.emptyPrefs,
    skips: const [uxContrastArtefact],
  ),
  UxScreen(
    'product-details-avoid',
    () => ProductDetailsScreen(
      product: UxFixtures.avoidProduct,
      userProfile: UxFixtures.profile,
      allergenCatalog: UxFixtures.allergens,
      onReport: () {},
    ),
    setUp: UxFixtures.emptyPrefs,
  ),
  UxScreen(
    'add-product-step-1-barcode',
    _wizard,
    skips: const [uxContrastArtefactLight],
  ),
  UxScreen(
    'add-product-step-2-photos',
    _wizard,
    arrange: _wizardStep(2),
  ),
  UxScreen(
    'add-product-step-3-contains',
    _wizard,
    arrange: _wizardStep(3),
  ),
  UxScreen(
    'add-product-step-4-may-contain',
    _wizard,
    arrange: _wizardStep(4),
  ),
  UxScreen(
    'add-product-summary',
    _wizard,
    arrange: _wizardSummaryMarked(),
  ),
  UxScreen(
    'add-product-summary-empty',
    _wizard,
    arrange: _wizardStep(AddProductWizardState.summaryStep),
  ),
  UxScreen(
    'add-product-success',
    () => AddProductSuccessScreen(onReturnToCommunity: () {}),
  ),
  UxScreen(
    'community-hub',
    () => Scaffold(
      body: CommunityScreen(
        currentNavIndex: 2,
        onNavIndexChanged: (_) {},
        pendingReviews: [UxFixtures.pendingReview],
        allergens: UxFixtures.allergens,
        verifiedCount: 8,
        addedCount: 3,
        onAddProductTap: () {},
        onStartReview: () {},
      ),
    ),
    skips: const [uxContrastArtefactDark],
  ),
  UxScreen(
    'community-review',
    () => CommunityReviewScreen(queue: [UxFixtures.pendingReview]),
    skips: const [uxContrastArtefactLight],
  ),
  UxScreen(
    'review-next-item',
    () => ReviewNextScreen(
      pointsEarned: 10,
      newWeeklyRank: 3,
      nextItem: UxFixtures.queueItem,
      onCheckNow: () {},
      onSkip: () {},
      onGoHome: () {},
    ),
  ),
  UxScreen(
    'review-all-clear',
    () => ReviewAllClearScreen(
      totalPointsEarned: 30,
      productsScanned: 3,
      onReturnHome: () {},
    ),
  ),
  UxScreen(
    'settings-profile',
    () => Scaffold(
      body: SettingsScreen(
        userProfile: UxFixtures.profile,
        allergens: UxFixtures.allergens,
        onProfileUpdated: (_) {},
        currentNavIndex: 3,
        onNavIndexChanged: (_) {},
        onContactTap: () {},
      ),
    ),
    setUp: UxFixtures.emptyPrefs,
  ),
  // #647: the account card, guest and signed in.
  UxScreen(
    'settings-profile-guest-account',
    () => Scaffold(
      body: SettingsScreen(
        userProfile: UxFixtures.profile,
        allergens: UxFixtures.allergens,
        onProfileUpdated: (_) {},
        currentNavIndex: 3,
        onNavIndexChanged: (_) {},
        onContactTap: () {},
        account: FakeAccountAuth(),
      ),
    ),
    setUp: UxFixtures.emptyPrefs,
  ),
  UxScreen(
    'settings-profile-signed-in',
    () => Scaffold(
      body: SettingsScreen(
        userProfile: UxFixtures.profile,
        allergens: UxFixtures.allergens,
        onProfileUpdated: (_) {},
        currentNavIndex: 3,
        onNavIndexChanged: (_) {},
        onContactTap: () {},
        account: FakeAccountAuth(registeredEmail: 'dana@example.com'),
      ),
    ),
    setUp: UxFixtures.emptyPrefs,
  ),
  UxScreen('sign-in-email', () => SignInScreen(account: FakeAccountAuth())),
  UxScreen(
    'sign-in-code',
    () => SignInScreen(account: FakeAccountAuth()),
    arrange: (tester) async {
      await tester.enterText(
        find.byKey(const ValueKey<String>(AppKeys.signInEmail)),
        'dana@example.com',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>(AppKeys.signInSendCode)),
      );
    },
  ),
  UxScreen(
    'onboarding-allergen-selection',
    () => OnboardingScreen(
      allergens: UxFixtures.allergens,
      userProfile: UxFixtures.newUser,
      onProfileUpdated: (_) {},
    ),
  ),
  UxScreen(
    'contact-us',
    () => const ContactScreen(),
  ),
  UxScreen(
    'report-issue',
    () => FeedbackScreen(
      productId: 'p-avoid',
      productName: 'עוגיות חמאה',
      productBarcode: '7290000000001',
      productImageUrl: null,
      onSubmit: (_, _, _) async {},
    ),
  ),
  UxScreen(
    'report-success',
    () => FeedbackSuccessScreen(onHome: () {}),
  ),
  UxScreen(
    'nav-drawer-user',
    () =>
        DrawerUserScreen(userName: 'דנה', onLogout: () {}, appVersion: '1.0.0'),
  ),
  UxScreen(
    'nav-drawer-admin',
    () => AdminNavigationDrawer(
      adminName: 'מנהל',
      onDestinationSelected: (_) {},
      onLogout: () {},
      appVersion: '1.0.0',
    ),
  ),
  UxScreen(
    'admin-trusted-brands',
    () => AdminBrandsScreen.testable(brandService: UxFakeBrandService()),
  ),

  // ---- §2 Derived screens -----------------------------------------------
  UxScreen(
    'onboarding-step-2-notifications',
    () => OnboardingStep2Screen(
      userProfile: UxFixtures.newUser,
      onProfileUpdated: (_) {},
    ),
  ),
  UxScreen(
    'allergen-management',
    () => AllergenManagementScreen(
      allergens: UxFixtures.allergens,
      userProfile: UxFixtures.profile,
      onProfileUpdated: (_) {},
    ),
  ),
  UxScreen(
    'profile-edit',
    _overlayHost,
    arrange: _open((c) => showProfileEditSheet(c, UxFixtures.profile)),
  ),
  UxScreen(
    'admin-brand-form',
    _overlayHost,
    arrange: _open(
      (c) => showBrandFormSheet(c, brandService: UxFakeBrandService()),
    ),
  ),
  UxScreen(
    'dialog-d1-wizard-exit',
    _overlayHost,
    arrange: _open((c) => showWizardExitDialog(c)),
  ),
  UxScreen(
    'dialog-d2-logout',
    _overlayHost,
    arrange: _open((c) => showLogoutDialog(c, keepsProfile: false, onConfirmed: () {})),
  ),
  UxScreen(
    'dialog-d3-brand-delete',
    _overlayHost,
    arrange: _open((c) => showBrandDeleteDialog(c)),
  ),
  UxScreen(
    'photo-source-picker',
    _overlayHost,
    arrange: _open((c) => showPhotoSourcePicker(c)),
  ),

  // ---- §3 Tier 1 ---------------------------------------------------------
  UxScreen(
    'favorites-empty',
    () => Scaffold(
      body: FavoritesScreen(
        userProfile: UxFixtures.profile,
        currentNavIndex: 4,
        onNavIndexChanged: (_) {},
      ),
    ),
    setUp: UxFixtures.emptyPrefs,
  ),
  UxScreen(
    'favorites-list',
    () => Scaffold(
      body: FavoritesScreen(
        userProfile: UxFixtures.profile,
        currentNavIndex: 4,
        onNavIndexChanged: (_) {},
      ),
    ),
    setUp: UxFixtures.oneFavorite,
  ),
  UxScreen('ai-feedback', () => const AiFeedbackScreen()),

  // ---- §5 Tier 3 destinations -------------------------------------------
  UxScreen(
    'scan-history',
    () => const ScanHistoryScreen(userProfile: UxFixtures.profile),
    setUp: UxFixtures.emptyPrefs,
  ),
  UxScreen(
    'saved-products',
    () => const SavedProductsScreen(),
    setUp: UxFixtures.emptyPrefs,
  ),
  UxScreen(
    'my-reviews',
    () => MyReviewsScreen(loadReviews: () async => const []),
  ),
  UxScreen('help-center', () => const HelpCenterScreen()),
  UxScreen('about', () => const AboutScreen(), setUp: UxFixtures.packageInfo),
  UxScreen(
    'app-preferences',
    () => const AppPreferencesScreen(),
    setUp: UxFixtures.emptyPrefs,
  ),
  UxScreen(
    'contribution-history',
    () => ContributionHistoryScreen(loadContributions: () async => const []),
  ),
  UxScreen(
    'admin-dashboard',
    () => AdminDashboardScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  UxScreen(
    'admin-reports',
    () => ReportsScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  UxScreen(
    'admin-system-settings',
    () => SystemSettingsScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  UxScreen(
    'admin-product-scans',
    () => ProductScansScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  UxScreen(
    'admin-community-management',
    () => CommunityManagementScreen(
      onDestinationSelected: (_) {},
      onLogout: () {},
    ),
  ),
  UxScreen('help-tips', () => const HelpTipsScreen()),
  UxScreen('scan-instructions', () => const ScanInstructionsScreen()),
  UxScreen(
    'active-discussion',
    () => const ActiveDiscussionScreen(),
  ),
  UxScreen('weekly-tip', () => const WeeklyTipScreen()),
];
