// Admin moderation CLI (#656): founders, merge, remove, restore,
// discontinue, revert and the open-work list, through the admin_* database
// functions (supabase/migrations/20261225180000_add_moderation_functions.sql).
//
// Usage (from the repo root):
//   dart scripts/moderate.dart open-work
//   dart scripts/moderate.dart remove <product-id>                 dry run
//   dart scripts/moderate.dart remove <product-id> --apply --note "..."
//   dart scripts/moderate.dart --help                              every command
//
// Every command except open-work is a dry run until --apply: the server
// validates it and answers with the change it would make.
//
// Environment:
//   SUPABASE_URL               https://<project>.supabase.co, or
//                              http://127.0.0.1:<port> / http://localhost:<port>
//   SUPABASE_SERVICE_ROLE_KEY  service-role key; read only from the
//                              environment, never written or printed
//
// Exit codes: 0 ok, help or dry run; 1 the server refused or a request failed
// or timed out; 2 usage or configuration error.
//
// See docs/admin/moderation-guide.md. No `package:` imports: this runs on the
// plain Dart VM.

import 'dart:async';
import 'dart:io';

import 'e2e_seed/http_sender.dart';
import 'moderation/moderation_command.dart';
import 'moderation/moderation_config.dart';
import 'moderation/moderation_runner.dart';

Future<void> main(List<String> args) async {
  try {
    final command = parseModerationArgs(args);
    if (command is ShowModerationUsage) {
      stdout.writeln(moderationUsage);
      return;
    }
    final config = resolveModerationConfig(Platform.environment);
    stdout.writeln('Target: ${config.apiUrl}');
    final client = seedHttpClient();
    try {
      final lines = await runModeration(
        send: httpSender(client, serviceRoleKey: config.serviceRoleKey),
        restUrl: config.restUrl,
        command: command,
      );
      lines.forEach(stdout.writeln);
    } finally {
      client.close(force: true);
    }
  } on ModerationUsageException catch (e) {
    stderr.writeln(e.message);
    exitCode = 2;
  } on ModerationFailure catch (e) {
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
