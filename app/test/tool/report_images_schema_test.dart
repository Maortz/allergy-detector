// Issue #582: schema.sql and the report-images migration declare the same
// image column, private bucket, storage.objects policies, image_path guard,
// column grant and daily upload cap, and the app uploads to that bucket. The
// schema parity check ignores storage.objects policies and grants (it compares
// the public schema's objects only), so this test keeps the files in step and
// checks what the storage.objects policies allow, whatever their names.
import 'dart:io';

import 'package:app/services/feedback_service.dart';
import 'package:flutter_test/flutter_test.dart';

const _schemaPath = '../supabase/schema.sql';
const _migrationsDir = '../supabase/migrations';
const _migrationPath =
    '$_migrationsDir/20261223000000_add_report_images.sql';

/// [sql] without `--` comments, with every whitespace run collapsed to one
/// space, so formatting differences do not matter.
String _normalized(String sql) => sql
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// One `create policy ... on storage.objects ...;` statement.
class _StoragePolicy {
  _StoragePolicy(this.source, this.sql) {
    final m = RegExp(
      r'^create policy ("[^"]*"|\w+) on storage\.objects'
      r'(?: as (?:permissive|restrictive))?'
      r'(?: for (all|select|insert|update|delete))?'
      r'(?: to ([\w, ]+?))?(?= using| with check|;|$)',
      caseSensitive: false,
    ).firstMatch(sql);
    if (m == null) throw FormatException('unparsed policy', sql);
    name = m.group(1)!;
    command = (m.group(2) ?? 'all').toLowerCase();
    roles = (m.group(3) ?? 'public')
        .split(',')
        .map((r) => r.trim().toLowerCase())
        .toSet();
  }

  final String source;
  final String sql;
  late final String name;

  /// `all` when the statement has no `for` clause (the Postgres default).
  late final String command;

  /// `{public}` when the statement has no `to` clause (the Postgres default).
  late final Set<String> roles;

  bool get coversReportImages => sql.contains("'report-images'");
  bool get filtersBucket => RegExp(r'\bbucket_id\s*=').hasMatch(sql);

  @override
  String toString() => '$source: $sql';
}

List<_StoragePolicy> _storagePolicies(String source, String normalizedSql) => [
      for (final m in RegExp(
        r'create policy (?:"[^"]*"|\w+) on storage\.objects[^;]*;',
        caseSensitive: false,
      ).allMatches(normalizedSql))
        _StoragePolicy(source, m.group(0)!),
    ];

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
    late List<_StoragePolicy> all;

    setUpAll(() {
      all = [
        ..._storagePolicies('schema.sql', schema),
        for (final e in migrations.entries) ..._storagePolicies(e.key, e.value),
      ];
      expect(all, isNotEmpty);
    });

    test('every policy is limited to one bucket', () {
      // A policy without a bucket_id filter covers report-images too.
      expect(all.where((p) => !p.filtersBucket), isEmpty);
    });

    test('report-images has exactly the insert and admin-read policies', () {
      for (final source in ['schema.sql', ...migrations.keys]) {
        final policies =
            all.where((p) => p.source == source && p.coversReportImages);
        if (source == 'schema.sql' ||
            source == _migrationPath.split('/').last) {
          expect(policies.map((p) => p.sql), [_insertPolicy, _readPolicy],
              reason: source);
        } else {
          expect(policies, isEmpty, reason: source);
        }
      }
    });

    test('no policy lets a client update or delete report images', () {
      expect(
        all.where((p) =>
            p.coversReportImages &&
            const {'update', 'delete', 'all'}.contains(p.command)),
        isEmpty,
      );
    });

    test('report images are read by admins only', () {
      final reads = all.where((p) =>
          p.coversReportImages && const {'select', 'all'}.contains(p.command));
      expect(reads, isNotEmpty);
      for (final p in reads) {
        expect(p.roles, {'authenticated'}, reason: '$p');
        expect(p.sql, contains('public.is_admin()'), reason: '$p');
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
