// Suite A (#432) screenshot ids. Pure Dart (through e2e_shot.dart), so the
// host-side manifest test can load it. Sibling suites add their own
// `support/suite_<x>/` list and never edit this one.
import '../harness/e2e_shot.dart';

abstract final class SuiteAShots {
  static const onb01Grid = E2eShot(
    id: 'ONB-01-grid',
    screen: 'onboarding-allergen-selection',
    description: 'Fresh launch: step 1 grid, 0 selected',
  );
  static const onb02Selected = E2eShot(
    id: 'ONB-02-selected',
    screen: 'onboarding-allergen-selection',
    description: 'Peanut + milk selected (counter 2)',
  );
  static const onb03StepTwo = E2eShot(
    id: 'ONB-03-step-two',
    screen: 'onboarding-step-2-notifications',
    description: 'Step 2 after continue',
  );
  static const onb03Home = E2eShot(
    id: 'ONB-03-home',
    screen: 'home-dashboard',
    description: 'Home with peanut + milk chips',
  );
  static const onb04Relaunch = E2eShot(
    id: 'ONB-04-relaunch-home',
    screen: 'home-dashboard',
    description: 'Relaunch lands on Home, selections kept',
  );
  static const onb05Blocked = E2eShot(
    id: 'ONB-05-blocked',
    screen: 'onboarding-allergen-selection',
    description: 'Continue disabled with 0 selected',
  );
  static const onb06AfterClose = E2eShot(
    id: 'ONB-06-after-close',
    screen: 'onboarding-allergen-selection',
    description: 'After ✕: still step 1, no crash',
  );
  static const onb07Error = E2eShot(
    id: 'ONB-07-error',
    screen: 'onboarding-allergen-selection',
    description: 'Catalog error state with retry',
  );
  static const onb07Recovered = E2eShot(
    id: 'ONB-07-recovered',
    screen: 'onboarding-allergen-selection',
    description: 'Grid after retry',
  );
  static const prf01BeforeSafe = E2eShot(
    id: 'PRF-01-before-safe',
    screen: 'product-details-safe',
    description: 'Sesame halva is Safe before',
  );
  static const prf01Management = E2eShot(
    id: 'PRF-01-management',
    screen: 'allergen-management',
    description: 'Sesame added (3 active)',
  );
  static const prf01AfterAvoid = E2eShot(
    id: 'PRF-01-after-avoid',
    screen: 'product-details-avoid',
    description: 'Sesame halva is Avoid after',
  );
  static const prf02BeforeAvoid = E2eShot(
    id: 'PRF-02-before-avoid',
    screen: 'product-details-avoid',
    description: 'Peanut snack is Avoid before',
  );
  static const prf02AfterSafe = E2eShot(
    id: 'PRF-02-after-safe',
    screen: 'product-details-safe',
    description: 'Peanut snack after peanut removed',
  );
  static const set01HomeDark = E2eShot(
    id: 'SET-01-home-dark',
    screen: 'home-dashboard',
    description: 'Dark after relaunch: Home',
  );
  static const set01SearchDark = E2eShot(
    id: 'SET-01-search-dark',
    screen: 'active-search-results',
    description: 'Dark: search',
  );
  static const set01DetailsDark = E2eShot(
    id: 'SET-01-details-dark',
    screen: 'product-details-safe',
    description: 'Dark: product details',
  );
  static const set01SettingsDark = E2eShot(
    id: 'SET-01-settings-dark',
    screen: 'settings-profile',
    description: 'Dark: settings',
  );
  static const set02SystemDark = E2eShot(
    id: 'SET-02-system-dark',
    screen: 'home-dashboard',
    description: 'System appearance follows OS dark',
  );
  static const set02SystemLight = E2eShot(
    id: 'SET-02-system-light',
    screen: 'home-dashboard',
    description: 'System appearance follows OS light',
  );
  static const set03EditSheet = E2eShot(
    id: 'SET-03-edit-sheet',
    screen: 'profile-edit',
    description: 'Profile edit sheet with new name',
  );
  static const set03DrawerName = E2eShot(
    id: 'SET-03-drawer-name',
    screen: 'nav-drawer-user',
    description: 'Drawer greets the new name',
  );
  static const set03Relaunch = E2eShot(
    id: 'SET-03-relaunch-drawer',
    screen: 'nav-drawer-user',
    description: 'Name kept after relaunch',
  );
  static const set04Drawer = E2eShot(
    id: 'SET-04-drawer',
    screen: 'nav-drawer-user',
    description: 'User drawer rows',
  );
  static const set05Dialog = E2eShot(
    id: 'SET-05-dialog',
    screen: 'nav-drawer-user',
    description: 'D-2 logout confirmation',
  );
  static const set05Onboarding = E2eShot(
    id: 'SET-05-onboarding',
    screen: 'onboarding-allergen-selection',
    description: 'After drawer logout',
  );
  static const set05SettingsOnboarding = E2eShot(
    id: 'SET-05-settings-onboarding',
    screen: 'onboarding-allergen-selection',
    description: 'After settings logout',
  );
  static const nav01Home = E2eShot(
    id: 'NAV-01-home',
    screen: 'home-dashboard',
    description: 'Home tab',
  );
  static const nav01Scan = E2eShot(
    id: 'NAV-01-scan',
    screen: 'search-scan',
    description: 'Scan tab',
  );
  static const nav01Community = E2eShot(
    id: 'NAV-01-community',
    screen: 'community-hub',
    description: 'Community tab (Favorites has no spec slug, so no shot)',
  );
  static const nav02Back = E2eShot(
    id: 'NAV-02-back',
    screen: 'home-dashboard',
    description: 'Back from a pushed route',
  );

  /// Every Suite A shot, in case-table order.
  static const List<E2eShot> all = [
    onb01Grid,
    onb02Selected,
    onb03StepTwo,
    onb03Home,
    onb04Relaunch,
    onb05Blocked,
    onb06AfterClose,
    onb07Error,
    onb07Recovered,
    prf01BeforeSafe,
    prf01Management,
    prf01AfterAvoid,
    prf02BeforeAvoid,
    prf02AfterSafe,
    set01HomeDark,
    set01SearchDark,
    set01DetailsDark,
    set01SettingsDark,
    set02SystemDark,
    set02SystemLight,
    set03EditSheet,
    set03DrawerName,
    set03Relaunch,
    set04Drawer,
    set05Dialog,
    set05Onboarding,
    set05SettingsOnboarding,
    nav01Home,
    nav01Scan,
    nav01Community,
    nav02Back,
  ];
}
