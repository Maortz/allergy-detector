// Suite D (#435): the help center (nav-drawer-user.md §3 row 5) and its
// entries to the AI assistant and the contact sheet (contact-us.md).
import 'package:app/screens/ai_feedback_screen.dart';
import 'package:app/screens/contact_screen.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/help_center_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../harness/e2e_waits.dart';
import 'main_shell_page.dart';

final class HelpCenterPage {
  HelpCenterPage(this.tester);

  final WidgetTester tester;

  static const title = 'מרכז עזרה';
  static const faqHeading = 'שאלות נפוצות';
  static const aiEntry = 'דווח על תקלה או הצעה';
  static const contactEntry = 'פנה אלינו';

  static const faqQuestions = [
    'איך סורקים מוצר?',
    'איך מעדכנים את רשימת האלרגיות שלי?',
    'מה המשמעות של צבעי הסטטוס?',
    'המוצר שחיפשתי לא נמצא — מה לעשות?',
  ];

  static const firstAnswer =
      'פתח את לשונית הסריקה, יישר את הברקוד בתוך המסגרת והמתן לקריאה אוטומטית.';

  Finder get screen => find.byType(HelpCenterScreen);

  Finder _inScreen(String s) =>
      find.descendant(of: screen, matching: find.text(s));

  Future<void> open() =>
      MainShellPage(tester).openDrawerDestination(DrawerDestination.helpCenter);

  Future<void> expandFaq(String question) async {
    final tile = _inScreen(question);
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await settle(tester);
  }

  Future<void> openAiFeedback() async {
    final entry = _inScreen(aiEntry);
    await tester.ensureVisible(entry);
    await settle(tester);
    await tester.tap(entry);
    await tester.pump();
    await pumpUntilFound(tester, find.byType(AiFeedbackScreen));
  }

  Future<void> openContact() async {
    final entry = _inScreen(contactEntry);
    await tester.ensureVisible(entry);
    await settle(tester);
    await tester.tap(entry);
    await tester.pump();
    await pumpUntilFound(tester, find.byType(ContactScreen));
    await settle(tester);
  }
}
