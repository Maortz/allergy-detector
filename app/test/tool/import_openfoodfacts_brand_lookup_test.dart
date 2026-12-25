import 'package:flutter_test/flutter_test.dart';

import '../../../scripts/import-openfoodfacts.dart';

/// The importer's brand lookup (`getOrCreateBrand`) must match names the way
/// `brands_name_he_unique_idx` does, `lower(btrim(name_he))` (#505), so a case
/// or space variant of a catalog brand reuses the row instead of failing the
/// insert with 23505.
void main() {
  group('brandNameKey', () {
    test('trims spaces and lower-cases', () {
      expect(brandNameKey('  Osem '), 'osem');
      expect(brandNameKey('OSEM'), brandNameKey('osem'));
      expect(brandNameKey('אסם'), 'אסם');
    });

    test('trims spaces only (like btrim) and keeps inner spaces', () {
      expect(brandNameKey('\tOsem'), '\tosem');
      expect(brandNameKey('Os  em'), 'os  em');
    });
  });

  group('brandNameFilter', () {
    test('is a case-insensitive contains match, not an exact eq', () {
      final filter = brandNameFilter('Osem');
      expect(filter, startsWith('name_he=ilike.'));
      expect(Uri.decodeComponent(filter.substring('name_he=ilike.'.length)),
          '*Osem*');
    });

    test('trims the name and escapes LIKE wildcards', () {
      final filter = brandNameFilter(r' 100%_a\b ');
      expect(Uri.decodeComponent(filter.substring('name_he=ilike.'.length)),
          r'*100\%\_a\\b*');
    });

    test('percent-encodes Hebrew so the URL stays valid', () {
      final filter = brandNameFilter('אסם');
      expect(Uri.parse('http://x/brands?$filter').queryParameters['name_he'],
          'ilike.*אסם*');
    });
  });

  group('pickBrandRow', () {
    test('finds a case variant', () {
      final rows = [
        {'id': 'b1', 'name_he': 'Osem'},
      ];
      expect(pickBrandRow(rows, 'osem')?['id'], 'b1');
    });

    test('finds a name stored with padding spaces', () {
      final rows = [
        {'id': 'b1', 'name_he': ' Osem '},
      ];
      expect(pickBrandRow(rows, 'Osem')?['id'], 'b1');
    });

    test('ignores a row that only contains the name', () {
      final rows = [
        {'id': 'b1', 'name_he': 'Osem Plus'},
      ];
      expect(pickBrandRow(rows, 'Osem'), isNull);
    });

    test('no rows, no brand', () {
      expect(pickBrandRow(const [], 'Osem'), isNull);
    });

    test('verified first, then oldest, then lowest id', () {
      final rows = [
        {'id': 'b3', 'name_he': 'Osem', 'created_at': '2026-01-01T00:00:00Z'},
        {'id': 'b2', 'name_he': 'Osem', 'created_at': '2026-01-01T00:00:00Z'},
        {'id': 'b4', 'name_he': 'Osem', 'created_at': '2025-01-01T00:00:00Z'},
      ];
      expect(pickBrandRow(rows, 'Osem')?['id'], 'b4');
      expect(
        pickBrandRow([...rows, {'id': 'b9', 'name_he': 'OSEM', 'is_verified': true}],
            'Osem')?['id'],
        'b9',
      );
      expect(pickBrandRow(rows.take(2).toList(), 'Osem')?['id'], 'b2');
    });
  });
}
