import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/settings_screen.dart';
import '../../helpers/test_fixtures.dart';

const _onboardingKey = Key('fake-onboarding');
const _openSettingsKey = Key('open-settings');

/// Stands in for `AppShell` (main.dart): the home route swaps between
/// onboarding and the main shell on `hasCompletedOnboarding`, and Settings is
/// pushed above it as a bare MaterialPageRoute, like MainContainer's drawer
/// "פרופיל" row does.
class _FakeAppShell extends StatefulWidget {
  const _FakeAppShell({required this.onProfileUpdated});

  final ValueChanged<UserProfile> onProfileUpdated;

  @override
  State<_FakeAppShell> createState() => _FakeAppShellState();
}

class _FakeAppShellState extends State<_FakeAppShell> {
  UserProfile _profile = TestFixtures.sampleProfile;

  void _update(UserProfile profile) {
    setState(() => _profile = profile);
    widget.onProfileUpdated(profile);
  }

  @override
  Widget build(BuildContext context) {
    if (!_profile.hasCompletedOnboarding) {
      return const Scaffold(key: _onboardingKey, body: SizedBox.expand());
    }
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          key: _openSettingsKey,
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SettingsScreen(
                userProfile: _profile,
                allergens: TestFixtures.sampleAllergens,
                onProfileUpdated: _update,
                currentNavIndex: 0,
                onNavIndexChanged: (_) {},
              ),
            ),
          ),
          child: const Text('פרופיל'),
        ),
      ),
    );
  }
}

Future<void> _usePhoneSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

/// Taps "התנתק מהחשבון" and waits for the D-2 dialog.
Future<void> _openLogoutDialog(WidgetTester tester) async {
  await tester.ensureVisible(find.text('התנתק מהחשבון'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('התנתק מהחשבון'));
  await tester.pumpAndSettle();
  expect(find.text('התנתק מהחשבון?'), findsOneWidget);
}

void main() {
  group('Settings logout navigation (D-2, settings-profile §5.6, #496)', () {
    testWidgets(
        'confirming logout pops Settings and leaves onboarding as the only '
        'route (#496)', (tester) async {
      await _usePhoneSurface(tester);
      UserProfile? emitted;
      await tester.pumpWidget(
        MaterialApp(home: _FakeAppShell(onProfileUpdated: (p) => emitted = p)),
      );
      await tester.tap(find.byKey(_openSettingsKey));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      await _openLogoutDialog(tester);
      await tester.tap(find.widgetWithText(TextButton, 'התנתק'));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byKey(_onboardingKey).hitTestable(), findsOneWidget);
      expect(
        tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
        isFalse,
      );
      expect(emitted, isNotNull);
      expect(emitted!.hasCompletedOnboarding, isFalse);
      expect(emitted!.selectedAllergenIds, isEmpty);
      expect(emitted!.displayName, isNull);
    });

    testWidgets('cancelling the logout dialog keeps Settings and the profile',
        (tester) async {
      await _usePhoneSurface(tester);
      UserProfile? emitted;
      await tester.pumpWidget(
        MaterialApp(home: _FakeAppShell(onProfileUpdated: (p) => emitted = p)),
      );
      await tester.tap(find.byKey(_openSettingsKey));
      await tester.pumpAndSettle();

      await _openLogoutDialog(tester);
      await tester.tap(find.widgetWithText(TextButton, 'ביטול'));
      await tester.pumpAndSettle();

      expect(find.text('התנתק מהחשבון?'), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.byKey(_onboardingKey), findsNothing);
      expect(emitted, isNull);
    });

    testWidgets('logout from a root-mounted Settings still clears the profile',
        (tester) async {
      await _usePhoneSurface(tester);
      UserProfile? emitted;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(
            userProfile: TestFixtures.sampleProfile,
            allergens: TestFixtures.sampleAllergens,
            onProfileUpdated: (p) => emitted = p,
            currentNavIndex: 0,
            onNavIndexChanged: (_) {},
          ),
        ),
      );

      await _openLogoutDialog(tester);
      await tester.tap(find.widgetWithText(TextButton, 'התנתק'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      // Nothing to pop: Settings is the root route.
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(emitted, isNotNull);
      expect(emitted!.hasCompletedOnboarding, isFalse);
    });
  });
}
