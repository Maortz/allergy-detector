import 'package:app/core/app_keys.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/theme/app_colors.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/widgets/brand_app_bar.dart';
import 'package:app/widgets/profile_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host({
  UserProfile? profile,
  VoidCallback? onProfilePressed,
  bool endDrawerOnly = false,
  bool noDrawer = false,
  ThemeData? theme,
  Widget body = const SizedBox.expand(),
}) =>
    MaterialApp(
      theme: theme ?? buildAppTheme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar:
              BrandAppBar(profile: profile, onProfilePressed: onProfilePressed),
          drawer: endDrawerOnly || noDrawer
              ? null
              : const Drawer(child: Text('user drawer')),
          endDrawer: endDrawerOnly && !noDrawer
              ? const Drawer(child: Text('admin drawer'))
              : null,
          body: body,
        ),
      ),
    );

/// The AppBar's own Material: the first Material under BrandAppBar.
Material barMaterial(WidgetTester tester) => tester.widget<Material>(find
    .descendant(of: find.byType(BrandAppBar), matching: find.byType(Material))
    .first);

void main() {
  testWidgets('shows the DD-8 brand text in Inter Medium 16 primary',
      (tester) async {
    await tester.pumpWidget(host());
    final text = tester.widget<Text>(find.text('בטוח לאכול'));
    expect(text.style!.fontSize, 16);
    expect(text.style!.fontWeight, FontWeight.w500);
    expect(text.style!.color, AppColors.primary);
  });

  testWidgets('RTL: brand right, menu left of it, avatar outermost left',
      (tester) async {
    await tester.pumpWidget(host(
        profile: const UserProfile(displayName: 'דניאל'),
        onProfilePressed: () {}));
    final brandX = tester.getCenter(find.text('בטוח לאכול')).dx;
    final menuX = tester.getCenter(find.byIcon(Icons.menu)).dx;
    final avatarX = tester.getCenter(find.byType(ProfileAvatar)).dx;
    expect(brandX, greaterThan(menuX));
    expect(menuX, greaterThan(avatarX));
    expect(tester.getSize(find.byType(ProfileAvatar)), const Size(36, 36));
  });

  testWidgets('avatar shows the profile initial', (tester) async {
    await tester
        .pumpWidget(host(profile: const UserProfile(displayName: 'דניאל')));
    expect(find.text('ד'), findsOneWidget);
  });

  testWidgets('menu icon uses onSurfaceVariant and keeps the E2E id + tooltip',
      (tester) async {
    await tester.pumpWidget(host());
    expect(tester.widget<Icon>(find.byIcon(Icons.menu)).color,
        AppColors.onSurfaceVariant);
    expect(find.byKey(const ValueKey<String>(AppKeys.navMenu)),
        findsOneWidget);
    expect(find.byTooltip('תפריט'), findsOneWidget);
  });

  testWidgets('menu opens the start drawer when the Scaffold has one',
      (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.byTooltip('תפריט'));
    await tester.pumpAndSettle();
    expect(find.text('user drawer'), findsOneWidget);
  });

  testWidgets(
      'menu falls back to the end drawer when the Scaffold has only one, single hamburger',
      (tester) async {
    await tester.pumpWidget(host(endDrawerOnly: true));
    expect(find.byIcon(Icons.menu), findsOneWidget);
    await tester.tap(find.byTooltip('תפריט'));
    await tester.pumpAndSettle();
    expect(find.text('admin drawer'), findsOneWidget);
  });

  testWidgets(
      'hides the menu on a Scaffold with no drawer (pushed route, #474)',
      (tester) async {
    await tester.pumpWidget(host(
        noDrawer: true, profile: const UserProfile(displayName: 'דניאל')));
    expect(find.byIcon(Icons.menu), findsNothing);
    expect(find.byTooltip('תפריט'), findsNothing);
    expect(find.byKey(const ValueKey<String>(AppKeys.navMenu)), findsNothing);
    expect(find.text('בטוח לאכול'), findsOneWidget);
    expect(find.byType(ProfileAvatar), findsOneWidget);
    expect(find.text('ד'), findsOneWidget);
  });

  testWidgets('avatar is a labelled button that fires onProfilePressed',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(host(
        profile: const UserProfile(displayName: 'דניאל'),
        onProfilePressed: () => taps++));
    expect(find.byTooltip('פרופיל'), findsOneWidget);
    await tester.tap(find.byTooltip('פרופיל'));
    expect(taps, 1);
  });

  testWidgets('avatar is decorative (no button) when onProfilePressed is null',
      (tester) async {
    await tester
        .pumpWidget(host(profile: const UserProfile(displayName: 'דניאל')));
    expect(find.byTooltip('פרופיל'), findsNothing);
    expect(find.byType(ProfileAvatar), findsOneWidget);
  });

  group('surface (#557, glossary app-bar)', () {
    testWidgets(
        'light: white surfaceContainerLowest bar with a 1 pt outlineVariant '
        'bottom border', (tester) async {
      await tester.pumpWidget(host());
      final bar = barMaterial(tester);
      expect(bar.color, AppColors.surfaceContainerLowest);
      expect(bar.shape,
          const Border(bottom: BorderSide(color: AppColors.outlineVariant)));
    });

    testWidgets(
        'dark: the theme app-bar surface (surfaceContainerLow), not darker '
        'than the page, with the dark outlineVariant border', (tester) async {
      await tester.pumpWidget(host(theme: buildDarkAppTheme()));
      final bar = barMaterial(tester);
      expect(bar.color, AppDarkColors.surfaceContainerLow);
      expect(bar.shape,
          const Border(bottom: BorderSide(color: AppDarkColors.outlineVariant)));
    });

    testWidgets('scrolled under: keeps the white surface and the hairline',
        (tester) async {
      await tester.pumpWidget(host(
        body: ListView(
          children: [for (var i = 0; i < 60; i++) Text('שורה $i')],
        ),
      ));
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      final bar = barMaterial(tester);
      expect(bar.elevation, greaterThan(0)); // scrolled-under state is active
      expect(bar.color, AppColors.surfaceContainerLowest);
      expect(bar.shape,
          const Border(bottom: BorderSide(color: AppColors.outlineVariant)));
    });
  });
}
