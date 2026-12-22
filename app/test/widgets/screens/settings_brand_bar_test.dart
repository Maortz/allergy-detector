import 'package:app/models/user_profile.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/widgets/brand_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_fixtures.dart';

const _openKey = Key('open-settings');

Widget _settings(UserProfile profile) => SettingsScreen(
      userProfile: profile,
      allergens: TestFixtures.sampleAllergens,
      onProfileUpdated: (_) {},
      currentNavIndex: 0,
      onNavIndexChanged: (_) {},
      onAdminBrandsTap: () {},
    );

/// Settings pushed by a bare MaterialPageRoute, as MainContainer does.
Widget _pushedHost(UserProfile profile) => MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: _openKey,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => _settings(profile)),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

Finder _inBar(Finder matching) =>
    find.descendant(of: find.byType(BrandAppBar), matching: matching);

Future<void> _phone(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

void main() {
  group('Settings & Profile brand bar (settings-profile §3 row 1, #478)', () {
    testWidgets('shows the brand bar, not the old "פרופיל" detail bar',
        (tester) async {
      await _phone(tester);
      await tester.pumpWidget(
        MaterialApp(home: _settings(TestFixtures.sampleProfile)),
      );

      expect(find.byType(BrandAppBar), findsOneWidget);
      expect(_inBar(find.text(BrandAppBar.brandText)), findsOneWidget);
      expect(find.text('פרופיל'), findsNothing);
    });

    testWidgets('root route: no back arrow and no menu button', (tester) async {
      await _phone(tester);
      await tester.pumpWidget(
        MaterialApp(home: _settings(TestFixtures.sampleProfile)),
      );

      expect(find.byType(BackButton), findsNothing);
      expect(find.byIcon(Icons.menu), findsNothing);
      expect(find.byTooltip(BrandAppBar.menuTooltip), findsNothing);
    });

    testWidgets('the bar avatar is decorative: we are already on the profile',
        (tester) async {
      await _phone(tester);
      await tester.pumpWidget(
        MaterialApp(home: _settings(TestFixtures.sampleProfile)),
      );

      expect(find.byTooltip(BrandAppBar.profileTooltip), findsNothing);
    });

    testWidgets('pushed: back arrow on the RTL right pops back to the host',
        (tester) async {
      await _phone(tester);
      await tester.pumpWidget(_pushedHost(TestFixtures.sampleProfile));
      await tester.tap(find.byKey(_openKey));
      await tester.pumpAndSettle();

      final back = _inBar(find.byType(BackButton));
      expect(back, findsOneWidget);
      expect(
        tester.getCenter(back).dx,
        greaterThan(
          tester.getCenter(_inBar(find.text(BrandAppBar.brandText))).dx,
        ),
      );
      expect(find.byIcon(Icons.menu), findsNothing);

      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byKey(_openKey), findsOneWidget);
    });

    testWidgets('admin: the "נהל מותגים" row stays and no menu appears (ST8)',
        (tester) async {
      await _phone(tester);
      await tester.pumpWidget(_pushedHost(
        TestFixtures.sampleProfile.copyWith(isAdmin: true, displayName: 'נועה'),
      ));
      await tester.tap(find.byKey(_openKey));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.menu), findsNothing);
      await tester.ensureVisible(find.text('נהל מותגים'));
      expect(find.text('נהל מותגים'), findsOneWidget);
    });

    testWidgets('the bar avatar shows the profile initial', (tester) async {
      await _phone(tester);
      await tester.pumpWidget(MaterialApp(
        home: _settings(
          TestFixtures.sampleProfile.copyWith(displayName: 'דניאל'),
        ),
      ));

      expect(_inBar(find.text('ד')), findsOneWidget);
    });

    testWidgets('a name saved in the edit sheet updates the bar avatar at once',
        (tester) async {
      await _phone(tester);
      await tester.pumpWidget(_pushedHost(TestFixtures.sampleProfile));
      await tester.tap(find.byKey(_openKey));
      await tester.pumpAndSettle();
      // No name yet: the bar avatar is the person icon, no initial.
      expect(_inBar(find.byIcon(Icons.person)), findsOneWidget);

      await tester.tap(find.text('ערוך פרופיל'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(TextField),
            )
            .first,
        'מיכל',
      );
      final save = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('שמור'),
      );
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(_inBar(find.text('מ')), findsOneWidget);
    });
  });
}
