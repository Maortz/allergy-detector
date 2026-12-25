import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _migrationPath =
    '../supabase/migrations/20261225120000_add_annex2_allergens.sql';
const _seedPath = '../supabase/seed.sql';

/// The 14 groups food labels in Israel must declare (EU 1169/2011, Annex 2),
/// in id order (#644).
const _expected = <(String, String, String)>[
  ('a0000000-0000-0000-0000-000000000001', 'בוטנים', 'Peanuts'),
  ('a0000000-0000-0000-0000-000000000002', 'אגוזים', 'Tree Nuts'),
  ('a0000000-0000-0000-0000-000000000003', 'ביצים', 'Eggs'),
  ('a0000000-0000-0000-0000-000000000004', 'חלב', 'Dairy'),
  ('a0000000-0000-0000-0000-000000000005', 'גלוטן', 'Gluten'),
  ('a0000000-0000-0000-0000-000000000006', 'סויה', 'Soy'),
  ('a0000000-0000-0000-0000-000000000007', 'שומשום', 'Sesame'),
  ('a0000000-0000-0000-0000-000000000008', 'דגים', 'Fish'),
  ('a0000000-0000-0000-0000-000000000009', 'סרטנאים', 'Crustaceans'),
  ('a0000000-0000-0000-0000-000000000010', 'רכיכות', 'Molluscs'),
  ('a0000000-0000-0000-0000-000000000011', 'חרדל', 'Mustard'),
  ('a0000000-0000-0000-0000-000000000012', 'סלרי', 'Celery'),
  ('a0000000-0000-0000-0000-000000000013', 'תורמוס', 'Lupin'),
  ('a0000000-0000-0000-0000-000000000014', 'סולפיטים', 'Sulphites'),
];

final _tuple = RegExp(r"\('(a0000000-0000-0000-0000-\d{12})', '([^']+)', '([^']+)'\)");

String _read(String path) => File(path).readAsStringSync();

List<(String, String, String)> _rows(String sql) => [
      for (final m in _tuple.allMatches(sql))
        (m.group(1)!, m.group(2)!, m.group(3)!),
    ];

/// Strips `--` comments, collapses whitespace and lower-cases.
String _normalise(String sql) => sql
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .toLowerCase();

void main() {
  group('allergen catalog SQL (#644)', () {
    test('the migration inserts exactly the 14 Annex 2 groups', () {
      expect(_rows(_read(_migrationPath)), _expected);
    });

    test('seed.sql lists the same 14 rows', () {
      expect(_rows(_read(_seedPath)), _expected);
    });

    test('ids and Hebrew names are unique', () {
      expect(_expected.map((r) => r.$1).toSet(), hasLength(14));
      expect(_expected.map((r) => r.$2).toSet(), hasLength(14));
    });

    test('the migration is idempotent and never rewrites a row', () {
      final sql = _normalise(_read(_migrationPath));
      expect(
        sql,
        contains('insert into public.allergens (id, name_he, name_en) values'),
      );
      expect(sql, contains('on conflict do nothing'));
      expect(
        sql,
        isNot(matches(RegExp(r'\b(update|delete|drop|truncate|alter)\b'))),
      );
    });

    test('the seed allergen insert skips rows the migration already added', () {
      final seed = _normalise(_read(_seedPath));
      final start = seed.indexOf('insert into allergens');
      expect(start, isNonNegative);
      final end = seed.indexOf(';', start);
      expect(end, greaterThan(start));
      expect(seed.substring(start, end + 1), endsWith('on conflict do nothing;'));
    });

    test('the six missing groups are present by Hebrew name', () {
      expect(
        _rows(_read(_migrationPath)).map((r) => r.$2),
        containsAll(['סרטנאים', 'רכיכות', 'חרדל', 'סלרי', 'תורמוס', 'סולפיטים']),
      );
    });
  });
}
