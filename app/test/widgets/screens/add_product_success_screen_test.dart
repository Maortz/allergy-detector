import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/app_keys.dart';
import 'package:app/models/add_product_origin.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/add_product_success_screen.dart';
import 'package:app/widgets/bottom_nav_bar.dart';
import 'package:app/widgets/brand_app_bar.dart';
import 'package:app/widgets/profile_avatar.dart';

void main() {
  group('AddProductSuccessScreen Widget Tests', () {
    Widget buildSubject({
      VoidCallback? onReturnToCommunity,
      ValueChanged<int>? onNavTap,
      UserProfile? profile,
      AddProductOrigin origin = AddProductOrigin.community,
    }) =>
        MaterialApp(
          home: AddProductSuccessScreen(
            onReturnToCommunity: onReturnToCommunity ?? () {},
            onNavTap: onNavTap,
            profile: profile,
            origin: origin,
          ),
        );

    testWidgets('community origin: CTA "חזרה לקהילה", Community tab active',
        (tester) async {
      await tester.pumpWidget(buildSubject());
      expect(find.widgetWithText(FilledButton, 'חזרה לקהילה'), findsOneWidget);
      expect(tester.widget<BottomNavBar>(find.byType(BottomNavBar)).currentIndex,
          2);
    });

    testWidgets('scan origin (#643): CTA "חזרה לסריקה", Scan tab active',
        (tester) async {
      var tapped = false;
      await tester.pumpWidget(buildSubject(
        origin: AddProductOrigin.scan,
        onReturnToCommunity: () => tapped = true,
      ));

      final cta = find.widgetWithText(FilledButton, 'חזרה לסריקה');
      expect(cta, findsOneWidget);
      expect(find.text('חזרה לקהילה'), findsNothing);
      expect(
        find.descendant(of: cta, matching: find.byIcon(Icons.qr_code_scanner)),
        findsOneWidget,
      );
      expect(tester.widget<BottomNavBar>(find.byType(BottomNavBar)).currentIndex,
          1);

      await tester.tap(cta);
      await tester.pump();
      expect(tapped, isTrue);
    });

    testWidgets('renders headline, body, and success check icon', (tester) async {
      await tester.pumpWidget(buildSubject());

      expect(find.text('המוצר נוסף בהצלחה!'), findsOneWidget);
      expect(
        find.textContaining('המוצר עובר כעת לבדיקת הקהילה'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    });

    testWidgets('renders the status badge pair', (tester) async {
      await tester.pumpWidget(buildSubject());

      expect(find.text('ממתין לאישור'), findsOneWidget);
      expect(find.text('סטטוס בדיקה'), findsOneWidget);
    });

    testWidgets('renders the DD-8 brand app-bar and community bottom nav',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      expect(find.byType(BrandAppBar), findsOneWidget);
      expect(find.text('בטוח לאכול'), findsOneWidget);
      expect(find.text('בטיחות מזון'), findsNothing);
      expect(find.byType(BottomNavBar), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'חזרה לקהילה'), findsOneWidget);
    });

    testWidgets('app bar: decorative avatar, no dead menu button',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      expect(find.byType(ProfileAvatar), findsOneWidget);
      expect(find.byIcon(Icons.person), findsOneWidget);
      expect(find.byTooltip('פרופיל'), findsNothing);
      expect(find.byIcon(Icons.menu), findsNothing);
      expect(find.byKey(const ValueKey<String>(AppKeys.navMenu)), findsNothing);
    });

    testWidgets('avatar shows the profile initial when a profile is passed',
        (tester) async {
      await tester.pumpWidget(
          buildSubject(profile: const UserProfile(displayName: 'דניאל')));

      expect(find.text('ד'), findsOneWidget);
    });

    testWidgets('RTL: brand on the leading (right) side, avatar left, not centred',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      final halfWidth = tester.getSize(find.byType(Scaffold)).width / 2;
      expect(tester.getCenter(find.text('בטוח לאכול')).dx,
          greaterThan(halfWidth));
      expect(tester.getCenter(find.byType(ProfileAvatar)).dx,
          lessThan(halfWidth));
    });

    testWidgets('community CTA invokes onReturnToCommunity', (tester) async {
      var tapped = false;
      await tester.pumpWidget(buildSubject(onReturnToCommunity: () => tapped = true));

      await tester.tap(find.widgetWithText(FilledButton, 'חזרה לקהילה'));
      await tester.pump();

      expect(tapped, isTrue);
    });

    testWidgets(
        'bottom-nav forwards the tapped index to onNavTap (not collapsed to Community)',
        (tester) async {
      int? lastIndex;
      await tester.pumpWidget(buildSubject(onNavTap: (i) => lastIndex = i));

      final navBar = tester.widget<BottomNavBar>(find.byType(BottomNavBar));
      navBar.onTap(0);

      expect(lastIndex, 0,
          reason:
              'Spec §5.3: tapping the Home tab must route to Home, not collapse to onReturnToCommunity.');
    });
  });
}
