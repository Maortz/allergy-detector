@Tags(<String>['golden'])
library;

import 'package:app/screens/contact_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Contact us — spec `contact-us.md` (§5.5 success), Stitch screen
/// `5a9bc40c2d8a46c7b760d2725cde2cf4` (success:
/// `e2e5fe4d593948bf8083412afe865a2c`). Host: direct.
void main() {
  setUp(goldenAppSetUp);

  Future<void> tapSend(WidgetTester t) async {
    await t.ensureVisible(find.text('שלח הודעה'));
    await t.pumpAndSettle();
    await t.tap(find.text('שלח הודעה'));
    await t.pump();
  }

  goldenCases('contact', <GoldenCase>[
    // divergence: #477 centred title (DD-15).
    GoldenCase('form', () => const ContactScreen()),
    GoldenCase(
      'validation_error',
      () => const ContactScreen(),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await tapSend(t);
        await t.ensureVisible(find.text('נא להזין שם'));
        await settleGolden(t);
      },
    ),
    // divergence: #377 success copy differs from the art (V-Art ⚠ in tracker).
    GoldenCase(
      'success',
      () => const ContactScreen(),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        final fields = find.byType(TextFormField);
        await t.enterText(fields.at(0), 'אביגיל בן-דוד כהן');
        await t.enterText(fields.at(1), 'avigail@example.com');
        await t.enterText(fields.last, 'שלום, מצאתי מוצר עם רשימת רכיבים חסרה.');
        FocusManager.instance.primaryFocus?.unfocus();
        await t.ensureVisible(find.byType(DropdownButtonFormField<String>));
        await t.pumpAndSettle();
        await t.tap(find.byType(DropdownButtonFormField<String>));
        await t.pumpAndSettle();
        await t.tap(find.text('תמיכה טכנית').last);
        await t.pumpAndSettle();
        await tapSend(t);
        await settleGolden(t);
      },
    ),
  ]);
}
