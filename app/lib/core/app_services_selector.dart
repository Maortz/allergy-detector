import '../e2e/e2e_app_services.dart';
import 'app_services.dart';
import 'e2e_config.dart';

/// Chooses the app's [AppServices] from the compile-time E2E switch
/// (issue #430).
///
/// This file is the ONLY production importer of `lib/e2e/` (enforced by
/// `test/unit/core/e2e_isolation_test.dart`). [E2EConfig.enabled] is a
/// `const`, so dart2js/AOT builds without `--dart-define=E2E=true` drop the
/// E2E branch — and with it every fake — from the output.
AppServices selectAppServices() {
  if (E2EConfig.enabled) {
    return E2EAppServices();
  }
  return const ProductionAppServices();
}
