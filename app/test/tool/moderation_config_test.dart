// Issue #656: configuration of scripts/moderate.dart
// (app/tool/moderation/moderation_config.dart).
import 'package:flutter_test/flutter_test.dart';

import '../../tool/moderation/moderation_command.dart';
import '../../tool/moderation/moderation_config.dart';

void main() {
  group('requireModerationApiUrl (#656)', () {
    test('accepts a hosted https project URL', () {
      expect(
        requireModerationApiUrl('https://abcd.supabase.co/'),
        Uri.parse('https://abcd.supabase.co'),
      );
    });

    test('accepts a local http stack', () {
      expect(
        requireModerationApiUrl('http://127.0.0.1:56321'),
        Uri.parse('http://127.0.0.1:56321'),
      );
      expect(
        requireModerationApiUrl('http://localhost:54321'),
        Uri.parse('http://localhost:54321'),
      );
    });

    test('refuses plain http to anything but a local stack, and odd URLs', () {
      for (final raw in [
        'http://abcd.supabase.co',
        'ftp://127.0.0.1',
        'https://user:pw@abcd.supabase.co',
        'https://abcd.supabase.co/rest/v1',
        'https://abcd.supabase.co?x=1',
        '',
        'not a url',
      ]) {
        expect(
          () => requireModerationApiUrl(raw),
          throwsA(isA<ModerationUsageException>()),
          reason: raw,
        );
      }
    });
  });

  group('resolveModerationConfig (#656)', () {
    test('resolves both values from the environment', () {
      final config = resolveModerationConfig({
        'SUPABASE_URL': 'https://abcd.supabase.co',
        'SUPABASE_SERVICE_ROLE_KEY': 'secret-key-656',
      });
      expect(config.apiUrl, Uri.parse('https://abcd.supabase.co'));
      expect(config.serviceRoleKey, 'secret-key-656');
      expect(config.restUrl, Uri.parse('https://abcd.supabase.co/rest/v1'));
    });

    test('missing values are configuration errors that never show the key',
        () {
      expect(
        () => resolveModerationConfig({
          'SUPABASE_SERVICE_ROLE_KEY': 'secret-key-656',
        }),
        throwsA(
          isA<ModerationUsageException>().having(
            (e) => e.message,
            'message',
            allOf(contains('SUPABASE_URL'), isNot(contains('secret-key-656'))),
          ),
        ),
      );
      expect(
        () => resolveModerationConfig({
          'SUPABASE_URL': 'https://abcd.supabase.co',
        }),
        throwsA(
          isA<ModerationUsageException>().having(
            (e) => e.message,
            'message',
            contains('SUPABASE_SERVICE_ROLE_KEY'),
          ),
        ),
      );
      expect(
        () => resolveModerationConfig({
          'SUPABASE_URL': 'http://abcd.supabase.co',
          'SUPABASE_SERVICE_ROLE_KEY': 'secret-key-656',
        }),
        throwsA(
          isA<ModerationUsageException>().having(
            (e) => e.toString(),
            'toString',
            isNot(contains('secret-key-656')),
          ),
        ),
      );
    });

    test('toString redacts the key', () {
      final text = ModerationConfig(
        apiUrl: Uri.parse('https://abcd.supabase.co'),
        serviceRoleKey: 'secret-key-656',
      ).toString();
      expect(text, contains('<redacted>'));
      expect(text, isNot(contains('secret-key-656')));
    });
  });
}
