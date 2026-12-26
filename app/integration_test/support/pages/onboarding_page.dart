import 'package:app/core/app_keys.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/onboarding_screen.dart';
import 'package:app/screens/onboarding_step_2_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fixtures/e2e_fixtures.dart';
import '../harness/e2e_waits.dart';

/// Onboarding steps 1–2 (`onboarding-allergen-selection.md`,
/// `onboarding-step-2-notifications.md`). Step 2 collects only the name: its
/// notification block is removed until the app can send notifications (#682).
final class OnboardingPage {
  OnboardingPage(this.tester);

  final WidgetTester tester;

  Finder get title => find.text('ברוכים הבאים ל-SafeBite');
  Finder get stepOneLabel => find.text('שלב 1 מתוך 2');
  Finder counter(int n) => find.text('בחרו אלרגנים ($n נבחרו)');
  Finder card(String allergenId) =>
      find.byKey(ValueKey<String>(AppKeys.onboardingAllergen(allergenId)));
  Finder get continueButton => find.descendant(
        of: find.byKey(const ValueKey<String>(AppKeys.onboardingContinue)),
        matching: find.byType(ElevatedButton),
      );
  Finder get closeButton => find.byTooltip('סגור');
  Finder get stepTwoTitle => find.text('כמעט סיימנו!');
  Finder get stepTwoLabel => find.text('שלב 2 מתוך 2');

  /// The removed step-2 notification button (#682). ONB-03 asserts it is gone.
  Finder get notificationPrompt => find.text('אפשר התראות');

  Finder get _grid => find
      .descendant(
        of: find.byType(OnboardingScreen),
        matching: find.byType(Scrollable),
      )
      .first;

  /// Whether the card shows the DD-13 `check_circle` selection badge. Scrolls
  /// the card into view first: the grid is lazy and disposes cards scrolled
  /// out of view.
  Future<bool> isSelected(String allergenId) async {
    await _scrollTo(allergenId);
    return find
        .descendant(
          of: card(allergenId),
          matching: find.byIcon(Icons.check_circle),
        )
        .evaluate()
        .isNotEmpty;
  }

  /// Brings the card into view: from the top of the grid, scrolling down
  /// until it is hit-testable (the grid may already be scrolled past it).
  Future<void> _scrollTo(String allergenId) async {
    if (card(allergenId).hitTestable().evaluate().isNotEmpty) return;
    tester.state<ScrollableState>(_grid).position.jumpTo(0);
    await tester.pump();
    await tester.scrollUntilVisible(
      card(allergenId).hitTestable(),
      120,
      scrollable: _grid,
    );
  }

  Future<void> toggle(String allergenId) async {
    await _scrollTo(allergenId);
    await tester.tap(card(allergenId));
    await tester.pump();
  }

  Future<void> tapContinue() async {
    await tester.tap(continueButton);
    await settle(tester);
    await pumpUntilFound(tester, stepTwoTitle);
  }

  Future<void> finishStepTwo(String name) async {
    await tester.enterText(
      find.descendant(
        of: find.byType(OnboardingStep2Screen),
        matching: find.byType(TextField),
      ),
      name,
    );
    await tester.pump();
    final finish =
        find.byKey(const ValueKey<String>(AppKeys.onboardingFinish));
    await tester.ensureVisible(finish);
    await tester.pump();
    await tester.tap(finish);
    await settle(tester);
    await pumpUntilFound(tester, find.byType(MainContainer));
  }

  Future<void> completeOnboarding({
    required Set<String> allergenIds,
    required String name,
  }) async {
    for (final id in allergenIds) {
      await toggle(id);
    }
    await tapContinue();
    await finishStepTwo(name);
  }

  /// Every catalog allergen (`E2eAllergens.all`, pinned to seed.sql) has a
  /// reachable card showing its Hebrew name.
  Future<void> expectCatalogComplete() async {
    for (final a in E2eAllergens.all) {
      await _scrollTo(a.id);
      expect(
        find.descendant(of: card(a.id), matching: find.text(a.nameHe)),
        findsOneWidget,
        reason: a.id,
      );
    }
  }
}
