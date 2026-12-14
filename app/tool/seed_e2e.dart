// Deterministic E2E seed CLI (#428).
//
// Usage (from the repo root, after `just e2e-up`):
//   dart scripts/seed-e2e.dart                       seed the fixtures
//   dart scripts/seed-e2e.dart --dry-run             print the plan only
//   dart scripts/seed-e2e.dart --make-admin <uid>    profiles.is_admin = true
//   dart scripts/seed-e2e.dart --revoke-admin <uid>  profiles.is_admin = false
//
// Environment:
//   E2E_SUPABASE_URL           API URL; default API_URL from `supabase status`
//   SUPABASE_SERVICE_ROLE_KEY  service-role key; default SERVICE_ROLE_KEY from
//                              `supabase status -o env` (parsed in memory,
//                              never written or printed)
//   SUPABASE_WORKDIR           --workdir passed to `supabase status`
//
// Only a local stack (127.0.0.1 / localhost) is ever written to.
//
// Exit codes: 0 ok / help / dry run; 1 a request failed or timed out
// (connect: seedConnectTimeout, response: seedResponseTimeout); 2 usage, guard
// refusal or `supabase status` failure.
//
// The fixture data lives in
// `integration_test/support/fixtures/e2e_fixture_data.dart`; see
// `scripts/README.md`. No `package:` imports: this runs on the plain Dart VM.

import 'dart:async';
import 'dart:io';

import 'e2e_seed/http_sender.dart';
import 'e2e_seed/seed_config.dart';
import 'e2e_seed/seed_plan.dart';
import 'e2e_seed/seed_runner.dart';

Future<void> main(List<String> args) async {
  try {
    switch (parseSeedArgs(args)) {
      case ShowUsage():
        stdout.writeln(seedUsage);
      case SeedFixtures(dryRun: true):
        _printDryRun();
      case SeedFixtures():
        final config = await _loadConfig();
        await _withSender(config, (send) async {
          final summary = await runSeed(
            send: send,
            restUrl: config.restUrl,
            log: (line) => stdout.writeln('  $line'),
          );
          final rows = summary.rowsWritten.entries
              .map((e) => '${e.key} ${e.value}')
              .join(', ');
          stdout.writeln(
            'Seeded E2E fixtures into ${config.apiUrl}: $rows '
            '(purged ${summary.purgedProducts} products)',
          );
        });
      case SetAdmin(:final uid, :final isAdmin):
        final config = await _loadConfig();
        await _withSender(config, (send) async {
          await setAdmin(
            send: send,
            restUrl: config.restUrl,
            uid: uid,
            isAdmin: isAdmin,
          );
          stdout.writeln(
            'Set profiles.is_admin=$isAdmin for $uid on ${config.apiUrl}',
          );
        });
    }
  } on SeedConfigException catch (e) {
    stderr.writeln(e.message);
    exitCode = 2;
  } on SeedFailure catch (e) {
    stderr.writeln(e);
    exitCode = 1;
  } on IOException catch (e) {
    stderr.writeln('request failed: $e');
    exitCode = 1;
  } on TimeoutException catch (e) {
    stderr.writeln('request failed: $e');
    exitCode = 1;
  }
}

void _printDryRun() {
  stdout.writeln(fixtureProductScopeQuery().describe());
  stdout.writeln(
    'then: purge returned product ids (feedback_reports, products), '
    'fixture pending_reviews',
  );
  for (final step in writeSteps()) {
    stdout.writeln(step.describe());
  }
}

Future<SeedConfig> _loadConfig() async {
  final env = Platform.environment;
  final statusEnv = needsSupabaseStatus(env)
      ? await _supabaseStatus(env['SUPABASE_WORKDIR'])
      : const <String, String>{};
  return resolveSeedConfig(environment: env, statusEnv: statusEnv);
}

/// Runs `supabase status -o env`. Its stdout holds keys, so it is parsed in
/// memory and never echoed; only stderr is ever surfaced.
Future<Map<String, String>> _supabaseStatus(String? workdir) async {
  final ProcessResult result;
  try {
    result = await Process.run('supabase', [
      'status',
      '-o',
      'env',
      if (workdir != null && workdir.isNotEmpty) ...['--workdir', workdir],
    ]);
  } on ProcessException catch (e) {
    throw SeedConfigException(
      'could not run `supabase status` (${e.message}). Install the Supabase '
      'CLI, or set E2E_SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY.',
    );
  }
  if (result.exitCode != 0) {
    final err = '${result.stderr}'.trim();
    throw SeedConfigException(
      '`supabase status` failed (exit ${result.exitCode}): $err\n'
      'Start the local stack first (scripts/e2e/supabase-up.sh or '
      '`just e2e-up`).',
    );
  }
  return parseStatusEnv('${result.stdout}');
}

Future<void> _withSender(
  SeedConfig config,
  Future<void> Function(SendRequest send) body,
) async {
  final client = seedHttpClient();
  try {
    await body(httpSender(client, serviceRoleKey: config.serviceRoleKey));
  } finally {
    client.close(force: true);
  }
}
