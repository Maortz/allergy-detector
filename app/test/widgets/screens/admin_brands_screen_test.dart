// test/widgets/screens/admin_brands_screen_test.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/screens/admin_brands_screen.dart';
import 'package:app/screens/admin_navigation_drawer.dart';
import 'package:app/models/brand.dart';
import 'package:app/services/brand_service.dart';
import 'package:app/theme/app_theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ---------------------------------------------------------------------------
// Fake BrandService — avoids live Supabase in tests.
// ---------------------------------------------------------------------------
class _FakeBrandService extends BrandService {
  List<Brand> brands;
  bool throwOnFetch;
  int fetchCount = 0;
  _FakeBrandService({this.brands = const [], this.throwOnFetch = false})
      : super(_FakeSupabaseClient());

  @override
  Future<List<Brand>> fetchBrands() async {
    fetchCount++;
    if (throwOnFetch) throw Exception('network error');
    return brands;
  }

  @override
  Future<void> updateVerification(String brandId, bool isVerified) async {}
}

class _FakeSupabaseClient extends Fake implements SupabaseClient {}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------
Widget _wrap(Widget child) => MaterialApp(
      theme: buildAppTheme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: child,
      ),
    );

AdminBrandsScreen _screen({
  List<Brand> brands = const [],
  bool throwOnFetch = false,
}) =>
    AdminBrandsScreen.testable(
      brandService: _FakeBrandService(
          brands: brands, throwOnFetch: throwOnFetch),
    );

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------
void main() {
  // A real client with no session: fetchIsAdmin short-circuits to false with
  // no network. Created in setUpAll, outside the widget tester's fake-async
  // zone, so its internals leave no pending timers in the tests.
  late SupabaseClient noSessionClient;
  setUpAll(() {
    noSessionClient = SupabaseClient(
      'http://localhost',
      'anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
  });
  tearDownAll(() => noSessionClient.dispose());

  group('AdminBrandsScreen — page header', () {
    testWidgets('renders H1 title "ניהול מותגים מאושרים"', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pump();
      expect(find.text('ניהול מותגים מאושרים'), findsOneWidget);
    });

    testWidgets('renders subtitle', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pump();
      expect(
        find.text('עדכן ואמת מותגים במאגר הנתונים של הקליניקה'),
        findsOneWidget,
      );
    });
  });

  group('AdminBrandsScreen — search bento card', () {
    testWidgets('search placeholder is "הקלד שם מותג…"', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pump();
      expect(find.widgetWithText(TextField, 'הקלד שם מותג…'), findsOneWidget);
    });

    testWidgets('typing filters brand list in real time', (tester) async {
      final brands = [
        const Brand(id: '1', name: 'תנובה', isVerified: true),
        const Brand(id: '2', name: 'שטראוס', isVerified: false),
      ];
      await tester.pumpWidget(_wrap(_screen(brands: brands)));
      await tester.pump();

      expect(find.text('תנובה'), findsOneWidget);
      expect(find.text('שטראוס'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'תנו');
      await tester.pump();

      expect(find.text('תנובה'), findsOneWidget);
      expect(find.text('שטראוס'), findsNothing);
    });

    testWidgets('clearing search text restores full list', (tester) async {
      final brands = [
        const Brand(id: '1', name: 'תנובה', isVerified: true),
        const Brand(id: '2', name: 'שטראוס', isVerified: false),
      ];
      await tester.pumpWidget(_wrap(_screen(brands: brands)));
      await tester.pump();

      await tester.enterText(find.byType(TextField).first, 'תנו');
      await tester.pump();
      expect(find.text('שטראוס'), findsNothing);

      await tester.enterText(find.byType(TextField).first, '');
      await tester.pump();
      expect(find.text('שטראוס'), findsOneWidget);
    });
  });

  group('AdminBrandsScreen — stats card', () {
    testWidgets('shows total brand count', (tester) async {
      final brands = [
        const Brand(id: '1', name: 'תנובה', isVerified: true),
        const Brand(id: '2', name: 'שטראוס', isVerified: false),
      ];
      await tester.pumpWidget(_wrap(_screen(brands: brands)));
      await tester.pump();
      expect(find.text('2'), findsOneWidget);
      expect(find.text('מותגים רשומים'), findsOneWidget);
    });

    testWidgets('renders LinearProgressIndicator for verified percentage',
        (tester) async {
      await tester.pumpWidget(_wrap(_screen(
        brands: [
          const Brand(id: '1', name: 'תנובה', isVerified: true),
          const Brand(id: '2', name: 'שטראוס', isVerified: false),
        ],
      )));
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });
  });

  group('AdminBrandsScreen — brand row card', () {
    testWidgets('shows brand name', (tester) async {
      await tester.pumpWidget(_wrap(_screen(
        brands: [const Brand(id: '1', name: 'תנובה', isVerified: true)],
      )));
      await tester.pump();
      expect(find.text('תנובה'), findsOneWidget);
    });

    testWidgets('shows metadata line "ממתין לבדיקת רכיבים" for unverified brand',
        (tester) async {
      await tester.pumpWidget(_wrap(_screen(
        brands: [const Brand(id: '2', name: 'שטראוס', isVerified: false)],
      )));
      await tester.pump();
      expect(find.text('ממתין לבדיקת רכיבים'), findsOneWidget);
    });

    testWidgets('shows "עדכון אחרון:" prefix for verified brand with timestamp',
        (tester) async {
      final recent = DateTime.now().subtract(const Duration(days: 2));
      await tester.pumpWidget(_wrap(_screen(
        brands: [
          Brand(
            id: '1',
            name: 'תנובה',
            isVerified: true,
            lastUpdated: recent,
          ),
        ],
      )));
      await tester.pump();
      // Metadata line starts with "עדכון אחרון: "
      expect(
        find.textContaining('עדכון אחרון:'),
        findsOneWidget,
      );
    });

    testWidgets('initial-letter chip shown when no logo URL', (tester) async {
      await tester.pumpWidget(_wrap(_screen(
        brands: [const Brand(id: '1', name: 'תנובה', isVerified: true)],
      )));
      await tester.pump();
      // The Hebrew first char "ת" renders inside the chip
      expect(find.text('ת'), findsOneWidget);
      // Icons.store must NOT appear
      expect(find.byIcon(Icons.store), findsNothing);
    });
  });

  group('AdminBrandsScreen — add-brand button', () {
    testWidgets('add-brand is FilledButton not FAB', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pump();
      expect(find.byType(FloatingActionButton), findsNothing);
      // The FilledButton.icon renders with the "הוספת מותג חדש" label
      expect(find.widgetWithText(FilledButton, 'הוספת מותג חדש'), findsOneWidget);
    });
  });

  group('AdminBrandsScreen — admin gate', () {
    testWidgets('shows denied view when isAdmin=false', (tester) async {
      final service = _FakeBrandService();
      await tester.pumpWidget(_wrap(
        AdminBrandsScreen.testable(
          brandService: service,
          isAdmin: false,
        ),
      ));
      await tester.pump();
      expect(find.byIcon(Icons.lock), findsOneWidget);
      expect(find.text('הגישה מוגבלת למנהלים בלבד'), findsOneWidget);
      // Brand list must NOT be shown when denied
      expect(find.byType(ListView), findsNothing);
      expect(service.fetchCount, 0,
          reason: 'a denied screen never fetches brands');
    });
  });

  group('AdminBrandsScreen — server admin gate (#504)', () {
    const deniedText = 'הגישה מוגבלת למנהלים בלבד';
    const adminHeader = 'ניהול מותגים מאושרים';
    const brand = Brand(id: '1', name: 'תנובה', isVerified: true);

    testWidgets('shows a spinner and fetches nothing while the check is pending',
        (tester) async {
      final service = _FakeBrandService(brands: [brand]);
      final check = Completer<bool>();
      await tester.pumpWidget(_wrap(AdminBrandsScreen.testable(
        brandService: service,
        adminCheck: () => check.future,
      )));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text(adminHeader), findsNothing);
      expect(find.text(deniedText), findsNothing);
      expect(service.fetchCount, 0);
    });

    testWidgets(
        'a check resolving true shows the admin body and fetches brands once',
        (tester) async {
      final service = _FakeBrandService(brands: [brand]);
      final check = Completer<bool>();
      await tester.pumpWidget(_wrap(AdminBrandsScreen.testable(
        brandService: service,
        adminCheck: () => check.future,
      )));
      check.complete(true);
      await tester.pump();
      await tester.pump();
      expect(find.text(adminHeader), findsOneWidget);
      expect(find.text('תנובה'), findsOneWidget);
      expect(find.text(deniedText), findsNothing);
      expect(service.fetchCount, 1);
    });

    testWidgets(
        'a check resolving false shows the denied view and fetches nothing',
        (tester) async {
      final service = _FakeBrandService(brands: [brand]);
      await tester.pumpWidget(_wrap(AdminBrandsScreen.testable(
        brandService: service,
        adminCheck: () async => false,
      )));
      await tester.pump();
      expect(find.byIcon(Icons.lock), findsOneWidget);
      expect(find.text(deniedText), findsOneWidget);
      expect(find.text(adminHeader), findsNothing);
      expect(service.fetchCount, 0);
    });

    testWidgets('a throwing check fails closed to the denied view',
        (tester) async {
      final service = _FakeBrandService(brands: [brand]);
      await tester.pumpWidget(_wrap(AdminBrandsScreen.testable(
        brandService: service,
        adminCheck: () async => throw Exception('profiles read failed'),
      )));
      await tester.pump();
      expect(find.text(deniedText), findsOneWidget);
      expect(find.text(adminHeader), findsNothing);
      expect(service.fetchCount, 0);
    });

    testWidgets('disposing before the check resolves throws nothing',
        (tester) async {
      final check = Completer<bool>();
      await tester.pumpWidget(_wrap(AdminBrandsScreen.testable(
        brandService: _FakeBrandService(brands: [brand]),
        adminCheck: () => check.future,
      )));
      await tester.pumpWidget(const SizedBox());
      check.complete(true);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    // The admin chrome is part of the gated layout: no drawer, no menu
    // button that opens it, and no edge swipe into it, unless the gate is true.
    Scaffold scaffoldOf(WidgetTester tester) =>
        tester.widget<Scaffold>(find.byType(Scaffold).first);

    void expectNoAdminChrome(WidgetTester tester) {
      expect(scaffoldOf(tester).drawer, isNull);
      expect(scaffoldOf(tester).endDrawer, isNull);
      expect(find.byIcon(Icons.menu), findsNothing);
      expect(find.byType(DrawerButton), findsNothing);
      expect(find.byType(EndDrawerButton), findsNothing);
      expect(find.byType(AdminNavigationDrawer), findsNothing);
    }

    testWidgets('builds no admin drawer or menu button while pending',
        (tester) async {
      final check = Completer<bool>();
      await tester.pumpWidget(_wrap(AdminBrandsScreen.testable(
        brandService: _FakeBrandService(brands: [brand]),
        adminCheck: () => check.future,
      )));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expectNoAdminChrome(tester);
    });

    testWidgets('builds no admin drawer or menu button when denied',
        (tester) async {
      await tester.pumpWidget(_wrap(AdminBrandsScreen.testable(
        brandService: _FakeBrandService(brands: [brand]),
        adminCheck: () async => false,
      )));
      await tester.pump();
      expect(find.text(deniedText), findsOneWidget);
      expectNoAdminChrome(tester);

      // An edge swipe from the RTL start (right) edge opens nothing either.
      await tester.dragFrom(
        tester.getTopRight(find.byType(Scaffold).first) + const Offset(-5, 300),
        const Offset(-300, 0),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(AdminNavigationDrawer), findsNothing);
    });

    testWidgets('builds no admin drawer or menu button when isAdmin=false',
        (tester) async {
      await tester.pumpWidget(_wrap(AdminBrandsScreen.testable(
        brandService: _FakeBrandService(),
        isAdmin: false,
      )));
      await tester.pump();
      expectNoAdminChrome(tester);
    });

    testWidgets('an admin gets the drawer, opened from the menu button',
        (tester) async {
      final check = Completer<bool>();
      await tester.pumpWidget(_wrap(AdminBrandsScreen.testable(
        brandService: _FakeBrandService(brands: [brand]),
        adminCheck: () => check.future,
      )));
      check.complete(true);
      await tester.pump();
      await tester.pump();
      expect(scaffoldOf(tester).drawer, isA<AdminNavigationDrawer>());
      expect(scaffoldOf(tester).endDrawer, isNull);

      await tester.tap(find.byIcon(Icons.menu).first);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(AdminNavigationDrawer), findsOneWidget);
    });

    testWidgets(
        'production constructor without a session shows the denied view (ADM-01, #504)',
        (tester) async {
      await tester.pumpWidget(_wrap(AdminBrandsScreen(client: noSessionClient)));
      await tester.pump();
      expect(find.text(deniedText), findsOneWidget);
      expect(find.text(adminHeader), findsNothing);
    });
  });

  group('AdminBrandsScreen — empty state', () {
    testWidgets('shows empty state when no brands', (tester) async {
      await tester.pumpWidget(_wrap(_screen(brands: [])));
      await tester.pump();
      expect(find.text('אין מותגים רשומים'), findsOneWidget);
      expect(find.text('הוסף מותג חדש כדי להתחיל'), findsOneWidget);
    });
  });

  group('AdminBrandsScreen — scaffold background', () {
    testWidgets('Scaffold has theme-aware surface background', (tester) async {
      await tester.pumpWidget(_wrap(_screen()));
      await tester.pump();
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
      // backgroundColor is now colorScheme.surface (theme-aware) — verify it
      // matches the light app theme value, which equals AppColors.surface.
      expect(scaffold.backgroundColor, buildAppTheme().colorScheme.surface);
    });
  });

  group('AdminBrandsScreen — dark mode', () {
    testWidgets('renders under the dark theme without exception (#294)',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: buildDarkAppTheme(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: _screen(),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('AdminBrandsScreen — large text (#454)', () {
    Future<void> pumpAt(WidgetTester tester, double textScale) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_wrap(_screen(
        brands: const [Brand(id: 'b1', name: 'תנובה', isVerified: true)],
      )));
      await tester.pump();
    }

    testWidgets('brand row stays single-row at 1.0x and stacks at 2.0x',
        (tester) async {
      await pumpAt(tester, 1.0);
      expect(
        tester.getTopLeft(find.byType(Switch)).dy,
        lessThan(tester.getBottomLeft(find.text('תנובה')).dy),
      );

      await pumpAt(tester, 2.0);
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.byType(Switch)).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(find.text('תנובה')).dy),
      );
    });
  });
}
