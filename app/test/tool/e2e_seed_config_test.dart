import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_seed/seed_config.dart';

const _uid = '0f8b2c4e-1d2a-4b3c-9e8f-0123456789ab';

void main() {
  group('requireLocalApiUrl', () {
    for (final ok in [
      'http://127.0.0.1:54321',
      'http://localhost:54321/',
      'http://LOCALHOST:55321',
    ]) {
      test('accepts $ok', () {
        final uri = requireLocalApiUrl(ok);
        expect(['127.0.0.1', 'localhost'], contains(uri.host));
      });
    }

    for (final bad in [
      'https://abcd.supabase.co',
      'http://127.0.0.1.evil.example:54321',
      'http://localhost@evil.example',
      'http://user@localhost:54321',
      'http://10.0.2.2:54321',
      'http://[::1]:54321',
      'ftp://localhost:54321',
      'http://localhost:54321/rest/v1',
      'not a url',
      '',
    ]) {
      test('refuses "$bad"', () {
        expect(() => requireLocalApiUrl(bad),
            throwsA(isA<SeedConfigException>()));
      });
    }
  });

  test('parseStatusEnv keeps KEY="value" lines and ignores the rest', () {
    const out = 'WARN: config section [inbucket] is deprecated\n'
        'Stopped services: [supabase_imgproxy_x]\n'
        'ANON_KEY="anon-value"\n'
        'API_URL="http://127.0.0.1:54321"\n'
        'SERVICE_ROLE_KEY="service-value"\n'
        'A new version of Supabase CLI is available\n';
    expect(parseStatusEnv(out), {
      'ANON_KEY': 'anon-value',
      'API_URL': 'http://127.0.0.1:54321',
      'SERVICE_ROLE_KEY': 'service-value',
    });
  });

  group('resolveSeedConfig', () {
    const status = {
      'API_URL': 'http://127.0.0.1:54321',
      'SERVICE_ROLE_KEY': 'from-status',
    };

    test('falls back to supabase status', () {
      final c = resolveSeedConfig(environment: const {}, statusEnv: status);
      expect(c.apiUrl.toString(), 'http://127.0.0.1:54321');
      expect(c.serviceRoleKey, 'from-status');
      expect(c.restUrl.toString(), 'http://127.0.0.1:54321/rest/v1');
    });

    test('env vars win over supabase status', () {
      final c = resolveSeedConfig(environment: const {
        'E2E_SUPABASE_URL': 'http://localhost:55321',
        'SUPABASE_SERVICE_ROLE_KEY': 'from-env',
      }, statusEnv: status);
      expect(c.apiUrl.port, 55321);
      expect(c.serviceRoleKey, 'from-env');
    });

    test('a missing key is a config error', () {
      expect(
        () => resolveSeedConfig(
          environment: const {},
          statusEnv: const {'API_URL': 'http://127.0.0.1:54321'},
        ),
        throwsA(isA<SeedConfigException>()),
      );
    });

    test('a non-local URL is refused even when it comes from the env', () {
      expect(
        () => resolveSeedConfig(environment: const {
          'E2E_SUPABASE_URL': 'https://abcd.supabase.co',
          'SUPABASE_SERVICE_ROLE_KEY': 'k',
        }),
        throwsA(isA<SeedConfigException>()),
      );
    });

    test('toString never reveals the key', () {
      final c = resolveSeedConfig(environment: const {}, statusEnv: status);
      expect(c.toString(), isNot(contains('from-status')));
    });
  });

  test('needsSupabaseStatus only when an env var is missing', () {
    expect(needsSupabaseStatus(const {}), isTrue);
    expect(needsSupabaseStatus(const {'E2E_SUPABASE_URL': 'x'}), isTrue);
    expect(
      needsSupabaseStatus(const {
        'E2E_SUPABASE_URL': 'x',
        'SUPABASE_SERVICE_ROLE_KEY': 'y',
      }),
      isFalse,
    );
  });

  group('parseSeedArgs', () {
    test('no args seeds; --dry-run seeds without writing', () {
      expect(parseSeedArgs(const []),
          isA<SeedFixtures>().having((c) => c.dryRun, 'dryRun', false));
      expect(parseSeedArgs(const ['--dry-run']),
          isA<SeedFixtures>().having((c) => c.dryRun, 'dryRun', true));
    });

    test('--make-admin / --revoke-admin take a uuid', () {
      expect(
        parseSeedArgs(const ['--make-admin', _uid]),
        isA<SetAdmin>()
            .having((c) => c.uid, 'uid', _uid)
            .having((c) => c.isAdmin, 'isAdmin', true),
      );
      expect(parseSeedArgs(const ['--revoke-admin', _uid]),
          isA<SetAdmin>().having((c) => c.isAdmin, 'isAdmin', false));
    });

    test('-h / --help show usage', () {
      expect(parseSeedArgs(const ['-h']), isA<ShowUsage>());
      expect(parseSeedArgs(const ['--help']), isA<ShowUsage>());
    });

    for (final bad in [
      ['--make-admin'],
      ['--make-admin', 'not-a-uuid'],
      ['--make-admin', 'x&is_admin=eq.false'],
      ['--bogus'],
      ['--dry-run', '--make-admin', _uid],
      ['--make-admin', _uid, '--revoke-admin', _uid],
    ]) {
      test('rejects $bad', () {
        expect(() => parseSeedArgs(bad), throwsA(isA<SeedConfigException>()));
      });
    }
  });
}
