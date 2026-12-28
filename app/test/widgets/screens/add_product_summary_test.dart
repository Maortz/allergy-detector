import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/allergen_declaration.dart';
import 'package:app/models/product.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/services/product_service.dart';
import 'package:app/widgets/allergen_declaration_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../integration_test/support/fixtures/e2e_fixtures.dart';
import '../../helpers/test_fixtures.dart';

/// Records what each addProduct call would have stored.
class _RecordingProductService extends ProductService {
  _RecordingProductService()
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  int calls = 0;
  List<String>? lastContains;
  List<String>? lastMayContain;

  @override
  Future<Product> addProduct({
    required String nameHe,
    String? brandName,
    String? barcode,
    String? ingredients,
    bool isKosher = false,
    List<String> containAllergenIds = const [],
    List<String> mayContainAllergenIds = const [],
    String? imageUrl,
    String? labelPhotoPath,
    String? requestId,
    void Function()? onSaveSent,
  }) async {
    calls++;
    lastContains = containAllergenIds;
    lastMayContain = mayContainAllergenIds;
    return Product(id: 'new-id', nameHe: nameHe);
  }
}

// TestFixtures.sampleAllergens: 1 גלוטן, 2 חלב, 3 ביצים, 4 אגוזים, 5 סויה.
void main() {
  late _RecordingProductService service;
  setUp(() => service = _RecordingProductService());

  Future<AddProductWizardState> pumpWizard(
    WidgetTester tester, {
    List<Allergen> allergens = TestFixtures.sampleAllergens,
  }) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('he')],
      locale: const Locale('he'),
      home: AddProductWizard(
        allergens: allergens,
        brands: const ['תנובה'],
        productService: service,
      ),
    ));
    await tester.enterText(
        find.byKey(const ValueKey<String>(AppKeys.wizardName)), 'מוצר בדיקה');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    return tester.state<AddProductWizardState>(find.byType(AddProductWizard));
  }

  Future<void> goTo(WidgetTester tester, AddProductWizardState state, int step) async {
    state.goToStepForTest(step);
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey<String>(key));
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder inGroup(AllergenMark mark, String text) => find.descendant(
        of: find.byKey(ValueKey<String>(AppKeys.wizardSummaryGroup(mark.name))),
        matching: find.text(text),
      );

  bool submitEnabled(WidgetTester tester) => tester
      .widget<ButtonStyleButton>(find
          .descendant(
            of: find.byKey(const ValueKey<String>(AppKeys.wizardSubmit)),
            matching: find.bySubtype<ButtonStyleButton>(),
          )
          .first)
      .enabled;

  const summary = AddProductWizardState.summaryStep;

  testWidgets('step 4 continues to the summary and sends nothing (#687)', (tester) async {
    final state = await pumpWizard(tester);
    await goTo(tester, state, 4);
    expect(find.text('סיום ושליחה'), findsNothing);

    await tapKey(tester, AppKeys.wizardContinue);

    expect(find.byKey(ValueKey<String>(AppKeys.wizardStep(summary))), findsOneWidget);
    expect(find.text(AddProductWizardState.summarySubtitle), findsOneWidget);
    expect(find.text('שלב 4 מתוך 4'), findsNothing);
    expect(find.text('100% הושלם'), findsOneWidget);
    expect(find.text(AddProductWizardState.summaryHeading), findsOneWidget);
    expect(find.text(AddProductWizardState.summaryIntro), findsOneWidget);
    expect(service.calls, 0);
  });

  testWidgets('every catalog allergen is in exactly one group', (tester) async {
    final state = await pumpWizard(tester);
    await goTo(tester, state, 3);
    await tapKey(tester, AppKeys.wizardContainsAllergen('2'));
    await goTo(tester, state, 4);
    await tapKey(tester, AppKeys.wizardMayContainAllergen('3'));
    await goTo(tester, state, summary);

    expect(inGroup(AllergenMark.contains, 'חלב'), findsOneWidget);
    expect(inGroup(AllergenMark.mayContain, 'ביצים'), findsOneWidget);
    for (final name in ['גלוטן', 'אגוזים', 'סויה']) {
      expect(inGroup(AllergenMark.notOnLabel, name), findsOneWidget, reason: name);
    }
    for (final a in TestFixtures.sampleAllergens) {
      expect(
        find.descendant(
            of: find.byType(AllergenDeclarationSummary), matching: find.text(a.nameHe)),
        findsOneWidget,
        reason: a.nameHe,
      );
    }
    expect(find.text(AllergenDeclarationSummary.nothingMarkedNote), findsNothing);
    expect(find.text(AllergenDeclarationSummary.notOnLabelNote), findsOneWidget);
  });

  testWidgets('with nothing marked the summary says the product will contain none, '
      'and it can still be sent', (tester) async {
    final state = await pumpWizard(tester);
    await goTo(tester, state, summary);

    expect(find.text(AllergenDeclarationSummary.nothingMarkedNote), findsOneWidget);
    expect(inGroup(AllergenMark.contains, AllergenDeclarationSummary.emptyGroup), findsOneWidget);
    expect(inGroup(AllergenMark.mayContain, AllergenDeclarationSummary.emptyGroup), findsOneWidget);
    for (final a in TestFixtures.sampleAllergens) {
      expect(inGroup(AllergenMark.notOnLabel, a.nameHe), findsOneWidget, reason: a.nameHe);
    }

    await tapKey(tester, AppKeys.wizardConfirmLabel);
    await tapKey(tester, AppKeys.wizardSubmit);

    expect(service.calls, 1);
    expect(service.lastContains, isEmpty);
    expect(service.lastMayContain, isEmpty);
    expect(find.text('המוצר נוסף בהצלחה!'), findsOneWidget);
  });

  testWidgets('nothing is sent until the label comparison is confirmed', (tester) async {
    final state = await pumpWizard(tester);
    await goTo(tester, state, summary);

    expect(find.text(AddProductWizardState.summaryConfirmLabel), findsOneWidget);
    expect(submitEnabled(tester), isFalse);
    await tester.tap(find.byKey(const ValueKey<String>(AppKeys.wizardSubmit)),
        warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(service.calls, 0);

    await tapKey(tester, AppKeys.wizardConfirmLabel);
    expect(submitEnabled(tester), isTrue);
  });

  testWidgets('an edit link returns to its step with every choice kept, and the '
      'confirmation must be given again', (tester) async {
    final state = await pumpWizard(tester);
    await goTo(tester, state, 3);
    await tapKey(tester, AppKeys.wizardContainsAllergen('2'));
    await goTo(tester, state, 4);
    await tapKey(tester, AppKeys.wizardMayContainAllergen('3'));
    await goTo(tester, state, summary);
    await tapKey(tester, AppKeys.wizardConfirmLabel);
    expect(submitEnabled(tester), isTrue);

    await tapKey(tester, AppKeys.wizardSummaryEdit(AllergenMark.contains.name));
    expect(find.text('מהם האלרגנים במוצר?'), findsOneWidget);
    expect(state.containsAllergenIds, {'2'});
    expect(state.mayContainAllergenIds, {'3'});

    await tapKey(tester, AppKeys.wizardContainsAllergen('1'));
    await tapKey(tester, AppKeys.wizardContinue); // → step 4
    await tapKey(tester, AppKeys.wizardContinue); // → summary
    expect(inGroup(AllergenMark.contains, 'גלוטן'), findsOneWidget);
    expect(inGroup(AllergenMark.contains, 'חלב'), findsOneWidget);
    expect(submitEnabled(tester), isFalse);

    await tapKey(tester, AppKeys.wizardSummaryEdit(AllergenMark.mayContain.name));
    expect(find.text('האם יש חשש לעקבות?'), findsOneWidget);
  });

  testWidgets('"חזרה" and system back from the summary return to step 4', (tester) async {
    final state = await pumpWizard(tester);
    await goTo(tester, state, summary);

    await tapKey(tester, AppKeys.wizardBack);
    expect(find.text('שלב 4 מתוך 4'), findsOneWidget);

    await tapKey(tester, AppKeys.wizardContinue);
    expect(find.text(AddProductWizardState.summarySubtitle), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('שלב 4 מתוך 4'), findsOneWidget);
  });

  testWidgets('marking "contains" after "may contain" keeps one mark and sends it once (#687)',
      (tester) async {
    final state = await pumpWizard(tester);
    await goTo(tester, state, 4);
    await tapKey(tester, AppKeys.wizardMayContainAllergen('2'));
    expect(state.mayContainAllergenIds, {'2'});
    await goTo(tester, state, 3);
    await tapKey(tester, AppKeys.wizardContainsAllergen('2'));
    expect(state.containsAllergenIds, {'2'});
    expect(state.mayContainAllergenIds, isEmpty);

    await goTo(tester, state, summary);
    expect(inGroup(AllergenMark.contains, 'חלב'), findsOneWidget);
    expect(inGroup(AllergenMark.mayContain, 'חלב'), findsNothing);
    await tapKey(tester, AppKeys.wizardConfirmLabel);
    await tapKey(tester, AppKeys.wizardSubmit);

    expect(service.lastContains, ['2']);
    expect(service.lastMayContain, isEmpty);
  });

  group('every step opens scrolled to the top (PR #740 review)', () {
    // A phone with the full 14-group catalog, so step 4 and the summary are
    // taller than the viewport and the footer CTA sits below the fold.
    Future<AddProductWizardState> pumpPhone(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      return pumpWizard(tester, allergens: E2eAppCatalog.allergens);
    }

    ScrollPosition bodyScroll(WidgetTester tester, int step) => tester
        .state<ScrollableState>(find
            .ancestor(
              of: find.byKey(ValueKey<String>(AppKeys.wizardStep(step))),
              matching: find.byType(Scrollable),
            )
            .first)
        .position;

    /// [text] is fully inside the wizard body's viewport.
    void expectOnScreen(WidgetTester tester, int step, String text) {
      final viewport = tester.getRect(find
          .ancestor(
            of: find.byKey(ValueKey<String>(AppKeys.wizardStep(step))),
            matching: find.byType(Scrollable),
          )
          .first);
      final rect = tester.getRect(find.text(text));
      expect(rect.top, greaterThanOrEqualTo(viewport.top), reason: text);
      expect(rect.bottom, lessThanOrEqualTo(viewport.bottom), reason: text);
    }

    testWidgets('"המשך" at the bottom of step 4 opens the summary at its top',
        (tester) async {
      final state = await pumpPhone(tester);
      await goTo(tester, state, 4);
      // Guard: step 4 is taller than the phone, so reaching its CTA scrolls.
      expect(bodyScroll(tester, 4).maxScrollExtent, greaterThan(0));
      await tapKey(tester, AppKeys.wizardContinue);
      expect(find.text(AddProductWizardState.summaryHeading), findsOneWidget);

      expect(bodyScroll(tester, summary).pixels, 0);
      expect(bodyScroll(tester, summary).maxScrollExtent, greaterThan(0));
      expectOnScreen(tester, summary, AllergenDeclarationSummary.nothingMarkedNote);
      expectOnScreen(tester, summary, AddProductWizardState.summaryHeading);
    });

    testWidgets('"שינוי" and "חזרה" from a scrolled summary open their step at its top',
        (tester) async {
      final state = await pumpPhone(tester);
      await goTo(tester, state, summary);
      final summaryScroll = bodyScroll(tester, summary);
      summaryScroll.jumpTo(summaryScroll.maxScrollExtent);
      await tester.pump();
      expect(summaryScroll.pixels, greaterThan(0));

      await tapKey(tester, AppKeys.wizardSummaryEdit(AllergenMark.mayContain.name));
      expect(find.text('האם יש חשש לעקבות?'), findsOneWidget);
      expect(bodyScroll(tester, 4).maxScrollExtent, greaterThan(0));
      expect(bodyScroll(tester, 4).pixels, 0);
      expectOnScreen(tester, 4, 'האם יש חשש לעקבות?');

      await tapKey(tester, AppKeys.wizardContinue);
      // "חזרה" sits in the footer, so reaching it scrolls the summary down.
      await tapKey(tester, AppKeys.wizardBack);
      expect(find.text('שלב 4 מתוך 4'), findsOneWidget);
      expect(bodyScroll(tester, 4).pixels, 0);
      expectOnScreen(tester, 4, 'האם יש חשש לעקבות?');
    });
  });

  testWidgets('an empty catalog shows the catalog error on the summary and no submit',
      (tester) async {
    final state = await pumpWizard(tester, allergens: const []);
    await goTo(tester, state, summary);

    expect(find.text('טעינת רשימת האלרגנים נכשלה. נסה שוב.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>(AppKeys.wizardSubmit)), findsNothing);
    expect(find.byType(AllergenDeclarationSummary), findsNothing);
  });
}
