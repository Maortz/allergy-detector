// Issue #708: after a report is sent, "חזרה לדף הבית" opens the Home tab and
// the back arrow returns to the screen the report was opened from. These
// tests go through the real report form and its real success screen, so
// they run the production navigation callbacks (the older tests inject
// their own `onHome`).
import 'package:app/models/user_profile.dart';
import 'package:app/screens/feedback_screen.dart';
import 'package:app/screens/feedback_success_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/product_report_route.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/recording_feedback_service.dart';
import '../../helpers/test_fixtures.dart';

const _reportLabel = 'דווח על טעות';
const _submitLabel = 'שלח דיווח לבדיקה';
const _homeLabel = 'חזרה לדף הבית';

/// The success screen's own app-bar back arrow (other screens below it also
/// have a "חזרה" tooltip).
Finder get _successBackArrow => find.descendant(
      of: find.byType(FeedbackSuccessScreen),
      matching: find.byTooltip('חזרה'),
    );

/// Runs a route transition to its end without pumpAndSettle: MainContainer's
/// Scan tab repeats its laser animation forever (CLAUDE.md).
Future<void> _pumpTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Sends the open report form and checks the success screen replaced it.
Future<void> _sendReport(WidgetTester tester) async {
  expect(find.byType(FeedbackScreen), findsOneWidget);
  await tester.ensureVisible(find.text(_submitLabel));
  await tester.tap(find.text(_submitLabel));
  await _pumpTransition(tester);
  expect(find.byType(FeedbackSuccessScreen), findsOneWidget);
  expect(find.byType(FeedbackScreen), findsNothing);
}

/// Mounts the real MainContainer (registered on [MainContainer.rootKey]),
/// selects [tab], and opens the report form above it.
Future<void> _openReportAboveTab(WidgetTester tester, int tab) async {
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    home: MainContainer(
      key: MainContainer.rootKey,
      userProfile: const UserProfile(hasCompletedOnboarding: true),
      allergens: const [],
      onProfileUpdated: (_) {},
    ),
  ));
  await tester.pump();
  MainContainer.rootKey.currentState!.setActiveTab(tab);
  await tester.pump();
  expect(MainContainer.rootKey.currentState!.currentIndex, tab);

  Navigator.of(MainContainer.rootKey.currentContext!).push(
    productReportRoute(
      TestFixtures.sampleProduct,
      feedbackService: RecordingFeedbackService(),
    ),
  );
  await _pumpTransition(tester);
}

void main() {
  setUp(() {
    // The favorite toggle and scan history read SharedPreferences.
    SharedPreferences.setMockInitialValues({});
  });

  group('report success navigation (#708)', () {
    testWidgets('A: the back arrow returns to the product page',
        (tester) async {
      final service = RecordingFeedbackService();
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        home: ProductDetailsScreen(
          product: TestFixtures.sampleProduct,
          userProfile: TestFixtures.sampleProfile,
          feedbackService: service,
        ),
      ));
      await tester.scrollUntilVisible(find.text(_reportLabel), 200);
      await tester.tap(find.text(_reportLabel));
      await _pumpTransition(tester);
      await _sendReport(tester);
      expect(service.calls, hasLength(1));

      await tester.tap(_successBackArrow);
      await _pumpTransition(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(FeedbackSuccessScreen), findsNothing);
      expect(find.byType(FeedbackScreen), findsNothing);
      expect(find.byType(ProductDetailsScreen), findsOneWidget);
    });

    testWidgets('B: "חזרה לדף הבית" opens the Home tab', (tester) async {
      await _openReportAboveTab(tester, 2); // קהילה, away from Home
      await _sendReport(tester);

      await tester.tap(find.widgetWithText(FilledButton, _homeLabel));
      await _pumpTransition(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(FeedbackSuccessScreen), findsNothing);
      expect(MainContainer.rootKey.currentState!.currentIndex, 0);
    });

    testWidgets('C: the back arrow returns to the opener tab, not Home',
        (tester) async {
      await _openReportAboveTab(tester, 2);
      await _sendReport(tester);

      await tester.tap(_successBackArrow);
      await _pumpTransition(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(FeedbackSuccessScreen), findsNothing);
      expect(MainContainer.rootKey.currentState!.currentIndex, 2);
    });
  });
}
