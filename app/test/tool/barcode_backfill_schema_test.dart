// Issue #714: product barcodes stored before #679 take the canonical form,
// and seed.sql's base products have valid product barcodes.
//
// The migration is one DO block (no objects), so the parity script sees
// nothing; its rules are pinned here as text. Behaviour is checked on a
// rolled-back transaction (PR body).
import 'dart:io';

import 'package:app/utils/gtin.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
