import '../core/clock.dart';

/// E2E-only fake (issue #430): a clock that only moves when told to.
///
/// Reached in the app solely via `selectAppServices()` under
/// `--dart-define=E2E=true`; tests may construct it directly.
final class ManualClock implements AppClock {
  ManualClock(DateTime initial) : _now = initial;

  DateTime _now;

  @override
  DateTime now() => _now;

  /// Moves the clock forward by [by] (must not be negative).
  void advance(Duration by) {
    assert(!by.isNegative, 'ManualClock.advance: duration must not be negative');
    _now = _now.add(by);
  }

  /// Jumps the clock to [value].
  void setNow(DateTime value) => _now = value;
}
