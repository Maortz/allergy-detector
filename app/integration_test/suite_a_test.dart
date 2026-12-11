// E2E Suite A (#432): onboarding, allergen profile, settings and navigation.
//
// 1. Cases: the case table of issue #432 (ONB-01..07, PRF-01..02,
//    SET-01..05, NAV-01..02). Each test name starts with its case id and
//    every case captures `<ID>-<step>` screenshots (SuiteAShots).
// 2. Reset policy: the runner resets and seeds the local stack once per suite
//    (`supabase db reset` + `seed-e2e`). Suite A never writes to the
//    database (catalog/product reads and anonymous sign-in only). Each case
//    resets local state with `persona.applyTo` inside `E2eApp.launch`.
// 3. Run: `scripts/e2e/run.sh web suite_a_test.dart` (see
//    docs/testing/e2e-suites.md, also for Android on your own emulator).
// 4. Cases do not depend on each other and may run alone.
import 'package:app/core/app_keys.dart';
import 'package:app/core/prefs_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/screens/allergen_management_screen.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/home_screen.dart';
import 'package:app/screens/onboarding_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/search_screen.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/theme/app_spacing.dart';
import 'package:app/widgets/allergen_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/fixtures/e2e_fixtures.dart';
import 'support/harness/e2e_app.dart';
import 'support/harness/e2e_backend.dart';
import 'support/harness/e2e_screenshots.dart';
import 'support/harness/e2e_system.dart';
import 'support/harness/e2e_waits.dart';
import 'support/pages/main_shell_page.dart';
import 'support/pages/onboarding_page.dart';
import 'support/pages/product_flow_page.dart';
import 'support/pages/settings_page.dart';
import 'support/suite_a/suite_a_shots.dart';

const _onboardingName = 'דנה בדיקה';
const _newName = 'נועה בדיקה';
final _peanut = E2eAllergens.peanuts;
final _milk = E2eAllergens.dairy;

