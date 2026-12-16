import 'package:app/services/auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'e2e_backend.dart';

/// Service-role Supabase client for HARNESS code only (#434).
///
/// Suites use it to assert DB state and to promote or demote the app's
/// anonymous session (`profiles.is_admin`). It must never be handed to the
/// app: widgets and services always use `Supabase.instance.client`, which
/// carries the anon key and the anonymous user's JWT.
///
/// It does not go through [E2eBackend.network], so DB asserts still work
/// while a case has the app's backend "down".
///
/// The key comes from the harness-only define file that
/// `scripts/e2e/run.sh` writes (`scripts/e2e/write-harness-defines.sh`): from
/// `supabase status` by default, or from the `E2E_SERVICE_ROLE_KEY`
/// environment variable with `--external-backend` (#528). [checkTarget]
/// refuses anything but a local stack.
final class E2eDb {
  E2eDb._(this.client);

  /// The local stack's service-role key; empty unless the harness define
  /// file was passed.
  static const String serviceRoleKey = String.fromEnvironment('E2E_SERVICE_ROLE_KEY');

  /// The service-role client. Harness code only.
  final SupabaseClient client;

  /// Throws a [StateError] unless [key] is set and [url] is a local stack
  /// (`http://127.0.0.1:<port>` or `http://localhost:<port>`).
  static void checkTarget(String url, String key) {
    if (key.isEmpty) {
      throw StateError(
        'E2E: E2E_SERVICE_ROLE_KEY missing; run via scripts/e2e/run.sh, '
        'which passes the harness define file (#434); with --external-backend, '
        'export E2E_SERVICE_ROLE_KEY first (docs/testing/e2e-runner.md)',
      );
    }
    final uri = Uri.tryParse(url);
    final local = uri != null &&
        uri.scheme == 'http' &&
        (uri.host == '127.0.0.1' || uri.host == 'localhost') &&
        uri.hasPort;
    if (!local) {
      throw StateError('E2E: refusing non-local Supabase URL $url');
    }
  }

  /// Opens the service-role client against [E2eBackend.url].
  static E2eDb open() {
    checkTarget(E2eBackend.url, serviceRoleKey);
    return E2eDb._(
      SupabaseClient(
        E2eBackend.url,
        serviceRoleKey,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );
  }

  /// The app's own anonymous user id.
  static Future<String> appUid() async =>
      (await AuthService(Supabase.instance.client).ensureSession()).id;

  /// Sets `profiles.is_admin` for [uid]. The upsert creates the profile row
  /// if the anonymous user has none; the `guard_profiles_is_admin` trigger
  /// lets `service_role` change the flag.
  Future<void> setAdmin(String uid, {required bool isAdmin}) async {
    await client.from('profiles').upsert({'id': uid, 'is_admin': isAdmin});
  }

  Future<void> dispose() => client.dispose();
}
