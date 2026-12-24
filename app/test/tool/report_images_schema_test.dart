// Issue #582: schema.sql and the report-images migration declare the same
// image column, private bucket, storage.objects policies, image_path guard,
// column grant and daily upload cap, and the app uploads to that bucket. The
// schema parity check ignores storage.objects policies, storage.buckets rows
// and grants (it compares the public schema's objects only), so this test
// keeps the files in step and checks what they leave behind, whatever the
// names: it replays every create/alter/drop policy on storage.objects and
// every insert/update/delete on storage.buckets, in order, and judges the
// policy set and the `report-images` bucket row that result.
//
// What this test is, and is not: it reads SQL as text, so it is not a SQL
// parser. It guards against accidental regressions and obvious bypasses (a
// policy that widens access, a bucket made public, a comment or quoting trick
// that hides a statement from the replay). It fails closed: SQL it does not
// model (dynamic `execute` in a file that touches storage, `E'...'` strings,
// `U&` escapes, comment markers inside string literals or quoted identifiers,
// non-ASCII text outside string literals and comments, a dollar quote right
// after a `$n` parameter, `standard_conforming_strings`, a bucket id that is
// not a plain string literal, an unparsed policy or bucket statement) fails
// with "unsupported construct, extend the test" instead of being skipped. A
// `--` comment ends at `\r` or `\n`, as in Postgres. It does not defend
// against malicious SQL authored by a repo committer, who could as well edit
// or delete this test. The check of the live database is the schema parity
// script plus the human migration review.
import 'dart:io';

import 'package:app/services/feedback_service.dart';
import 'package:flutter_test/flutter_test.dart';

const _schemaPath = '../supabase/schema.sql';
const _migrationsDir = '../supabase/migrations';
const _migrationPath =
    '$_migrationsDir/20261223000000_add_report_images.sql';

/// Names of storage.objects policies whose `using` / `with check` may contain
/// an `or`. Every entry needs a comment saying why the `or` cannot widen the
/// policy beyond its bucket. None today.
const _orAllowedPolicies = <String>{};

/// [sql] with CRLF and a lone CR turned into LF. Postgres ends a `--`
/// comment at either `\r` or `\n`, so every reader here sees the same lines.
String _unixLines(String sql) =>
    sql.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

/// [sql] without `--` comments, with every whitespace run collapsed to one
/// space, so formatting differences do not matter.
String _normalized(String sql) => _unixLines(sql)
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// SQL that this text-level test does not model. Thrown instead of reading
/// the SQL a way Postgres might not.
class _UnsupportedSql implements Exception {
  _UnsupportedSql(this.file, this.what);

  final String file;
  final String what;

  @override
  String toString() =>
      '$file: unsupported construct, extend the test: $what';
}

/// [sql] in the form the policy and bucket replays read: no `--` or `/* */`
/// comments, lower case, simple quoted identifiers unquoted
/// (`"storage"."objects"` is `storage.objects`), whitespace collapsed and
/// removed around `.`.
///
/// Throws [_UnsupportedSql] for what the replays do not model (see the file
/// header): `E'...'` strings, `U&` escapes, comment markers inside a string
/// literal or quoted identifier, non-ASCII text outside string literals and
/// comments, `standard_conforming_strings`, and dynamic `execute` (any in a
/// file that mentions `storage`; elsewhere anything but
/// `execute '<one string literal>'`, which the replay reads as is).
String _canonical(String sql, [String file = 'sql']) {
  final canonical = _withoutComments(_unixLines(sql), file)
      .toLowerCase()
      .replaceAllMapped(RegExp(r'"([a-z_][a-z0-9_$]*)"'), (m) => m[1]!)
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r' ?\. ?'), '.')
      .trim();
  if (canonical.contains('standard_conforming_strings')) {
    throw _UnsupportedSql(file, 'standard_conforming_strings');
  }
  final code = canonical.replaceAll(RegExp("'(?:[^']|'')*'"), "''");
  final touchesStorage = canonical.contains('storage');
  for (final m in RegExp(r'\bexecute\b').allMatches(code)) {
    final after = code.substring(m.end);
    // `execute function` in a trigger, `grant/revoke execute on`.
    if (RegExp(r'^ (?:function|procedure|on) ').hasMatch(after)) continue;
    if (touchesStorage) {
      throw _UnsupportedSql(file, 'dynamic SQL (execute) in a file that '
          'touches storage');
    }
    if (!RegExp(r"^ ''(?: ?;| using\b)").hasMatch(after)) {
      throw _UnsupportedSql(
          file, 'execute of anything but one string literal');
    }
  }
  return canonical;
}

bool _isIdentChar(String s, int at) =>
    at >= 0 && at < s.length && RegExp(r'[A-Za-z0-9_$]').hasMatch(s[at]);

