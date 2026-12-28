import 'package:app/services/add_product_save_controller.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/widgets/add_product_save_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(
      theme: buildAppTheme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: child),
      ),
    );

void main() {
  testWidgets('says what the save is doing, without a second spinner',
      (tester) async {
    await tester.pumpWidget(_host(const AddProductSaveStatus(
        phase: AddProductSavePhase.uploadingPhotos)));
    expect(find.text(AddProductSaveStatus.uploadingPhotosLabel), findsOneWidget);
    expect(find.text(AddProductSaveStatus.stopWaitingLabel), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pumpWidget(_host(
        const AddProductSaveStatus(phase: AddProductSavePhase.saving)));
    expect(find.text(AddProductSaveStatus.savingLabel), findsOneWidget);
  });

  testWidgets('offers to stop waiting when given a callback', (tester) async {
    var stopped = 0;
    await tester.pumpWidget(_host(AddProductSaveStatus(
      phase: AddProductSavePhase.saving,
      onStopWaiting: () => stopped++,
    )));
    expect(find.text(AddProductSaveStatus.stopWaitingHint), findsOneWidget);
    await tester.tap(find.text(AddProductSaveStatus.stopWaitingLabel));
    expect(stopped, 1);
    expect(tester.getSize(find.byType(TextButton)).height,
        greaterThanOrEqualTo(48));
  });

  testWidgets('idle shows nothing', (tester) async {
    await tester.pumpWidget(
        _host(const AddProductSaveStatus(phase: AddProductSavePhase.idle)));
    expect(find.byType(Text), findsNothing);
  });
}
