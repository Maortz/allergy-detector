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
import 'package:app/core/prefs_keys.dart';
import 'package:app/screens/onboarding_screen.dart';
import 'package:app/theme/app_spacing.dart';
import 'package:app/widgets/allergen_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/fixtures/e2e_fixtures.dart';
import 'support/harness/e2e_app.dart';
import 'support/harness/e2e_backend.dart';
import 'support/harness/e2e_screenshots.dart';
import 'support/harness/e2e_waits.dart';
import 'support/pages/main_shell_page.dart';
import 'support/pages/onboarding_page.dart';
import 'support/suite_a/suite_a_shots.dart';

const _onboardingName = 'דנה בדיקה';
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
      expect(page.isSelected(_peanut.id), isTrue);
      expect(page.isSelected(_milk.id), isFalse);

      await page.toggle(_milk.id);
      expect(page.counter(2), findsOneWidget);
      expect(page.isSelected(_peanut.id), isTrue);
      expect(page.isSelected(_milk.id), isTrue);
      await takeShot(tester, SuiteAShots.onb02Selected);

      await page.toggle(_milk.id);
      expect(page.counter(1), findsOneWidget);
      expect(page.isSelected(_milk.id), isFalse);
      expect(page.isSelected(_peanut.id), isTrue);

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
      expect(page.isSelected(_peanut.id), isTrue);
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
}
