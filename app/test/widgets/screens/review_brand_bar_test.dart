import 'package:app/models/user_profile.dart';
import 'package:app/screens/review_all_clear_screen.dart';
import 'package:app/screens/review_next_screen.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/widgets/brand_app_bar.dart';
import 'package:app/widgets/profile_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Issue #476: review-next and review-all-clear use the DD-8 brand bar —
/// "בטוח לאכול" on the RTL-leading (right) side, the avatar on the left, not
/// centred. These pushed routes have no drawer, so no menu (as #474).
typedef _Case = ({String name, Widget Function(UserProfile? profile) screen});

final List<_Case> _cases = <_Case>[
  (
    name: 'review-next',
    screen: (profile) => ReviewNextScreen(profile: profile),
  ),
  (
    name: 'review-all-clear',
    screen: (profile) => ReviewAllClearScreen(profile: profile),
  ),
];

Future<void> _pump(WidgetTester tester, Widget screen) async {
  await tester.pumpWidget(MaterialApp(theme: buildAppTheme(), home: screen));
  await tester.pump();
}

void main() {
  for (final c in _cases) {
    group(c.name, () {
      testWidgets('uses the shared brand bar, brand right and avatar left',
          (tester) async {
        await _pump(tester, c.screen(null));

        expect(find.byType(BrandAppBar), findsOneWidget);
        final bar = tester.getRect(find.byType(AppBar));
        final brand = tester.getRect(find.text(BrandAppBar.brandText));
        final avatar = tester.getRect(find.byType(ProfileAvatar));
        expect(brand.center.dx, greaterThan(bar.center.dx));
        expect(
          brand.right,
          moreOrLessEquals(bar.right - NavigationToolbar.kMiddleSpacing,
              epsilon: 1),
        );
        expect(avatar.center.dx, lessThan(bar.center.dx));
      });

      testWidgets('avatar shows the profile initial and stays decorative',
          (tester) async {
        await _pump(
            tester, c.screen(const UserProfile(displayName: 'דניאל')));

        final avatar = find.byType(ProfileAvatar);
        expect(find.descendant(of: avatar, matching: find.text('ד')),
            findsOneWidget);
        expect(find.byTooltip(BrandAppBar.profileTooltip), findsNothing);
        // Pushed route with no drawer: no dead menu button.
        expect(find.byTooltip(BrandAppBar.menuTooltip), findsNothing);
      });
    });
  }
}
