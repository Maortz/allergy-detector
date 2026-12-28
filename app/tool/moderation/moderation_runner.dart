// Runs one command of the admin moderation CLI, scripts/moderate.dart
// (issue #656): the PostgREST RPC request, the formatting of the result or
// of the open-work list, and the failure for a refused request.
// #720: merge also prints the allergens that differ and the corrections it
// moves.
//
// Pure apart from the injected [SendRequest], so it is unit tested with a
// fake backend in `test/tool/moderation_runner_test.dart`. The real
// transport is the seed tool's `e2e_seed/http_sender.dart`. No `package:`
// imports: the CLI runs on the plain Dart VM.

import 'dart:convert';

import '../e2e_seed/seed_plan.dart';
import '../e2e_seed/seed_runner.dart';
import 'moderation_command.dart';

/// The server refused a command, or a request failed (CLI exit code 1).
final class ModerationFailure implements Exception {
  const ModerationFailure({
    required this.command,
    required this.statusCode,
    this.code,
    required this.message,
  });

  final String command;
  final int statusCode;

  /// The Postgres error code (e.g. 55000), when the server sent one.
  final String? code;
  final String message;

  @override
  String toString() {
    final code = this.code == null ? '' : ', ${this.code}';
    return '$command refused (HTTP $statusCode$code): $message';
  }
}

/// `POST <restUrl>/rpc/<function>` with [params] as the JSON body.
PostgrestRequest moderationRequest(
  Uri restUrl,
  String function,
  Map<String, Object?> params,
) =>
    PostgrestRequest(
      method: 'POST',
      uri: restUrl.replace(path: '${restUrl.path}/rpc/$function'),
      body: jsonEncode(params),
    );

/// Runs [command] and returns the lines to print. Throws [ModerationFailure]
/// when the server answers with a non-2xx status or an unexpected body.
Future<List<String>> runModeration({
  required SendRequest send,
  required Uri restUrl,
  required ModerationCommand command,
}) async {
  switch (command) {
    case ShowModerationUsage():
      return const [moderationUsage];
    case ModerationAction():
      final body = await _call(
        send,
        moderationRequest(restUrl, command.function, command.rpcParams),
        command.name,
      );
      if (body is! Map<String, Object?>) {
        throw _unexpected(command.name, body);
      }
      return describeActionResult(command, body);
    case ListOpenWork(:final limit):
      final body = await _call(
        send,
        moderationRequest(restUrl, 'admin_open_work', {'p_limit': limit}),
        'open-work',
      );
      if (body is! List) throw _unexpected('open-work', body);
      return describeOpenWork([
        for (final row in body)
          if (row is Map<String, Object?>)
            row
          else
            throw _unexpected('open-work', body),
      ]);
  }
}

ModerationFailure _unexpected(String command, Object? body) =>
    ModerationFailure(
      command: command,
      statusCode: 200,
      message: 'unexpected response: ${jsonEncode(body)}',
    );

Future<Object?> _call(
  SendRequest send,
  PostgrestRequest request,
  String command,
) async {
  final response = await send(request);
  if (!response.isOk) {
    throw _failure(command, response);
  }
  try {
    return jsonDecode(response.body);
  } on FormatException {
    throw ModerationFailure(
      command: command,
      statusCode: response.statusCode,
      message: 'unexpected response: ${response.body}',
    );
  }
}

ModerationFailure _failure(String command, PostgrestResponse response) {
  Object? decoded;
  try {
    decoded = jsonDecode(response.body);
  } on FormatException {
    decoded = null;
  }
  if (decoded is Map && decoded['message'] is String) {
    final hint = decoded['hint'];
    final code = decoded['code'];
    return ModerationFailure(
      command: command,
      statusCode: response.statusCode,
      code: code is String && code.isNotEmpty ? code : null,
      message: hint is String && hint.isNotEmpty
          ? '${decoded['message']} (hint: $hint)'
          : decoded['message'] as String,
    );
  }
  return ModerationFailure(
    command: command,
    statusCode: response.statusCode,
    message: response.body,
  );
}

