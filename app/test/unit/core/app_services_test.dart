import 'package:app/core/clock.dart';
import 'package:app/core/e2e_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('E2E switch is off in a normal flutter test run', () {
    expect(E2EConfig.enabled, isFalse);
  });

  test('SystemClock tracks wall time', () {
    final before = DateTime.now();
    final n = const SystemClock().now();
    final after = DateTime.now();
    expect(!n.isBefore(before) && !n.isAfter(after), isTrue);
  });
}