List<String> _sorted(List<String> l) => [...l]..sort();

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(E2eBackend.ensureInitialized);

  group('Onboarding', () {
    testWidgets(
        'ONB-01 fresh launch shows the local catalog grid, step 1 of 2, '
        'ordered RTL', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.fresh);
      final page = OnboardingPage(tester);

      expect(page.title, findsOneWidget);
      expect(page.stepOneLabel, findsOneWidget);
      expect(page.counter(0), findsOneWidget);

      // RTL: the first card sits at the right edge, the second to its left.
      final cards = find.byType(AllergenCard);
      final first = tester.getRect(cards.at(0));
      final second = tester.getRect(cards.at(1));
      final width = tester.getSize(find.byType(OnboardingScreen)).width;
      expect(first.right, moreOrLessEquals(width - AppSpacing.margin, epsilon: 1));
      expect(second.top, moreOrLessEquals(first.top, epsilon: 1));
      expect(second.right, lessThan(first.left));

      await takeShot(tester, SuiteAShots.onb01Grid);
      await page.expectCatalogComplete();
    });

    testWidgets(
        'ONB-02 selecting and deselecting allergens updates the counter and '
        'the selected state', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.fresh);
      final page = OnboardingPage(tester);

      await page.toggle(_peanut.id);
      expect(page.counter(1), findsOneWidget);
      expect(await page.isSelected(_peanut.id), isTrue);
      expect(await page.isSelected(_milk.id), isFalse);

      await page.toggle(_milk.id);
      expect(page.counter(2), findsOneWidget);
      expect(await page.isSelected(_peanut.id), isTrue);
      expect(await page.isSelected(_milk.id), isTrue);
      await takeShot(tester, SuiteAShots.onb02Selected);

      await page.toggle(_milk.id);
      expect(page.counter(1), findsOneWidget);
      expect(await page.isSelected(_milk.id), isFalse);
      expect(await page.isSelected(_peanut.id), isTrue);

      await page.toggle(_milk.id);
      expect(page.counter(2), findsOneWidget);
    });

    testWidgets(
        'ONB-03 continue + finish lands on Home showing exactly the chosen '
        'allergens', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.fresh);
      final page = OnboardingPage(tester);
      final shell = MainShellPage(tester);

      await page.toggle(_peanut.id);
      await page.toggle(_milk.id);
      await page.tapContinue();
      expect(page.stepTwoLabel, findsOneWidget);
      expect(page.stepTwoTitle, findsOneWidget);
      await takeShot(tester, SuiteAShots.onb03StepTwo);

      await page.finishStepTwo(_onboardingName);
      expect(shell.shell, findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(
        _sorted(shell.homeChipLabels()),
        _sorted([_peanut.nameHe, _milk.nameHe]),
      );
      await takeShot(tester, SuiteAShots.onb03Home);
    });

    testWidgets(
        'ONB-04 after onboarding a relaunch goes straight to Home with '
        'selections kept', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.fresh);
      await OnboardingPage(tester).completeOnboarding(
        allergenIds: {_peanut.id, _milk.id},
        name: _onboardingName,
      );
      await app.waitForPrefs(
        (p) =>
            p.getBool(PrefsKeys.hasCompletedOnboarding) == true &&
            (p
                    .getStringList(PrefsKeys.selectedAllergenIds)
                    ?.toSet()
                    .containsAll({_peanut.id, _milk.id}) ??
                false),
        reason: 'onboarding persisted',
      );

      await app.relaunch();
      final shell = MainShellPage(tester);
      expect(shell.shell, findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(
        _sorted(shell.homeChipLabels()),
        _sorted([_peanut.nameHe, _milk.nameHe]),
      );
      await takeShot(tester, SuiteAShots.onb04Relaunch);
    });

    testWidgets('ONB-05 continue is blocked with zero allergens selected',
        (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.fresh);
      final page = OnboardingPage(tester);

      expect(tester.widget<ElevatedButton>(page.continueButton).onPressed,
          isNull);
      await tester.tap(page.continueButton, warnIfMissed: false);
      await tester.pump();

      // Spec §5.1: disabled, no message.
      expect(page.stepTwoTitle, findsNothing);
      expect(page.counter(0), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await takeShot(tester, SuiteAShots.onb05Blocked);
    });

    testWidgets(
        'ONB-06 the close button on step 1 does not crash and keeps the user '
        'on onboarding', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.fresh);
      final page = OnboardingPage(tester);

      await page.toggle(_peanut.id);
      // onboarding-allergen-selection.md §4.1: ✕ "behaviour TBD — likely
      // no-op". Asserted: no crash, still on step 1, selection kept.
      await tester.tap(page.closeButton);
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(page.title, findsOneWidget);
      expect(page.counter(1), findsOneWidget);
      expect(await page.isSelected(_peanut.id), isTrue);
      await takeShot(tester, SuiteAShots.onb06AfterClose);
    });

    testWidgets(
        'ONB-07 with the backend stopped the catalog shows a retry state that '
        'recovers', (tester) async {
      E2eBackend.network.goDown();
      addTearDown(E2eBackend.network.comeBack);
      await E2eApp.launch(tester, persona: E2ePersona.fresh);
      final page = OnboardingPage(tester);

      // No spec defines AppShell's catalog-error copy: assert behaviour only,
      // with the glossary retry CTA (active-search-results §5.4).
      final retry = find.widgetWithText(ElevatedButton, 'נסה שוב');
      expect(find.byType(OnboardingScreen), findsNothing);
      expect(retry, findsOneWidget);
      await takeShot(tester, SuiteAShots.onb07Error);

      E2eBackend.network.comeBack();
      await tester.tap(retry);
      await pumpUntilFound(tester, page.title);

      expect(page.counter(0), findsOneWidget);
      await takeShot(tester, SuiteAShots.onb07Recovered);
      await page.expectCatalogComplete();
    });
  });

  group('Allergen profile', () {
    // Skipped: spec divergence, see #495.
    testWidgets(
        'PRF-01 adding sesame turns the sesame-only fixture from Safe to Avoid',
        skip: true, (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final flow = ProductFlowPage(app);
      final settings = SettingsPage(tester);
      final shell = MainShellPage(tester);

      const product = E2eProducts.unselectedOnly;
      expect(product.allergens.map((a) => a.allergenId),
          [E2eAllergens.sesameId]);
      expect(E2ePersona.peanutMilk.expectedStatus(product), FixtureStatus.safe);

      // Before.
      await flow.searchAndOpen(product);
      expect(flow.status(AllergenStatus.safe), findsOneWidget);
      await takeShot(tester, SuiteAShots.prf01BeforeSafe);
      await shell.backToShellRoot();

      // Change.
      await settings.open();
      await settings.openAllergenManagement();
      expect(settings.managedCounter(2), findsOneWidget);
      await settings.toggleManagedAllergen(E2eAllergens.sesame.nameHe);
      expect(settings.managedCounter(3), findsOneWidget);
      await takeShot(tester, SuiteAShots.prf01Management);
      await app.waitForPrefs(
        (p) =>
            p
                .getStringList(PrefsKeys.selectedAllergenIds)
                ?.contains(E2eAllergens.sesameId) ??
            false,
        reason: 'sesame saved',
      );
      await shell.backToShellRoot();

      // After. peanutMilk's default filter hides Avoid from lists
      // (settings-profile §5.3), so open by barcode.
      await flow.openByBarcode(product.barcode);
      expect(flow.status(AllergenStatus.avoid), findsOneWidget);
      expect(flow.status(AllergenStatus.safe), findsNothing);
      await takeShot(tester, SuiteAShots.prf01AfterAvoid);
    });

    // Skipped: spec divergence, see #495.
    testWidgets(
        'PRF-02 removing peanut means the peanut-only fixture is no longer '
        'Avoid',
        skip: true, (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final flow = ProductFlowPage(app);
      final settings = SettingsPage(tester);
      final shell = MainShellPage(tester);

      const product = E2eProducts.containsPeanut;
      expect(product.barcode, E2eBarcodes.known);

      // Before.
      await flow.openByBarcode(product.barcode);
      expect(flow.status(AllergenStatus.avoid), findsOneWidget);
      await takeShot(tester, SuiteAShots.prf02BeforeAvoid);
      await shell.backToShellRoot();

      // Change.
      await settings.open();
      await settings.openAllergenManagement();
      await settings.toggleManagedAllergen(E2eAllergens.peanuts.nameHe);
      expect(settings.managedCounter(1), findsOneWidget);
      await app.waitForPrefs(
        (p) => !(p
                .getStringList(PrefsKeys.selectedAllergenIds)
                ?.contains(E2eAllergens.peanutsId) ??
            true),
        reason: 'peanuts removed',
      );
      await shell.backToShellRoot();

      // After: the product contains peanut only, and dairy is still selected.
      await flow.openByBarcode(product.barcode);
      expect(flow.status(AllergenStatus.avoid), findsNothing);
      expect(flow.status(AllergenStatus.safe), findsOneWidget);
      await takeShot(tester, SuiteAShots.prf02AfterSafe);
    });
  });

  group('Settings', () {
    testWidgets(
        'SET-01 choosing dark appearance makes the whole app dark and survives '
        'a relaunch', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final settings = SettingsPage(tester);
      final shell = MainShellPage(tester);

      await settings.open();
      await settings.chooseAppearance('כהה');
      await app.waitForPrefs(
        (p) => p.getString(PrefsKeys.appearanceMode) == 'dark',
        reason: 'dark persisted',
      );
      // Platform brightness stays pinned to light throughout (E2eApp.launch),
      // so dark can only come from the saved choice.
      await app.relaunch();

      _expectBrightness(tester, find.byType(HomeScreen), Brightness.dark);
      await takeShot(tester, SuiteAShots.set01HomeDark);

      await shell.selectTab(1);
      await tester
          .tap(find.byKey(const ValueKey<String>(AppKeys.scanSearchEntry)));
      await tester.pump();
      await pumpUntilFound(tester, find.byType(SearchScreenContent));
      await settle(tester);
      _expectBrightness(
          tester, find.byType(SearchScreenContent), Brightness.dark);
      await takeShot(tester, SuiteAShots.set01SearchDark);

      const product = E2eProducts.noAllergens;
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey<String>(AppKeys.searchField)),
          matching: find.byType(TextField),
        ),
        product.nameHe,
      );
      final row =
          find.byKey(ValueKey<String>(AppKeys.searchResultRow(product.id)));
      await pumpUntilFound(tester, row);
      await tester.tap(row);
      await tester.pump();
      await pumpUntilFound(tester, find.byType(ProductDetailsScreen));
      await settle(tester);
      _expectBrightness(
          tester, find.byType(ProductDetailsScreen), Brightness.dark);
      await takeShot(tester, SuiteAShots.set01DetailsDark);

      await shell.backToShellRoot();
      await settings.open();
      _expectBrightness(tester, find.byType(SettingsScreen), Brightness.dark);
      await takeShot(tester, SuiteAShots.set01SettingsDark);
    });

    testWidgets('SET-02 system appearance follows the OS brightness',
        (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final settings = SettingsPage(tester);
      final shell = MainShellPage(tester);

      await settings.open();
      await settings.chooseAppearance('מערכת');
      // peanutMilk stores no appearance, which ThemeService reads as system,
      // so the tap may persist nothing: absent counts as 'system'.
      await app.waitForPrefs(
        (p) => (p.getString(PrefsKeys.appearanceMode) ?? 'system') == 'system',
        reason: 'system appearance',
      );
      await shell.backToShellRoot();

      await setPlatformBrightness(tester, Brightness.dark);
      _expectBrightness(tester, find.byType(HomeScreen), Brightness.dark);
      await takeShot(tester, SuiteAShots.set02SystemDark);

      await setPlatformBrightness(tester, Brightness.light);
      _expectBrightness(tester, find.byType(HomeScreen), Brightness.light);
      await takeShot(tester, SuiteAShots.set02SystemLight);
    });

    testWidgets(
        'SET-03 editing the profile name updates the drawer greeting now and '
        'after a relaunch', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final settings = SettingsPage(tester);
      final shell = MainShellPage(tester);

      // peanutMilk has no display name (nav-drawer-user §4.1 fallback).
      await shell.openDrawer();
      expect(shell.drawerGreeting('משתמש'), findsOneWidget);
      await pressSystemBack(tester);

      await settings.open();
      await settings.openProfileEdit();
      await takeShot(tester, SuiteAShots.set03EditSheet);
      await settings.saveDisplayName(_newName);

      await shell.backToShellRoot();
      await shell.openDrawer();
      expect(shell.drawerGreeting(_newName), findsOneWidget);
      await takeShot(tester, SuiteAShots.set03DrawerName);

      await app.waitForPrefs(
        (p) => p.getString(PrefsKeys.displayName) == _newName,
        reason: 'display name persisted',
      );
      await app.relaunch();
      await shell.openDrawer();
      expect(shell.drawerGreeting(_newName), findsOneWidget);
      await takeShot(tester, SuiteAShots.set03Relaunch);
    });

    testWidgets(
        'SET-04 every user drawer row opens its destination and back returns '
        'to the shell', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final shell = MainShellPage(tester);

      await shell.openDrawer();
      for (final d in DrawerDestination.values) {
        expect(
          find.descendant(
            of: shell.drawerRow(d),
            matching: find.text(MainShellPage.drawerLabels[d]!),
          ),
          findsOneWidget,
          reason: d.name,
        );
      }
      await takeShot(tester, SuiteAShots.set04Drawer);
      await pressSystemBack(tester); // closes the drawer

      for (final d in DrawerDestination.values) {
        final screen = find.byType(MainShellPage.drawerScreens[d]!);
        await shell.openDrawerDestination(d);
        expect(screen, findsOneWidget, reason: d.name);
        await pressSystemBack(tester);
        expect(screen, findsNothing, reason: d.name);
        expect(shell.shell, findsOneWidget, reason: d.name);
      }
    });

    // Skipped: spec ambiguity, see #494.
    testWidgets('SET-04 reopened drawer highlights the visited row',
        skip: true, (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final shell = MainShellPage(tester);

      await shell.openDrawerDestination(DrawerDestination.about);
      await pressSystemBack(tester);
      await shell.openDrawer();
      expect(shell.isDrawerRowHighlighted(DrawerDestination.about), isTrue);
    });

    testWidgets(
        'SET-05 drawer logout asks for confirmation, then returns to a fresh '
        'onboarding', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final shell = MainShellPage(tester);
      final onboarding = OnboardingPage(tester);

      await shell.tapDrawerLogout();
      expect(find.text(LogoutDialog.title), findsOneWidget);
      expect(find.text(LogoutDialog.body), findsOneWidget);
      expect(find.widgetWithText(TextButton, LogoutDialog.cancel),
          findsOneWidget);
      expect(find.widgetWithText(TextButton, LogoutDialog.confirm),
          findsOneWidget);
      await takeShot(tester, SuiteAShots.set05Dialog);

      // §5.4: cancel dismisses and keeps the session.
      await tester.tap(find.widgetWithText(TextButton, LogoutDialog.cancel));
      await pumpUntilGone(tester, find.text(LogoutDialog.title));
      expect(shell.shell, findsOneWidget);
      expect(find.byType(OnboardingScreen), findsNothing);

      await shell.tapDrawerLogout();
      await tester.tap(find.widgetWithText(TextButton, LogoutDialog.confirm));
      await pumpUntilFound(tester, onboarding.title);
      expect(onboarding.counter(0), findsOneWidget);
      expect(shell.shell, findsNothing);
      await app.waitForPrefs(
        (p) =>
            p.getBool(PrefsKeys.hasCompletedOnboarding) != true &&
            (p.getStringList(PrefsKeys.selectedAllergenIds) ?? const [])
                .isEmpty &&
            p.getString(PrefsKeys.displayName) == null,
        reason: 'profile cleared (D-2)',
      );
      await takeShot(tester, SuiteAShots.set05Onboarding);
    });

    // Skipped: spec divergence, see #496.
    testWidgets(
        'SET-05 settings logout confirms, then returns to onboarding (D-2)',
        skip: true, (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final settings = SettingsPage(tester);

      await settings.open();
      await settings.tapLogout();
      await tester.tap(find.widgetWithText(TextButton, LogoutDialog.confirm));
      await pumpUntilFound(tester, OnboardingPage(tester).title.hitTestable());
      // D-2: confirm navigates to onboarding with pushAndRemoveUntil.
      expect(find.byType(SettingsScreen), findsNothing);
      await takeShot(tester, SuiteAShots.set05SettingsOnboarding);
    });
  });

  group('Navigation', () {
    testWidgets(
        'NAV-01 the four bottom tabs render in RTL order and keep their state',
        (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final shell = MainShellPage(tester);

      // Glossary bottom-nav order, RTL: each label sits left of the previous.
      final xs = [
        for (final l in MainShellPage.tabLabels)
          tester
              .getCenter(find.descendant(
                of: find.byType(NavigationBar),
                matching: find.text(l),
              ))
              .dx,
      ];
      for (var i = 1; i < xs.length; i++) {
        expect(xs[i], lessThan(xs[i - 1]), reason: MainShellPage.tabLabels[i]);
      }

      final before = [
        for (final t in MainShellPage.tabScreens)
          tester.state(find.byType(t, skipOffstage: false)),
      ];
      const shots = [
        SuiteAShots.nav01Home,
        SuiteAShots.nav01Scan,
        SuiteAShots.nav01Community,
      ];
      for (var i = 0; i < MainShellPage.tabScreens.length; i++) {
        await shell.selectTab(i);
        expect(shell.selectedTab, i);
        for (var j = 0; j < MainShellPage.tabScreens.length; j++) {
          // The other tabs are offstage in the IndexedStack.
          expect(
            find.byType(MainShellPage.tabScreens[j]),
            i == j ? findsOneWidget : findsNothing,
            reason: 'tab $i selected, screen $j',
          );
        }
        if (i < shots.length) await takeShot(tester, shots[i]);
      }

      await shell.selectTab(0);
      for (var i = 0; i < MainShellPage.tabScreens.length; i++) {
        // The IndexedStack keeps each tab's State.
        expect(
          identical(
            tester.state(
                find.byType(MainShellPage.tabScreens[i], skipOffstage: false)),
            before[i],
          ),
          isTrue,
          reason: '${MainShellPage.tabScreens[i]}',
        );
      }
    });

    testWidgets(
        'NAV-02 system back pops pushed routes and the drawer, and root back '
        'keeps the app mounted', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final shell = MainShellPage(tester);
      final settings = SettingsPage(tester);

      // Drawer (nav-drawer-user §5.1): back closes it.
      await shell.openDrawer();
      await pressSystemBack(tester);
      expect(find.byType(DrawerUserScreen), findsNothing);
      expect(shell.shell, findsOneWidget);

      // A two-level pushed route.
      await settings.open();
      await settings.openAllergenManagement();
      await pressSystemBack(tester);
      expect(find.byType(AllergenManagementScreen), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
      await pressSystemBack(tester);
      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      await takeShot(tester, SuiteAShots.nav02Back);

      // Root: the app hands exit to the platform and stays mounted, never a
      // blank navigator. The browser-chrome back button and the engine's page
      // exit are host-level and not driven here.
      final pops = recordSystemNavigatorPop(tester);
      await pressSystemBack(tester);
      expect(pops, hasLength(1));
      expect(shell.shell, findsOneWidget);
      expect(find.byType(HomeScreen), findsOneWidget);
    });
  });
}

void _expectBrightness(WidgetTester tester, Finder within, Brightness b) =>
    expect(Theme.of(tester.element(within)).brightness, b, reason: '$within');
