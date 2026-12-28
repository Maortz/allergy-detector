// Issue #701: catalog text search by product name and brand name.
//
// schema.sql and the #701 migration define the same search_products function.
// The parity script compares only object names, so the function body, the
// grant and the rules visible in the text are pinned here. Behaviour is
// checked on a rolled-back transaction and through PostgREST (PR body).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261227100000_add_search_products.sql';

String _read(String path) => File(path).readAsStringSync();

/// [sql] without comments, whitespace collapsed to one space, lower case.
String _code(String sql) => sql
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

/// The raw `create or replace function public.<name>( ... $$;` statement.
String _function(String sql, String name) {
  final match = RegExp(
    'create or replace function public\\.$name\\(.*?\\\$\\\$;',
    dotAll: true,
  ).firstMatch(sql);
  if (match == null) throw StateError('no function $name found');
  return match.group(0)!;
}

void main() {
  late final String schema;
  late final String migration;

  setUpAll(() {
    schema = _read(_schemaPath);
    migration = _read(_migrationPath);
  });

  test('the migration declares exactly search_products', () {
    expect(parseDeclarations(migration), {'function|search_products'});
  });

  test('schema.sql and the migration define it identically', () {
    expect(
      _function(schema, 'search_products'),
      _function(migration, 'search_products'),
    );
  });

  test('the migration is idempotent', () {
    final code = _code(migration);
    expect(code, isNot(contains('create table')));
    expect(code, isNot(contains('drop ')));
    expect(
      RegExp(r'create function ').hasMatch(code),
      isFalse,
      reason: 'the function is created with or replace',
    );
  });

  test('it is a stable SECURITY INVOKER function with an empty search_path', () {
    for (final sql in [schema, migration]) {
      final fn = _code(_function(sql, 'search_products'));
      expect(fn, contains('returns setof public.products'));
      expect(fn, contains("stable set search_path = ''"));
      expect(fn, isNot(contains('security definer')));
    }
  });

  test('it hides archived products and matches every word in name and brand '
      'without LIKE', () {
    for (final sql in [schema, migration]) {
      final fn = _code(_function(sql, 'search_products'));
      expect(fn, contains('left join public.brands as b on b.id = p.brand_id'));
      expect(fn, contains('where not p.is_archived'));
      expect(
        fn,
        contains(
          "regexp_split_to_table(lower(btrim(coalesce(p_query, ''))), '\\s+')",
        ),
      );
      expect(
        fn,
        contains(
          "strpos(lower(p.name_he || ' ' || coalesce(b.name_he, '')), w.word) "
          '= 0',
        ),
      );
      expect(fn, isNot(contains(' like ')));
      expect(fn, isNot(contains('ilike')));
    }
  });

  test('both client roles may call it', () {
    for (final sql in [schema, migration]) {
      expect(
        _code(sql),
        contains(
          'grant execute on function public.search_products(text) '
          'to anon, authenticated;',
        ),
      );
    }
  });
}
