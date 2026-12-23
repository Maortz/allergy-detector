import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261223200000_add_community_insights.sql';
const _seedPath = '../supabase/seed.sql';

const _table = 'community_insights';
const _columns = {
  'id',
  'type',
  'title',
  'body',
  'target_url',
  'published_at',
};

String _read(String path) => File(path).readAsStringSync();

/// SQL with `--` line comments removed, so commented-out text never counts.
String _code(String sql) => sql.replaceAll(RegExp(r'--[^\n]*'), '');

/// Column names of `create table [if not exists] [public.]<table> ( ... );`.
Set<String> _createTableColumns(String sql) {
  final body = RegExp(
    'create table (?:if not exists )?(?:public\\.)?$_table \\((.*?)\\n\\);',
    dotAll: true,
  ).firstMatch(_code(sql))?.group(1);
  if (body == null) throw StateError('no `create table $_table` found');
  return {
    for (final line in body.split('\n').map((l) => l.trim()))
      if (line.isNotEmpty) RegExp(r'^\w+').firstMatch(line)!.group(0)!,
  };
}

/// The `community_insights` objects the schema parity check compares.
Set<String> _insightDeclarations(String sql) => {
      for (final d in parseDeclarations(sql))
        if (d.split('|').contains(_table)) d,
    };

void main() {
  group('community_insights (#614)', () {
    late String schema;
    late String migration;

    setUpAll(() {
      schema = _read(_schemaPath);
      migration = _read(_migrationPath);
    });

    test('schema.sql declares the table, RLS and the public read policy', () {
      expect(_insightDeclarations(schema), {
        'table|$_table',
        'rls|$_table',
        'policy|$_table|community_insights_public_read',
      });
    });

    test('the migration declares exactly what schema.sql declares', () {
      expect(_insightDeclarations(migration), _insightDeclarations(schema));
    });

    test('schema.sql and the migration create the same six columns', () {
      expect(_createTableColumns(schema), _columns);
      expect(_createTableColumns(migration), _columns);
    });

    for (final (name, path) in [
      ('schema.sql', _schemaPath),
      ('the migration', _migrationPath),
    ]) {
      group(name, () {
        late String code;
        setUpAll(() => code = _code(_read(path)));

        test('limits type to weekly_tip and active_discussion', () {
          expect(
            code,
            contains(RegExp(
              r"type text not null check \(type in "
              r"\('weekly_tip', 'active_discussion'\)\)",
            )),
          );
        });

        test('defaults id and published_at, leaves target_url nullable', () {
          expect(code,
              contains('id uuid primary key default gen_random_uuid()'));
          expect(code,
              contains('published_at timestamptz not null default now()'));
          expect(code, contains(RegExp(r'target_url text,?\n')));
        });

        test('indexes (type, published_at desc)', () {
          expect(
            code,
            contains(RegExp(
              r'create index (?:if not exists )?idx_community_insights_type_published'
              r'\s+on (?:public\.)?community_insights\s*'
              r'\(type, published_at desc\);',
            )),
          );
        });

        test('lets anon and authenticated select, and nothing else', () {
          expect(
            code,
            contains(RegExp(
              r'create policy "community_insights_public_read"\s+'
              r'on (?:public\.)?community_insights\s+'
              r'for select to anon, authenticated using \(true\);',
            )),
          );
          expect(
            RegExp(r'create policy "[^"]+"\s+on (?:public\.)?community_insights\b')
                .allMatches(code),
            hasLength(1),
          );
        });
      });
    }

    test('the migration is idempotent (re-runnable in the SQL Editor)', () {
      final code = _code(migration);
      expect(code, contains('create table if not exists public.$_table ('));
      expect(code, contains('create index if not exists'));
      expect(
        code,
        contains('drop policy if exists "community_insights_public_read" '
            'on public.$_table;'),
      );
    });

    test('schema.sql points at the migration', () {
      expect(
        schema,
        contains('-- Migration: supabase/migrations/'
            '20261223200000_add_community_insights.sql (issue #614).'),
      );
    });
  });

  group('seed.sql community_insights rows (#614)', () {
    late String seed;
    setUpAll(() => seed = _read(_seedPath));

    test('the header lists the d… prefix next to the other tables', () {
      expect(
        seed,
        contains('a… allergens, b… brands, c… products, d… community_insights,'),
      );
      expect(seed, contains('e… pending_reviews.'));
    });

    test('inserts the weekly tip and the active discussion with the spec copy',
        () {
      final rows = RegExp(
        r"\(\s*'(d0000000-0000-0000-0000-[0-9a-f]{12})',\s*'(\w+)',\s*"
        r"'([^']+)',\s*'([^']+)',\s*'([^']+)'\s*\)",
      ).allMatches(seed).map((m) => [
            for (var i = 1; i <= 5; i++) m.group(i)!,
          ]);
      expect(rows, [
        [
          'd0000000-0000-0000-0000-000000000001',
          'weekly_tip',
          'טיפ השבוע',
          'איך לקרוא תוויות של יצרנים בינלאומיים בצורה בטוחה ומדויקת.',
          '2026-12-21T00:00:00Z',
        ],
        [
          'd0000000-0000-0000-0000-000000000002',
          'active_discussion',
          'דיון פעיל',
          'תחליפי חלב חדשים בשוק - האם הם בטוחים לאלרגיים לחלבון חלב?',
          '2026-12-21T00:00:00Z',
        ],
      ]);
    });

    test('names the inserted columns explicitly', () {
      expect(
        seed,
        contains('insert into community_insights '
            '(id, type, title, body, published_at) values'),
      );
    });
  });
}
