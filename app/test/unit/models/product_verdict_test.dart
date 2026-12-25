import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/models/product_verdict.dart';
import 'package:app/models/user_profile.dart';
import 'package:flutter_test/flutter_test.dart';

ProductAllergen _a(String id, String name, String severity) =>
    ProductAllergen(allergenId: id, allergenNameHe: name, severity: severity);

void main() {
  // active-search-results §6.4, glossary #product-row Variant B, DD-3.
  group('UserProfile.verdictFor', () {
    const profile = UserProfile(selectedAllergenIds: {'peanut', 'milk'});

    test('safe when no selected allergen matches', () {
      final p = Product(id: 'p', nameHe: 'חלווה', allergens: [
        _a('sesame', 'שומשום', 'contains'),
      ], verified: true);
      final v = profile.verdictFor(p);
      expect(v.status, AllergenStatus.safe);
      expect(v.matchedAllergenNameHe, isNull);
      expect(v.contextualText, 'בטוח לצריכה');
    });

    test('unchecked when no selected allergen matches and nobody checked it '
        '(#640)', () {
      final p = Product(id: 'p', nameHe: 'חלווה', allergens: [
        _a('sesame', 'שומשום', 'contains'),
      ]);
      final v = profile.verdictFor(p);
      expect(v.status, AllergenStatus.unchecked);
      expect(v.matchedAllergenNameHe, isNull);
      expect(v.contextualText, 'המידע עוד לא אומת');
      expect(v.contextualText, isNot(contains('בטוח')));
    });

    test('warnings never depend on checking (#640)', () {
      for (final verified in [true, false]) {
        final avoid = Product(id: 'p', nameHe: 'x', allergens: [
          _a('peanut', 'בוטנים', 'contains'),
        ], verified: verified);
        final caution = Product(id: 'p', nameHe: 'x', allergens: [
          _a('milk', 'חלב', 'may_contain'),
        ], verified: verified);
        expect(profile.verdictFor(avoid).status, AllergenStatus.avoid);
        expect(profile.verdictFor(caution).status, AllergenStatus.caution);
      }
    });

    test('with no allergens selected, only a checked product is safe (#640)',
        () {
      const empty = UserProfile();
      expect(empty.statusFor(const Product(id: 'p', nameHe: 'x')),
          AllergenStatus.unchecked);
      expect(
          empty.statusFor(const Product(id: 'p', nameHe: 'x', verified: true)),
          AllergenStatus.safe);
    });

    test('avoid names the contained allergen', () {
      final p = Product(id: 'p', nameHe: 'x', allergens: [
        _a('peanut', 'בוטנים', 'contains'),
      ]);
      final v = profile.verdictFor(p);
      expect(v.status, AllergenStatus.avoid);
      expect(v.contextualText, 'מכיל בוטנים');
    });

    test('caution names the may-contain allergen', () {
      final p = Product(id: 'p', nameHe: 'x', allergens: [
        _a('milk', 'חלב', 'may_contain'),
      ]);
      final v = profile.verdictFor(p);
      expect(v.status, AllergenStatus.caution);
      expect(v.contextualText, 'חשש לחלב');
    });

    test('contains wins over may-contain and names the contained allergen', () {
      final p = Product(id: 'p', nameHe: 'x', allergens: [
        _a('milk', 'חלב', 'may_contain'),
        _a('peanut', 'בוטנים', 'contains'),
      ]);
      expect(profile.verdictFor(p).contextualText, 'מכיל בוטנים');
    });

    test('first matched selected allergen in product order', () {
      final p = Product(id: 'p', nameHe: 'x', allergens: [
        _a('sesame', 'שומשום', 'contains'),
        _a('milk', 'חלב', 'contains'),
        _a('peanut', 'בוטנים', 'contains'),
      ]);
      expect(profile.verdictFor(p).contextualText, 'מכיל חלב');
    });

    test('unknown severity is treated as contains', () {
      final p = Product(id: 'p', nameHe: 'x', allergens: [
        _a('peanut', 'בוטנים', 'trace'),
      ]);
      expect(profile.verdictFor(p).status, AllergenStatus.avoid);
      expect(profile.verdictFor(p).contextualText, 'מכיל בוטנים');
    });

    test('missing allergen name still names the fallback', () {
      final p = Product(id: 'p', nameHe: 'x', allergens: [
        _a('peanut', ProductAllergen.unknownNameHe, 'contains'),
      ]);
      expect(profile.verdictFor(p).contextualText, 'מכיל לא ידוע');
    });

    test('statusFor agrees with verdictFor', () {
      for (final verified in [true, false]) {
        for (final allergens in [
          <ProductAllergen>[],
          [_a('peanut', 'בוטנים', 'contains')],
          [_a('milk', 'חלב', 'may_contain')],
          [_a('sesame', 'שומשום', 'contains')],
        ]) {
          final p = Product(
              id: 'p', nameHe: 'x', allergens: allergens, verified: verified);
          expect(profile.statusFor(p), profile.verdictFor(p).status);
        }
      }
    });
  });

  group('ProductVerdict constructors', () {
    test('const safe carries no allergen', () {
      const v = ProductVerdict.safe();
      expect(v.status, AllergenStatus.safe);
      expect(v.matchedAllergenNameHe, isNull);
    });

    test('const unchecked carries no allergen (#640)', () {
      const v = ProductVerdict.unchecked();
      expect(v.status, AllergenStatus.unchecked);
      expect(v.matchedAllergenNameHe, isNull);
      expect(ProductVerdict.uncheckedLabel, 'לא נבדק');
      expect(ProductVerdict.uncheckedPageNote,
          'המידע עוד לא אומת. בדקו את התווית');
    });
  });
}
