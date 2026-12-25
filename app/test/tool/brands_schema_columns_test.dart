import 'dart:io';

import 'package:app/models/brand.dart';
import 'package:flutter_test/flutter_test.dart';

/// Column names of `create table <table> ( ... );` in [sql]: the first word
/// of each non-blank, non-comment line of the body.
Set<String> _createTableColumns(String sql, String table) {
  final body = RegExp('create table $table \\((.*?)\\n\\);', dotAll: true)
      .firstMatch(sql)
      ?.group(1);
  if (body == null) throw StateError('no `create table $table` found');
  return {
    for (final line in body.split('\n').map((l) => l.trim()))
      if (line.isNotEmpty && !line.startsWith('--'))
        RegExp(r'^\w+').firstMatch(line)!.group(0)!,
  };
}

/// Columns added to [table] by idempotent `add column if not exists`.
Set<String> _addedColumns(String sql, String table) => {
      for (final m in RegExp(
        'alter table (?:public\\.)?$table\\s+add column if not exists\\s+(\\w+)',
        caseSensitive: false,
      ).allMatches(sql))
        m.group(1)!,
    };

late final Set<String> schemaBrandColumns;

void main() {
  setUpAll(() {
    schemaBrandColumns = _createTableColumns(
      File('../supabase/schema.sql').readAsStringSync(),
      'brands',
    );
  });

  test('schema.sql brands declares the admin-trusted-brands §6.1 columns', () {
    expect(
      schemaBrandColumns,
      containsAll(<String>[
        'id', 'name_he', 'logo_url', 'is_verified', 'last_updated', 'notes',
      ]),
    );
  });

  test('migrations/ add every brands column schema.sql declares', () {
    final files = Directory('../supabase/migrations')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.sql'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final migrated = <String>{};
    for (final f in files) {
      final sql = f.readAsStringSync();
      if (sql.contains('create table brands (')) {
        migrated.addAll(_createTableColumns(sql, 'brands'));
      }
      migrated.addAll(_addedColumns(sql, 'brands'));
    }
    expect(migrated, containsAll(schemaBrandColumns));
  });

  test('Brand.toJson writes only columns brands has', () {
    const brand = Brand(
        id: 'b1', name: 'n', logoUrl: 'u', isVerified: true, notes: 'x');
    expect(brand.toJson().keys, everyElement(isIn(schemaBrandColumns)));
    // The DB stamps this one (default + brands_set_last_updated trigger).
    expect(brand.toJson().keys, isNot(contains('last_updated')));
  });

  test('schema.sql and the #503 migration both let the DB own last_updated',
      () {
    RegExp trigger(String events) => RegExp(
          'create trigger brands_set_last_updated\\s+before $events on brands'
          r'\s+for each row execute function public\.set_brands_last_updated\(\)',
        );
    // #503 stamped updates only; #505 (PR #622 review) stamps inserts too, so
    // the final schema and the later migration fire on both.
    final paths = {
      '../supabase/schema.sql': trigger('insert or update'),
      '../supabase/migrations/20261218000000_add_brands_admin_columns.sql':
          trigger('update'),
      '../supabase/migrations/20261223210000_add_brands_contributor_insert.sql':
          trigger('insert or update'),
    };
    for (final MapEntry(key: path, value: pattern) in paths.entries) {
      expect(File(path).readAsStringSync(), contains(pattern), reason: path);
    }
    for (final path in [
      '../supabase/schema.sql',
      '../supabase/migrations/20261218000000_add_brands_admin_columns.sql',
    ]) {
      expect(File(path).readAsStringSync(),
          contains('new.last_updated = now();'),
          reason: path);
    }
  });

  test('schema.sql and the #503 migration carry the same public-read note on '
      'notes', () {
    const note = '-- is_verified and notes are publicly readable (anon) via '
        'brands_public_read; do not store private data in notes.';
    expect(File('../supabase/schema.sql').readAsStringSync(), contains(note));
    expect(
      File('../supabase/migrations/20261218000000_add_brands_admin_columns.sql')
          .readAsStringSync(),
      contains(note),
    );
  });
}
