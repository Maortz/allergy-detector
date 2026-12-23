// Issue #582: schema.sql and the report-images migration declare the same
// image column, private bucket, storage.objects policies, image_path guard,
// column grant and daily upload cap, and the app uploads to that bucket. The
// schema parity check ignores storage.objects policies and grants (it compares
// the public schema's objects only), so this test keeps the files in step and
// checks what the storage.objects policies allow, whatever their names: it
// replays every create/alter/drop policy on storage.objects, in order, and
// judges the policy set that results.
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

/// [sql] without `--` comments, with every whitespace run collapsed to one
/// space, so formatting differences do not matter.
String _normalized(String sql) => sql
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// [sql] in the form the policy replay reads: no `--` or `/* */` comments,
/// lower case, simple quoted identifiers unquoted (`"storage"."objects"` is
/// `storage.objects`), whitespace collapsed and removed around `.`.
String _canonical(String sql) => sql
    .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), ' ')
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .toLowerCase()
    .replaceAllMapped(RegExp(r'"([a-z_][a-z0-9_$]*)"'), (m) => m[1]!)
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r' ?\. ?'), '.')
    .trim();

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
    for (final m in RegExp(r'\b(create|alter|drop) policy\b[^;]*;?')
        .allMatches(sql)) {
      final stmt = m.group(0)!;
      final head = RegExp(
        '^(create|alter|drop) policy (if exists )?($_ident) on '
        '($_ident(?:\\.$_ident)?)',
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
          final using = c.take('using(?= ?\\()') ? c.parenthesized() : null;
          final check =
              c.take('with check(?= ?\\()') ? c.parenthesized() : null;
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
            if (c.take('using(?= ?\\()')) p.using = c.parenthesized();
            if (c.take('with check(?= ?\\()')) {
              p.withCheck = c.parenthesized();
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
        'schema.sql': _canonical(File(_schemaPath).readAsStringSync()),
        for (final n in names)
          n: _canonical(File('$_migrationsDir/$n').readAsStringSync()),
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
