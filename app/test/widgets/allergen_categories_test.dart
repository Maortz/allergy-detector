import 'package:app/models/allergen.dart';
import 'package:app/widgets/allergen_categories.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/fixtures/e2e_fixture_data.dart';

void main() {
  final catalog = [
    for (final a in E2eAllergens.all)
      Allergen(id: a.id, nameHe: a.nameHe, nameEn: a.nameEn),
  ];

  test('every catalog allergen lands in its wizard group (#644)', () {
    expect(
      {for (final a in catalog) a.nameHe: categoryFor(a)},
      {
        'ביצים': AllergenCategory.dairyEggs,
        'חלב': AllergenCategory.dairyEggs,
        'בוטנים': AllergenCategory.glutenLegumes,
        'גלוטן': AllergenCategory.glutenLegumes,
        'סויה': AllergenCategory.glutenLegumes,
        'תורמוס': AllergenCategory.glutenLegumes,
        'אגוזים': AllergenCategory.nutsSeeds,
        'שומשום': AllergenCategory.nutsSeeds,
        'דגים': AllergenCategory.other,
        'סרטנאים': AllergenCategory.other,
        'רכיכות': AllergenCategory.other,
        'חרדל': AllergenCategory.other,
        'סלרי': AllergenCategory.other,
        'סולפיטים': AllergenCategory.other,
      },
    );
  });

  test('grouping keeps all 14', () {
    final groups = groupAllergensByCategory(catalog);
    expect(groups.values.fold<int>(0, (n, g) => n + g.length), 14);
  });
}
