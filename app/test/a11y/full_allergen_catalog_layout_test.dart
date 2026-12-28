import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen_declaration.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/allergen_management_screen.dart';
import 'package:app/screens/onboarding_screen.dart';
import 'package:app/widgets/allergen_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/fixtures/e2e_fixtures.dart';
import '../helpers/ux_guidelines.dart';
import 'ux_fixtures.dart';

/// Issue #644: the four screens that show the allergen grid, and the
/// add-product summary (#687), hold the full
/// 14-group catalog (EU 1169/2011 Annex 2) at 320 dp and at large text, and
/// every allergen, the last one included, can be reached and selected.
/// RTL only, light only (the per-screen UX suite covers dark).
void main() {
  test('the fixture catalog is the full 14-group list', () {
    expect(E2eAppCatalog.allergens, hasLength(14));
  });

  for (final screen in _screens) {
    group(screen.name, () {
      for (final check in const [
        UxCheck.narrow320,
        UxCheck.textScale130,
        UxCheck.textScale200,
      ]) {
        testWidgets('${screen.name} [light] ${check.description}',
            (tester) async {
          expect(
            await uxViolations(tester, screen, check, UxTheme.light),
            isEmpty,
          );
        });
      }

      for (final (size, scale) in const [
        (Size(320, 640), 1.0),
        (Size(360, 800), 2.0),
      ]) {
        testWidgets(
            '${screen.name}: every allergen is reachable and the last is '
            'selectable at ${size.width.toInt()} dp, ${scale}x text',
            (tester) async {
          await pumpUxScreen(
            tester,
            screen,
            theme: UxTheme.light,
            size: size,
            textScale: scale,
          );
          final scrollable = find.byType(Scrollable).first;

          for (final a in E2eAppCatalog.allergens) {
            // The wizard groups by category, so catalog order is not the
            // visual order: start every search from the top.
            tester.state<ScrollableState>(scrollable).position.jumpTo(0);
            await tester.pump();
            await tester.scrollUntilVisible(
              find.text(a.nameHe),
              100,
              scrollable: scrollable,
            );
            // scrollUntilVisible ends with Scrollable.ensureVisible and no
            // frame: lay out the new offset before hit-testing the tile.
            await tester.pump();
            expect(find.text(a.nameHe), findsOneWidget, reason: a.nameHe);
          }

          await tester.tap(find.text('סולפיטים'));
          await tester.pumpAndSettle();
          final card = tester.widget<AllergenCard>(
            find.ancestor(
              of: find.text('סולפיטים'),
              matching: find.byType(AllergenCard),
            ),
          );
          expect(card.isSelected, isTrue);
        },
      );
      }
    });
  }

  // #687: the summary lists all 14 allergens without overflow at 320 dp and
  // at large text, each once, under "לא מופיע בתווית" when nothing is marked.
  final summary = UxScreen(
    'add-product-summary',
    _wizard,
    arrange: _wizardStep(AddProductWizardState.summaryStep),
  );
  group(summary.name, () {
    for (final check in const [UxCheck.narrow320, UxCheck.textScale130, UxCheck.textScale200]) {
      testWidgets('${summary.name} [light] ${check.description}', (tester) async {
        expect(await uxViolations(tester, summary, check, UxTheme.light), isEmpty);
      });
    }

    testWidgets('${summary.name}: every allergen is listed once, not on the label, at 320 dp, 2.0x text',
        (tester) async {
      await pumpUxScreen(tester, summary,
          theme: UxTheme.light, size: const Size(320, 640), textScale: 2.0);
      final notOnLabel = find.byKey(
          ValueKey<String>(AppKeys.wizardSummaryGroup(AllergenMark.notOnLabel.name)));
      for (final a in E2eAppCatalog.allergens) {
        expect(find.descendant(of: notOnLabel, matching: find.text(a.nameHe)),
            findsOneWidget, reason: a.nameHe);
      }
    });
  });
}

UxArrange _wizardStep(int step) => (tester) async {
      tester
          .state<AddProductWizardState>(find.byType(AddProductWizard))
          .goToStepForTest(step);
    };

Widget _wizard() => AddProductWizard(
      allergens: E2eAppCatalog.allergens,
      brands: UxFixtures.brandNames,
      productService: UxFakeProductService(),
    );

final List<UxScreen> _screens = <UxScreen>[
  UxScreen(
    'onboarding-allergen-selection',
    () => OnboardingScreen(
      allergens: E2eAppCatalog.allergens,
      userProfile: UxFixtures.newUser,
      onProfileUpdated: (_) {},
    ),
  ),
  UxScreen(
    'allergen-management',
    () => AllergenManagementScreen(
      allergens: E2eAppCatalog.allergens,
      userProfile: UxFixtures.newUser,
      onProfileUpdated: (_) {},
    ),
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
];