/// Whether [s] has a character outside ASCII.
bool _hasNonAscii(String s) => s.codeUnits.any((u) => u > 0x7F);

/// [sql] with its `--` and (nested) `/* */` comments replaced by a space,
/// read the way Postgres reads them: never inside a string literal, a quoted
/// identifier or a dollar-quoted body (whose text is read the same way, as
/// the function or `do` body it is); a `--` comment ends at `\r` or `\n`.
/// Throws [_UnsupportedSql] for an `E'...'` string, a `U&` escape, a comment
/// marker inside a string literal or quoted identifier, a non-ASCII
/// character outside a string literal or comment (Postgres reads non-ASCII
/// letters as identifier and dollar-quote tag characters, this lexer does
/// not), a dollar quote right after a `$n` parameter, and anything
/// unterminated.
String _withoutComments(String sql, String file) {
  Never unsupported(String what) => throw _UnsupportedSql(file, what);
  const markers = ['--', '/*', '*/'];
  final out = StringBuffer();
  var i = 0;
  while (i < sql.length) {
    final c = sql[i];
    if (sql.startsWith('--', i)) {
      final newline = sql.indexOf(RegExp(r'[\r\n]'), i);
      i = newline < 0 ? sql.length : newline;
      out.write(' ');
    } else if (sql.startsWith('/*', i)) {
      var depth = 0;
      var j = i;
      do {
        if (j >= sql.length) unsupported('an unterminated /* comment');
        if (sql.startsWith('/*', j)) {
          depth++;
          j += 2;
        } else if (sql.startsWith('*/', j)) {
          depth--;
          j += 2;
        } else {
          j++;
        }
      } while (depth > 0);
      i = j;
      out.write(' ');
    } else if (c == "'") {
      if (i > 0 && 'eE'.contains(sql[i - 1]) && !_isIdentChar(sql, i - 2)) {
        unsupported("an E'...' string");
      }
      var j = i + 1;
      while (true) {
        final close = sql.indexOf("'", j);
        if (close < 0) unsupported('an unterminated string literal');
        j = close + 1;
        if (j < sql.length && sql[j] == "'") {
          j++; // '' is a quote inside the literal
          continue;
        }
        break;
      }
      final literal = sql.substring(i, j);
      if (markers.any(literal.contains)) {
        unsupported('a comment marker inside the string literal $literal');
      }
      out.write(literal);
      i = j;
    } else if (c == '"') {
      final close = sql.indexOf('"', i + 1);
      if (close < 0) unsupported('an unterminated quoted identifier');
      final identifier = sql.substring(i, close + 1);
      if ((close + 1 < sql.length && sql[close + 1] == '"') ||
          markers.any(identifier.contains) ||
          _hasNonAscii(identifier)) {
        unsupported('the quoted identifier $identifier');
      }
      out.write(identifier);
      i = close + 1;
    } else if (c == '&' &&
        i > 0 &&
        'uU'.contains(sql[i - 1]) &&
        !_isIdentChar(sql, i - 2) &&
        i + 1 < sql.length &&
        '\'"'.contains(sql[i + 1])) {
      unsupported('a U& Unicode escape');
    } else if (c == r'$' && !_isIdentChar(sql, i - 1)) {
      // `$1$a$`: Postgres reads the parameter `$1`, then starts a `$a$`
      // quote, where this lexer would see one identifier-like run.
      if (RegExp(r'\$[0-9]+\$').matchAsPrefix(sql, i) != null) {
        unsupported(r'a dollar quote right after a $n parameter');
      }
      final tag =
          RegExp(r'\$(?:[A-Za-z_][A-Za-z0-9_]*)?\$').matchAsPrefix(sql, i);
      if (tag == null) {
        out.write(c);
        i++;
        continue;
      }
      final delimiter = tag[0]!;
      final close = sql.indexOf(delimiter, tag.end);
      if (close < 0) unsupported('an unterminated $delimiter body');
      out
        ..write(delimiter)
        ..write(_withoutComments(sql.substring(tag.end, close), file))
        ..write(delimiter);
      i = close + delimiter.length;
    } else {
      if (_hasNonAscii(c)) {
        unsupported('the non-ASCII character "$c" outside a string literal '
            'or comment');
      }
      out.write(c);
      i++;
    }
  }
  return out.toString();
}

const _ident = r'(?:"[^"]*"|[a-z_][a-z0-9_$]*)';

/// A storage.objects policy as the database would hold it.
class _Policy {
  _Policy(this.name, this.command, this.roles, this.using, this.withCheck,
      this.source);

  String name;

  /// `all` when the statement has no `for` clause (the Postgres default).
  final String command;

  /// `{public}` when the statement has no `to` clause (the Postgres default).
  Set<String> roles;
  String? using;
  String? withCheck;

