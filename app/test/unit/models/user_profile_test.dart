import 'package:flutter_test/flutter_test.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';

void main() {
  group('UserProfile', () {
    test('default values are empty', () {
      const profile = UserProfile();
      expect(profile.selectedAllergenIds, isEmpty);
      expect(profile.hasCompletedOnboarding, false);
    });

    test('constructor accepts parameters', () {
      final profile = UserProfile(
        selectedAllergenIds: {'1', '2'},
        hasCompletedOnboarding: true,
      );
      expect(profile.selectedAllergenIds, {'1', '2'});
      expect(profile.hasCompletedOnboarding, true);
    });

    test('isAllergenSelected returns correct value', () {
      const profile = UserProfile(selectedAllergenIds: {'1', '2'});
      expect(profile.isAllergenSelected('1'), true);
      expect(profile.isAllergenSelected('3'), false);
    });

    test('toggleAllergen adds new allergen', () {
      const profile = UserProfile(selectedAllergenIds: {'1'});
      const allergen = Allergen(id: '2', nameHe: 'חלב');
      final updated = profile.toggleAllergen(allergen);
      expect(updated.selectedAllergenIds, {'1', '2'});
    });

    test('toggleAllergen removes existing allergen', () {
      const profile = UserProfile(selectedAllergenIds: {'1', '2'});
      const allergen = Allergen(id: '1', nameHe: 'גלוטן');
      final updated = profile.toggleAllergen(allergen);
      expect(updated.selectedAllergenIds, {'2'});
    });

    test('toggleAllergen returns new instance', () {
      const profile = UserProfile(selectedAllergenIds: {'1'});
      const allergen = Allergen(id: '2', nameHe: 'חלב');
      final updated = profile.toggleAllergen(allergen);
      expect(identical(profile, updated), false);
    });

    test('copyWith creates new instance', () {
      const profile = UserProfile(selectedAllergenIds: {'1'}, hasCompletedOnboarding: false);
      final updated = profile.copyWith(hasCompletedOnboarding: true);
      expect(updated.hasCompletedOnboarding, true);
      expect(updated.selectedAllergenIds, {'1'});
    });

    test('copyWith preserves unchanged values', () {
      const profile = UserProfile(selectedAllergenIds: {'1', '2'}, hasCompletedOnboarding: true);
      final updated = profile.copyWith(selectedAllergenIds: {'3'});
      expect(updated.selectedAllergenIds, {'3'});
      expect(updated.hasCompletedOnboarding, true);
    });

    test('copyWith returns new instance', () {
      const profile = UserProfile();
      final updated = profile.copyWith(hasCompletedOnboarding: true);
      expect(identical(profile, updated), false);
    });

    group('copyWith email (#705)', () {
      const withEmail = UserProfile(
        selectedAllergenIds: {'1'},
        hasCompletedOnboarding: true,
        displayName: 'דנה',
        email: 'dana@example.com',
        avatarData: 'abc',
        productFilterLevel: ProductFilterLevel.safeOnly,
        isAdmin: true,
      );

      test('copyWith(email: () => null) clears the email', () {
        expect(withEmail.copyWith(email: () => null).email, isNull);
      });

      test('copyWith without email keeps it', () {
        expect(withEmail.copyWith(hasCompletedOnboarding: false).email,
            'dana@example.com');
        expect(withEmail.copyWith(selectedAllergenIds: {'2'}).email,
            'dana@example.com');
      });

      test('email: null keeps it (no wrapper means not passed)', () {
        expect(withEmail.copyWith(email: null).email, 'dana@example.com');
      });

      test('copyWith(email: () => value) replaces it', () {
        expect(withEmail.copyWith(email: () => 'noa@example.com').email,
            'noa@example.com');
      });

      test('copyWith(email: () => null) keeps every other field', () {
        final cleared = withEmail.copyWith(email: () => null);
        expect(cleared.selectedAllergenIds, {'1'});
        expect(cleared.hasCompletedOnboarding, isTrue);
        expect(cleared.displayName, 'דנה');
        expect(cleared.avatarData, 'abc');
        expect(cleared.productFilterLevel, ProductFilterLevel.safeOnly);
        expect(cleared.isAdmin, isTrue);
      });

      test('displayName and avatarData still treat null as keep', () {
        final kept = withEmail.copyWith(displayName: null, avatarData: null);
        expect(kept.displayName, 'דנה');
        expect(kept.avatarData, 'abc');
      });
    });

    group('displayInitial (home-dashboard §7.6)', () {
      test('first letter of the display name', () {
        expect(const UserProfile(displayName: 'דניאל').displayInitial, 'ד');
      });
      test('ignores surrounding whitespace', () {
        expect(const UserProfile(displayName: '  דניאל ').displayInitial, 'ד');
      });
      test('null when the name is null, empty or blank', () {
        expect(const UserProfile().displayInitial, isNull);
        expect(const UserProfile(displayName: '').displayInitial, isNull);
        expect(const UserProfile(displayName: '   ').displayInitial, isNull);
      });
    });
  });

  group('verdictFor and removed products (#656)', () {
    const profile = UserProfile(selectedAllergenIds: {'peanut', 'milk'});

    Product removed(List<ProductAllergen> allergens) => Product(
          id: 'p1',
          nameHe: 'מוצר',
          verified: true,
          isArchived: true,
          allergens: allergens,
        );

    test('a removed product with no match is unchecked, never safe', () {
      expect(
        profile.verdictFor(removed(const [])).status,
        AllergenStatus.unchecked,
      );
    });

    test('a removed product still warns: contains is avoid', () {
      expect(
        profile
            .verdictFor(removed([
              ProductAllergen(
                allergenId: 'peanut',
                allergenNameHe: 'בוטנים',
                severity: 'contains',
              ),
            ]))
            .status,
        AllergenStatus.avoid,
      );
    });

    test('a removed product still warns: may_contain is caution', () {
      expect(
        profile
            .verdictFor(removed([
              ProductAllergen(
                allergenId: 'milk',
                allergenNameHe: 'חלב',
                severity: 'may_contain',
              ),
            ]))
            .status,
        AllergenStatus.caution,
      );
    });
  });

  group('ProductFilterLevel.allows', () {
    test('showAll admits every status (hides nothing)', () {
      const level = ProductFilterLevel.showAll;
      expect(level.allows(AllergenStatus.safe), true);
      expect(level.allows(AllergenStatus.caution), true);
      expect(level.allows(AllergenStatus.avoid), true);
      expect(level.allows(AllergenStatus.unchecked), true);
    });

    test('cautionAndAbove admits safe + caution; rejects avoid', () {
      const level = ProductFilterLevel.cautionAndAbove;
      expect(level.allows(AllergenStatus.safe), true);
      expect(level.allows(AllergenStatus.caution), true);
      expect(level.allows(AllergenStatus.avoid), false);
      expect(level.allows(AllergenStatus.unchecked), true);
    });

    test('safeOnly admits only safe (hides unchecked, #640)', () {
      const level = ProductFilterLevel.safeOnly;
      expect(level.allows(AllergenStatus.safe), true);
      expect(level.allows(AllergenStatus.caution), false);
      expect(level.allows(AllergenStatus.avoid), false);
      expect(level.allows(AllergenStatus.unchecked), false);
    });
  });
}
