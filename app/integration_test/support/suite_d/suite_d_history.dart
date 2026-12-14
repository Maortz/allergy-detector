// Suite D (#435) HIS-02 seeding (nav-drawer-user.md §3 row 2, scan history).
//
// The fixture catalog has 24 products and the history dedupes by product id,
// so the cap (`ScanHistoryService.maxEntries`) cannot be reached with real
// scans alone. HIS-02 first records synthetic entries through the app's own
// `ScanHistoryService.record` (never raw SharedPreferences keys), all older
// than the real scans that follow.
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/services/scan_history_service.dart';

import 'suite_d_data.dart';

/// Records [SuiteDData.historySyntheticCount] synthetic scans, one minute
/// apart and all before [before]; n = 1 is the oldest.
Future<void> seedSyntheticHistory({
  required DateTime before,
  required UserProfile profile,
}) async {
  const count = SuiteDData.historySyntheticCount;
  for (var n = 1; n <= count; n++) {
    await ScanHistoryService.record(
      Product(
        id: SuiteDData.historySyntheticId(n),
        nameHe: SuiteDData.historySyntheticName(n),
      ),
      profile,
      now: before.subtract(Duration(minutes: count + 1 - n)),
    );
  }
}
