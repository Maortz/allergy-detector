import 'package:app/services/auth_service.dart';
import 'package:app/theme/app_fonts.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'e2e_network.dart';

/// One-time Supabase bootstrap for E2E suites (#432), against the local stack
/// only (#427). Mirrors the app's `main()`, except that Supabase talks through
/// [network], so a suite can simulate a stopped backend (ONB-07).
abstract final class E2eBackend {
  static const String url = String.fromEnvironment('SUPABASE_URL');
  static const String anonKey = String.fromEnvironment('SUPABASE_KEY');

  /// The backend on/off switch every Supabase request goes through.
  static final E2eBackendSwitch network = E2eBackendSwitch();

  static bool _initialized = false;

  /// Initialises Supabase once per process (idempotent).
  static Future<void> ensureInitialized() async {
    if (_initialized) return;
    if (url.isEmpty || anonKey.isEmpty) {
      throw StateError(
        'E2E: SUPABASE_URL/SUPABASE_KEY missing; run via scripts/e2e/run.sh '
        'or pass --dart-define-from-file=<env file>',
      );
    }
    // The same guard as the runner: E2E never talks to a hosted project.
    if (!url.startsWith('http://127.0.0.1:') &&
        !url.startsWith('http://localhost:')) {
      throw StateError('E2E: refusing non-local SUPABASE_URL $url');
    }
    AppFonts.configure();
    await Supabase.initialize(
      url: url,
      publishableKey: anonKey,
      httpClient: network,
    );
    // Best-effort, like main(): a failed anonymous sign-in must not block.
    try {
      await AuthService(Supabase.instance.client).ensureSession();
    } catch (e) {
      debugPrint('E2E: anonymous session bootstrap failed: $e');
    }
    _initialized = true;
  }
}