  /// The file of the last statement that created or altered it.
  String source;

  Iterable<String> get _expressions => [using, withCheck].whereType<String>();

  /// The buckets this policy is limited to, or null when it is not: when an
  /// expression is missing, or is not a conjunction with a
  /// `bucket_id = '<bucket>'` term at its top level.
  Set<String>? get buckets {
    if (_expressions.isEmpty) return null;
    final result = <String>{};
    for (final e in _expressions) {
      final bucket = _bucketOf(e);
      if (bucket == null) return null;
      result.add(bucket);
    }
    return result;
  }

  bool get hasOr => _expressions.any(
      (e) => RegExp(r'\bor\b').hasMatch(e.replaceAll(RegExp("'[^']*'"), "''")));

  bool get coversReportImages => buckets?.contains('report-images') ?? true;

  /// Everything that decides what the policy allows.
  String get definition => '$name for $command to ${(roles.toList()..sort())} '
      'using ($using) with check ($withCheck)';

  @override
  String toString() => '$source: $definition';
}

/// [s] without parentheses that wrap all of it.
String _unwrap(String s) {
  var t = s.trim();
  while (t.startsWith('(') && _closing(t, 0) == t.length - 1) {
    t = t.substring(1, t.length - 1).trim();
  }
  return t;
}

/// The index of the `)` matching the `(` at [open] in [s], skipping string
/// literals; -1 when there is none.
int _closing(String s, int open) {
  var depth = 0;
  var inString = false;
  for (var i = open; i < s.length; i++) {
    final c = s[i];
    if (c == "'") inString = !inString;
    if (inString) continue;
    if (c == '(') depth++;
    if (c == ')' && --depth == 0) return i;
  }
  return -1;
}

/// The bucket [expression] is limited to by a top-level
/// `bucket_id = '<bucket>'` conjunct, or null.
String? _bucketOf(String expression) {
  final e = _unwrap(expression);
  final conjuncts = <String>[];
  var depth = 0;
  var inString = false;
  var start = 0;
  for (var i = 0; i < e.length; i++) {
    final c = e[i];
    if (c == "'") inString = !inString;
    if (inString) continue;
    if (c == '(') depth++;
    if (c == ')') depth--;
    if (depth == 0 && e.startsWith(' and ', i)) {
      conjuncts.add(e.substring(start, i));
      start = i + 5;
    }
  }
  conjuncts.add(e.substring(start));
  final buckets = {
    for (final c in conjuncts)
      RegExp(r"^(?:(?:storage\.)?objects\.)?bucket_id ?= ?'([^']*)'$")
          .firstMatch(_unwrap(c))
          ?.group(1),
  }..remove(null);
  return buckets.length == 1 ? buckets.single : null;
}

/// Reads one statement left to right.
class _Cursor {
  _Cursor(this.s);

  final String s;
  int i = 0;
  Match? last;

  bool take(String pattern) {
    while (i < s.length && s[i] == ' ') {
      i++;
    }
    last = RegExp(pattern).matchAsPrefix(s, i);
    if (last == null) return false;
    i = last!.end;
    return true;
  }

  /// The text inside the parenthesized expression that starts here.
  String parenthesized() {
    while (i < s.length && s[i] == ' ') {
      i++;
    }
    final close = i < s.length && s[i] == '(' ? _closing(s, i) : -1;
    if (close < 0) throw FormatException('unbalanced expression', s, i);
    final inner = s.substring(i + 1, close).trim();
    i = close + 1;
    return inner;
  }

  Set<String>? roles() => take('to ($_ident(?: ?, ?$_ident)*)')
      ? last![1]!.split(',').map((r) => r.trim()).toSet()
      : null;

  void end() {
    if (!take(r'(?:cascade|restrict)? ?;?$')) {
      throw FormatException('unparsed policy clause', s, i);
    }
  }
}

