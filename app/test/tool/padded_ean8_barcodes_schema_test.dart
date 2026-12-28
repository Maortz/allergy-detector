// Issue #732: a zero-padded EAN-8 is canonicalised to its 8 digits.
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
    '../supabase/migrations/20261228100000_canonical_padded_ean8_barcodes.sql';
const _name = 'canonical_barcode';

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

  test('the migration declares only canonical_barcode', () {
    expect(parseDeclarations(migration), {'function|$_name'});
  });

  test('schema.sql defines canonical_barcode as the migration does', () {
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
      expect(fn, contains("language plpgsql immutable set search_path = ''"));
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

  test('canonical_barcode folds a 13-digit form that starts with 00000 to 8 '
      'digits', () {
    final fn = _code(_function(migration, _name));
    expect(fn, contains('if v_len not in (8, 12, 13, 14) then return null;'));
    expect(fn, contains('case when i % 2 = 1 then 3 else 1 end'));
    expect(fn, contains("if v_len = 12 then v_code := '0' || v_code;"));
    expect(
      fn,
      contains("elsif v_len = 14 and left(v_code, 1) = '0' then "
          'v_code := substr(v_code, 2); end if;'),
    );
    expect(
      fn,
      contains("if length(v_code) = 13 and left(v_code, 5) = '00000' then "
          'return substr(v_code, 6); end if; return v_code;'),
    );
  });

  test('the app rule agrees on the issue codes', () {
    // The same codes are asserted against the SQL function on the scratch
    // stack (PR body).
    const expected = {
      '0000020000004': '20000004',
      '00000020000004': '20000004',
      '0000072900000': '72900000',
      '0000100000009': '0000100000009',
      '042100005264': '0042100005264',
      '09520428000037': '9520428000037',
    };
    for (final MapEntry(key: code, value: canonical) in expected.entries) {
      expect(Gtin.canonical(code), canonical, reason: code);
    }
    expect(Gtin.problemForAdding('0000020000004'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('00000020000004'), BarcodeProblem.inStore);
    expect(Gtin.problemForAdding('0000072900000'), isNull);
  });
}
