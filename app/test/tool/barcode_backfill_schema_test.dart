// Issue #714: product barcodes stored before #679 take the canonical form,
// and seed.sql's base products have valid product barcodes.
//
// The migration is one DO block (no objects), so the parity script sees
// nothing; its rules are pinned here as text. Behaviour is checked on a
// rolled-back transaction (PR body).
import 'dart:io';

import 'package:app/utils/gtin.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _seedPath = '../supabase/seed.sql';
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261228000000_backfill_canonical_barcodes.sql';

/// The seed products' new barcodes (#714): valid EAN-13, prefix 729.
const _newSeedBarcodes = {
  'c0000000-0000-0000-0000-000000000001': '7290000000015',
  'c0000000-0000-0000-0000-000000000002': '7290000000022',
  'c0000000-0000-0000-0000-000000000003': '7290000000039',
};

String _read(String path) => File(path).readAsStringSync();

/// [sql] without comments, whitespace collapsed to one space, lower case.
String _code(String sql) => sql
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

/// Product id -> barcode for every `products` row in seed.sql.
Map<String, String> _seedBarcodes() => {
  for (final m in RegExp(
    r"\('(c0000000-0000-0000-0000-\d{12})', '[^']+', '(\d+)'",
  ).allMatches(_read(_seedPath)))
    m.group(1)!: m.group(2)!,
};

void main() {
  group('seed.sql (#714)', () {
    test('the base products have the new barcodes', () {
      expect(_seedBarcodes(), _newSeedBarcodes);
    });

    test('every seed barcode is a canonical product barcode the add flow '
        'accepts', () {
      for (final barcode in _seedBarcodes().values) {
        expect(Gtin.canonical(barcode), barcode, reason: barcode);
        expect(Gtin.problemForAdding(barcode), isNull, reason: barcode);
      }
    });
  });

  group('backfill migration (#714)', () {
    late final String migration;
    late final String code;

    setUpAll(() {
      migration = _read(_migrationPath);
      code = _code(migration);
    });

    test('declares no objects and only updates rows', () {
      expect(parseDeclarations(migration), isEmpty);
      for (final word in [
        'create ', 'drop ', 'delete ', 'truncate ', 'grant ', 'revoke ',
        'execute', 'storage',
      ]) {
        expect(code, isNot(contains(word)), reason: word);
      }
      expect(code.trim(), startsWith(r'do $$'));
      expect(migration.codeUnits.every((u) => u < 0x80), isTrue,
          reason: 'ASCII only, for the migration-replay lexer');
    });

    test('locks products so no row changes between check and update', () {
      expect(code,
          contains('lock table public.products in share row exclusive mode;'));
    });

    test('moves only the old seed rows, and only to a free barcode', () {
      const old = {
        'c0000000-0000-0000-0000-000000000001': '72900001',
        'c0000000-0000-0000-0000-000000000002': '72900002',
        'c0000000-0000-0000-0000-000000000003': '72900003',
      };
      for (final MapEntry(key: id, value: barcode) in _newSeedBarcodes.entries) {
        expect(code, contains("('$id'::uuid, '${old[id]}', '$barcode')"));
      }
      expect(code, contains('p.barcode = s.old_barcode'));
      expect(
        code,
        contains('not exists (select 1 from public.products o '
            'where o.barcode = s.new_barcode)'),
      );
    });

    test('a blank barcode becomes null', () {
      expect(
        code,
        contains("update public.products set barcode = null "
            "where barcode is not null and btrim(barcode) = '';"),
      );
    });

    test('rewrites to canonical_barcode only when no other product shares '
        'the canonical form', () {
      expect(code, contains('public.canonical_barcode(barcode) as canonical'));
      expect(
        code,
        contains('case when canonical is null then 1 '
            'else count(*) over (partition by canonical) end as same'),
      );
      expect(code, contains('set barcode = k.canonical'));
      expect(
        code,
        contains('and k.canonical is not null and k.canonical <> k.barcode '
            'and k.same = 1;'),
      );
    });

    test('reports invalid, in-store and shared barcodes, deleting nothing', () {
      expect(code, contains("'not a valid product barcode'"));
      expect(code, contains('public.is_in_store_barcode(k.canonical)'));
      expect(code, contains("'an in-store code'"));
      expect(code, contains("'the same product barcode as product(s) '"));
      expect(code, contains('raise warning'));
      expect(code, contains('raise notice'));
    });

    test('schema.sql points products.barcode at the migration', () {
      expect(
        _read(_schemaPath),
        contains('20261228000000_backfill_canonical_barcodes.sql (issue #714)'),
      );
    });
  });
}
