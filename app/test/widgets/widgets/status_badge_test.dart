import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/widgets/status_badge.dart';
import 'package:app/models/allergen.dart';
import 'package:app/theme/app_colors.dart';

void main() {
  group('StatusBadge', () {
    testWidgets('displays "בטוח" with check icon for safe status', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: StatusBadge(status: AllergenStatus.safe),
          ),
        ),
      );

      expect(find.text('בטוח'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('displays "זהירות" with warning icon for caution status', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: StatusBadge(status: AllergenStatus.caution),
          ),
        ),
      );

      expect(find.text('זהירות'), findsOneWidget);
      expect(find.byIcon(Icons.warning), findsOneWidget);
    });

    testWidgets('displays "הימנע" with dangerous icon for avoid status', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: StatusBadge(status: AllergenStatus.avoid),
          ),
        ),
      );

      expect(find.text('הימנע'), findsOneWidget);
      expect(find.byIcon(Icons.dangerous), findsOneWidget);
    });

    testWidgets('hides icon when showIcon is false', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: StatusBadge(status: AllergenStatus.safe, showIcon: false),
          ),
        ),
      );

      expect(find.text('בטוח'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNothing);
    });

    testWidgets('displays grey "לא נבדק" with help icon for unchecked (#640)',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: StatusBadge(status: AllergenStatus.unchecked)),
        ),
      );

      final colors = AppColorsExt.light();
      expect(find.text('לא נבדק'), findsOneWidget);
      expect(find.byIcon(Icons.help), findsOneWidget);
      expect(find.textContaining('בטוח'), findsNothing);
      expect(tester.widget<Text>(find.text('לא נבדק')).style!.color,
          colors.uncheckedText);
      final box = tester.widget<Container>(find
          .ancestor(of: find.text('לא נבדק'), matching: find.byType(Container))
          .first);
      expect((box.decoration! as BoxDecoration).color,
          colors.uncheckedBackground);
    });
  });
}