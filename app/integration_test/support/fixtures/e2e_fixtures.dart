// The shared E2E fixture manifest (#428): every product, barcode, persona and
// prefs preset the `test/` and `integration_test/` suites use, so neither
// side needs magic strings.
//
// It lives under `integration_test/` because the web build of `flutter drive`
// roots its file system there and cannot read files outside it (#432, the
// same finding as #491).
//
// Import paths:
// - from `integration_test/<suite>_test.dart`:
//   `import 'support/fixtures/e2e_fixtures.dart';`
// - from `integration_test/support/<dir>/…`:
//   `import '../fixtures/e2e_fixtures.dart';`
// - from `test/…`: the old `test_fixtures/` path still works (a re-export
//   shim), e.g. `import '../test_fixtures/e2e_fixtures.dart';`.
//
// Personas:
// - widget / golden tests: `SharedPreferences.setMockInitialValues(persona.prefs)`
// - on a device: `await persona.applyTo(await SharedPreferences.getInstance())`
//   before `pumpWidget`.
//
// The raw data (ids, barcodes, names) lives in `e2e_fixture_data.dart`, which
// this file re-exports; the seed CLI (`scripts/seed-e2e.dart`) reads that same
// file, so the database and the assertions never drift. This file adds the
// Flutter-side pieces (app models, SharedPreferences) and deliberately does
// not import `flutter_test`, so integration code can use it too.

import 'package:app/core/prefs_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'e2e_fixture_data.dart';

export 'e2e_fixture_data.dart';

/// The verdict declared for [product] when a user selected [allergenIds].
///
/// Only the allergen sets the manifest declares are supported: the empty set
/// (a verified product is safe, an unverified one unchecked, #640) and
/// [E2eAllergens.peanutMilkIds]. Any other set throws a [StateError] instead
/// of guessing.
FixtureStatus expectedStatusFor(
  Set<String> allergenIds,
  FixtureProduct product,
) {
  if (allergenIds.isEmpty) {
    return product.verified ? FixtureStatus.safe : FixtureStatus.unchecked;
  }
  if (allergenIds.length == E2eAllergens.peanutMilkIds.length &&
      allergenIds.containsAll(E2eAllergens.peanutMilkIds)) {
    return product.expectedWithPeanutMilk;
  }
  throw StateError(
    'no declared expectations for allergen set $allergenIds '
    '(declare them in e2e_fixture_data.dart first)',
  );
}

extension FixtureStatusApp on FixtureStatus {
  /// The app's [AllergenStatus] for this verdict.
  AllergenStatus get appStatus => switch (this) {
        FixtureStatus.safe => AllergenStatus.safe,
        FixtureStatus.caution => AllergenStatus.caution,
        FixtureStatus.avoid => AllergenStatus.avoid,
        FixtureStatus.unchecked => AllergenStatus.unchecked,
      };
}

extension FixtureProductApp on FixtureProduct {
  /// This fixture as the app's [Product], with brand and allergen names
  /// resolved from the manifest (as the services' joins would).
  Product toProduct() {
    final brand = E2eBrands.byId(brandId);
    return Product(
      id: id,
      nameHe: nameHe,
      barcode: barcode,
      brandId: brandId,
      brandNameHe: brand?.nameHe,
      brandTrustScore: brand?.trustScore,
      imageUrl: imageUrl,
      ingredients: ingredients,
      isKosher: isKosher,
      allergens: [
        for (final link in allergens)
          ProductAllergen(
            allergenId: link.allergenId,
            allergenNameHe: E2eAllergens.byId(link.allergenId).nameHe,
            severity: link.severity.wire,
          ),
      ],
      verified: verified,
    );
  }
}

/// The base allergen catalog as app models (what `AllergenService` returns).
abstract final class E2eAppCatalog {
  static final List<Allergen> allergens = List.unmodifiable([
    for (final a in E2eAllergens.all)
      Allergen(id: a.id, nameHe: a.nameHe, nameEn: a.nameEn),
  ]);
}

/// Local-profile presets (SharedPreferences) for E2E and widget tests.
enum E2ePersona {
  /// First launch: never onboarded, nothing stored.
  fresh(onboarded: false, allergenIds: <String>{}),

  /// The main persona: peanuts + dairy, default filter (hides Avoid).
  peanutMilk(onboarded: true, allergenIds: E2eAllergens.peanutMilkIds),

  /// peanuts + dairy, every product listed.
  peanutMilkShowAll(
    onboarded: true,
    allergenIds: E2eAllergens.peanutMilkIds,
    filterLevel: ProductFilterLevel.showAll,
  ),

  /// peanuts + dairy, only Safe products listed.
  safeOnly(
    onboarded: true,
    allergenIds: E2eAllergens.peanutMilkIds,
    filterLevel: ProductFilterLevel.safeOnly,
  ),

  /// Onboarded without selecting any allergen.
  noAllergens(onboarded: true, allergenIds: <String>{}),

  /// peanuts + dairy in dark appearance.
  darkMode(
    onboarded: true,
    allergenIds: E2eAllergens.peanutMilkIds,
    appearanceMode: 'dark',
  );

  const E2ePersona({
    required this.onboarded,
    required this.allergenIds,
    this.filterLevel = ProductFilterLevel.cautionAndAbove,
    this.appearanceMode,
  });

  final bool onboarded;
  final Set<String> allergenIds;
  final ProductFilterLevel filterLevel;

  /// `ThemeService` storage value, or null for the system default.
  final String? appearanceMode;

  /// The profile `AppShell` builds from [prefs].
  UserProfile get profile => UserProfile(
        selectedAllergenIds: allergenIds,
        hasCompletedOnboarding: onboarded,
        productFilterLevel: filterLevel,
      );

  /// The SharedPreferences entries for this persona, keyed by [PrefsKeys].
  Map<String, Object> get prefs => {
        if (onboarded) ...{
          PrefsKeys.selectedAllergenIds: allergenIds.toList()..sort(),
          PrefsKeys.hasCompletedOnboarding: true,
          PrefsKeys.productFilterLevel: filterLevel.storageValue,
        },
        PrefsKeys.appearanceMode: ?appearanceMode,
      };

  /// The verdict this persona sees for [p].
  FixtureStatus expectedStatus(FixtureProduct p) =>
      expectedStatusFor(allergenIds, p);

  /// Whether [p] is visible in product lists at this persona's filter level.
  bool lists(FixtureProduct p) =>
      filterLevel.allows(expectedStatus(p).appStatus);

  /// Replaces everything in [store] with this persona's [prefs].
  Future<void> applyTo(SharedPreferences store) async {
    await store.clear();
    for (final MapEntry(:key, :value) in prefs.entries) {
      switch (value) {
        case bool b:
          await store.setBool(key, b);
        case String s:
          await store.setString(key, s);
        case List<String> l:
          await store.setStringList(key, l);
        default:
          throw StateError('unsupported prefs value for $key: $value');
      }
    }
  }
}
