import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/screens/main_container.dart';

/// Issue #505 part 1: the add-product entry point in [MainContainer] hands the
/// catalog brand names to the wizard, so the step-1 dropdown lists them
/// (add-product-step-1-barcode.md §6).
// Never pumpAndSettle here: the Scan tab's laser animation repeats forever.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const _profile = UserProfile(hasCompletedOnboarding: true);

Future<void> _pumpMain(
  WidgetTester tester,
  Future<List<String>> Function() loadBrandNames,
) async {
  await tester.pumpWidget(MaterialApp(
    home: MainContainer(
      userProfile: _profile,
      allergens: const [],
      onProfileUpdated: (_) {},
      loadBrandNames: loadBrandNames,
    ),
  ));
  await tester.pump();
}

Future<void> _openWizard(WidgetTester tester) async {
  final community = tester.widget<CommunityScreen>(
      find.byType(CommunityScreen, skipOffstage: false));
  community.onAddProductTap!();
  await _settle(tester);
}

AddProductWizard _wizard(WidgetTester tester) =>
    tester.widget<AddProductWizard>(find.byType(AddProductWizard));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Community "add product" opens the wizard with the catalog '
      'brand names', (tester) async {
    await _pumpMain(tester, () async => ['אסם', 'תנובה']);

    await _openWizard(tester);

    expect(_wizard(tester).brands, ['אסם', 'תנובה']);
  });

  testWidgets('the brand names are reloaded after the wizard closes',
      (tester) async {
    var calls = 0;
    await _pumpMain(tester, () async {
      calls++;
      return calls == 1 ? ['אסם'] : ['אסם', 'מותג חדש'];
    });

    await _openWizard(tester);
    expect(_wizard(tester).brands, ['אסם']);

    Navigator.of(tester.element(find.byType(AddProductWizard))).pop();
    await _settle(tester);
    await _openWizard(tester);

    expect(_wizard(tester).brands, ['אסם', 'מותג חדש']);
  });

  testWidgets('a failed load still opens the wizard, retried once, with an '
      'empty brand list', (tester) async {
    var calls = 0;
    await _pumpMain(tester, () async {
      calls++;
      throw Exception('network down');
    });

    await _openWizard(tester);

    expect(_wizard(tester).brands, isEmpty);
    expect(calls, 2, reason: 'the startup load and one retry on open');
  });

  testWidgets('an empty startup load is retried when the wizard opens',
      (tester) async {
    var calls = 0;
    await _pumpMain(tester, () async {
      calls++;
      return calls == 1 ? <String>[] : ['אסם'];
    });

    await _openWizard(tester);

    expect(_wizard(tester).brands, ['אסם']);
  });
}
