import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/models/allergen.dart';
import 'package:app/models/allergen_catalog_status.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/screens/home_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/widgets/brand_app_bar.dart';
import '../../helpers/test_fixtures.dart';

// Never pumpAndSettle here: the Scan tab's laser animation repeats forever.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const _profile = UserProfile(hasCompletedOnboarding: true, selectedAllergenIds: {'1'});

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<StateSetter> pumpHost(
    WidgetTester tester, {
    required List<Allergen> Function() allergens,
    AllergenCatalogStatus status = AllergenCatalogStatus.ready,
    VoidCallback? onRetry,
  }) async {
    await tester.binding.setSurfaceSize(const Size(440, 950));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late StateSetter setHost;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(builder: (context, setState) {
        setHost = setState;
        return MainContainer(
          userProfile: _profile,
          allergens: allergens(),
          allergenCatalogStatus: status,
          onRetryAllergens: onRetry,
          onProfileUpdated: (_) {},
          loadBrandNames: () async => const ['תנובה'],
        );
      }),
    ));
    await _frames(tester);
    return setHost;
  }

  testWidgets('Home gets the catalog status and the retry callback (#692)', (tester) async {
    var retries = 0;
    await pumpHost(tester,
        allergens: () => const [],
        status: AllergenCatalogStatus.unavailable,
        onRetry: () => retries++);
    final home = tester.widget<HomeScreen>(find.byType(HomeScreen));
    expect(home.catalogStatus, AllergenCatalogStatus.unavailable);
    home.onRetryCatalog!();
    expect(retries, 1);
  });

  testWidgets('a catalog that loads while Settings is open reaches it (#692)', (tester) async {
    var allergens = const <Allergen>[];
    final setHost = await pumpHost(tester, allergens: () => allergens);
    tester.widget<BrandAppBar>(find.byType(BrandAppBar).first).onProfilePressed!();
    await _frames(tester);
    expect(tester.widget<SettingsScreen>(find.byType(SettingsScreen)).allergens, isEmpty);

    setHost(() => allergens = TestFixtures.sampleAllergens);
    await _frames(tester);

    final settings = tester.widget<SettingsScreen>(find.byType(SettingsScreen));
    expect(settings.allergens, hasLength(5));
    // The profile the route was opened with is kept (no reset of its edits).
    expect(settings.userProfile, same(_profile));
  });

  testWidgets('the add-product wizard can retry the catalog and gets it when it loads (#692)',
      (tester) async {
    var retries = 0;
    var allergens = const <Allergen>[];
    final setHost = await pumpHost(tester,
        allergens: () => allergens, onRetry: () => retries++);
    tester
        .widget<CommunityScreen>(find.byType(CommunityScreen, skipOffstage: false))
        .onAddProductTap!();
    await _frames(tester);

    final wizard = tester.widget<AddProductWizard>(find.byType(AddProductWizard));
    expect(wizard.allergens, isEmpty);
    wizard.onRetryCatalog!();
    expect(retries, 1);

    setHost(() => allergens = TestFixtures.sampleAllergens);
    await _frames(tester);
    expect(tester.widget<AddProductWizard>(find.byType(AddProductWizard)).allergens,
        hasLength(5));
  });
}
