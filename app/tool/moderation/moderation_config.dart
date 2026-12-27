// Configuration of the admin moderation CLI, scripts/moderate.dart
// (issue #656): the API URL guard and the environment lookup.
//
// Pure: no I/O and no package imports, so it runs on the plain Dart VM and is
// unit tested in `test/tool/moderation_config_test.dart`.
//
// Safety: the service-role key bypasses RLS. It is read only from the
// environment, never appears in `ModerationConfig.toString()` or in an
// exception message, and is sent over plain http only to a local stack.

import 'moderation_command.dart';

/// Returns `scheme://host[:port]` for [raw], or throws
/// [ModerationUsageException] unless it is an https URL, or an http URL whose
/// host is exactly `127.0.0.1` or `localhost`, without user info, with an
/// empty or `/` path, and without a query or fragment.
Uri requireModerationApiUrl(String raw) {
  ModerationUsageException refuse() => ModerationUsageException(
        'refusing API URL "$raw": SUPABASE_URL must be '
        'https://<project>.supabase.co, or http://127.0.0.1:<port> or '
        'http://localhost:<port> for a local stack',
      );

  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.host.isEmpty) throw refuse();
  final local = uri.host == '127.0.0.1' || uri.host == 'localhost';
  if (uri.scheme != 'https' && !(uri.scheme == 'http' && local)) {
    throw refuse();
  }
  if (uri.userInfo.isNotEmpty) throw refuse();
  if (uri.path.isNotEmpty && uri.path != '/') throw refuse();
  if (uri.hasQuery || uri.hasFragment) throw refuse();
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
  );
}

/// The resolved target of a moderation run.
final class ModerationConfig {
  const ModerationConfig({required this.apiUrl, required this.serviceRoleKey});

  final Uri apiUrl;
  final String serviceRoleKey;

  /// PostgREST base URL.
  Uri get restUrl => apiUrl.replace(path: '/rest/v1');

  @override
  String toString() =>
      'ModerationConfig(apiUrl: $apiUrl, serviceRoleKey: <redacted>)';
}

bool _nonEmpty(String? v) => v != null && v.trim().isNotEmpty;

/// Reads `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` from [environment].
/// The URL always passes [requireModerationApiUrl].
ModerationConfig resolveModerationConfig(Map<String, String> environment) {
  const hint = 'Set it in the shell from the Supabase dashboard '
      '(Project Settings, API); never in a file in the repo.';

  final url = environment['SUPABASE_URL'];
  if (!_nonEmpty(url)) {
    throw const ModerationUsageException('SUPABASE_URL is not set. $hint');
  }
  final apiUrl = requireModerationApiUrl(url!);

  final key = environment['SUPABASE_SERVICE_ROLE_KEY'];
  if (!_nonEmpty(key)) {
    throw const ModerationUsageException(
      'SUPABASE_SERVICE_ROLE_KEY is not set. $hint',
    );
  }
  return ModerationConfig(apiUrl: apiUrl, serviceRoleKey: key!.trim());
}
