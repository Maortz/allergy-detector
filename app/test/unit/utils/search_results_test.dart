import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/utils/search_results.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('searchResultsSubtitle', () {
    test('embeds the query in the spec copy', () {
      expect(
        searchResultsSubtitle('במבה'),
        'מציג תוצאות עבור "במבה" בהתאם לפרופיל האלרגיות שלך',
      );
    });
  });

  // Moved from search_test.dart (#92): the profile filter level and the card
  // verdict share statusFor semantics. Since #471 the level is the only filter.
  group('productsVisibleTo', () {
    final caution = Product(
      id: 'p2',
      nameHe: 'עוגיות',
      allergens: [
        ProductAllergen(
            allergenId: 'a2', allergenNameHe: 'אגוזים', severity: 'may_contain'),
      ],
      verified: true,
    );
    final avoid = Product(
      id: 'p3',
      nameHe: 'חטיף בוטנים',
      allergens: [
        ProductAllergen(
            allergenId: 'a2', allergenNameHe: 'אגוזים', severity: 'contains'),
      ],
      verified: true,
    );
    final safe = Product(id: 'p1', nameHe: 'מים', verified: true);
    final unchecked = Product(id: 'p4', nameHe: 'חלווה');

    test('cautionAndAbove keeps caution, hides avoid, keeps order', () {
      const profile = UserProfile(
        selectedAllergenIds: {'a2'},
        productFilterLevel: ProductFilterLevel.cautionAndAbove,
      );
      expect(profile.statusFor(caution), AllergenStatus.caution);
      expect(productsVisibleTo(profile, [safe, avoid, caution]), [safe, caution]);
    });

    test('safeOnly hides caution and avoid', () {
      const profile = UserProfile(
        selectedAllergenIds: {'a2'},
        productFilterLevel: ProductFilterLevel.safeOnly,
      );
      expect(productsVisibleTo(profile, [safe, avoid, caution]), [safe]);
    });

    test('non-matching product stays visible at safeOnly', () {
      const profile = UserProfile(
        selectedAllergenIds: {'a99'},
        productFilterLevel: ProductFilterLevel.safeOnly,
      );
      expect(productsVisibleTo(profile, [caution]), [caution]);
    });

    test('showAll returns the same list instance', () {
      const profile = UserProfile(
        selectedAllergenIds: {'a2'},
        productFilterLevel: ProductFilterLevel.showAll,
      );
      final all = [safe, avoid, caution];
      expect(identical(productsVisibleTo(profile, all), all), isTrue);
    });

    test('safeOnly hides an unchecked product; cautionAndAbove shows it (#640)',
        () {
      const safeOnly = UserProfile(
        selectedAllergenIds: {'a2'},
        productFilterLevel: ProductFilterLevel.safeOnly,
      );
      const cautionAndAbove = UserProfile(
        selectedAllergenIds: {'a2'},
        productFilterLevel: ProductFilterLevel.cautionAndAbove,
      );
      expect(safeOnly.statusFor(unchecked), AllergenStatus.unchecked);
      expect(productsVisibleTo(safeOnly, [safe, unchecked]), [safe]);
      expect(productsVisibleTo(cautionAndAbove, [safe, unchecked]),
          [safe, unchecked]);
    });
  });
}
