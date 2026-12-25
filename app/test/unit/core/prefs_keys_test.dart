import 'package:app/core/prefs_keys.dart';
import 'package:app/services/theme_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('keys keep their persisted values (renaming one loses user data)', () {
    expect(PrefsKeys.selectedAllergenIds, 'selected_allergen_ids');
    expect(PrefsKeys.hasCompletedOnboarding, 'has_completed_onboarding');
    expect(PrefsKeys.displayName, 'display_name');
    expect(PrefsKeys.email, 'email');
    expect(PrefsKeys.avatarData, 'avatar_data');
    expect(PrefsKeys.productFilterLevel, 'product_filter_level');
    expect(PrefsKeys.appearanceMode, 'appearance_mode');
    expect(PrefsKeys.legacyIsAdmin, 'is_admin');
    expect(PrefsKeys.allergenCatalog, 'allergen_catalog');
  });

  test('ThemeService stores the appearance under PrefsKeys.appearanceMode',
      () async {
    SharedPreferences.setMockInitialValues({});
    await ThemeService.save(ThemeMode.dark);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PrefsKeys.appearanceMode), 'dark');
  });
}
