// Suite D (#435): the AI feedback assistant (#337), reached from the help
// center. Gemini and GitHub are the #430 fakes (scripted session, recording
// backend), so nothing leaves the machine.
import 'package:app/core/app_keys.dart';
import 'package:app/screens/ai_feedback_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../harness/e2e_waits.dart';

final class AiFeedbackPage {
  AiFeedbackPage(this.tester);

  final WidgetTester tester;

  static const greeting =
      'שלום! ספר/י לי בקצרה על התקלה או ההצעה שלך, ואשאל שאלות עד שיהיה לנו דיווח מסודר.';
  static const summaryNote =
      'סיכמתי את הדיווח. בדוק/י ולחץ/י "צור דיווח" כדי לשלוח.';
  static const successTitle = 'תודה על המשוב!';
  static const closeLabel = 'סגור';

  static String successBody(int n) => 'הדיווח נפתח בהצלחה (#$n).';

  Finder get screen => find.byType(AiFeedbackScreen);

  Finder text(String s) =>
      find.descendant(of: screen, matching: find.text(s));

  Finder get _input => find.descendant(
        of: find.byKey(const ValueKey<String>(AppKeys.aiFeedbackInput)),
        matching: find.byType(TextField),
      );

  /// Waits until the chat input is enabled (the AI session is ready).
  Future<void> waitUntilReady() => pumpUntil(
        tester,
        () =>
            _input.evaluate().isNotEmpty &&
            (tester.widget<TextField>(_input).enabled ?? true),
        reason: 'AI feedback input to be enabled',
      );

  Future<void> send(String message, {required String awaitText}) async {
    await tester.enterText(_input, message);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>(AppKeys.aiFeedbackSend)));
    await tester.pump();
    await pumpUntilFound(tester, find.text(awaitText));
    await settle(tester);
  }

  Future<void> createIssue() async {
    final button =
        find.byKey(const ValueKey<String>(AppKeys.aiFeedbackCreateIssue));
    await tester.ensureVisible(button);
    await settle(tester);
    await tester.tap(button);
    await tester.pump();
    await pumpUntilFound(tester, find.text(successTitle));
  }

  Future<void> closeSuccess() async {
    await tester.tap(find.widgetWithText(FilledButton, closeLabel));
    await tester.pump();
    await pumpUntilGone(tester, screen);
    await settle(tester);
  }
}
