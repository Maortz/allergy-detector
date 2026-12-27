/// The single source for the SharedPreferences keys that hold the local
/// profile and app settings.
///
/// Shared by the app (`AppShell`, `ThemeService`) and the E2E fixture
/// manifest (#428, `test_fixtures/e2e_fixtures.dart`), so personas seed
/// exactly the keys the app reads.
///
/// The values are persisted on users' devices: never change one, or existing
/// installs lose that setting.
abstract final class PrefsKeys {
  static const String selectedAllergenIds = 'selected_allergen_ids';
  static const String hasCompletedOnboarding = 'has_completed_onboarding';
  static const String displayName = 'display_name';
  static const String email = 'email';
  static const String avatarData = 'avatar_data';
  static const String productFilterLevel = 'product_filter_level';
  static const String appearanceMode = 'appearance_mode';

  /// The last allergen catalog loaded from the server, as a JSON list (#692).
  /// Not user data: logout keeps it.
  static const String allergenCatalog = 'allergen_catalog';

  /// Legacy flag from before admin status moved to `profiles.is_admin`;
  /// only ever removed.
  static const String legacyIsAdmin = 'is_admin';
}
