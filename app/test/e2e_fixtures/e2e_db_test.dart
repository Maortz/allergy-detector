import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/harness/e2e_db.dart';

void main() {
  group('E2eDb.checkTarget', () {
    test('accepts a local stack', () {
      E2eDb.checkTarget('http://127.0.0.1:54321', 'k');
      E2eDb.checkTarget('http://localhost:56321', 'k');
    });
    test('refuses an empty key, naming the define', () {
      expect(() => E2eDb.checkTarget('http://127.0.0.1:54321', ''),
          throwsA(isA<StateError>().having((e) => e.message, 'message', contains('E2E_SERVICE_ROLE_KEY'))));
    });
    test('the missing-key error names the --external-backend route (#528)', () {
      expect(
          () => E2eDb.checkTarget('http://127.0.0.1:54321', ''),
          throwsA(isA<StateError>().having((e) => e.message, 'message',
              allOf(contains('--external-backend'), contains('export E2E_SERVICE_ROLE_KEY'), contains('docs/testing/e2e-runner.md')))));
    });
    test('refuses hosted and LAN URLs', () {
      for (final url in ['https://x.supabase.co', 'http://10.0.2.2:54321', 'http://127.0.0.1.evil.com:1']) {
        expect(() => E2eDb.checkTarget(url, 'k'), throwsStateError, reason: url);
      }
    });
  });
}
