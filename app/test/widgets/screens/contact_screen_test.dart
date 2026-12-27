import 'dart:async';

import 'package:app/screens/contact_screen.dart';
import 'package:app/services/contact_mail.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_url_launcher.dart';

Widget _buildSubject() => const MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: ContactScreen(),
      ),
    );

Future<void> _selectSubject(WidgetTester tester, String subject) async {
  // The direct-contact section above the form pushes the dropdown down, so
  // scroll it into view before tapping.
  await tester.ensureVisible(find.byType(DropdownButtonFormField<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.byType(DropdownButtonFormField<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(subject).last);
  await tester.pumpAndSettle();
}

/// The message is the only `TextFormField` (the subject is a dropdown).
Future<void> _enterMessage(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextFormField), text);
  await tester.pump();
}

Future<void> _tapOpen(WidgetTester tester) async {
  final button = find.text('פתח באפליקציית הדוא"ל');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _fillValidForm(WidgetTester tester) async {
  await _enterMessage(tester, 'שלום, יש לי שאלה');
  await _selectSubject(tester, 'תמיכה טכנית');
}

void main() {
  group('ContactScreen form (#707)', () {
    testWidgets('shows only the subject and message fields (#707)',
        (tester) async {
      await tester.pumpWidget(_buildSubject());
      expect(find.byType(TextFormField), findsOneWidget);
      expect(find.byType(DropdownButtonFormField<String>), findsOneWidget);
      expect(find.text('שם מלא'), findsNothing);
      expect(find.text('דוא"ל'), findsNothing);
      expect(find.text('שלח הודעה'), findsNothing);
      expect(find.text('פתח באפליקציית הדוא"ל'), findsOneWidget);
      expect(
        find.text(
          'ההודעה תיפתח באפליקציית הדוא"ל שלכם, ותישלח רק כשתלחצו שם על שליחה.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
        'empty submit shows the §5.3 subject and message errors and opens '
        'nothing', (tester) async {
      final fake = installFakeUrlLauncher();
      await tester.pumpWidget(_buildSubject());
      await _tapOpen(tester);

      expect(find.text('נא לבחור נושא'), findsOneWidget);
      expect(find.text('נא לכתוב הודעה'), findsOneWidget);
      expect(find.text('נא למלא שם מלא'), findsNothing);
      expect(fake.launched, isEmpty);
    });

    testWidgets(
        'a valid form opens one mailto: link with the address, subject and '
        'message', (tester) async {
      final fake = installFakeUrlLauncher();
      await tester.pumpWidget(_buildSubject());
      await _enterMessage(tester, '  חסר חלב & "גלוטן"\nשורה 2 + 3=5?  ');
      await _selectSubject(tester, 'דיווח על טעות במוצר');
      await _tapOpen(tester);

      final uri = Uri.parse(fake.launched.single);
      expect(uri.scheme, 'mailto');
      expect(uri.path, kContactEmail);
      expect(uri.queryParameters, {
        'subject': 'דיווח על טעות במוצר',
        'body': 'חסר חלב & "גלוטן"\nשורה 2 + 3=5?',
      });
      expect(fake.canLaunchCalls, 0);
    });

    testWidgets('never claims the message was sent, and keeps the form',
        (tester) async {
      installFakeUrlLauncher(FakeLaunchOutcome.opens);
      await tester.pumpWidget(_buildSubject());
      await _fillValidForm(tester);
      await _tapOpen(tester);

      expect(find.textContaining('נשלח'), findsNothing);
      expect(find.text('ההודעה נשלחה בהצלחה!'), findsNothing);
      expect(find.byType(Form), findsOneWidget);
      expect(find.text('שלום, יש לי שאלה'), findsOneWidget);
      expect(find.byKey(ContactScreen.mailFallbackKey), findsNothing);
    });

    for (final outcome in [
      FakeLaunchOutcome.refuses,
      FakeLaunchOutcome.throws,
    ]) {
      testWidgets(
          'when no mail app opens (${outcome.name}) shows the fallback and '
          'keeps the text', (tester) async {
        installFakeUrlLauncher(outcome);
        await tester.pumpWidget(_buildSubject());
        await _fillValidForm(tester);
        await _tapOpen(tester);

        final card = find.byKey(ContactScreen.mailFallbackKey);
        expect(card, findsOneWidget);
        expect(
          find.descendant(
            of: card,
            matching: find.text('לא הצלחנו לפתוח אפליקציית דוא"ל'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: card,
            matching: find.text(
              'אפשר להעתיק את הכתובת ולשלוח לנו את ההודעה מכל תיבת דוא"ל. '
              'מה שכתבתם נשאר בטופס.',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: card, matching: find.text('העתק כתובת')),
          findsOneWidget,
        );
        final selectable = tester.widget<SelectableText>(
          find.descendant(of: card, matching: find.byType(SelectableText)),
        );
        expect(selectable.data, kContactEmail);
        expect(find.text('שלום, יש לי שאלה'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the copy button puts the address on the clipboard',
        (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      installFakeUrlLauncher(FakeLaunchOutcome.refuses);
      await tester.pumpWidget(_buildSubject());
      await _fillValidForm(tester);
      await _tapOpen(tester);

      await tester.tap(find.text('העתק כתובת'));
      await tester.pump();

      expect(copied, kContactEmail);
      expect(find.text('הכתובת הועתקה'), findsOneWidget);
    });

    testWidgets('a later successful open hides the fallback', (tester) async {
      final fake = installFakeUrlLauncher(FakeLaunchOutcome.refuses);
      await tester.pumpWidget(_buildSubject());
      await _fillValidForm(tester);
      await _tapOpen(tester);
      expect(find.byKey(ContactScreen.mailFallbackKey), findsOneWidget);

      fake.outcome = FakeLaunchOutcome.opens;
      await _tapOpen(tester);

      expect(find.byKey(ContactScreen.mailFallbackKey), findsNothing);
      expect(fake.launched, hasLength(2));
    });

    testWidgets(
        'an unexpected launcher error shows the fallback and re-enables the '
        'button', (tester) async {
      final fake = installFakeUrlLauncher(FakeLaunchOutcome.throwsUnexpected);
      await tester.pumpWidget(_buildSubject());
      await _fillValidForm(tester);
      await _tapOpen(tester);

      expect(tester.takeException(), isNull);
      expect(find.byKey(ContactScreen.mailFallbackKey), findsOneWidget);
      expect(find.text('שלום, יש לי שאלה'), findsOneWidget);
      final button = tester.widget<ButtonStyleButton>(find.ancestor(
        of: find.text('פתח באפליקציית הדוא"ל'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ));
      expect(button.onPressed, isNotNull);

      fake.outcome = FakeLaunchOutcome.opens;
      await _tapOpen(tester);

      expect(fake.launched, hasLength(2));
      expect(find.byKey(ContactScreen.mailFallbackKey), findsNothing);
    });

    testWidgets(
        'a second tap while the mail app is opening launches nothing more',
        (tester) async {
      final fake = installFakeUrlLauncher();
      fake.hold = Completer<void>();
      await tester.pumpWidget(_buildSubject());
      await _fillValidForm(tester);

      final button = find.text('פתח באפליקציית הדוא"ל');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();

      expect(fake.launched, hasLength(1));

      fake.hold!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('a message of only spaces is refused', (tester) async {
      final fake = installFakeUrlLauncher();
      await tester.pumpWidget(_buildSubject());
      await _enterMessage(tester, '   ');
      await _selectSubject(tester, 'תמיכה טכנית');
      await _tapOpen(tester);

      expect(find.text('נא לכתוב הודעה'), findsOneWidget);
      expect(fake.launched, isEmpty);
    });

    testWidgets('writes nothing the user typed to the log (#707)',
        (tester) async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? m, {int? wrapWidth}) {
        if (m != null) logs.add(m);
      };
      try {
        installFakeUrlLauncher(FakeLaunchOutcome.refuses);
        await tester.pumpWidget(_buildSubject());
        await _enterMessage(tester, 'milk_is_missing');
        await _selectSubject(tester, 'דיווח על טעות במוצר');
        await _tapOpen(tester);

        expect(
          logs.where((l) =>
              l.contains('milk_is_missing') ||
              l.contains('דיווח על טעות במוצר')),
          isEmpty,
        );
      } finally {
        debugPrint = original;
      }
    });
  });

  group('ContactScreen direct-contact section', () {
    testWidgets('renders the hero intro card copy (CC1)', (tester) async {
      await tester.pumpWidget(_buildSubject());
      expect(
        find.text(
          'אנחנו כאן כדי לעזור לכם לשמור על ביטחון תזונתי. '
          'צרו איתנו קשר בכל שאלה או משוב.',
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.support_agent), findsOneWidget);
    });

    testWidgets('one address row; no phone or hours rows (#707)',
        (tester) async {
      await tester.pumpWidget(_buildSubject());
      expect(find.text('דואר אלקטרוני'), findsOneWidget);
      expect(find.text(kContactEmail), findsOneWidget);
      expect(find.text('מוקד טלפוני'), findsNothing);
      expect(find.text('03-1234567'), findsNothing);
      expect(find.text('שעות פעילות'), findsNothing);
      expect(find.text("א'-ה' | 09:00-17:00"), findsNothing);
      expect(find.byIcon(Icons.phone_outlined), findsNothing);
      expect(find.byIcon(Icons.schedule_outlined), findsNothing);
    });

    testWidgets('the address row opens a bare mailto: link', (tester) async {
      final fake = installFakeUrlLauncher();
      await tester.pumpWidget(_buildSubject());
      await tester.tap(find.text('דואר אלקטרוני'));
      await tester.pumpAndSettle();
      expect(fake.launched, ['mailto:$kContactEmail']);
    });

    testWidgets('the address row shows the fallback when no mail app opens',
        (tester) async {
      installFakeUrlLauncher(FakeLaunchOutcome.throws);
      await tester.pumpWidget(_buildSubject());
      await tester.tap(find.text('דואר אלקטרוני'));
      await tester.pumpAndSettle();
      expect(find.byKey(ContactScreen.mailFallbackKey), findsOneWidget);
    });

    testWidgets('points product mistakes to "דווח על טעות" on the product page',
        (tester) async {
      await tester.pumpWidget(_buildSubject());
      expect(
        find.text(
          'טעות בפרטי מוצר? דווחו עליה בדף המוצר, בכפתור "דווח על טעות". '
          'כך הדיווח נשמר אצלנו יחד עם פרטי המוצר.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('renders under the dark theme without exception (#294)',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: buildDarkAppTheme(),
        home: const Directionality(
          textDirection: TextDirection.rtl,
          child: ContactScreen(),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('פתח באפליקציית הדוא"ל'), findsOneWidget);
    });
  });
}
