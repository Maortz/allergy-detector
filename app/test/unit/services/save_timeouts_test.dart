import 'package:app/services/save_timeouts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a request may take 15 s', () {
    expect(const SaveTimeouts().request, const Duration(seconds: 15));
  });

  test('an upload gets 15 s plus its size at 16 KiB/s (#703)', () {
    const timeouts = SaveTimeouts();
    expect(timeouts.upload(0), const Duration(seconds: 15));
    expect(timeouts.upload(16 * 1024 * 60), const Duration(seconds: 75));
    // A 2 MB label photo on a weak uplink still has ~2 minutes.
    expect(timeouts.upload(2 * 1024 * 1024),
        const Duration(seconds: 15 + 128));
  });
}
