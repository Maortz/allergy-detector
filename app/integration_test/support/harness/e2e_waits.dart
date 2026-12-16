import 'package:flutter_test/flutter_test.dart';

/// Upper bound for any single E2E wait. Covers network latency against the
/// local stack and AppShell's catalog error path with the backend down, which
/// took about 23 s on web (measured, #432 ONB-07).
const Duration kE2eTimeout = Duration(seconds: 45);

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

/// Awaits [read] until its value satisfies [matcher], pumping 200 ms frames in
/// between, or fails after [timeout]. For state outside the widget tree, such
/// as a database row a write is expected to change.
Future<void> pollUntil<T>(
  WidgetTester tester,
  Future<T> Function() read,
  Matcher matcher, {
  required String reason,
  Duration timeout = kE2eTimeout,
}) async {
  final watch = Stopwatch()..start();
  while (true) {
    final value = await read();
    if (matcher.matches(value, <Object?, Object?>{})) return;
    if (watch.elapsed > timeout) {
      throw TestFailure(
        'Timed out after $timeout waiting for $reason (last value: $value)',
      );
    }
    await tester.pump(const Duration(milliseconds: 200));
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
