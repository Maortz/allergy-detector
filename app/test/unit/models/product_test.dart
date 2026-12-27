import 'package:flutter_test/flutter_test.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/models/allergen.dart';

void main() {
  group('Product', () {
    test('has correct properties', () {
      const product = Product(
        id: '1',
        nameHe: 'מוצר בדיקה',
        barcode: '123456789',
        brandNameHe: 'מותג בדיקה',
        isKosher: true,
      );
      expect(product.id, '1');
      expect(product.nameHe, 'מוצר בדיקה');
      expect(product.barcode, '123456789');
      expect(product.brandNameHe, 'מותג בדיקה');
      expect(product.isKosher, true);
    });

    test('fromJson creates instance correctly', () {
      final json = {
        'id': '2',
        'name_he': 'מוצר מJSON',
        'barcode': '987654321',
        'brands': {'name_he': 'מותג'},
        'is_kosher': true,
      };
      final product = Product.fromJson(json);
      expect(product.id, '2');
      expect(product.nameHe, 'מוצר מJSON');
      expect(product.barcode, '987654321');
      expect(product.brandNameHe, 'מותג');
      expect(product.isKosher, true);
    });

    test('fromJson handles missing optional fields', () {
      final json = {'id': '3', 'name_he': 'מוצר בסיסי'};
      final product = Product.fromJson(json);
      expect(product.id, '3');
      expect(product.barcode, isNull);
      expect(product.brandId, isNull);
      expect(product.brandNameHe, isNull);
      expect(product.isKosher, false);
    });

    test('fromJson attaches the allergens and allergenIds the caller passes',
        () {
      final json = {'id': '4', 'name_he': 'מוצר עם אלרגנים', 'is_archived': true};
      final allergens = [
        ProductAllergen(
            allergenId: 'milk', allergenNameHe: 'חלב', severity: 'may_contain'),
      ];
      final product = Product.fromJson(
        json,
        allergens: allergens,
        allergenIds: const ['milk'],
      );
      expect(product.isArchived, isTrue);
      expect(product.mayContainAllergens.single.allergenId, 'milk');
      expect(product.allergenIds, ['milk']);
    });

    test('fromJson defaults to no allergens and null allergenIds', () {
      final product = Product.fromJson({'id': '5', 'name_he': 'מוצר'});
      expect(product.allergens, isEmpty);
      expect(product.allergenIds, isNull);
    });

    test('containsAllergens getter filters by severity', () {
      final product = Product(
        id: '1',
        nameHe: 'Test',
        allergens: [
          ProductAllergen(allergenId: '1', allergenNameHe: 'גלוטן', severity: 'contains'),
          ProductAllergen(allergenId: '2', allergenNameHe: 'חלב', severity: 'may_contain'),
        ],
      );
      expect(product.containsAllergens.length, 1);
      expect(product.containsAllergens.first.allergenId, '1');
    });

    test('mayContainAllergens getter filters by severity', () {
      final product = Product(
        id: '1',
        nameHe: 'Test',
        allergens: [
          ProductAllergen(allergenId: '1', allergenNameHe: 'גלוטן', severity: 'contains'),
          ProductAllergen(allergenId: '2', allergenNameHe: 'חלב', severity: 'may_contain'),
        ],
      );
      expect(product.mayContainAllergens.length, 1);
      expect(product.mayContainAllergens.first.allergenId, '2');
    });

    test('default isKosher is false', () {
      final product = Product(id: '1', nameHe: 'Test');
      expect(product.isKosher, false);
    });

    test('default isArchived is false', () {
      final product = Product(id: '1', nameHe: 'Test');
      expect(product.isArchived, false);
    });

    test('default verified is false (#640)', () {
      expect(const Product(id: '1', nameHe: 'Test').verified, isFalse);
    });

    test('fromJson reads verified (#640)', () {
      expect(
          Product.fromJson({'id': '6', 'name_he': 'x', 'verified': true})
              .verified,
          isTrue);
      expect(
          Product.fromJson({'id': '7', 'name_he': 'x', 'verified': false})
              .verified,
          isFalse);
    });

    test('fromJson treats a missing or null verified as not checked (#640)',
        () {
      expect(Product.fromJson({'id': '8', 'name_he': 'x'}).verified, isFalse);
      expect(
          Product.fromJson({'id': '9', 'name_he': 'x', 'verified': null})
              .verified,
          isFalse);
    });

    test('fromJson reads is_discontinued and merged_into (#656)', () {
      final product = Product.fromJson({
        'id': '1',
        'name_he': 'x',
        'is_discontinued': true,
        'merged_into': '2',
      });
      expect(product.isDiscontinued, isTrue);
      expect(product.mergedIntoId, '2');

      final plain = Product.fromJson({'id': '1', 'name_he': 'x'});
      expect(plain.isDiscontinued, isFalse);
      expect(plain.mergedIntoId, isNull);
    });

    test('an archived row is never verified (#656)', () {
      expect(
        Product.fromJson({
          'id': '1',
          'name_he': 'x',
          'verified': true,
          'is_archived': true,
        }).verified,
        isFalse,
      );
      expect(
        Product.fromJson({'id': '1', 'name_he': 'x', 'verified': true})
            .verified,
        isTrue,
      );
    });

    test('default allergens is empty list', () {
      final product = Product(id: '1', nameHe: 'Test');
      expect(product.allergens, isEmpty);
      expect(product.containsAllergens, isEmpty);
      expect(product.mayContainAllergens, isEmpty);
    });
  });

  group('ProductAllergen', () {
    test('has correct properties', () {
      final productAllergen = ProductAllergen(
        allergenId: '1',
        allergenNameHe: 'גלוטן',
        severity: 'contains',
      );
      expect(productAllergen.allergenId, '1');
      expect(productAllergen.allergenNameHe, 'גלוטן');
      expect(productAllergen.severity, 'contains');
    });

    test('severityLevel parses known wire values', () {
      final contains = ProductAllergen(
          allergenId: '1', allergenNameHe: 'גלוטן', severity: 'contains');
      final mayContain = ProductAllergen(
          allergenId: '2', allergenNameHe: 'חלב', severity: 'may_contain');
      expect(contains.severityLevel, AllergenSeverity.contains);
      expect(mayContain.severityLevel, AllergenSeverity.mayContain);
    });

    test('severityLevel treats unknown severity fail-safe as contains', () {
      for (final raw in const ['trace', 'unknown', 'CONTAINS', '', 'typo']) {
        final pa = ProductAllergen(
            allergenId: '1', allergenNameHe: 'גלוטן', severity: raw);
        expect(pa.severityLevel, AllergenSeverity.contains,
            reason: 'severity "$raw" should resolve fail-safe to contains');
      }
    });
  });

  group('unknown severity safety hole (#105)', () {
    test('product with unknown severity is surfaced via containsAllergens', () {
      final product = Product(
        id: '1',
        nameHe: 'Test',
        allergens: [
          ProductAllergen(
              allergenId: '1', allergenNameHe: 'גלוטן', severity: 'trace'),
        ],
      );
      expect(product.containsAllergens.length, 1);
      expect(product.mayContainAllergens, isEmpty);
    });

    test('statusFor returns avoid for a selected unknown-severity allergen', () {
      final product = Product(
        id: '1',
        nameHe: 'Test',
        allergens: [
          ProductAllergen(
              allergenId: '1', allergenNameHe: 'גלוטן', severity: 'trace'),
        ],
      );
      const profile = UserProfile(selectedAllergenIds: {'1'});
      expect(profile.statusFor(product), AllergenStatus.avoid);
    });
  });
}