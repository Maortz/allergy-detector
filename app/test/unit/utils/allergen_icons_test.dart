import 'package:app/models/allergen.dart';
import 'package:app/utils/allergen_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../integration_test/support/fixtures/e2e_fixture_data.dart';

void main() {
  final catalog = [
    for (final a in E2eAllergens.all)
      Allergen(id: a.id, nameHe: a.nameHe, nameEn: a.nameEn),
  ];

  // `_components-glossary.md#allergen-chip`, "Allergen icon mapping" (#644).
  const expected = <String, IconData>{
    'בוטנים': Icons.park,
    'אגוזים': Icons.spa,
    'ביצים': Icons.egg,
    'חלב': Icons.water_drop,
    'גלוטן': Icons.grass,
    'סויה': Icons.local_dining,
    'שומשום': Icons.grain,
    'דגים': Icons.set_meal,
    'סרטנאים': Icons.pool,
    'רכיכות': Icons.waves,
    'חרדל': Icons.filter_vintage,
    'סלרי': Icons.yard,
    'תורמוס': Icons.scatter_plot,
    'סולפיטים': Icons.science,
  };

  test('every catalog allergen gets its glossary icon', () {
    for (final a in catalog) {
      expect(allergenIconFor(a), expected[a.nameHe], reason: a.nameHe);
    }
  });

  test('the 14 catalog allergens have 14 different icons', () {
    expect(catalog.map(allergenIconFor).toSet(), hasLength(14));
  });

  test('a UUID id with only the Hebrew name resolves the same icon', () {
    // Product details and the review card only carry the Hebrew name.
    for (final a in catalog) {
      expect(
        allergenIcon(id: a.id, nameHe: a.nameHe),
        allergenIconFor(a),
        reason: a.nameHe,
      );
    }
  });

  test('English name alone resolves the icon', () {
    for (final a in catalog) {
      expect(allergenIcon(nameEn: a.nameEn), allergenIconFor(a),
          reason: a.nameEn);
    }
  });

  test('specific rules win over generic ones', () {
    expect(allergenIcon(nameEn: 'Shellfish'), Icons.pool);
    expect(allergenIcon(id: 'peanut'), Icons.park);
    expect(
      allergenIcon(id: 'a-tree-nuts', nameEn: 'Tree nuts', nameHe: 'אגוזי עץ'),
      Icons.spa,
    );
    // 'Lupine' contains 'pine': lupin must not resolve as pine nut.
    expect(allergenIcon(nameEn: 'Lupine'), Icons.scatter_plot);
    expect(allergenIcon(nameEn: 'Pine nuts', nameHe: 'צנובר'), Icons.eco);
  });

  test('legacy slug ids keep working', () {
    expect(allergenIcon(id: 'milk'), Icons.water_drop);
    expect(allergenIcon(id: 'wheat', nameHe: 'חיטה'), Icons.grass);
    expect(allergenIcon(id: 'soy'), Icons.local_dining);
    expect(allergenIcon(id: 'walnut'), Icons.energy_savings_leaf);
  });

  test('an unknown allergen falls back to label_outline', () {
    expect(
      allergenIcon(id: 'a0000000-0000-0000-0000-000000000099', nameHe: 'פול'),
      Icons.label_outline,
    );
  });
}
