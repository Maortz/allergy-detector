import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/screens/search_scan_screen.dart';
import 'package:app/utils/gtin.dart';

void main() {
  group('ManualBarcodeEntry (#323)', () {
    // Mirror production: the screen renders this inside an RTL scroll view,
    // so the card has unbounded vertical space, with the recently-scanned
    // section below it.
    Widget host(ValueChanged<String> onSubmitted, {double textScale = 1}) =>
        MaterialApp(
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ManualBarcodeEntry(onSubmitted: onSubmitted),
                      const Text('נסרק לאחרונה'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

    void setViewport(WidgetTester tester, Size size) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    /// Asserts the icon and the field are centred in the card on both axes.
    void expectCentred(WidgetTester tester) {
      final card = tester.getRect(find.byKey(ManualBarcodeEntry.cardKey));
      final icon = tester.getRect(find.byIcon(Icons.keyboard));
      final field = tester.getRect(find.byType(TextField));
      expect(field.center.dx, moreOrLessEquals(card.center.dx, epsilon: 1));
      expect(icon.center.dx, moreOrLessEquals(card.center.dx, epsilon: 1));
      // Vertical centring (Column centred in a min-height box): the gap above
      // the icon equals the gap below the field.
      expect(
        icon.top - card.top,
        moreOrLessEquals(card.bottom - field.bottom, epsilon: 1),
      );
    }

    // The card must be exactly the viewfinder height at every width (the
    // old 1:1 square was as tall as the viewport was wide) and keep the
    // section below near the top of the page.
    for (final width in <double>[1024, 768, 2560]) {
      testWidgets(
          'wide web at ${width.toInt()} dp: the card stays 320 dp tall and the section below stays in view (#585)',
          (tester) async {
        setViewport(tester, Size(width, 768));
        await tester.pumpWidget(host((_) {}));

        expect(tester.takeException(), isNull);
        final card = tester.getSize(find.byKey(ManualBarcodeEntry.cardKey));
        // A 1:1 square was `width` dp tall here and pushed the section below
        // the 768 dp fold.
        expect(card, Size(width, SearchScanScreen.viewfinderHeight));
        expect(
          tester.getBottomLeft(find.text('נסרק לאחרונה')).dy,
          lessThan(768),
        );
        expectCentred(tester);
      });
    }

    testWidgets('phone: full-width card at the viewfinder height (#585)',
        (tester) async {
      setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(host((_) {}));

      expect(
        tester.getSize(find.byKey(ManualBarcodeEntry.cardKey)),
        const Size(390, SearchScanScreen.viewfinderHeight),
      );
      expectCentred(tester);
    });

    testWidgets(
        'narrow phone at 2x text: no overflow, the card stays at the 320 dp minimum (#585)',
        (tester) async {
      setViewport(tester, const Size(320, 640));
      await tester.pumpWidget(host((_) {}, textScale: 2));

      expect(tester.takeException(), isNull);
      // At 2x the content (~232 dp) still fits inside the minimum, so the
      // card does not need to grow; this guards against overflow only. The
      // growth case is covered by the test below.
      expect(
        tester.getSize(find.byKey(ManualBarcodeEntry.cardKey)).height,
        SearchScanScreen.viewfinderHeight,
      );
    });

    testWidgets(
        'content taller than 320 dp: the card grows past the minimum instead of overflowing (#585)',
        (tester) async {
      setViewport(tester, const Size(320, 640));
      // Padding + icon + field need only ~232 dp at 2x and still fit inside
      // 320 dp at 4x, so an extreme scale is what pushes the content past the
      // minimum. Unrealistic for a device, but it exercises the min-height
      // (not fixed-height) behaviour the card is built on.
      await tester.pumpWidget(host((_) {}, textScale: 8));

      expect(tester.takeException(), isNull);
      final card = tester.getRect(find.byKey(ManualBarcodeEntry.cardKey));
      expect(card.height, greaterThan(SearchScanScreen.viewfinderHeight));
      // Nothing is clipped: icon and field sit inside the grown card.
      final icon = tester.getRect(find.byIcon(Icons.keyboard));
      final field = tester.getRect(find.byType(TextField));
      expect(icon.top, greaterThanOrEqualTo(card.top));
      expect(field.bottom, lessThanOrEqualTo(card.bottom));
      // The section below follows the grown card rather than overlapping it.
      expect(
        tester.getTopLeft(find.text('נסרק לאחרונה')).dy,
        greaterThanOrEqualTo(card.bottom),
      );
    });

    testWidgets('restricts input to digits only', (tester) async {
      await tester.pumpWidget(host((_) {}));

      await tester.enterText(find.byType(TextField), 'a1b2-3c');
      await tester.pump();

      // Letters and symbols are stripped by FilteringTextInputFormatter.
      expect(find.text('123'), findsOneWidget);
    });

    testWidgets('constrains the field width to the design-system max',
        (tester) async {
      await tester.pumpWidget(host((_) {}));

      final box = tester.widget<ConstrainedBox>(
        find
            .ancestor(
              of: find.byType(TextField),
              matching: find.byType(ConstrainedBox),
            )
            .first,
      );
      expect(box.constraints.maxWidth, ManualBarcodeEntry.maxFieldWidth);
    });

    testWidgets('submits the trimmed entered barcode', (tester) async {
      String? submitted;
      await tester.pumpWidget(host((v) => submitted = v));

      await tester.enterText(find.byType(TextField), '7290000000015');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      expect(submitted, '7290000000015');
    });

    testWidgets('a UPC-A is submitted in its 13-digit form (#679)',
        (tester) async {
      String? submitted;
      await tester.pumpWidget(host((v) => submitted = v));

      await tester.enterText(find.byType(TextField), '042100005264');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      expect(submitted, '0042100005264');
    });

    testWidgets(
        'an invalid number shows the error under the field and is not '
        'submitted (#679)', (tester) async {
      String? submitted;
      await tester.pumpWidget(host((v) => submitted = v));

      await tester.enterText(find.byType(TextField), '7290000066319');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      expect(submitted, isNull);
      expect(find.text(BarcodeProblem.invalid.message), findsOneWidget);
    });

    testWidgets('editing clears the error', (tester) async {
      await tester.pumpWidget(host((_) {}));
      await tester.enterText(find.byType(TextField), '7290000066319');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(find.text(BarcodeProblem.invalid.message), findsOneWidget);

      await tester.enterText(find.byType(TextField), '72900');
      await tester.pump();

      expect(find.text(BarcodeProblem.invalid.message), findsNothing);
    });

    testWidgets('an empty submit does nothing', (tester) async {
      String? submitted;
      await tester.pumpWidget(host((v) => submitted = v));

      await tester.enterText(find.byType(TextField), '');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      expect(submitted, isNull);
      expect(find.text(BarcodeProblem.invalid.message), findsNothing);
    });
  });
}
