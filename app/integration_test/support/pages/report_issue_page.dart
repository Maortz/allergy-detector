// Suite D (#435): the product report screen (`report-issue.md`) and its
// success screen (`report-success.md`).
import 'package:app/core/app_keys.dart';
import 'package:app/screens/feedback_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../harness/e2e_waits.dart';

final class ReportIssuePage {
  ReportIssuePage(this.tester);

  final WidgetTester tester;

  static const title = 'דיווח על שגיאה';
  static const submitLabel = 'שלח דיווח לבדיקה';
  static const cancelLabel = 'ביטול';
  static const successHeadline = 'הדיווח נשלח בהצלחה!';
  static const errorToast = 'שגיאה בשליחת המשוב. נסה שנית.';

  /// `report-issue.md` §6.3 keys → chip labels.
  static const chipLabels = <String, String>{
    'allergens_wrong': 'אלרגנים שגויים',
    'ingredients_wrong': 'רכיבים לא נכונים',
    'image_mismatch': 'תמונה לא תואמת',
    'other': 'אחר',
  };

  Finder get screen => find.byType(FeedbackScreen);

  Finder text(String s) =>
      find.descendant(of: screen, matching: find.text(s));

  Finder _chipLabel(String key) => text(chipLabels[key]!);

  /// §4.4 selected state: SemiBold label in the primary color.
  bool isChipSelected(String key) {
    final label = _chipLabel(key);
    final style = tester.widget<Text>(label).style;
    final primary = Theme.of(tester.element(label)).colorScheme.primary;
    return style?.fontWeight == FontWeight.w600 && style?.color == primary;
  }

  Future<void> chooseChip(String key) async {
    final label = _chipLabel(key);
    await tester.ensureVisible(label);
    await tester.tap(label);
    await tester.pump();
  }

  Future<void> enterDetails(String details) async {
    await tester.enterText(
      find.descendant(of: screen, matching: find.byType(TextField)),
      details,
    );
    await tester.pump();
  }

  Future<void> submit() async {
    final button = find.byKey(const ValueKey<String>(AppKeys.feedbackSubmit));
    await tester.ensureVisible(button);
    await settle(tester);
    await tester.tap(button);
    await tester.pump();
  }

  Future<void> cancel() async {
    final button = find.widgetWithText(OutlinedButton, cancelLabel);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await pumpUntilGone(tester, screen);
    await settle(tester);
  }
}
