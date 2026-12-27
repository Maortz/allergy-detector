// Issue #700: 8-digit store codes (RCN-8) are refused like the 13-digit ones.
//
// The parity script compares only object names, so the function body, grants
// and the rule text are pinned here. Behaviour is checked on a scratch stack
// (PR body).
import 'dart:io';

import 'package:app/utils/gtin.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261227230000_refuse_8_digit_in_store_barcodes.sql';
const _name = 'is_in_store_barcode';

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

  test('the migration declares only is_in_store_barcode', () {
    expect(parseDeclarations(migration), {'function|$_name'});
  });

  test('schema.sql defines is_in_store_barcode as the migration does', () {
    expect(_function(schema, _name), _function(migration, _name));
  });

  test('the migration is idempotent', () {
    final code = _code(migration);
    expect(code, isNot(contains('create table')));
    expect(RegExp(r'create function ').hasMatch(code), isFalse);
    expect(code, isNot(contains('drop ')));
  });

  test('the helper stays internal, immutable and pins an empty search_path',
      () {
    for (final sql in [schema, migration]) {
      final fn = _code(_function(sql, _name));
      expect(fn, contains("language sql immutable set search_path = ''"));
      expect(fn, isNot(contains('security definer')));
      final code = _code(sql);
      expect(
        code,
        contains('revoke execute on function public.$_name(text) '
            'from public, anon, authenticated;'),
      );
      expect(code, isNot(contains('grant execute on function public.$_name(')));
    }
  });

  test('is_in_store_barcode covers the 13-digit and the 8-digit prefixes', () {
    final fn = _code(_function(migration, _name));
    expect(
      fn,
      contains("(length(p_canonical) = 13 and (left(p_canonical, 1) = '2' "
          "or left(p_canonical, 2) in ('02', '04')))"),
    );
    expect(
      fn,
      contains("or (length(p_canonical) = 8 "
          "and left(p_canonical, 1) in ('0', '2'))"),
    );
  });

  test('the app rule agrees on the issue codes', () {
    // The same codes are asserted against the SQL function on the scratch
    // stack (PR body).
    const expected = {
      '20000004': true,
      '01234565': true,
      '72900000': false,
      '0042100005264': false, // UPC-E 04252614, expanded
      '2000000000008': true,
    };
    for (final MapEntry(key: code, value: inStore) in expected.entries) {
      expect(Gtin.isInStore(code), inStore, reason: code);
    }
  });
}
