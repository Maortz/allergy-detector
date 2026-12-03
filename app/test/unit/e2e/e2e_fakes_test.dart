import 'package:app/e2e/manual_clock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ManualClock', () {
    test('returns the initial time and does not drift', () {
      final clock = ManualClock(DateTime.utc(2026, 1, 15, 9));
      expect(clock.now(), DateTime.utc(2026, 1, 15, 9));
      expect(clock.now(), DateTime.utc(2026, 1, 15, 9));
    });

    test('advance moves time forward', () {
      final clock = ManualClock(DateTime.utc(2026, 1, 15, 9));
      clock.advance(const Duration(hours: 2));
      expect(clock.now(), DateTime.utc(2026, 1, 15, 11));
    });

    test('setNow replaces the current time', () {
      final clock = ManualClock(DateTime.utc(2026, 1, 15, 9));
      clock.setNow(DateTime.utc(2027));
      expect(clock.now(), DateTime.utc(2027));
    });
  });
}
