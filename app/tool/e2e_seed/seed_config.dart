// Configuration for the E2E seed CLI (#428): argument parsing, parsing of
// `supabase status -o env`, the localhost-only guard and config resolution.
//
// Pure: no I/O and no imports, so it runs on the plain Dart VM and is unit
// tested in `test/tool/e2e_seed_config_test.dart`.
//
// Safety: the service-role key bypasses RLS. It is only ever accepted for a
// local stack (`127.0.0.1` / `localhost`), and it never appears in
// `SeedConfig.toString()` or in an exception message.

/// A usage, guard or configuration error (CLI exit code 2).
final class SeedConfigException implements Exception {
  const SeedConfigException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// What the CLI was asked to do.
sealed class SeedCommand {
  const SeedCommand();
}

/// Seed the fixtures; with [dryRun], only print the plan.
final class SeedFixtures extends SeedCommand {
  const SeedFixtures({this.dryRun = false});

  final bool dryRun;
}

/// Set `profiles.is_admin` for [uid].
final class SetAdmin extends SeedCommand {
  const SetAdmin({required this.uid, required this.isAdmin});

  final String uid;
  final bool isAdmin;
}

/// Print [seedUsage].
final class ShowUsage extends SeedCommand {
  const ShowUsage();
}

const String seedUsage = '''
Usage: dart scripts/seed-e2e.dart [command]

Seeds deterministic E2E fixtures into the LOCAL Supabase stack (#428).

Commands:
  (no args)               purge the fixture scope, then insert every fixture
  --dry-run               print the plan without reading config or writing
  --make-admin <uid>      set profiles.is_admin = true for <uid>
  --revoke-admin <uid>    set profiles.is_admin = false for <uid>
  -h, --help              show this help

Environment:
  E2E_SUPABASE_URL           API URL (default: API_URL from `supabase status`)
  SUPABASE_SERVICE_ROLE_KEY  service-role key (default: SERVICE_ROLE_KEY from
                             `supabase status`); never written or printed
  SUPABASE_WORKDIR           --workdir for `supabase status`

Only http(s)://127.0.0.1 or http(s)://localhost API URLs are accepted.
Exit codes: 0 ok, 1 a request failed, 2 usage/config error.''';

final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

SeedConfigException _usageError(String reason) =>
    SeedConfigException('$reason\n\n$seedUsage');

/// Parses the CLI arguments. Throws [SeedConfigException] (with the usage
/// text) for unknown flags, a missing or non-UUID uid, or more than one
/// command.
SeedCommand parseSeedArgs(List<String> args) {
  SeedCommand? command;

  void set(SeedCommand next) {
    if (command != null) throw _usageError('only one command is allowed');
    command = next;
  }

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    switch (arg) {
      case '-h' || '--help':
        set(const ShowUsage());
      case '--dry-run':
        set(const SeedFixtures(dryRun: true));
      case '--make-admin' || '--revoke-admin':
        if (i + 1 >= args.length) throw _usageError('$arg needs a <uid>');
        final uid = args[++i];
        if (!_uuid.hasMatch(uid)) {
          throw _usageError('$arg: "$uid" is not a UUID');
        }
        set(SetAdmin(uid: uid, isAdmin: arg == '--make-admin'));
      default:
        throw _usageError('unknown argument "$arg"');
    }
  }
  return command ?? const SeedFixtures();
}

final _statusLine = RegExp(r'^([A-Z][A-Z0-9_]*)="(.*)"$');

/// Parses `supabase status -o env` output. Keeps only `KEY="value"` lines;
/// warnings, banners and anything else are ignored.
Map<String, String> parseStatusEnv(String output) {
  final env = <String, String>{};
  for (final raw in output.split('\n')) {
    final line = raw.trimRight();
    final m = _statusLine.firstMatch(line);
    if (m != null) env[m.group(1)!] = m.group(2)!;
  }
  return env;
}

/// Returns `scheme://host:port` for [raw], or throws [SeedConfigException]
/// unless it is a plain http(s) URL whose host is exactly `127.0.0.1` or
/// `localhost`, without user info, with an empty or `/` path, and without a
/// query or fragment.
Uri requireLocalApiUrl(String raw) {
  SeedConfigException refuse() => SeedConfigException(
        'refusing non-local API URL "$raw": the E2E seed only writes to a '
        'local stack (http://127.0.0.1:<port> or http://localhost:<port>)',
      );

  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.host.isEmpty) throw refuse();
  if (uri.scheme != 'http' && uri.scheme != 'https') throw refuse();
  if (uri.host != '127.0.0.1' && uri.host != 'localhost') throw refuse();
  if (uri.userInfo.isNotEmpty) throw refuse();
  if (uri.path.isNotEmpty && uri.path != '/') throw refuse();
  if (uri.hasQuery || uri.hasFragment) throw refuse();
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
  );
}

bool _nonEmpty(String? v) => v != null && v.isNotEmpty;

/// Whether `supabase status` must be consulted: false only when both
/// `E2E_SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are set.
bool needsSupabaseStatus(Map<String, String> environment) =>
    !(_nonEmpty(environment['E2E_SUPABASE_URL']) &&
        _nonEmpty(environment['SUPABASE_SERVICE_ROLE_KEY']));

/// The resolved target of a seed run.
final class SeedConfig {
  const SeedConfig({required this.apiUrl, required this.serviceRoleKey});

  final Uri apiUrl;
  final String serviceRoleKey;

  /// PostgREST base URL.
  Uri get restUrl => apiUrl.replace(path: '/rest/v1');

  @override
  String toString() =>
      'SeedConfig(apiUrl: $apiUrl, serviceRoleKey: <redacted>)';
}

/// Resolves the config: env vars win, then `API_URL` / `SERVICE_ROLE_KEY`
/// from [statusEnv]. The URL always passes [requireLocalApiUrl].
SeedConfig resolveSeedConfig({
  required Map<String, String> environment,
  Map<String, String> statusEnv = const {},
}) {
  const hint = 'Start the local stack (scripts/e2e/supabase-up.sh, or '
      '`just e2e-up`) or set E2E_SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY.';

  final envUrl = environment['E2E_SUPABASE_URL'];
  final url = _nonEmpty(envUrl) ? envUrl : statusEnv['API_URL'];
  if (!_nonEmpty(url)) {
    throw const SeedConfigException('no local Supabase API URL found. $hint');
  }
  final apiUrl = requireLocalApiUrl(url!);

  final envKey = environment['SUPABASE_SERVICE_ROLE_KEY'];
  final key = _nonEmpty(envKey) ? envKey : statusEnv['SERVICE_ROLE_KEY'];
  if (!_nonEmpty(key)) {
    throw const SeedConfigException('no service-role key found. $hint');
  }
  return SeedConfig(apiUrl: apiUrl, serviceRoleKey: key!);
}
