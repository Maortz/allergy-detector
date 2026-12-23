import 'package:app/models/pending_review.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/allergen_management_screen.dart';
import 'package:app/screens/community_review_screen.dart';
import 'package:app/screens/contact_screen.dart';
import 'package:app/screens/feedback_success_screen.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/theme/app_typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Issue #581: four detail bars styled their own title with `h3` (20 pt) or
/// Inter `labelBold`. They now use the glossary detail-bar title —
/// `AppTypography.titleSm` (the specs' `titleMedium`, Public Sans SemiBold
/// 16 pt) in `onSurface` — like #484, #559 and #573
/// (`default_title_app_bars_test.dart`). Settings ("פרופיל"), also listed in
/// the issue, already uses the brand bar since #478.
typedef _Case = ({String title, Widget Function() screen});

final List<_Case> _cases = <_Case>[
  (
    title: 'נהל אלרגיות',
    screen: () => AllergenManagementScreen(
          allergens: const [],
          userProfile: const UserProfile(),
          onProfileUpdated: (_) {},
        ),
  ),
  (title: 'דיווח נשלח', screen: () => FeedbackSuccessScreen(onHome: () {})),
  (title: 'צור קשר', screen: () => const ContactScreen()),
  (
    title: 'סקירת מוצר',
    screen: () => const CommunityReviewScreen(queue: <PendingReview>[]),
  ),
];

Finder _barTitle(String title) => find.descendant(
      of: find.byType(AppBar),
      matching: find.text(title),
    );

/// The app is RTL: production gets it from the Hebrew locale above the
/// Navigator; two of these screens rely on that ambient direction.
Future<void> _pump(WidgetTester tester, Widget screen, ThemeData theme) async {
  await tester.pumpWidget(MaterialApp(
    theme: theme,
    home: Directionality(textDirection: TextDirection.rtl, child: screen),
  ));
  await tester.pump();
}

void main() {
  for (final c in _cases) {
    group(c.title, () {
      testWidgets('title is AppTypography.titleSm in onSurface (#581)',
          (tester) async {
        await _pump(tester, c.screen(), buildAppTheme());
        final title = tester.widget<Text>(_barTitle(c.title));
        final scheme =
            Theme.of(tester.element(find.byType(Scaffold).first)).colorScheme;
        expect(title.style?.fontSize, 16);
        expect(title.style?.fontWeight, FontWeight.w600);
        expect(title.style?.height, 24 / 16);
        expect(title.style?.fontFamily, AppTypography.titleSm.fontFamily);
        expect(title.style?.fontFamily, isNot(AppTypography.labelBold.fontFamily));
        expect(title.style?.color, scheme.onSurface);
      });

      testWidgets('title follows the dark-theme onSurface (#581)',
          (tester) async {
        await _pump(tester, c.screen(), buildDarkAppTheme());
        final title = tester.widget<Text>(_barTitle(c.title));
        final scheme =
            Theme.of(tester.element(find.byType(Scaffold).first)).colorScheme;
        expect(title.style?.color, scheme.onSurface);
        expect(title.style?.fontSize, 16);
      });

      testWidgets('title is right-aligned, not centred (DD-15)',
          (tester) async {
        await _pump(tester, c.screen(), buildAppTheme());
        final bar = tester.getRect(find.byType(AppBar));
        final text = tester.getRect(_barTitle(c.title));
        expect(text.right, greaterThan(bar.center.dx));
      });
    });
  }
}