/// [value] as `key: value` pairs, nested objects flattened with `.`.
Map<String, Object?> _flatten(Object? value, [String prefix = '']) {
  if (value is! Map) return {if (prefix.isNotEmpty) prefix: value};
  return {
    for (final entry in value.entries)
      ..._flatten(
        entry.value,
        prefix.isEmpty ? '${entry.key}' : '$prefix.${entry.key}',
      ),
  };
}

String _text(Object? value) => switch (value) {
      null => 'null',
      List() => '[${value.map(_text).join(', ')}]',
      _ => value.toString(),
    };

bool _same(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);

/// A merge's `allergen_differences` (#720): one line per allergen where the
/// duplicate and the kept product differ. None for other commands.
List<String> _allergenLines(Map<String, Object?> result) =>
    switch (result['allergen_differences']) {
      List(isEmpty: true) => const ['  allergens: the same on both products'],
      final List differences => [
          '  allergens that differ (duplicate, kept -> kept after the merge):',
          for (final entry in differences)
            if (entry is Map)
              '    ${_text(entry['allergen'])}: ${_text(entry['source'])}, '
                  '${_text(entry['target'])} -> ${_text(entry['target_after'])}',
        ],
      _ => const [],
    };

/// The lines that describe the [result] of [action].
List<String> describeActionResult(
  ModerationAction action,
  Map<String, Object?> result,
) {
  final title = StringBuffer('${action.name} ${action.subject}');
  final name = result['name_he'];
  final targetName = result['target_name_he'];
  if (action.function == 'admin_merge_products' && name != null) {
    title.write(' ($name into $targetName)');
  } else if (name != null) {
    title.write(' ($name)');
  }

  final before = _flatten(result['before']);
  final after = _flatten(result['after']);
  final keys = {...before.keys, ...after.keys}.toList()..sort();
  final applied = result['applied'] == true;
  final added = result['added_contains'];

  return [
    title.toString(),
    for (final key in keys)
      if (!_same(before[key], after[key]))
        '  $key: ${_text(before[key])} -> ${_text(after[key])}',
    if (result.containsKey('barcode_moved'))
      '  barcode moved: ${result['barcode_moved']}',
    if (result.containsKey('favorites_moved'))
      '  favorites moved: ${result['favorites_moved']}',
    if (result.containsKey('revisions_superseded'))
      '  pending revisions closed: ${result['revisions_superseded']}',
    ..._allergenLines(result),
    if (result.containsKey('corrections_moved'))
      '  allergen corrections moved to the kept product: '
          '${result['corrections_moved']}',
    if (added is List && added.isNotEmpty)
      '  added as contains: ${added.map(_text).join(', ')}',
    if (result['recheck'] == true)
      applied
          ? '  re-check opened: two trusted confirmations make it checked again'
          : '  a re-check will be opened',
    if (result['changed'] == false)
      'Nothing to change: it is already in that state.'
    else if (applied)
      'Applied.'
    else
      'Dry run: nothing was changed. Run again with --apply to make this '
          'change.',
  ];
}

const _openWorkLabels = {
  'credible_allergen_correction': ('credible allergen correction', 'revision'),
  'product_not_exists': ('reported as not existing', 'report'),
  'allergen_report': ('allergen report', 'report'),
};

/// The lines that list the open-work [rows] of `admin_open_work`.
List<String> describeOpenWork(List<Map<String, Object?>> rows) {
  if (rows.isEmpty) return const ['Open work: nothing open.'];
  return [
    'Open work: ${rows.length} item(s)',
    for (final row in rows) ...() {
      final category = '${row['category']}';
      final (label, kind) = _openWorkLabels[category] ?? (category, 'item');
      final barcode = row['barcode'];
      final removed = row['product_archived'] == true ? ' REMOVED' : '';
      final detail = row['detail'];
      return [
        '[$label] ${row['product_name_he']} '
            '(${barcode is String && barcode.isNotEmpty ? barcode : 'no barcode'})'
            '$removed product ${row['product_id']}, '
            '$kind ${row['item_id']}, ${row['created_at']}',
        if (detail is String && detail.isNotEmpty) '    $detail',
      ];
    }(),
  ];
}
