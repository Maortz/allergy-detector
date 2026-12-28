import 'package:app/models/allergen.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_fixtures.dart';

/// Issue #473: the Add Product wizard chrome follows
/// `_components-glossary.md#wizard-chrome` / DD-5 — app-bar title in titleSm
/// with the step subtitle below it, an RTL-trailing ✕ that exits, a one-line
/// summary submit label (#687), and step 3/4 grids that don't stretch on wide layouts.
const List<Allergen> _catalog = TestFixtures.sampleAllergens;

Widget _host({Widget? home}) => MaterialApp(
      theme: buildAppTheme(),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      home: home ??
          const AddProductWizard(allergens: _catalog, brands: ['תנובה']),
    );

AddProductWizardState _state(WidgetTester tester) =>
    tester.state<AddProductWizardState>(find.byType(AddProductWizard));

void main() {
  testWidgets('app-bar title is titleSm in onSurface, right-aligned',
      (tester) async {
    await tester.pumpWidget(_host());

    final bar = tester.widget<AppBar>(find.byType(AppBar));
    expect(bar.centerTitle, isFalse);
    final title = tester.widget<Text>(find.text('הוספת מוצר חדש'));
    final scheme =
        Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    expect(title.style?.fontSize, 16);
    expect(title.style?.fontWeight, FontWeight.w600);
    expect(title.style?.fontFamily, AppTypography.titleSm.fontFamily);
    expect(title.style?.color, scheme.onSurface);

    final barRect = tester.getRect(find.byType(AppBar));
    final titleRect = tester.getRect(find.text('הוספת מוצר חדש'));
    expect(
      titleRect.right,
      moreOrLessEquals(barRect.right - NavigationToolbar.kMiddleSpacing,
          epsilon: 1),
    );
  });

  testWidgets('step subtitle sits under the title and follows the step',
      (tester) async {
    await tester.pumpWidget(_host());

    final subtitle = find.text('שלב 1 מתוך 4');
    expect(subtitle, findsOneWidget);
    expect(find.descendant(of: find.byType(AppBar), matching: subtitle),
        findsOneWidget);
    expect(tester.getRect(subtitle).top,
        greaterThanOrEqualTo(tester.getRect(find.text('הוספת מוצר חדש')).bottom));
    expect(tester.widget<Text>(subtitle).style?.fontSize, 12);
    final scheme =
        Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    expect(tester.widget<Text>(subtitle).style?.color, scheme.outline);

    _state(tester).goToStepForTest(3);
    await tester.pump();
    expect(find.text('שלב 3 מתוך 4'), findsOneWidget);
    expect(find.text('שלב 1 מתוך 4'), findsNothing);
  });

  testWidgets('no leading back arrow; ✕ is on the RTL-trailing (left) side',
      (tester) async {
    await tester.pumpWidget(_host());

    expect(find.byType(BackButton), findsNothing);
    final close = find.byTooltip(AddProductWizardState.wizardCloseTooltip);
    expect(close, findsOneWidget);
    expect(find.descendant(of: close, matching: find.byIcon(Icons.close)),
        findsOneWidget);
    final barRect = tester.getRect(find.byType(AppBar));
    expect(tester.getCenter(close).dx, lessThan(barRect.center.dx));
  });

  testWidgets('✕ on a later step confirms, then exits the wizard',
      (tester) async {
    await tester.pumpWidget(_host(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) =>
                const AddProductWizard(allergens: _catalog, brands: ['תנובה']),
          )),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, 'מוצר');
    _state(tester).goToStepForTest(3);
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('לצאת מהוספת מוצר?'), findsOneWidget);

    await tester.tap(find.text('צא'));
    await tester.pumpAndSettle();
    expect(find.byType(AddProductWizard), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('summary submit label is Inter SemiBold 14 pt on one line',
      (tester) async {
    await tester.pumpWidget(_host());
    _state(tester).goToStepForTest(AddProductWizardState.summaryStep);
    await tester.pump();

    final label = find.text('סיום ושליחה');
    await tester.ensureVisible(label);
    final paragraph = tester.renderObject<RenderParagraph>(label);
    final style = paragraph.text.style!;
    expect(style.fontSize, 14);
    expect(style.fontWeight, FontWeight.w600);
    expect(style.fontFamily, AppTypography.labelBold.fontFamily);
    // One line at 1.0x: the paragraph is a single 20 pt line, not two.
    expect(paragraph.size.height, lessThan(2 * 20));
    // Not scaled down (a FittedBox would cancel the user's text size).
    expect(find.ancestor(of: label, matching: find.byType(FittedBox)),
        findsNothing);
  });

  testWidgets('step-1 brand dropdown text uses the bundled Inter body style',
      (tester) async {
    await tester.pumpWidget(_host());

    final hint = find.text('בחר מותג מהרשימה');
    expect(hint, findsOneWidget);
    final style = tester.renderObject<RenderParagraph>(hint).text.style!;
    expect(style.fontFamily, AppTypography.bodyMd.fontFamily);
    expect(style.fontSize, 16);
  });

  for (final (width, columns) in [(390.0, 2), (1024.0, 4)]) {
    testWidgets('step 3/4 grids use $columns columns at $width dp wide',
        (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_host());

      for (final step in [3, 4]) {
        _state(tester).goToStepForTest(step);
        await tester.pump();
        final grid = tester.widget<GridView>(find.byType(GridView).first);
        final delegate =
            grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
        expect(delegate.crossAxisCount, columns, reason: 'step $step');
      }
    });
  }
}
