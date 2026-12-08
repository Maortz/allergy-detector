import 'package:app/utils/text_scale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<double> _scaleUnder(WidgetTester tester, TextScaler scaler) async {
  late double factor;
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(textScaler: scaler),
      child: Builder(
        builder: (context) {
          factor = textScaleOf(context);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return factor;
}

void main() {
  testWidgets('is 1.0 with no scaling', (tester) async {
    expect(await _scaleUnder(tester, TextScaler.noScaling), 1.0);
  });

  testWidgets('reads the factor from MediaQuery.textScaler', (tester) async {
    expect(await _scaleUnder(tester, const TextScaler.linear(2.0)), 2.0);
    expect(
      await _scaleUnder(tester, const TextScaler.linear(1.3)),
      closeTo(1.3, 1e-9),
    );
  });
}