/// Replays every create/alter/drop policy on storage.objects in [files]
/// (name to canonical SQL, applied in the order given) and returns the
/// resulting policies by name. Throws on a statement it cannot read, so a
/// new spelling fails the test instead of being skipped.
Map<String, _Policy> _replayStoragePolicies(Map<String, String> files) {
  final policies = <String, _Policy>{};
  for (final MapEntry(key: source, value: sql) in files.entries) {
    // The expression readers ([_bucketOf], [_closing]) skip only '...'
    // strings: a dollar quote or a quoted identifier holding
    // ` and bucket_id = 'x' and ` would look like a bucket filter.
    String? expression(String? e) {
      if (e != null && (e.contains(r'$') || e.contains('"'))) {
        throw _UnsupportedSql(source, 'a dollar quote or quoted identifier '
            'in the policy expression ($e)');
      }
      return e;
    }

    for (final m in RegExp(r'\b(create|alter|drop) policy\b[^;]*;?')
        .allMatches(sql)) {
      final stmt = m.group(0)!;
      // The table must be the whole token: `on u&"..."` or `on "a b"` does
      // not parse, and fails, instead of being read as another table.
      final head = RegExp(
        '^(create|alter|drop) policy (if exists )?($_ident) on '
        '($_ident(?:\\.$_ident)?)(?=[ ;]|\$)',
      ).firstMatch(stmt);
      if (head == null) throw FormatException('unparsed policy', stmt);
      final table = head[4]!;
      if (table == 'objects') {
        throw FormatException('unqualified policy table "objects"', stmt);
      }
      if (table != 'storage.objects') continue;
      final name = head[3]!;
      final c = _Cursor(stmt.substring(head.end));
      switch (head[1]) {
        case 'create':
          if (policies.containsKey(name)) {
            throw FormatException('policy $name already exists', stmt);
          }
          c.take('as (?:permissive|restrictive)');
          final command = c.take('for (all|select|insert|update|delete)')
              ? c.last![1]!
              : 'all';
          final roles = c.roles() ?? {'public'};
          final using = expression(
              c.take('using(?= ?\\()') ? c.parenthesized() : null);
          final check = expression(
              c.take('with check(?= ?\\()') ? c.parenthesized() : null);
          c.end();
          policies[name] = _Policy(name, command, roles, using, check, source);
        case 'alter':
          final p = policies.remove(name) ??
              (throw FormatException('policy $name does not exist', stmt));
          p.source = source;
          if (c.take('rename to ($_ident)')) {
            p.name = c.last![1]!;
          } else {
            p.roles = c.roles() ?? p.roles;
            if (c.take('using(?= ?\\()')) {
              p.using = expression(c.parenthesized());
            }
            if (c.take('with check(?= ?\\()')) {
              p.withCheck = expression(c.parenthesized());
            }
          }
          c.end();
          policies[p.name] = p;
        case 'drop':
          if (policies.remove(name) == null && head[2] == null) {
            throw FormatException('policy $name does not exist', stmt);
          }
          c.end();
      }
    }
  }
  return policies;
}

/// [s] split at its top-level commas (not inside parentheses, brackets or
/// string literals), each part trimmed.
List<String> _splitTopLevel(String s) {
  final parts = <String>[];
  var depth = 0;
  var inString = false;
  var start = 0;
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (c == "'") inString = !inString;
    if (inString) continue;
    if (c == '(' || c == '[') depth++;
    if (c == ')' || c == ']') depth--;
    if (c == ',' && depth == 0) {
      parts.add(s.substring(start, i).trim());
      start = i + 1;
    }
  }
  return parts..add(s.substring(start).trim());
}

/// A bucket column value in a form that ignores spacing.
String _bucketValue(String v) => v.replaceAll(' ', '');

/// The `report-images` row of storage.buckets a database built from
/// [canonicalFiles] (applied in the order given) would hold, by column.
const _expectedBucket = {
  'id': "'report-images'",
  'name': "'report-images'",
  'public': 'false',
  'file_size_limit': '5242880',
  'allowed_mime_types': "array['image/jpeg','image/png','image/webp',"
      "'image/heic','image/heif']",
};

