@Tags(<String>['golden'])
library;

import 'package:app/screens/contact_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_url_launcher.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Contact us — spec `contact-us.md` (§4, §5.6 mail unavailable), Stitch
/// screen `5a9bc40c2d8a46c7b760d2725cde2cf4`. Host: direct.
void main() {
  setUp(goldenAppSetUp);

  Future<void> tapSend(WidgetTester t) async {
    await t.ensureVisible(find.text(ContactScreen.submitLabel));
    await settleGolden(t);
    await t.tap(find.text(ContactScreen.submitLabel));
    await t.pump();
  }

  goldenCases('contact', <GoldenCase>[
    GoldenCase('form', () => const ContactScreen()),
    GoldenCase(
      'validation_error',
      () => const ContactScreen(),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await tapSend(t);
        await t.ensureVisible(find.text('נא לבחור נושא'));
        await settleGolden(t);
      },
    ),
    GoldenCase(
      'mail_unavailable',
      () => const ContactScreen(),
      variants: GoldenVariant.phoneThemes,
      prepare: () async {
        installFakeUrlLauncher(FakeLaunchOutcome.refuses);
      },
      arrange: (t) async {
        await t.enterText(
          find.byType(TextFormField),
          'שלום, מצאתי מוצר עם רשימת רכיבים חסרה.',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await t.ensureVisible(find.byType(DropdownButtonFormField<String>));
        await settleGolden(t);
        await t.tap(find.byType(DropdownButtonFormField<String>));
        await settleGolden(t);
        await t.tap(find.text('תמיכה טכנית').last);
        await settleGolden(t);
        await tapSend(t);
        await settleGolden(t);
        await t.ensureVisible(find.byKey(ContactScreen.mailFallbackKey));
        await settleGolden(t);
      },
    ),
  ]);
}
