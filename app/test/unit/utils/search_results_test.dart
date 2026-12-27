import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/utils/search_results.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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

  group('SearchResultsView (#706)', () {
    const profile = UserProfile(selectedAllergenIds: {'a2'}); // default level

    test('default level hides avoid and counts it', () {
      final view = SearchResultsView.of(profile, [safe, avoid, caution]);
      expect(view.shown, [safe, caution]);
      expect(view.hiddenCount, 1);
    });

    test('showHidden shows every loaded row in order, count unchanged', () {
      final view =
          SearchResultsView.of(profile, [safe, avoid, caution], showHidden: true);
      expect(view.shown, [safe, avoid, caution]);
      expect(view.hiddenCount, 1);
    });

    test('showAll hides nothing', () {
      const all = UserProfile(
        selectedAllergenIds: {'a2'},
        productFilterLevel: ProductFilterLevel.showAll,
      );
      expect(SearchResultsView.of(all, [avoid]).hiddenCount, 0);
    });
  });

  group('hidden results copy (#706)', () {
    test('singular and plural', () {
      expect(hiddenResultsNotice(1), 'מוצר אחד מוסתר לפי רמת סינון המוצרים');
      expect(
          hiddenResultsNotice(20), '20 מוצרים מוסתרים לפי רמת סינון המוצרים');
      expect(shownHiddenResultsNotice(1),
          'מוצג גם מוצר אחד שרמת סינון המוצרים מסתירה');
      expect(shownHiddenResultsNotice(3),
          'מוצגים גם 3 מוצרים שרמת סינון המוצרים מסתירה');
    });
  });
}
