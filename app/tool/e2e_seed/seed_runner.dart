// Runs the E2E seed plan (#428) over an injected [SendRequest], so the whole
// sequence (scope query → purge → write, and the admin helper) is unit tested
// with a fake backend (`test/tool/e2e_seed_runner_test.dart`). The real
// transport is `http_sender.dart`.
//
// No `package:` imports: the CLI runs on the plain Dart VM.

import 'dart:convert';

import 'seed_plan.dart';

/// A PostgREST response: status code and decoded body text.
final class PostgrestResponse {
  const PostgrestResponse({required this.statusCode, required this.body});

  final int statusCode;
  final String body;

  bool get isOk => statusCode >= 200 && statusCode < 300;
}

/// Sends one request. Implementations add the credentials.
typedef SendRequest = Future<PostgrestResponse> Function(
  PostgrestRequest request,
);

/// A step the backend refused or answered unexpectedly (CLI exit code 1).
final class SeedFailure implements Exception {
  const SeedFailure({
    required this.step,
    required this.statusCode,
    required this.body,
  });

  final String step;
  final int statusCode;
  final String body;

  @override
  String toString() => '$step failed: HTTP $statusCode $body';
}

/// What a seed run did.
final class SeedSummary {
  const SeedSummary({required this.purgedProducts, required this.rowsWritten});

  /// Products deleted by the purge (fixtures plus any leftovers in scope).
  final int purgedProducts;

  /// Rows inserted or upserted, keyed by table.
  final Map<String, int> rowsWritten;
}

Future<PostgrestResponse> _sendStep(
  SendRequest send,
  SeedStep step,
  Uri restUrl,
) async {
  final res = await send(step.toRequest(restUrl));
  if (!res.isOk) {
    throw SeedFailure(
      step: step.describe(),
      statusCode: res.statusCode,
      body: res.body,
    );
  }
  return res;
}

List<String> _parseIds(String step, PostgrestResponse res) {
  SeedFailure bad() => SeedFailure(
        step: step,
        statusCode: res.statusCode,
        body: 'expected a JSON list of {id} objects, got: ${res.body}',
      );

  final Object? decoded;
  try {
    decoded = jsonDecode(res.body);
  } on FormatException {
    throw bad();
  }
  if (decoded is! List) throw bad();
  return [
    for (final row in decoded)
      if (row is Map && row['id'] is String) row['id'] as String else throw bad(),
  ];
}

/// Purges the fixture scope, then writes the whole manifest. Stops at the
/// first non-2xx response with a [SeedFailure].
Future<SeedSummary> runSeed({
  required SendRequest send,
  required Uri restUrl,
  void Function(String line)? log,
}) async {
  final scope = fixtureProductScopeQuery();
  log?.call(scope.describe());
  final scopeRes = await _sendStep(send, scope, restUrl);
  final ids = _parseIds(scope.describe(), scopeRes);

  final rowsWritten = <String, int>{};
  for (final step in [...purgeSteps(ids), ...writeSteps()]) {
    log?.call(step.describe());
    await _sendStep(send, step, restUrl);
    final written = switch (step) {
      InsertRows(:final rows) || UpsertRows(:final rows) => rows.length,
      _ => null,
    };
    if (written != null) {
      rowsWritten[step.table] = (rowsWritten[step.table] ?? 0) + written;
    }
  }
  return SeedSummary(purgedProducts: ids.length, rowsWritten: rowsWritten);
}

/// Sets `profiles.is_admin` for [uid]. Fails when no profiles row exists
/// (the uid has never signed in to this stack).
Future<void> setAdmin({
  required SendRequest send,
  required Uri restUrl,
  required String uid,
  required bool isAdmin,
}) async {
  final step = adminStep(uid, isAdmin: isAdmin);
  final res = await _sendStep(send, step, restUrl);
  Object? decoded;
  try {
    decoded = jsonDecode(res.body);
  } on FormatException {
    decoded = null;
  }
  if (decoded is! List || decoded.isEmpty) {
    throw SeedFailure(
      step: step.describe(),
      statusCode: res.statusCode,
      body: 'no profiles row for uid $uid: start the app once '
          '(anonymous sign-in) first',
    );
  }
}
