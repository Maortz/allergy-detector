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
    // BrandService stamps this one itself.
    expect(schemaBrandColumns, contains('last_updated'));
  });
}
