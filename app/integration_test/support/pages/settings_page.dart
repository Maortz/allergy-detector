import 'package:app/screens/allergen_management_screen.dart';
import 'package:app/screens/app_preferences_screen.dart';
import 'package:app/screens/contribution_history_screen.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../harness/e2e_waits.dart';
import 'main_shell_page.dart';

/// Settings (`settings-profile.md`), allergen management
/// (`allergen-management.md`) and the profile-edit sheet (`profile-edit.md`).
final class SettingsPage {
  SettingsPage(this.tester);

  final WidgetTester tester;

  Finder _inSettings(String label) => find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.text(label),
      );

  Future<void> _scrollSettingsTo(Finder target) => tester.scrollUntilVisible(
        target.hitTestable(),
        120,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );

  Future<void> open() =>
      MainShellPage(tester).openDrawerDestination(DrawerDestination.profile);

  /// [label] is `'בהיר'`, `'כהה'` or `'מערכת'`.
  Future<void> chooseAppearance(String label) async {
    final option = _inSettings(label);
    await _scrollSettingsTo(option);
    await tester.tap(option);
    await settle(tester);
  }

  Future<void> openAllergenManagement() async {
    final row = _inSettings('נהל אלרגיות');
    await _scrollSettingsTo(row);
    await tester.tap(row);
    await settle(tester);
    await pumpUntilFound(tester, find.byType(AllergenManagementScreen));
  }

  /// Settings §4.3 "העדפות אפליקציה" row (Suite D, #435).
  Future<void> openAppPreferences() async {
    final row = _inSettings('העדפות אפליקציה');
    await _scrollSettingsTo(row);
    await tester.tap(row);
    await settle(tester);
    await pumpUntilFound(tester, find.byType(AppPreferencesScreen));
  }

  /// Settings §4.3 "היסטוריית תרומות" row (Suite C MYR-01, #650).
  Future<void> openContributionHistory() async {
    final row = _inSettings('היסטוריית תרומות');
    await _scrollSettingsTo(row);
    await tester.tap(row);
    await settle(tester);
    await pumpUntilFound(tester, find.byType(ContributionHistoryScreen));
  }

  Finder managedCounter(int n) => find.text('אלרגנים פעילים: $n');

  Future<void> toggleManagedAllergen(String nameHe) async {
    final card = find.descendant(
      of: find.byType(AllergenManagementScreen),
      matching: find.text(nameHe),
    );
    await tester.scrollUntilVisible(
      card.hitTestable(),
      120,
      scrollable: find
          .descendant(
            of: find.byType(AllergenManagementScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(card);
    await tester.pump();
  }

  Future<void> openProfileEdit() async {
    // A TextButton.icon, so widgetWithText(TextButton, …) would miss it.
    final edit = _inSettings('ערוך פרופיל');
    await _scrollSettingsTo(edit);
    await tester.tap(edit);
    await settle(tester);
    await pumpUntilFound(tester, find.byType(BottomSheet));
  }

  Future<void> saveDisplayName(String name) async {
    // The name field is the sheet's first TextField (the e-mail field below
    // it is a TextFormField, which wraps a TextField too).
    final field = find
        .descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(TextField),
        )
        .first;
    await tester.enterText(field, name);
    await tester.pump();
    final save = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('שמור'),
    );
    await tester.ensureVisible(save);
    await tester.pump();
    await tester.tap(save);
    await settle(tester);
    await pumpUntilGone(tester, find.byType(BottomSheet));
  }

  Future<void> tapLogout() async {
    final button = _inSettings('התנתק מהחשבון');
    await _scrollSettingsTo(button);
    await tester.tap(button);
    await settle(tester);
    await pumpUntilFound(tester, find.text(LogoutDialog.title));
  }
}
