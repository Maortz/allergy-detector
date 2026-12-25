import 'package:app/models/user_profile.dart';
import 'package:app/screens/contribution_history_screen.dart';
import 'package:app/screens/my_reviews_screen.dart';
import 'package:app/screens/saved_products_screen.dart';
import 'package:app/screens/scan_history_screen.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Issues #484 and #549: the Tier-3 history and list screens use the glossary
/// detail-bar title — `AppTypography.titleSm` (the specs' `titleMedium`) in
/// `onSurface`, right-aligned (DD-15).
typedef _Case = ({String title, Widget Function() screen});

final List<_Case> _cases = <_Case>[
  (title: 'היסטוריית סריקה', screen: () => const ScanHistoryScreen(userProfile: UserProfile())),
  (
    title: 'ביקורות שלי',
    screen: () => MyReviewsScreen(loadReviews: () async => const []),
  ),
  (
    title: 'היסטוריית תרומות',
    screen: () =>
        ContributionHistoryScreen(loadContributions: () async => const []),
  ),
  (title: 'מוצרים שמורים', screen: () => const SavedProductsScreen()),
];

Future<void> _pumpDirect(
    WidgetTester tester, Widget screen, ThemeData theme) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  await tester.pumpWidget(MaterialApp(theme: theme, home: screen));
  await tester.pump();
}

Future<void> _pumpPushed(WidgetTester tester, Widget screen) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => screen)),
        child: const Text('open'),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pump();
  // Finish the route transition without pumpAndSettle (loading spinners).
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  for (final c in _cases) {
    group(c.title, () {
      testWidgets('title is AppTypography.titleSm in onSurface (#484)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildAppTheme());
        final title = tester.widget<Text>(find.text(c.title));
        final scheme =
            Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
        expect(title.style?.fontSize, 16);
        expect(title.style?.fontWeight, FontWeight.w600);
        expect(title.style?.height, 24 / 16);
        expect(title.style?.fontFamily, AppTypography.titleSm.fontFamily);
        expect(title.style?.color, scheme.onSurface);
      });

      testWidgets('title follows the dark-theme onSurface (#484)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildDarkAppTheme());
        final title = tester.widget<Text>(find.text(c.title));
        final scheme =
            Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
        expect(title.style?.color, scheme.onSurface);
        expect(title.style?.color, isNot(scheme.primary));
      });

      testWidgets('title is right-aligned, not centred (DD-15, #484)',
          (tester) async {
        await _pumpDirect(tester, c.screen(), buildAppTheme());
        expect(tester.widget<AppBar>(find.byType(AppBar)).centerTitle,
            isFalse);
        final bar = tester.getRect(find.byType(AppBar));
        final text = tester.getRect(find.text(c.title));
        expect(
          text.right,
          moreOrLessEquals(bar.right - NavigationToolbar.kMiddleSpacing,
              epsilon: 1),
        );
      });

      testWidgets('pushed: back arrow on the right, title beside it (#484)',
          (tester) async {
        await _pumpPushed(tester, c.screen());
        final bar = tester.getRect(find.byType(AppBar));
        final back = tester.getRect(find.byType(BackButton));
        final text = tester.getRect(find.text(c.title));
        expect(back.center.dx, greaterThan(bar.center.dx));
        expect(
          text.right,
          moreOrLessEquals(
              bar.right - kToolbarHeight - NavigationToolbar.kMiddleSpacing,
              epsilon: 1),
        );
      });
    });
  }
}
