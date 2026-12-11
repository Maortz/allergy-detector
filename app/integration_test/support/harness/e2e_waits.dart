import 'package:flutter_test/flutter_test.dart';

/// Upper bound for any single E2E wait. Covers network latency against the
/// local stack and AppShell's catalog retry backoff (about 2 s).
const Duration kE2eTimeout = Duration(seconds: 20);

/// Pumps 100 ms frames until [condition] holds, or fails after [timeout].
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  required String reason,
  Duration timeout = kE2eTimeout,
}) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > timeout) {
      throw TestFailure('Timed out after $timeout waiting for $reason');
    }
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Pumps until [finder] finds at least one widget.
Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = kE2eTimeout,
}) =>
    pumpUntil(
      tester,
      () => finder.evaluate().isNotEmpty,
      reason: '$finder',
      timeout: timeout,
    );

/// Pumps until [finder] finds nothing.
Future<void> pumpUntilGone(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = kE2eTimeout,
}) =>
    pumpUntil(
      tester,
      () => finder.evaluate().isEmpty,
      reason: 'absence of $finder',
      timeout: timeout,
    );

/// `pumpAndSettle` capped at 10 s.
///
/// Safe only because the harness always mounts
/// `MyApp(services: E2EAppServices())`, whose frozen Scan laser (#430) leaves
/// no perpetual animation. Prefer the finder-based waits above.
Future<void> settle(WidgetTester tester) => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 10),
    );
