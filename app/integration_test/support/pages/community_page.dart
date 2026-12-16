import 'package:app/core/app_keys.dart';
import 'package:app/screens/community_review_screen.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/screens/home_screen.dart';
import 'package:app/screens/review_all_clear_screen.dart';
import 'package:app/screens/review_next_screen.dart';
import 'package:app/widgets/stat_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../harness/e2e_waits.dart';
import '../suite_c/suite_c_data.dart';
import 'main_shell_page.dart';

/// The community hub (`community-hub.md`), the review flow
/// (`community-review.md`, `review-next-item.md`, `review-all-clear.md`) and
/// the viewport override CMR-06 uses.
final class CommunityPage {
  CommunityPage(this.tester);

  final WidgetTester tester;

  static const addProductLabel = 'הוספת מוצר חדש';
  static const startLabel = 'התחל בבדיקה';
  static const verifiedLabel = 'אומתו בהצלחה';
  static const addedLabel = 'מוצרים נוספו';
  static const helpTitle = 'עזרו לקהילה';
  static const peerTitle = 'בקרת עמיתים';
  static const loadQueueError = 'אירעה שגיאה בטעינת רשימת הבדיקות. נסה שוב.';
  static const reasonLabel = 'סיבת הפסילה (במידה ונפסל)';
  static const reasonRequired = 'יש להזין סיבת פסילה';
  static const checkNow = 'בדוק עכשיו';
  static const allClearTitle = 'כל הכבוד!';
  static const allClearHome = 'חזרה לבית';

  Future<void> open() async {
    await MainShellPage(tester).selectTab(2);
    await pumpUntilFound(tester, find.byType(CommunityScreen));
  }

  /// The value shown on the stat card labelled [label].
  String statValue(String label) => tester
      .widget<StatCard>(
        find.byWidgetPredicate((w) => w is StatCard && w.label == label),
      )
      .value;

  Future<void> waitForStats({required int verified, required int added}) =>
      pumpUntil(
        tester,
        () =>
            statValue(verifiedLabel) == '$verified' &&
            statValue(addedLabel) == '$added',
        reason: 'stat cards $verified verified / $added added',
      );

  Finder pendingText(int n) => find.textContaining(
        n == 1 ? 'מוצר אחד' : '$n מוצרים',
        findRichText: true,
      );

  /// Waits for the live queue: in debug builds the hub shows a stub queue
  /// until its first `pending_reviews` load resolves.
  Future<void> waitForPending(int n) => pumpUntilFound(tester, pendingText(n));

  Finder get startButton => find.widgetWithText(FilledButton, startLabel);

  bool get startEnabled => tester.widget<FilledButton>(startButton).enabled;

  Future<void> tapStart({bool twice = false}) async {
    await tester.ensureVisible(startButton);
    await tester.pump();
    await tester.tap(startButton);
    if (twice) {
      await tester.tap(startButton, warnIfMissed: false);
    }
    await tester.pump();
  }

  Future<void> waitForReview() async {
    await pumpUntilFound(tester, find.byType(CommunityReviewScreen));
    await settle(tester);
  }

  Finder remaining(int n) => find.text('$n נותרו');

  /// Approves the current item and waits for the next-item or All Clear
  /// screen.
  Future<void> approve() async {
    final button = find.byKey(const ValueKey<String>(AppKeys.reviewApprove));
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await pumpUntil(
      tester,
      () =>
          find.byType(ReviewNextScreen).evaluate().isNotEmpty ||
          find.byType(ReviewAllClearScreen).evaluate().isNotEmpty,
      reason: 'next-item or All Clear screen',
    );
    await settle(tester);
  }

  Future<void> enterReason(String text) async {
    final field = find.widgetWithText(TextField, reasonLabel);
    await tester.ensureVisible(field);
    await tester.pump();
    await tester.enterText(field, text);
    await tester.pump();
  }

  Future<void> tapReject() async {
    final button = find.byKey(const ValueKey<String>(AppKeys.reviewReject));
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();
  }

  Future<void> checkNextNow() async {
    final button = find.text(checkNow);
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await waitForReview();
  }

  Future<void> returnHome() async {
    final button = find.text(allClearHome);
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await pumpUntilFound(tester, find.byType(HomeScreen));
    await settle(tester);
  }

  /// Overrides the surface width. The CALLER registers
  /// `addTearDown(() => binding.setSurfaceSize(null))` once per test.
  Future<void> setViewportWidth(double w) async {
    await IntegrationTestWidgetsFlutterBinding.instance
        .setSurfaceSize(Size(w, SuiteCData.viewportHeight));
    await tester.pump();
    await settle(tester);
  }

  /// The rect of the first [text], scoped to a [within] widget type if given.
  Rect rectOfText(String text, {Type? within}) {
    final finder = within == null
        ? find.text(text)
        : find.descendant(of: find.byType(within), matching: find.text(text));
    return tester.getRect(finder.first);
  }
}
