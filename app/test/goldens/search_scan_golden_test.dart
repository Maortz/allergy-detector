@Tags(<String>['golden'])
library;

import 'package:app/screens/search_scan_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Search & Scan — spec `search-scan.md` (§5 camera denied, §7.4
/// recently-scanned empty), Stitch screen `b075f5753b7948a9bb115786f1b922ed`
/// (camera denied: `a1c46da747004d06bbba53e509eda8f6`; recent empty:
/// `bc36d27a550c4c799e77debf1c80e5d9`). Host: real `MainContainer`, Scan tab
/// (index 1). The camera is off on host, so the viewfinder shows the
/// inverse-surface placeholder with the frozen laser.
void main() {
  setUp(goldenAppSetUp);

  goldenCases('search_scan', <GoldenCase>[
    // divergence: #469 shell app bar lacks brand text + avatar (DD-8).
    // divergence: #470 viewfinder placeholder unpainted; wide viewfinder overflows; SS3-SS7.
    GoldenCase(
      'populated',
      () => goldenMainContainer(GoldenFixtures.activeUser),
      prepare: () => GoldenFixtures.seedScanHistory(goldenNow),
      arrange: (t) => openMainTab(t, 1),
    ),
    GoldenCase(
      'recent_empty',
      () => goldenMainContainer(GoldenFixtures.activeUser),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) => openMainTab(t, 1),
    ),
    GoldenCase(
      'camera_denied',
      () => goldenMainContainer(GoldenFixtures.activeUser),
      variants: GoldenVariant.phoneThemes,
      prepare: () => GoldenFixtures.seedScanHistory(goldenNow),
      arrange: (t) async {
        await openMainTab(t, 1);
        t
            .state<SearchScanScreenState>(find.byType(SearchScanScreen))
            .onScannerError(
              const MobileScannerException(
                errorCode: MobileScannerErrorCode.permissionDenied,
              ),
            );
        // onScannerError defers its setState to a post-frame callback. With
        // the laser frozen nothing schedules a frame, so request one.
        t.binding.scheduleFrame();
        await settleGolden(t);
        expect(find.text('גישה למצלמה נדחתה'), findsOneWidget);
      },
    ),
  ]);
}
