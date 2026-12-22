import 'dart:async';
import 'dart:ui' show BoxHeightStyle;

import 'package:app/models/brand.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/admin_brands_screen.dart';
import 'package:app/services/brand_service.dart';
import 'package:app/theme/app_spacing.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/widgets/brand_app_bar.dart';
import 'package:app/widgets/profile_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Issue #481 (TB2 / TB10): admin-trusted-brands uses the DD-8 brand bar with
/// exactly one menu button and the admin's avatar, and "הוספת מותג חדש" sits
/// on the RTL-leading (right) side.
/// Issue #563 (§4.1): the page header H1 + subtitle sit at the RTL content margin (right edge).
class _FakeBrandService extends BrandService {
  _FakeBrandService(this.brands) : super(_FakeSupabaseClient());

  final List<Brand> brands;

  @override
  Future<List<Brand>> fetchBrands() async => brands;

  @override
  Future<void> updateVerification(String brandId, bool isVerified) async {}
}

class _FakeSupabaseClient extends Fake implements SupabaseClient {}

const _title = 'ניהול מותגים מאושרים';
const _subtitle = 'עדכן ואמת מותגים במאגר הנתונים של הקליניקה';

Future<void> _pump(WidgetTester tester,
    {List<Brand> brands = const [], bool isAdmin = true}) async {
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: AdminBrandsScreen.testable(
        brandService: _FakeBrandService(brands),
        isAdmin: isAdmin,
        profile: const UserProfile(displayName: 'רונית', isAdmin: true),
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  testWidgets('brand bar: brand text, one menu button and the avatar',
      (tester) async {
    await _pump(tester);

    expect(find.byType(BrandAppBar), findsOneWidget);
    expect(find.text(BrandAppBar.brandText), findsOneWidget);
    expect(find.byIcon(Icons.menu), findsOneWidget);
    final avatar = find.byType(ProfileAvatar);
    expect(find.descendant(of: avatar, matching: find.text('ר')),
        findsOneWidget);

    final bar = tester.getRect(find.byType(AppBar));
    expect(tester.getCenter(find.text(BrandAppBar.brandText)).dx,
        greaterThan(bar.center.dx));
    expect(tester.getCenter(find.byIcon(Icons.menu)).dx,
        lessThan(bar.center.dx));
  });

  testWidgets(
      'the single menu button opens the admin drawer from the RTL right '
      'edge (#480)', (tester) async {
    await _pump(tester);
    expect(find.byType(DrawerButton), findsNothing);
    expect(find.byType(EndDrawerButton), findsNothing);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    final scaffold = tester.state<ScaffoldState>(find.byType(Scaffold).first);
    expect(scaffold.isDrawerOpen, isTrue);
    expect(scaffold.hasEndDrawer, isFalse);
    final screen = tester.getRect(find.byType(Scaffold).first);
    final drawer = tester.getRect(find.byType(Drawer));
    expect(drawer.right, moreOrLessEquals(screen.right));
    expect(drawer.left, greaterThan(screen.left));
  });

  testWidgets('no menu button for a non-admin (gate, #504)', (tester) async {
    await _pump(tester, isAdmin: false);

    expect(find.byType(BrandAppBar), findsOneWidget);
    expect(find.byIcon(Icons.menu), findsNothing);
  });

  for (final (state, adminCheck) in <(String, Future<bool> Function())>[
    ('denied', () async => false),
    ('pending', () => Completer<bool>().future),
  ]) {
    testWidgets('pushed, $state gate: a back button leads out', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AdminBrandsScreen.testable(
                  brandService: _FakeBrandService(const []),
                  adminCheck: adminCheck,
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(BackButton), findsOneWidget);
      expect(find.byIcon(Icons.menu), findsNothing);
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('open'), findsOneWidget);
      expect(find.byType(AdminBrandsScreen), findsNothing);
    });
  }

  testWidgets('admin: no back button beside the menu', (tester) async {
    await _pump(tester);
    expect(find.byType(BackButton), findsNothing);
  });

  testWidgets('"הוספת מותג חדש" is right-aligned (TB10)', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pump(tester);

    final button = find.widgetWithText(FilledButton, 'הוספת מותג חדש');
    await tester.ensureVisible(button);
    final screen = tester.getRect(find.byType(Scaffold).first);
    final rect = tester.getRect(button);
    expect(rect.center.dx, greaterThan(screen.center.dx));
  });

  for (final size in const <Size>[Size(390, 844), Size(1024, 768)]) {
    testWidgets(
        'page header is right-aligned at the content margin at '
        '${size.width.toInt()} dp (§4.1, #563)', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(tester);

      final contentRight = size.width - AppSpacing.margin;
      final title = tester.getRect(find.text(_title));
      final subtitle = tester.getRect(find.text(_subtitle));

      // Precondition: the H1 fits on one line, so its box hugs the glyphs
      // and a left-aligned header leaves its right edge short of the margin.
      expect(title.width, lessThan(size.width - 2 * AppSpacing.margin));
      expect(title.right, moreOrLessEquals(contentRight, epsilon: 0.5));
      expect(subtitle.right, moreOrLessEquals(contentRight, epsilon: 0.5));
    });
  }

  testWidgets('wrapped header lines end at the right edge at 2.0x (#563)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester);

    const contentRight = 390 - AppSpacing.margin;
    final finder = find.text(_title);
    final paragraph = tester.renderObject<RenderParagraph>(finder);
    final origin = tester.getTopLeft(finder);
    // BoxHeightStyle.max: every box on a line spans the full line height, so
    // boxes share a `top` per line (glyph-tight boxes differ for spaces).
    final boxes = paragraph.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: _title.length),
      boxHeightStyle: BoxHeightStyle.max,
    );
    // Rightmost glyph edge of every visual line, in global coordinates.
    final lineRights = <double, double>{};
    for (final box in boxes) {
      final r = origin.dx + box.right;
      lineRights.update(box.top, (v) => r > v ? r : v, ifAbsent: () => r);
    }
    expect(lineRights.length, greaterThan(1), reason: 'H1 should wrap at 2.0x');
    for (final right in lineRights.values) {
      expect(right, moreOrLessEquals(contentRight, epsilon: 0.5));
    }
    expect(tester.takeException(), isNull);
  });
}
