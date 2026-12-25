import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261224000000_add_brands_name_he_unique_index.sql';

/// [sql] without `--` line comments, whitespace collapsed to single spaces.
String _normalized(String sql) => sql
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ');

/// Maintainer decision on PR #622 (option A, #505): one brand per
/// `lower(btrim(name_he))`, nothing else folded.
void main() {
  late String schema;
  late String migration;

  setUpAll(() {
    schema = _normalized(File(_schemaPath).readAsStringSync());
    migration = _normalized(File(_migrationPath).readAsStringSync());
  });

  test('schema.sql has the unique index on lower(btrim(name_he))', () {
    expect(
      schema,
      contains('create unique index brands_name_he_unique_idx '
          'on brands (lower(btrim(name_he)));'),
    );
  });

  test('the migration creates the same index, idempotently', () {
    expect(
      migration,
      contains('create unique index if not exists brands_name_he_unique_idx '
          'on public.brands (lower(btrim(name_he)));'),
    );
  });

  test('the migration stops with a list of duplicates before the index, and '
      'never merges or deletes rows', () {
    final guard = migration.indexOf('raise exception');
    final index = migration.indexOf('create unique index');
    expect(guard, isNonNegative);
    expect(guard, lessThan(index),
        reason: 'the duplicate check runs before the index is created');
    expect(migration, contains('group by lower(btrim(name_he))'));
    expect(migration, contains('having count(*) > 1'));
    expect(migration, contains('string_agg(id::text'),
        reason: 'the error lists the ids of each duplicate group');
    expect(migration, isNot(contains('delete from')));
    expect(migration, isNot(contains('update ')));
  });

  test('normalisation is btrim + lower only', () {
    final expressions = {
      for (final m in RegExp(r'lower\((.*?)\)\)').allMatches(migration))
        m.group(0)!,
    };
    expect(expressions, everyElement(contains('btrim(name_he)')));
    expect(migration, isNot(contains('regexp_replace')));
    expect(migration, isNot(contains('translate(')));
    expect(migration, isNot(contains('unaccent')));
  });
}
