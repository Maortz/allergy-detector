// Suite D (#435): the contact sheet (`contact-us.md`), opened from the help
// center's "פנה אלינו" entry as a bottom sheet.
import 'package:app/screens/contact_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../harness/e2e_waits.dart';

/// Index into the sheet's [TextFormField]s, in widget order.
enum ContactField { name, email, message }

final class ContactPage {
  ContactPage(this.tester);

  final WidgetTester tester;

  static const emailRow = 'דואר אלקטרוני';
  static const phoneRow = 'מוקד טלפוני';
  static const hoursRow = 'שעות פעילות';
  static const submitLabel = 'שלח הודעה';
  static const subjectHint = 'בחר נושא';
  static const successTitle = 'ההודעה נשלחה בהצלחה!';
  static const successBody = 'נחזור אליכם בהקדם האפשרי.';
  static const returnHomeLabel = 'חזרה לדף הבית';
  static const invalidEmailError = 'נא להזין כתובת דוא"ל תקינה';

  /// `contact-us.md` §5.3 inline error copy (name, e-mail, subject, message).
  static const specErrors = [
    'נא למלא שם מלא',
    'נא להזין כתובת דוא"ל תקינה',
    'נא לבחור נושא',
    'נא לכתוב הודעה',
  ];

  Finder get screen => find.byType(ContactScreen);

  /// The contact form; gone once the in-place success state shows (§5.5).
  Finder get form => find.descendant(of: screen, matching: find.byType(Form));

  Finder text(String s) =>
      find.descendant(of: screen, matching: find.text(s));

  Future<void> tapRow(String label) async {
    final row = text(label);
    await tester.ensureVisible(row);
    await settle(tester);
    await tester.tap(row);
    await tester.pump();
  }

  Future<void> enter(ContactField f, String value) async {
    final field = find
        .descendant(of: screen, matching: find.byType(TextFormField))
        .at(f.index);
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

  Future<void> returnHome() async {
    final button = text(returnHomeLabel);
    await tester.ensureVisible(button);
    await settle(tester);
    await tester.tap(button);
    await pumpUntilGone(tester, screen);
    await settle(tester);
  }
}
