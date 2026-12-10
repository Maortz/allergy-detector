@Tags(<String>['golden'])
library;

import 'package:app/screens/feedback_success_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Report success — spec `report-success.md`, Stitch screen
/// `4bb210f9ac7143e0a6d1558dd950a62d`. Host: direct.
void main() {
  setUp(goldenAppSetUp);

  goldenCases('report_success', <GoldenCase>[
    // divergence: #477 centred title (DD-15).
    // divergence: #479 footer brand "בדיקת אלרגנים" (DD-8).
    GoldenCase('default', () => FeedbackSuccessScreen(onHome: () {})),
  ]);
}
