@Tags(<String>['golden'])
library;

import 'package:app/core/app_keys.dart';
import 'package:app/screens/sign_in_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_account_auth.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Sign in — spec `sign-in.md` (#647), no Stitch screen (built from existing
/// components and tokens). The frozen golden clock keeps the code step at the
/// full 60-second resend wait. Host: direct.
void main() {
  setUp(goldenAppSetUp);

  Future<void> toCodeStep(WidgetTester t) async {
    await t.enterText(
      find.byKey(const ValueKey<String>(AppKeys.signInEmail)),
      'dana@example.com',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await settleGolden(t);
    await t.tap(find.byKey(const ValueKey<String>(AppKeys.signInSendCode)));
    await settleGolden(t);
    FocusManager.instance.primaryFocus?.unfocus();
    await settleGolden(t);
  }

  goldenCases('sign_in', <GoldenCase>[
    GoldenCase('email', () => SignInScreen(account: FakeAccountAuth())),
    GoldenCase(
      'code',
      () => SignInScreen(account: FakeAccountAuth()),
      arrange: toCodeStep,
    ),
    GoldenCase(
      'wrong_code',
      () => SignInScreen(account: FakeAccountAuth()),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await toCodeStep(t);
        await t.enterText(
          find.byKey(const ValueKey<String>(AppKeys.signInCode)),
          '654321',
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await settleGolden(t);
        await t.tap(find.byKey(const ValueKey<String>(AppKeys.signInVerify)));
        await settleGolden(t);
        FocusManager.instance.primaryFocus?.unfocus();
        await settleGolden(t);
      },
    ),
    GoldenCase(
      'reason',
      () => SignInScreen(
        account: FakeAccountAuth(),
        reason: 'כדי להוסיף מוצר יש להתחבר',
      ),
      variants: GoldenVariant.phoneThemes,
    ),
  ]);
}
