import 'package:app/core/prefs_keys.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/services/theme_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../test_fixtures/e2e_fixtures.dart';

void main() {
  group('status matrix', () {
    for (final persona in E2ePersona.values) {
      test('${persona.name}: UserProfile.statusFor matches every declared '
          'expectation', () {
        for (final p in E2eProducts.all) {
          expect(
            persona.profile.statusFor(p.toProduct()),
            persona.expectedStatus(p).appStatus,
            reason: p.key,
          );
        }
      });
    }

    test('peanutMilk verdicts match the #428 AC table', () {
      final s = E2ePersona.peanutMilk.expectedStatus;
      expect(s(E2eProducts.noAllergens), FixtureStatus.safe);
      expect(s(E2eProducts.mayContainMilk), FixtureStatus.caution);
      expect(s(E2eProducts.containsPeanut), FixtureStatus.avoid);
      expect(s(E2eProducts.containsPeanutMayContainMilk), FixtureStatus.avoid);
      expect(s(E2eProducts.unselectedOnly), FixtureStatus.safe);
      expect(s(E2eProducts.everyAllergen), FixtureStatus.avoid);
      expect(s(E2eProducts.unverified), FixtureStatus.unchecked);
    });

    test('noAllergens and fresh see checked products as safe and the '
        'unverified one as unchecked (#640)', () {
      for (final p in E2eProducts.all) {
        final expected =
            p.verified ? FixtureStatus.safe : FixtureStatus.unchecked;
        expect(E2ePersona.noAllergens.expectedStatus(p), expected,
            reason: p.key);
        expect(E2ePersona.fresh.expectedStatus(p), expected, reason: p.key);
      }
    });

    test('only checked fixtures are declared safe (#640)', () {
      for (final p in E2eProducts.all) {
        if (p.expectedWithPeanutMilk == FixtureStatus.safe) {
          expect(p.verified, isTrue, reason: p.key);
        }
        if (p.expectedWithPeanutMilk == FixtureStatus.unchecked) {
          expect(p.verified, isFalse, reason: p.key);
        }
      }
      expect(E2eProducts.all.where((p) => !p.verified).map((p) => p.key),
          ['unverified']);
    });

    test('expectations are refused for an undeclared allergen set', () {
      expect(
        () => expectedStatusFor({E2eAllergens.sesameId}, E2eProducts.noAllergens),
        throwsStateError,
      );
    });
  });

  group('filter levels', () {
    Set<String> listed(E2ePersona p) =>
        E2eProducts.all.where(p.lists).map((x) => x.key).toSet();
    Set<String> withStatus(FixtureStatus s) => E2eProducts.all
        .where((x) => E2ePersona.peanutMilk.expectedStatus(x) == s)
        .map((x) => x.key)
        .toSet();

    test('the matrix has avoid and caution products, so hiding is observable',
        () {
      expect(withStatus(FixtureStatus.avoid), isNotEmpty);
      expect(withStatus(FixtureStatus.caution), isNotEmpty);
    });

    test('default filter (cautionAndAbove) hides exactly the avoid products',
        () {
      expect(E2ePersona.peanutMilk.filterLevel,
          ProductFilterLevel.cautionAndAbove);
      expect(listed(E2ePersona.peanutMilk),
          E2eProducts.all.map((x) => x.key).toSet()
            ..removeAll(withStatus(FixtureStatus.avoid)));
    });

    test('showAll lists everything; safeOnly lists only safe', () {
      expect(listed(E2ePersona.peanutMilkShowAll),
          E2eProducts.all.map((x) => x.key).toSet());
      expect(listed(E2ePersona.safeOnly), withStatus(FixtureStatus.safe));
    });

    test('the search series is listed for every persona', () {
      for (final persona in E2ePersona.values) {
        expect(E2eProducts.searchSeries.every(persona.lists), isTrue,
            reason: persona.name);
      }
    });
  });

  group('prefs presets', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('fresh has never onboarded: no prefs at all', () {
      expect(E2ePersona.fresh.prefs, isEmpty);
      expect(E2ePersona.fresh.profile.hasCompletedOnboarding, isFalse);
    });

    test('peanutMilk writes exactly the keys AppShell reads', () {
      expect(E2ePersona.peanutMilk.prefs, {
        PrefsKeys.selectedAllergenIds: [
          E2eAllergens.peanutsId,
          E2eAllergens.dairyId,
        ],
        PrefsKeys.hasCompletedOnboarding: true,
        PrefsKeys.productFilterLevel: 'caution_and_above',
      });
    });

    test('every filter level round-trips through ProductFilterLevel.fromStorage',
        () {
      for (final persona in E2ePersona.values.where((p) => p.onboarded)) {
        expect(
          ProductFilterLevel.fromStorage(
            persona.prefs[PrefsKeys.productFilterLevel] as String?,
          ),
          persona.filterLevel,
          reason: persona.name,
        );
      }
    });

    test('noAllergens is onboarded with an empty allergen list', () {
      expect(E2ePersona.noAllergens.prefs[PrefsKeys.selectedAllergenIds],
          isEmpty);
      expect(E2ePersona.noAllergens.prefs[PrefsKeys.hasCompletedOnboarding],
          isTrue);
    });

    test('darkMode is read back as ThemeMode.dark by ThemeService', () async {
      SharedPreferences.setMockInitialValues(E2ePersona.darkMode.prefs);
      expect(await ThemeService.load(), ThemeMode.dark);
    });

    test('applyTo replaces whatever was stored before', () async {
      SharedPreferences.setMockInitialValues({
        'search_cache': 'stale',
        PrefsKeys.appearanceMode: 'dark',
      });
      final prefs = await SharedPreferences.getInstance();
      await E2ePersona.peanutMilk.applyTo(prefs);
      expect(prefs.getKeys(), E2ePersona.peanutMilk.prefs.keys.toSet());
      expect(prefs.getStringList(PrefsKeys.selectedAllergenIds),
          [E2eAllergens.peanutsId, E2eAllergens.dairyId]);
    });
  });

  group('model conversion', () {
    test('toProduct resolves brand and allergen names from the manifest', () {
      final p = E2eProducts.containsPeanutMayContainMilk.toProduct();
      expect(p.brandNameHe, E2eBrands.englishName.nameHe);
      expect(p.brandTrustScore, E2eBrands.englishName.trustScore);
      expect(p.containsAllergens.single.allergenNameHe, 'בוטנים');
      expect(p.mayContainAllergens.single.allergenNameHe, 'חלב');
    });

    test('noBrand converts without a brand', () {
      final p = E2eProducts.noBrand.toProduct();
      expect(p.brandId, isNull);
      expect(p.brandNameHe, isNull);
    });

    test('app catalog mirrors the fixture catalog', () {
      expect(E2eAppCatalog.allergens.map((a) => (a.id, a.nameHe)),
          E2eAllergens.all.map((a) => (a.id, a.nameHe)));
    });
  });
}