/// Replays every insert/update/delete on storage.buckets in [files] (name to
/// canonical SQL, in order) and returns the rows by id literal. Throws
/// [_UnsupportedSql] for any other use of storage.buckets, and for a form
/// it does not read: an insert must be one `values` tuple, optionally with
/// `on conflict (id) do nothing` or
/// `on conflict (id) do update set <col> = excluded.<col>, ...`; an update
/// or delete must end in exactly `where id = '<id>'`.
Map<String, Map<String, String>> _replayBuckets(Map<String, String> files) {
  final buckets = <String, Map<String, String>>{};
  for (final MapEntry(key: file, value: sql) in files.entries) {
    Never unsupported(String what, String stmt) =>
        throw _UnsupportedSql(file, '$what: $stmt');
    if (RegExp(r'\b(?:insert into|update|delete from|truncate|alter table|'
            r'drop table) (?:only |table )?buckets\b')
        .hasMatch(sql)) {
      unsupported('an unqualified buckets table', sql);
    }
    final statements = RegExp(
      r'\b(insert into|update|delete from) storage\.buckets\b([^;]*);?',
    ).allMatches(sql).toList();
    if (statements.length !=
        RegExp(r'\bstorage\.buckets\b').allMatches(sql).length) {
      unsupported('storage.buckets used other than by one insert, update '
          'or delete', file);
    }
    for (final m in statements) {
      final stmt = m[0]!;
      final c = _Cursor(m[2]!);
      switch (m[1]) {
        case 'insert into':
          if (!c.take(r'\(([^()]*)\) values')) {
            unsupported('an insert without a column list and values', stmt);
          }
          final columns = _splitTopLevel(c.last![1]!);
          final values = _splitTopLevel(c.parenthesized());
          if (columns.length != values.length) {
            unsupported('an insert whose columns and values differ', stmt);
          }
          final row = {
            for (var k = 0; k < columns.length; k++)
              columns[k]: _bucketValue(values[k]),
          };
          final id = row['id'] ??
              unsupported('an insert without an id column', stmt);
          // Rows are keyed by the id's text, so it must be the one spelling
          // updates and deletes use too: `'report' || '-images'` or
          // `$$report-images$$` would be another key for the same row.
          if (!RegExp(r"^'[^']*'$").hasMatch(id)) {
            unsupported('an insert whose id is not a plain string literal',
                stmt);
          }
          var update = <String>[];
          var onConflict = false;
          if (c.take(r'on conflict \(id\) do nothing')) {
            onConflict = true;
          } else if (c.take(r'on conflict \(id\) do update set (.*?) ?$')) {
            onConflict = true;
            update = _splitTopLevel(c.last![1]!);
            for (final set in update) {
              if (!RegExp(r'^([a-z_]+) ?= ?excluded\.\1$').hasMatch(set)) {
                unsupported('an on conflict update the test does not read',
                    stmt);
              }
            }
          }
          if (!c.take(r'$')) unsupported('an unparsed insert clause', stmt);
          final existing = buckets[id];
          if (existing == null) {
            buckets[id] = row;
          } else if (!onConflict) {
            unsupported('a second insert of $id would fail', stmt);
          } else {
            for (final set in update) {
              final column = set.split(RegExp(r' ?='))[0];
              existing[column] =
                  row[column] ?? unsupported('$column not inserted', stmt);
            }
          }
        case 'update':
          final where = RegExp(r"^ set (.*) where id ?= ?('[^']*')$")
              .firstMatch(m[2]!);
          if (where == null) {
            unsupported("an update not ending in where id = '<id>'", stmt);
          }
          final row = buckets[where[2]!];
          for (final set in _splitTopLevel(where[1]!)) {
            final kv = RegExp(r'^([a-z_]+) ?= ?(.+)$').firstMatch(set) ??
                unsupported('an update the test does not read', stmt);
            if (kv[1] == 'id') {
              unsupported('an update of a bucket id', stmt);
            }
            row?[kv[1]!] = _bucketValue(kv[2]!);
          }
        case 'delete from':
          final where =
              RegExp(r"^ where id ?= ?('[^']*')$").firstMatch(m[2]!) ??
                  unsupported("a delete not ending in where id = '<id>'",
                      stmt);
          buckets.remove(where[1]!);
      }
    }
  }
  return buckets;
}

/// Why the `report-images` bucket a database built from [files] would hold
/// is not the expected private one, or null when it is.
String? _bucketProblem(Map<String, String> files) {
  try {
    final row = _replayBuckets(files)["'report-images'"];
    if (row == null) return 'no report-images bucket';
    for (final MapEntry(key: column, value: expected)
        in _expectedBucket.entries) {
      if (row[column] != expected) {
        return 'report-images.$column is ${row[column]}, not $expected';
      }
    }
    if (row.length != _expectedBucket.length) {
      return 'report-images sets other columns: $row';
    }
    return null;
  } on _UnsupportedSql catch (e) {
    return '$e';
  }
}

/// The normalized `create or replace function public.<name>(...) ... $$;`
/// statement in [sql].
String? _function(String sql, String name) => RegExp(
      'create or replace function public\\.$name\\(.*?\\\$\\\$.*?\\\$\\\$;',
    ).firstMatch(sql)?.group(0);

const _insertPolicy = 'create policy "report_images_owner_insert" on '
    'storage.objects for insert to authenticated with check ( '
    "bucket_id = 'report-images' and (storage.foldername(name))[1] = "
    '(select auth.uid()::text) and public.report_image_uploads_today() < '
    'public.report_images_daily_cap() );';
const _readPolicy = 'create policy "report_images_admin_read" on '
    'storage.objects for select to authenticated using '
    "(bucket_id = 'report-images' and public.is_admin());";

