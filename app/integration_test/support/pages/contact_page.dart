// Suite D (#435): the contact sheet (`contact-us.md`), opened from the help
// center's "פנה אלינו" entry as a bottom sheet. It opens the user's mail app
// (#707).
import 'package:app/screens/contact_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../harness/e2e_waits.dart';

final class ContactPage {
  ContactPage(this.tester);

  final WidgetTester tester;

  static const emailRow = 'דואר אלקטרוני';
  static const removedRows = ['מוקד טלפוני', 'שעות פעילות'];
  static const submitLabel = 'פתח באפליקציית הדוא"ל';
  static const subjectHint = 'בחר נושא';
  static const productMistakeNote =
      'טעות בפרטי מוצר? דווחו עליה בדף המוצר, בכפתור "דווח על טעות". כך הדיווח נשמר אצלנו יחד עם פרטי המוצר.';
  static const mailUnavailableTitle = 'לא הצלחנו לפתוח אפליקציית דוא"ל';

  /// Removed by #707; must never show again.
  static const oldSuccessTitle = 'ההודעה נשלחה בהצלחה!';

  /// `contact-us.md` §5.3 inline error copy (subject, message).
  static const specErrors = ['נא לבחור נושא', 'נא לכתוב הודעה'];

  Finder get screen => find.byType(ContactScreen);

  /// The contact form; it stays after the mail app is asked to open (#707).
  Finder get form => find.descendant(of: screen, matching: find.byType(Form));

  /// The mail-unavailable card (§5.6).
  Finder get mailFallback => find.descendant(
        of: screen,
        matching: find.byKey(ContactScreen.mailFallbackKey),
      );

  Finder text(String s) =>
      find.descendant(of: screen, matching: find.text(s));

  Future<void> tapRow(String label) async {
    final row = text(label);
    await tester.ensureVisible(row);
    await settle(tester);
    await tester.tap(row);
    await tester.pump();
  }

  /// Types [value] into the message field, the sheet's one [TextFormField].
  Future<void> enterMessage(String value) async {
    final field =
        find.descendant(of: screen, matching: find.byType(TextFormField));
    await tester.ensureVisible(field);
    await settle(tester);
    await tester.enterText(field, value);
    await tester.pump();
  }

  Future<void> chooseSubject(String subject) async {
    final hint = text(subjectHint);
    await tester.ensureVisible(hint);
    await settle(tester);
    await tester.tap(hint);
    await settle(tester);
    await tester.tap(find.text(subject).last);
    await settle(tester);
  }

  Future<void> submit() async {
    final button = find.widgetWithText(FilledButton, submitLabel);
    await tester.ensureVisible(button);
    await settle(tester);
    await tester.tap(button);
    await settle(tester);
  }

  /// The number of fields that currently show an inline error.
  int get errorCount => tester
      .widgetList<InputDecorator>(
        find.descendant(of: screen, matching: find.byType(InputDecorator)),
      )
      .where((d) => d.decoration.errorText != null)
      .length;
}
