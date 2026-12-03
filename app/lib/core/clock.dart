/// Source of "now" for time-dependent UI and caches (issue #430).
///
/// Production uses [SystemClock]; E2E runs and tests inject a controllable
/// clock so greetings, relative times and TTLs are deterministic.
abstract interface class AppClock {
  DateTime now();
}

/// The wall clock: [now] returns [DateTime.now].
final class SystemClock implements AppClock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now();
}
