// Schema parity check for the local Supabase E2E stack (issue #427).
//
// Fails when a table, function, enum/type, trigger, RLS flag or RLS policy
// declared in `supabase/schema.sql` is missing from the migrated local
// database, i.e. when `schema.sql` and `supabase/migrations/` have drifted
// apart (the #421 class of bug, for every object rather than one table).
//
// Run it through `scripts/e2e/check-schema-parity.sh`, which resolves the
// database container from `supabase/config.toml`. From app/:
//
//   dart tool/schema_parity.dart \
//     --schema ../supabase/schema.sql --container supabase_db_allergy-detector
//
// Exit codes: 0 = parity, 1 = objects missing, 2 = usage / query error.
import 'dart:io';

/// One identifier: `"Quoted Name"` (kept verbatim) or a bare word (folded to
/// lower case, as Postgres does).
const _ident = r'("[^"]+"|[A-Za-z_][A-Za-z0-9_$]*)';

/// An optionally schema-qualified identifier: group 1 = schema, group 2 = name.
const _qualified = '(?:$_ident\\s*\\.\\s*)?$_ident';

final _table = RegExp(
  '\\bcreate\\s+(?:unlogged\\s+)?table\\s+(?:if\\s+not\\s+exists\\s+)?'
  '$_qualified',
  caseSensitive: false,
);
final _function = RegExp(
  '\\bcreate\\s+(?:or\\s+replace\\s+)?function\\s+$_qualified\\s*\\(',
  caseSensitive: false,
);
final _type = RegExp(
  '\\bcreate\\s+type\\s+$_qualified\\s+as\\b',
  caseSensitive: false,
);
final _rls = RegExp(
  '\\balter\\s+table\\s+(?:if\\s+exists\\s+)?(?:only\\s+)?$_qualified'
  '\\s+enable\\s+row\\s+level\\s+security\\b',
  caseSensitive: false,
);
final _policy = RegExp(
  '\\bcreate\\s+policy\\s+$_ident\\s+on\\s+$_qualified',
  caseSensitive: false,
);
final _trigger = RegExp(
  '\\bcreate\\s+(?:or\\s+replace\\s+)?(?:constraint\\s+)?trigger\\s+$_ident',
  caseSensitive: false,
);

final _lineComment = RegExp(r'--[^\n]*');
final _blockComment = RegExp(r'/\*[\s\S]*?\*/');

/// Catalog rows in the same `kind|name` (policies: `policy|table|name`) shape
/// [parseDeclarations] emits, so the two sets can be diffed directly.
const catalogQuery = '''
select 'table|' || c.relname
  from pg_catalog.pg_class c
  join pg_catalog.pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind in ('r', 'p')
union all
select 'rls|' || c.relname
  from pg_catalog.pg_class c
  join pg_catalog.pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind in ('r', 'p') and c.relrowsecurity
union all
select 'function|' || p.proname
  from pg_catalog.pg_proc p
  join pg_catalog.pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
union all
select 'type|' || t.typname
  from pg_catalog.pg_type t
  join pg_catalog.pg_namespace n on n.oid = t.typnamespace
 where n.nspname = 'public'
union all
select 'policy|' || tablename || '|' || policyname
  from pg_catalog.pg_policies
 where schemaname = 'public'
union all
select 'trigger|' || tgname
  from pg_catalog.pg_trigger
 where not tgisinternal;
''';

String _name(String raw) =>
    raw.startsWith('"') ? raw.substring(1, raw.length - 1) : raw.toLowerCase();

/// `true` when [schema] (group 1 of [_qualified]) is absent or `public`.
bool _isPublic(String? schema) => schema == null || _name(schema) == 'public';

/// Every object [sql] declares in the `public` schema, as `kind|name` keys
/// (`policy|<table>|<policy>` for policies). Comments are ignored. Triggers
/// are keyed by name only, because one may sit on a non-public table (e.g.
/// `on_auth_user_created` on `auth.users`).
Set<String> parseDeclarations(String sql) {
  final code = sql.replaceAll(_blockComment, ' ').replaceAll(_lineComment, '');
  final declared = <String>{};

  void collect(RegExp pattern, String kind) {
    for (final m in pattern.allMatches(code)) {
      if (_isPublic(m.group(1))) declared.add('$kind|${_name(m.group(2)!)}');
    }
  }

  collect(_table, 'table');
  collect(_function, 'function');
  collect(_type, 'type');
  collect(_rls, 'rls');
  for (final m in _policy.allMatches(code)) {
    if (_isPublic(m.group(2))) {
      declared.add('policy|${_name(m.group(3)!)}|${_name(m.group(1)!)}');
    }
  }
  for (final m in _trigger.allMatches(code)) {
    declared.add('trigger|${_name(m.group(1)!)}');
  }
  return declared;
}

/// The non-blank, trimmed lines of `psql -At` output.
Set<String> parseCatalogRows(String psqlOutput) => psqlOutput
    .split('\n')
    .map((line) => line.trim())
    .where((line) => line.isNotEmpty)
    .toSet();

/// Declarations absent from [actual], sorted for stable output. Objects that
/// exist only in the database (Supabase internals, extensions) are ignored.
List<String> missingObjects(Set<String> declared, Set<String> actual) =>
    declared.difference(actual).toList()..sort();

const _usage =
    'usage: dart tool/schema_parity.dart '
    '--schema <path/to/schema.sql> --container <supabase_db_container>';

Future<void> main(List<String> args) async {
  String? schemaPath;
  String? container;
  for (var i = 0; i < args.length; i++) {
    final hasValue = i + 1 < args.length;
    switch (args[i]) {
      case '--schema' when hasValue:
        schemaPath = args[++i];
      case '--container' when hasValue:
        container = args[++i];
      default:
        stderr.writeln('Unknown or incomplete argument: ${args[i]}\n$_usage');
        exit(2);
    }
  }
  if (schemaPath == null || container == null) {
    stderr.writeln(_usage);
    exit(2);
  }

  final schemaFile = File(schemaPath);
  if (!schemaFile.existsSync()) {
    stderr.writeln('Schema file not found: $schemaPath');
    exit(2);
  }
  final declared = parseDeclarations(await schemaFile.readAsString());
  if (declared.isEmpty) {
    stderr.writeln(
      'No declarations parsed from $schemaPath; refusing to pass.',
    );
    exit(2);
  }

  final result = await Process.run('docker', [
    'exec',
    container,
    'psql',
    '-U',
    'postgres',
    '-d',
    'postgres',
    '-X',
    '-v',
    'ON_ERROR_STOP=1',
    '-A',
    '-t',
    '-c',
    catalogQuery,
  ]);
  if (result.exitCode != 0) {
    stderr.writeln(
      'Catalog query in $container failed (exit ${result.exitCode}):\n'
      '${result.stderr}',
    );
    exit(2);
  }

  final missing = missingObjects(
    declared,
    parseCatalogRows(result.stdout as String),
  );
  if (missing.isEmpty) {
    stdout.writeln(
      'Schema parity OK: all ${declared.length} objects declared in '
      '$schemaPath exist in $container.',
    );
    return;
  }
  stderr.writeln(
    'Schema parity FAILED: ${missing.length} object(s) declared in '
    '$schemaPath are missing from $container:',
  );
  for (final key in missing) {
    stderr.writeln('  - $key');
  }
  stderr.writeln(
    'Add a migration under supabase/migrations/ that creates them, then '
    're-run scripts/e2e/supabase-up.sh.',
  );
  exit(1);
}
