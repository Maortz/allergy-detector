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

  testWidgets('an empty catalog shows the catalog error on the summary and no submit',
      (tester) async {
    final state = await pumpWizard(tester, allergens: const []);
    await goTo(tester, state, summary);

    expect(find.text('טעינת רשימת האלרגנים נכשלה. נסה שוב.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>(AppKeys.wizardSubmit)), findsNothing);
    expect(find.byType(AllergenDeclarationSummary), findsNothing);
  });
}
