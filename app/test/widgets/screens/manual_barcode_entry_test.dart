import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/screens/search_scan_screen.dart';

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

    testWidgets('wide web: the card stays 320 dp tall and the section below stays in view (#585)',
        (tester) async {
      setViewport(tester, const Size(1024, 768));
      await tester.pumpWidget(host((_) {}));

      expect(tester.takeException(), isNull);
      final card = tester.getSize(find.byKey(ManualBarcodeEntry.cardKey));
      // A 1:1 square was 1024 dp tall here and pushed the section below
      // the 768 dp fold.
      expect(card, const Size(1024, SearchScanScreen.viewfinderHeight));
      expect(tester.getBottomLeft(find.text('נסרק לאחרונה')).dy, lessThan(768));
    });

    testWidgets('phone: full-width card at the viewfinder height (#585)',
        (tester) async {
      setViewport(tester, const Size(390, 844));
      await tester.pumpWidget(host((_) {}));

      expect(
        tester.getSize(find.byKey(ManualBarcodeEntry.cardKey)),
        const Size(390, SearchScanScreen.viewfinderHeight),
      );
      // The field is still centred in the card.
      final card = tester.getRect(find.byKey(ManualBarcodeEntry.cardKey));
      final field = tester.getRect(find.byType(TextField));
      expect(field.center.dx, moreOrLessEquals(card.center.dx, epsilon: 1));
    });

    testWidgets('narrow phone at 2x text: the card grows instead of overflowing (#585)',
        (tester) async {
      setViewport(tester, const Size(320, 640));
      await tester.pumpWidget(host((_) {}, textScale: 2));

      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byKey(ManualBarcodeEntry.cardKey)).height,
        greaterThanOrEqualTo(SearchScanScreen.viewfinderHeight),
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

      await tester.enterText(find.byType(TextField), '7290000000001');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();

      expect(submitted, '7290000000001');
    });
  });
}