void main() {
  late String schema;
  late String migration;

  /// Every migration file, normalized, by file name.
  late Map<String, String> migrations;

  setUpAll(() {
    schema = _normalized(File(_schemaPath).readAsStringSync());
    migration = _normalized(File(_migrationPath).readAsStringSync());
    migrations = {
      for (final f in Directory(_migrationsDir).listSync().whereType<File>())
        if (f.path.endsWith('.sql'))
          f.uri.pathSegments.last: _normalized(f.readAsStringSync()),
    };
    expect(migrations, contains(_migrationPath.split('/').last));
  });

  test('schema.sql feedback_reports declares image_path', () {
    final table = RegExp(r'create table feedback_reports \((.*?)\);')
        .firstMatch(schema)
        ?.group(1);
    expect(table, isNotNull);
    expect(table, contains('image_path text,'));
  });

  test('the migration adds image_path to feedback_reports', () {
    expect(
      migration,
      contains('alter table public.feedback_reports '
          'add column if not exists image_path text;'),
    );
  });

  test('both declare the same private bucket the app uploads to', () {
    const bucket = "insert into storage.buckets (id, name, public, "
        "file_size_limit, allowed_mime_types) values ( 'report-images', "
        "'report-images', false, 5242880, array['image/jpeg', 'image/png', "
        "'image/webp', 'image/heic', 'image/heif'] )";
    expect(schema, contains(bucket));
    expect(migration, contains(bucket));
    expect(FeedbackService.imageBucket, 'report-images');
  });

  test('both declare the owner-folder, capped insert and admin-only read '
      'policies', () {
    for (final sql in [schema, migration]) {
      expect(sql, contains(_insertPolicy));
      expect(sql, contains(_readPolicy));
    }
  });

  group('storage.objects policies, judged by what they allow', () {
    /// The policies of a database built from schema.sql, and of one built
    /// from every migration in file-name order.
    late Map<String, List<_Policy>> databases;
    late Map<String, String> canonicalFiles;

    setUpAll(() {
      final names = migrations.keys.toList()..sort();
      canonicalFiles = {
        'schema.sql':
            _canonical(File(_schemaPath).readAsStringSync(), 'schema.sql'),
        for (final n in names)
          n: _canonical(File('$_migrationsDir/$n').readAsStringSync(), n),
      };
      databases = {
        'schema.sql': _replayStoragePolicies(
          {'schema.sql': canonicalFiles['schema.sql']!},
        ).values.toList(),
        'migrations': _replayStoragePolicies(
          {for (final n in names) n: canonicalFiles[n]!},
        ).values.toList(),
      };
    });

    test('every policy is a conjunction limited to one bucket, with no `or`',
        () {
      for (final MapEntry(key: db, value: policies) in databases.entries) {
        expect(policies, isNotEmpty, reason: db);
        for (final p in policies) {
          // Without a top-level bucket_id filter a policy covers
          // report-images too; an `or` can widen any filter.
          expect(p.buckets, isNotNull, reason: '$db: $p');
          if (!_orAllowedPolicies.contains(p.name)) {
            expect(p.hasOr, isFalse, reason: '$db: $p');
          }
        }
      }
    });

    test('report-images has exactly the insert and admin-read policies', () {
      final expected = _replayStoragePolicies({
        'expected': _canonical('$_insertPolicy $_readPolicy'),
      }).values.map((p) => p.definition).toList();
      expect(expected, hasLength(2));
      for (final MapEntry(key: db, value: policies) in databases.entries) {
        expect(
          policies.where((p) => p.coversReportImages).map((p) => p.definition),
          unorderedEquals(expected),
          reason: db,
        );
      }
    });

    test('no policy lets a client update or delete report images', () {
      for (final MapEntry(key: db, value: policies) in databases.entries) {
        expect(
          policies.where((p) =>
              p.coversReportImages &&
              const {'update', 'delete', 'all'}.contains(p.command)),
          isEmpty,
          reason: db,
        );
      }
    });

    test('report images are read by admins only', () {
      for (final MapEntry(key: db, value: policies) in databases.entries) {
        final reads = policies.where((p) =>
            p.coversReportImages &&
            const {'select', 'all'}.contains(p.command));
        expect(reads, isNotEmpty, reason: db);
        for (final p in reads) {
          expect(p.roles, {'authenticated'}, reason: '$db: $p');
          expect(p.using, contains('public.is_admin()'), reason: '$db: $p');
        }
      }
    });

    test('no file alters the storage.objects table itself', () {
      // `alter table storage.objects disable row level security` (or a
      // `force`/`no force` change) would bypass every policy above.
      for (final MapEntry(key: file, value: sql) in canonicalFiles.entries) {
        expect(
          sql,
          isNot(matches(RegExp(r'\balter table [^;]*storage\.objects\b'))),
          reason: file,
        );
      }
    });

    // Third review of #606: a public bucket serves every object without any
    // storage.objects policy, so the row itself is judged, after every file.
    test('report-images stays private, 5 MB and image types only', () {
      final migrationsOnly = Map.of(canonicalFiles)..remove('schema.sql');
      expect(_bucketProblem(migrationsOnly), isNull);
      expect(
        _bucketProblem({'schema.sql': canonicalFiles['schema.sql']!}),
        isNull,
      );
    });
  });

  // Third review of #606: each bypass a reviewer found, appended to the real
  // migration (or schema.sql), now fails; the unmodified files pass (above).
  group('known bypasses fail', () {
    late String rawMigration;
    late Map<String, String> canonicalMigrations;
    final migrationName = _migrationPath.split('/').last;

    setUpAll(() {
      rawMigration = File(_migrationPath).readAsStringSync();
      canonicalMigrations = {
        for (final n in migrations.keys.toList()..sort())
          n: _canonical(File('$_migrationsDir/$n').readAsStringSync(), n),
      };
    });

    const unsupported = {
      "a '--' literal hiding the rest of the line":
          "select '--'; create policy evil on storage.objects for delete "
              'to authenticated using (true);',
      "'/*' ... '*/' literals hiding what is between them":
          "select '/*'; create policy evil on storage.objects for delete "
              "to authenticated using (true); select '*/';",
      "an E'' string hiding an `or`":
          'create policy evil on storage.objects for select to '
              "authenticated using (bucket_id = 'avatars' and name = e'\\'' "
              "or true or name = e'\\'');",
      'a U& escaped schema name':
          r'create policy evil on U&"\0073torage".objects for delete to '
              'authenticated using (true);',
      'dynamic SQL building a policy':
          r"do $$ begin execute 'create ' || 'policy evil on "
              "storage.objects for delete to authenticated using (true)'; "
              r'end $$;',
      'standard_conforming_strings':
          'set standard_conforming_strings = off;',
      // Fifth review of #606: Postgres reads non-ASCII letters in a dollar
      // tag, so `$é$ -- $é$` is a string and the rest of the line runs.
      'a non-ASCII dollar-quote tag hiding the rest of the line':
          r'select $é$ -- $é$; create policy evil on storage.objects for '
              'delete to authenticated using (true);',
      'a non-ASCII identifier': 'create policy évil on storage.objects for '
          'delete to authenticated using (true);',
      'a non-ASCII quoted identifier': 'create policy "évil" on '
          'storage.objects for delete to authenticated using (true);',
      // `$1` then the quote `$a$ ' $a$`, where the old lexer read a string
      // literal from the `'` on and hid the policy.
      'a dollar quote right after a parameter':
          r"select $1$a$ ' $a$; create policy evil on storage.objects for "
              r"delete to authenticated using (true); select $a$ ' $a$;",
    };

    for (final MapEntry(key: name, value: sql) in unsupported.entries) {
      test('$name is an unsupported construct', () {
        for (final (file, raw) in [
          (migrationName, rawMigration),
          ('schema.sql', File(_schemaPath).readAsStringSync()),
        ]) {
          expect(
            () => _canonical('$raw\n$sql\n', file),
            throwsA(isA<_UnsupportedSql>().having((e) => '$e', 'message',
                contains('unsupported construct, extend the test'))),
            reason: file,
          );
        }
      });
    }

    // Fifth review of #606: Postgres ends a `--` comment at `\r` as well as
    // `\n`, so the statement after it runs; the replay must see it too.
    for (final (name, newline) in [('CR', '\r'), ('CRLF', '\r\n')]) {
      test('a -- comment ending in $name does not hide the next statement',
          () {
        for (final (file, raw) in [
          (migrationName, rawMigration),
          ('schema.sql', File(_schemaPath).readAsStringSync()),
        ]) {
          final mutated = _canonical(
            '$raw\n-- note${newline}create policy evil on storage.objects '
            'for delete to authenticated using (true);\n',
            file,
          );
          final policies = _replayStoragePolicies({file: mutated});
          expect(policies, contains('evil'), reason: file);
          expect(policies['evil']!.buckets, isNull, reason: file);
          expect(_normalized('-- note${newline}create policy evil;'),
              'create policy evil;');
        }
      });
    }

    // Found with the fifth review of #606: the expression readers skip only
    // '...' strings, so these looked limited to the avatars bucket.
    for (final using in [
      r"$$ and bucket_id = 'avatars' and $$ = name",
      "public.\"f and bucket_id = 'avatars' and g\"(name)",
    ]) {
      test('a policy expression hiding a bucket filter in $using fails', () {
        for (final sql in [
          'create policy p on storage.objects for delete to authenticated '
              'using ($using);',
          'create policy p on storage.objects for select using (true); '
              'alter policy p on storage.objects with check ($using);',
        ]) {
          expect(
            () => _replayStoragePolicies({'m': _canonical(sql)}),
            throwsA(isA<_UnsupportedSql>()),
            reason: sql,
          );
        }
      });
    }

    test('non-ASCII text in string literals and comments is fine', () {
      expect(
        _canonical("select 'שלום', \$\$ select 'é'; \$\$; -- הערה\r\n"
            '/* é */ select 1;'),
        "select 'שלום', \$\$ select 'é'; \$\$; select 1;",
      );
      // A dollar-quoted body is read as the code it is.
      expect(() => _canonical(r'do $$ begin perform é; end $$;'),
          throwsA(isA<_UnsupportedSql>()));
    });

    test('dynamic SQL elsewhere must be one string literal', () {
      expect(
        () => _canonical(
            r"do $$ begin execute 'create ' || 'policy p on t'; end $$;"),
        throwsA(isA<_UnsupportedSql>()),
      );
      expect(
        _canonical(r"do $$ begin execute 'create policy p on t'; end $$;"),
        contains("execute 'create policy p on t';"),
      );
    });

    const bucketBypasses = [
      "update storage.buckets set public = true where id = 'report-images';",
      'update storage.buckets set public = true, file_size_limit = null '
          "where id = 'report-images';",
      "insert into storage.buckets (id, name, public) values ('report-images',"
          " 'report-images', true) on conflict (id) do update set public = "
          'excluded.public;',
      "insert into storage.buckets (id, name, public) values ('report-images',"
          " 'report-images', true);",
      'update storage.buckets set public = true;',
      "delete from storage.buckets where id = 'report-images';",
      'truncate storage.buckets;',
      'set search_path = storage; update buckets set public = true;',
      // Fifth review of #606: another spelling of the id used to be another
      // row key, so the real row looked untouched.
      "insert into storage.buckets (id, name, public) values ('report' || "
          "'-images', 'x', true) on conflict (id) do update set public = "
          'excluded.public;',
      r'insert into storage.buckets (id, name, public) values '
          r"($$report-images$$, 'x', true) on conflict (id) do update set "
          'public = excluded.public;',
      "insert into storage.buckets (id, name, public) values ('report-images'"
          "::text, 'x', true) on conflict (id) do update set public = "
          'excluded.public;',
      "update storage.buckets set id = 'old' where id = 'report-images';",
    ];

    for (final sql in bucketBypasses) {
      test('the bucket check rejects: $sql', () {
        final mutated = Map.of(canonicalMigrations)
          ..[migrationName] = _canonical('$rawMigration\n$sql\n');
        expect(_bucketProblem(mutated), isNotNull);
      });
    }

    test('another bucket may be added and changed', () {
      final mutated = Map.of(canonicalMigrations)
        ..['99999999999999_avatars.sql'] = _canonical(
            "insert into storage.buckets (id, name, public) values ('avatars', "
            "'avatars', true) on conflict (id) do nothing; update "
            "storage.buckets set public = false where id = 'avatars';");
      expect(_bucketProblem(mutated), isNull);
    });
  });

  group('image_path guard (review of #606)', () {
    test('both declare the same guard trigger function and trigger', () {
      final fn = _function(migration, 'guard_feedback_reports_image_path');
      expect(fn, isNotNull);
      expect(_function(schema, 'guard_feedback_reports_image_path'), fn);
      // Own folder, one file name, no `..`, an object the user owns; and no
      // client change afterwards.
      expect(fn, contains("split_part(new.image_path, '/', 1) <> _uid"));
      expect(fn, contains("strpos(new.image_path, '..') > 0"));
      expect(fn, contains('and o.owner_id = _uid'));
      expect(fn, contains("if tg_op = 'UPDATE' then"));
      const trigger = 'create trigger feedback_reports_guard_image_path '
          'before insert or update on public.feedback_reports for each row '
          'execute function public.guard_feedback_reports_image_path();';
      expect(schema, contains(trigger));
      expect(
        migration,
        contains('drop trigger if exists feedback_reports_guard_image_path '
            'on public.feedback_reports; $trigger'),
      );
    });

    test('both hide image_path from client reads with a column grant', () {
      const grant = 'revoke select on public.feedback_reports from anon, '
          'authenticated; grant select (id, product_id, type, message, '
          'submitted_at, resolved) on public.feedback_reports to anon, '
          'authenticated;';
      for (final sql in [schema, migration]) {
        expect(sql, contains(grant));
      }
      final paths = _function(migration, 'feedback_report_image_paths');
      expect(paths, contains('if not public.is_admin() then'));
      expect(_function(schema, 'feedback_report_image_paths'), paths);
    });
  });

  test('both declare the same daily upload cap, 20 per user per UTC day', () {
    for (final name in [
      'report_images_daily_cap',
      'report_image_uploads_today',
    ]) {
      expect(_function(migration, name), isNotNull, reason: name);
      expect(_function(schema, name), _function(migration, name),
          reason: name);
    }
    expect(_function(migration, 'report_images_daily_cap'),
        contains(r'as $$ select 20; $$;'));
    expect(
      _function(migration, 'report_image_uploads_today'),
      contains("created_at >= (date_trunc('day', now() at time zone 'utc') "
          "at time zone 'utc')"),
    );
  });
}
