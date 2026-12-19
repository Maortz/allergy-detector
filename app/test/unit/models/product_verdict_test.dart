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
      ]);
      final v = profile.verdictFor(p);
      expect(v.status, AllergenStatus.safe);
      expect(v.matchedAllergenNameHe, isNull);
      expect(v.contextualText, 'בטוח לצריכה');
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
      for (final allergens in [
        <ProductAllergen>[],
        [_a('peanut', 'בוטנים', 'contains')],
        [_a('milk', 'חלב', 'may_contain')],
        [_a('sesame', 'שומשום', 'contains')],
      ]) {
        final p = Product(id: 'p', nameHe: 'x', allergens: allergens);
        expect(profile.statusFor(p), profile.verdictFor(p).status);
      }
    });
  });

  group('ProductVerdict constructors', () {
    test('const safe carries no allergen', () {
      const v = ProductVerdict.safe();
      expect(v.status, AllergenStatus.safe);
      expect(v.matchedAllergenNameHe, isNull);
    });
  });
}
