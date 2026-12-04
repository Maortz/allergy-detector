import 'dart:async';

import 'helpers/bundled_fonts.dart';

/// Global test bootstrap for every file under `test/` (issue #429): loads the
/// bundled fonts, with google_fonts runtime fetching disabled, before any test
/// runs.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  await loadBundledFonts();
  await testMain();
}
