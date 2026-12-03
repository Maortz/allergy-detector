import 'package:app/core/app_keys.dart';
import 'package:app/widgets/e2e_target.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Issue #430: stable Keys + Semantics identifiers for E2E suites.
void main() {
  group('E2ETarget', () {
    Widget target() => const MaterialApp(
      home: Center(
        child: E2ETarget(
          id: 'x.y',
          child: SizedBox(width: 40, height: 20),
        ),
      ),
    );

    testWidgets('exposes a ValueKey and a semantics identifier',
        (tester) async {
      await tester.pumpWidget(target());
      expect(find.byKey(const ValueKey<String>('x.y')), findsOneWidget);
      expect(find.bySemanticsIdentifier('x.y'), findsOneWidget);
    });

    testWidgets('does not change layout', (tester) async {
      await tester.pumpWidget(target());
      final keyed = find.byKey(const ValueKey<String>('x.y'));
      expect(tester.getSize(keyed), const Size(40, 20));
      expect(
        tester.getTopLeft(keyed),
        tester.getTopLeft(find.byType(SizedBox).last),
      );
    });

    test('AppKeys ids are stable', () {
      expect(AppKeys.productStatus('avoid'), 'product.status.avoid');
      expect(AppKeys.wizardStep(3), 'wizard.step.3');
      expect(AppKeys.navScan, 'nav.scan');
    });
  });
}
