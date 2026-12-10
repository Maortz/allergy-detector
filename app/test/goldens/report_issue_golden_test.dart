@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:app/screens/feedback_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Report issue — spec `report-issue.md`, Stitch screen
/// `a6741117c9f14b84938c4abda143a5dd`. The error path uses `AppToast.error`
/// (cross-cutting toast decision). Host: direct.
void main() {
  setUp(goldenAppSetUp);

  Widget report(Future<void> Function(String, String, XFile?) onSubmit) =>
      FeedbackScreen(
        productId: GoldenFixtures.avoidProduct.id,
        productName: GoldenFixtures.avoidProduct.nameHe,
        productBarcode: GoldenFixtures.avoidProduct.barcode,
        productImageUrl: null,
        onSubmit: onSubmit,
      );

  goldenCases('report_issue', <GoldenCase>[
    // divergence: #479 title not AppTypography.titleMedium.
    GoldenCase('default', () => report((_, _, _) async {})),
    GoldenCase(
      'submit_error',
      () => report(
        (_, _, _) =>
            Future<void>.error(const SocketException('Connection refused')),
      ),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await t.ensureVisible(find.text('שלח דיווח לבדיקה'));
        await t.pumpAndSettle();
        await t.tap(find.text('שלח דיווח לבדיקה'));
        await settleGolden(t);
      },
    ),
  ]);
}
