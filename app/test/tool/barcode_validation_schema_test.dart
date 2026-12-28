// Issue #679: only real product barcodes are stored.
//
// schema.sql and the #679 migration define the same two internal helpers
// (canonical_barcode, is_in_store_barcode; #700 redefines
// is_in_store_barcode, #732 canonical_barcode) and the add and correction
// functions that refuse an invalid barcode (BC001) and an in-store code
// (BC002). The parity script compares only object names, so the function
// bodies, grants and the rules visible in the text are pinned here.
// Behaviour is checked on a rolled-back transaction (PR body).
import 'dart:io';

import 'package:app/utils/gtin.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261225150000_validate_product_barcodes.sql';
const _migrationsDir = '../supabase/migrations';

String _read(String path) => File(path).readAsStringSync();

/// The definition of [name] in the newest migration that defines it: a later
/// migration (e.g. #700's in-store rule) may redefine a #679 function.
String _latestDefinition(String name) {
  final files = Directory(_migrationsDir)
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.sql'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final defines = RegExp('create or replace function public\\.$name\\(');
  final latest = files.lastWhere(
    (f) => defines.hasMatch(f.readAsStringSync()),
  );
  return _function(latest.readAsStringSync(), name);
}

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

const _helpers = {'canonical_barcode', 'is_in_store_barcode'};
const _functions = {
  ..._helpers,
  'add_product_with_allergens',
  'propose_product_correction',
};

void main() {
  late final String schema;
  late final String migration;

  setUpAll(() {
    schema = _read(_schemaPath);
    migration = _read(_migrationPath);
  });

  test('the migration declares exactly the four functions', () {
    expect(parseDeclarations(migration), {
      for (final name in _functions) 'function|$name',
    });
  });

  test('schema.sql defines each function as the newest migration that '
      'defines it', () {
    for (final name in _functions) {
      expect(_function(schema, name), _latestDefinition(name), reason: name);
    }
  });

  test('the migration is idempotent', () {
    final code = _code(migration);
    expect(code, isNot(contains('create table')));
    expect(
      RegExp(r'create function ').hasMatch(code),
      isFalse,
      reason: 'every function is created with or replace',
    );
    expect(code, isNot(contains('drop ')));
  });

  test('the helpers are internal, immutable and pin an empty search_path', () {
    for (final sql in [schema, migration]) {
      for (final name in _helpers) {
        final fn = _code(_function(sql, name));
        expect(fn, contains("immutable set search_path = ''"), reason: name);
        expect(fn, isNot(contains('security definer')), reason: name);
      }
      final code = _code(sql);
      for (final name in _helpers) {
        expect(
          code,
          contains(
            'revoke execute on function public.$name(text) '
            'from public, anon, authenticated;',
          ),
          reason: name,
        );
        expect(
          code,
          isNot(contains('grant execute on function public.$name(')),
          reason: name,
        );
      }
    }
  });

  test('canonical_barcode is the app rule', () {
    final fn = _code(_function(migration, 'canonical_barcode'));
    expect(fn, contains('if v_len not in (8, 12, 13, 14) then return null;'));
    expect(fn, contains("return '0' || v_code;"));
    expect(
      fn,
      contains(
        "if v_len = 14 and left(v_code, 1) = '0' then "
        'return substr(v_code, 2);',
      ),
    );
    expect(fn, contains('case when i % 2 = 1 then 3 else 1 end'));
  });

  test('is_in_store_barcode covers the 2, 02 and 04 prefixes', () {
    expect(
      _code(_function(migration, 'is_in_store_barcode')),
      contains(
        "length(p_canonical) = 13 and (left(p_canonical, 1) = '2' "
        "or left(p_canonical, 2) in ('02', '04'))",
      ),
    );
  });

  test('add_product_with_allergens refuses before writing and stores the '
      'canonical barcode', () {
    final fn = _code(_function(migration, 'add_product_with_allergens'));
    final insert = fn.indexOf('insert into public.products');
    final invalid = fn.indexOf("errcode = 'bc001'");
    final inStore = fn.indexOf("errcode = 'bc002'");
    expect(invalid, isNonNegative);
    expect(inStore, isNonNegative);
    expect(invalid, lessThan(insert));
    expect(inStore, lessThan(insert));
    expect(fn, contains('p_name_he, v_barcode, p_brand_id'));
    expect(fn, contains("'barcode', v_barcode,"));
    expect(fn, isNot(contains('p_name_he, p_barcode')));
    expect(fn, isNot(contains("'barcode', p_barcode")));
    // The #623 session guard is kept.
    expect(fn, contains('if caller_id is null then'));
  });

  test('propose_product_correction refuses before comparing and stores the '
      'canonical barcode', () {
    final fn = _code(_function(migration, 'propose_product_correction'));
    final compare = fn.indexOf(
      "select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) "
      'into v_changes',
    );
    final invalid = fn.indexOf("errcode = 'bc001'");
    final inStore = fn.indexOf("errcode = 'bc002'");
    expect(compare, isNonNegative);
    expect(invalid, isNonNegative);
    expect(inStore, isNonNegative);
    expect(invalid, lessThan(compare));
    expect(inStore, lessThan(compare));
    expect(
      fn,
      contains(
        "p_changes := jsonb_set(p_changes, '{barcode}', to_jsonb(v_barcode));",
      ),
    );
    // The #646 removal refusal is kept.
    expect(
      fn,
      contains("'a correction cannot remove the barcode or the label photo'"),
    );
  });

  test('the server codes are the ones the app maps', () {
    final code = _code(migration);
    for (final problem in BarcodeProblem.values) {
      expect(
        code,
        contains("errcode = '${problem.serverCode.toLowerCase()}'"),
        reason: problem.name,
      );
    }
  });
}
