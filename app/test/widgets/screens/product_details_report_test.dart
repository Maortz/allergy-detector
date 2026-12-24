// Issue #509: the product-details "דווח על טעות" row stores the report through
// FeedbackService, and the form follows report-issue.md §1 / §5.5: success
// only after a stored row, error toast and stay on the form otherwise.
import 'dart:async';
import 'dart:typed_data';

import 'package:app/screens/feedback_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/services/feedback_service.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/recording_feedback_service.dart';
import '../../helpers/test_fixtures.dart';

const _reportLabel = 'דווח על טעות';
const _submitLabel = 'שלח דיווח לבדיקה';
const _successHeadline = 'הדיווח נשלח בהצלחה!';
const _errorToast = 'שגיאה בשליחת המשוב. נסה שנית.';

Future<void> _openReport(
  WidgetTester tester, {
  FeedbackService? feedbackService,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    home: ProductDetailsScreen(
      product: TestFixtures.sampleProduct,
      userProfile: TestFixtures.sampleProfile,
      feedbackService: feedbackService,
    ),
  ));
  await tester.scrollUntilVisible(find.text(_reportLabel), 200);
  await tester.tap(find.text(_reportLabel));
  await tester.pumpAndSettle();
  expect(find.byType(FeedbackScreen), findsOneWidget);
}

Future<void> _tapSubmit(WidgetTester tester) async {
  await tester.ensureVisible(find.text(_submitLabel));
  await tester.tap(find.text(_submitLabel));
  await tester.pump();
}

void main() {
  setUp(() {
    // The favorite toggle reads SharedPreferences on mount.
    SharedPreferences.setMockInitialValues({});
  });

  group('product details report row (#509)', () {
    testWidgets('opening the form needs no Supabase until submit',
        (tester) async {
      // No service injected and Supabase is not initialised in tests: the
      // route must only resolve the real client when the user submits.
      await _openReport(tester);
      expect(find.text(_successHeadline), findsNothing);
    });

    testWidgets('submit stores one report and shows success only after the '
        'insert completes', (tester) async {
      final service = RecordingFeedbackService()
        ..pending = Completer<void>();
      await _openReport(tester, feedbackService: service);

      await tester.tap(find.text('רכיבים לא נכונים'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), '  חסר רכיב  ');
      await _tapSubmit(tester);

      expect(service.calls.single, (
        productId: TestFixtures.sampleProduct.id,
        type: 'ingredients_wrong',
        message: 'חסר רכיב',
      ));
      // Insert still in flight: the form stays up (§5.5 step 2).
      expect(find.byType(FeedbackScreen), findsOneWidget);
      expect(find.text(_successHeadline), findsNothing);

      service.pending!.complete();
      await tester.pumpAndSettle();
      expect(find.text(_successHeadline), findsOneWidget);
      expect(find.byType(FeedbackScreen), findsNothing);
    });

    testWidgets('a failed insert shows the error toast and keeps the form; a '
        'retry stores the report', (tester) async {
      final service = RecordingFeedbackService()
        ..error = Exception('offline');
      await _openReport(tester, feedbackService: service);

      await _tapSubmit(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(_errorToast), findsOneWidget);
      expect(find.byType(FeedbackScreen), findsOneWidget);
      expect(find.text(_successHeadline), findsNothing);
      // Default chip (§6.2 / §7.7).
      expect(service.calls.single.type, 'allergens_wrong');

      // The floating toast can cover the submit button; dismiss it first.
      ScaffoldMessenger.of(tester.element(find.byType(FeedbackScreen)))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();
      service.error = null;
      await _tapSubmit(tester);
      await tester.pumpAndSettle();

      expect(service.calls, hasLength(2));
      expect(find.text(_successHeadline), findsOneWidget);
    });

    testWidgets('the picked image reaches FeedbackService (#582)',
        (tester) async {
      final service = RecordingFeedbackService();
      await _openReport(tester, feedbackService: service);
      final image = XFile.fromData(Uint8List(4), name: 'label.jpg');

      // The picker is a platform channel; call the form's submit callback the
      // way _submit does, with a picked file.
      await tester
          .widget<FeedbackScreen>(find.byType(FeedbackScreen))
          .onSubmit('image_mismatch', '', image);

      expect(service.calls.single.type, 'image_mismatch');
      expect(service.images.single, same(image));
    });
  });
}
