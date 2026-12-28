import 'package:app/core/app_keys.dart';
import 'package:app/widgets/barcode_not_found_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _barcode = '7290000000001';

Widget _host({
  required ValueChanged<BarcodeNotFoundAction> onResult,
  bool canAddProduct = true,
  String message = BarcodeNotFoundSheet.body,
  String heading = BarcodeNotFoundSheet.title,
}) =>
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async => onResult(await showBarcodeNotFoundSheet(
                context,
                barcode: _barcode,
                canAddProduct: canAddProduct,
                message: message,
                heading: heading,
              )),
              child: const Text('פתח'),
            ),
          ),
        ),
      ),
    );

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('פתח'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('says not found, shows the barcode and both actions, RTL',
      (tester) async {
    await tester.pumpWidget(_host(onResult: (_) {}));
    await _open(tester);

    expect(find.text(BarcodeNotFoundSheet.title), findsOneWidget);
    expect(find.text(BarcodeNotFoundSheet.body), findsOneWidget);
    expect(find.text(BarcodeNotFoundSheet.barcodeLabel), findsOneWidget);
    expect(find.text(_barcode), findsOneWidget);
    expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsOneWidget);
    expect(find.text(BarcodeNotFoundSheet.scanAgainLabel), findsOneWidget);
    expect(find.byKey(const ValueKey(AppKeys.scanNotFoundAddProduct)),
        findsOneWidget);
    expect(find.byKey(const ValueKey(AppKeys.scanNotFoundScanAgain)),
        findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text(BarcodeNotFoundSheet.title))),
      TextDirection.rtl,
    );
    // The digit run stays LTR inside the RTL sheet.
    expect(tester.widget<Text>(find.text(_barcode)).textDirection,
        TextDirection.ltr);
  });

  testWidgets('add product resolves to addProduct', (tester) async {
    BarcodeNotFoundAction? result;
    await tester.pumpWidget(_host(onResult: (a) => result = a));
    await _open(tester);

    await tester.tap(find.text(BarcodeNotFoundSheet.addProductLabel));
    await tester.pumpAndSettle();

    expect(result, BarcodeNotFoundAction.addProduct);
    expect(find.byType(BarcodeNotFoundSheet), findsNothing);
  });

  testWidgets('scan again resolves to scanAgain', (tester) async {
    BarcodeNotFoundAction? result;
    await tester.pumpWidget(_host(onResult: (a) => result = a));
    await _open(tester);

    await tester.tap(find.text(BarcodeNotFoundSheet.scanAgainLabel));
    await tester.pumpAndSettle();

    expect(result, BarcodeNotFoundAction.scanAgain);
  });

  testWidgets('tapping outside the sheet counts as scan again',
      (tester) async {
    BarcodeNotFoundAction? result;
    await tester.pumpWidget(_host(onResult: (a) => result = a));
    await _open(tester);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(result, BarcodeNotFoundAction.scanAgain);
  });

  testWidgets('canAddProduct false hides the add action', (tester) async {
    await tester.pumpWidget(_host(onResult: (_) {}, canAddProduct: false));
    await _open(tester);

    expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);
    expect(find.text(BarcodeNotFoundSheet.scanAgainLabel), findsOneWidget);
  });

  testWidgets('a custom message replaces the body', (tester) async {
    await tester.pumpWidget(
      _host(onResult: (_) {}, canAddProduct: false, message: 'הסבר'),
    );
    await _open(tester);

    expect(find.text('הסבר'), findsOneWidget);
    expect(find.text(BarcodeNotFoundSheet.body), findsNothing);
    expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);
  });

  testWidgets('a custom heading replaces the title (#713)', (tester) async {
    await tester.pumpWidget(
      _host(
        onResult: (_) {},
        heading: BarcodeNotFoundSheet.removedTitle,
        message: BarcodeNotFoundSheet.removedBody,
        canAddProduct: false,
      ),
    );
    await _open(tester);

    expect(find.text(BarcodeNotFoundSheet.removedTitle), findsOneWidget);
    expect(find.text(BarcodeNotFoundSheet.title), findsNothing);
    expect(find.text(BarcodeNotFoundSheet.removedBody), findsOneWidget);
    expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);
    expect(find.text(BarcodeNotFoundSheet.scanAgainLabel), findsOneWidget);
  });
}
