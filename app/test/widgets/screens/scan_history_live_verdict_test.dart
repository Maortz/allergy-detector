import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/models/recent_scan.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/home_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/scan_history_screen.dart';
import 'package:app/screens/search_scan_screen.dart';
import 'package:app/services/scan_history_service.dart';
import 'package:app/widgets/status_badge.dart';

/// Issue #641: scan history, the home "פעילות אחרונה" feed and the Scan tab's
/// "נסרק לאחרונה" row show the verdict for the current profile and the newest
/// product data, never a verdict frozen at scan time.
///
/// The Scan tab (`SearchScanScreen`, perpetual laser animation) is in the
/// [MainContainer] tree, so those tests pump in a loop instead of
/// `pumpAndSettle`.

final peanutBar = Product(
  id: 'p-peanut',
  nameHe: 'חטיף בוטנים',
  brandNameHe: 'במבה',
  verified: true,
  allergens: [
    ProductAllergen(
      allergenId: 'peanut',
      allergenNameHe: 'בוטנים',
      severity: 'contains',
    ),
  ],
);

const base = UserProfile(
  hasCompletedOnboarding: true,
  productFilterLevel: ProductFilterLevel.showAll,
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Widget _host(UserProfile profile, {ProductsByIdsFetcher? fetch}) =>
    MaterialApp(
      home: MainContainer(
        userProfile: profile,
        allergens: const [],
        onProfileUpdated: (_) {},
        fetchProductsByIds: fetch,
      ),
    );

Product _copy(Product p, {String? nameHe, bool? verified}) => Product(
      id: p.id,
      nameHe: nameHe ?? p.nameHe,
      brandNameHe: p.brandNameHe,
      imageUrl: p.imageUrl,
      allergens: p.allergens,
      verified: verified ?? p.verified,
    );

List<RecentActivity> _homeFeed(WidgetTester tester) =>
    tester.widget<HomeScreen>(find.byType(HomeScreen)).recentActivity!;

List<RecentScan> _scanRow(WidgetTester tester) => tester
    .widget<SearchScanScreen>(find.byType(SearchScanScreen, skipOffstage: false))
    .recentScans!;

AllergenStatus _badge(WidgetTester tester, Finder within) => tester
    .widget<StatusBadge>(
        find.descendant(of: within, matching: find.byType(StatusBadge)))
    .status;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('verdict follows the current profile (#641)', () {
    testWidgets(
        'home feed and Scan recent row show the new verdict after a profile '
        'change, without a new scan', (tester) async {
      await ScanHistoryService.record(peanutBar, base);

      await tester.pumpWidget(_host(base));
      await _settle(tester);
      expect(_homeFeed(tester).single.status, AllergenStatus.safe);
      expect(_scanRow(tester).single.status, AllergenStatus.safe);

      await tester.pumpWidget(
          _host(base.copyWith(selectedAllergenIds: {'peanut'})));
      await _settle(tester);
      expect(_homeFeed(tester).single.status, AllergenStatus.avoid);
      expect(_scanRow(tester).single.status, AllergenStatus.avoid);
      expect(_badge(tester, find.byType(HomeScreen)), AllergenStatus.avoid);
    });

    testWidgets('the home feed filter uses the recomputed verdict',
        (tester) async {
      await ScanHistoryService.record(peanutBar, base);
      const profile = UserProfile(hasCompletedOnboarding: true);
      final onHome = find.descendant(
        of: find.byType(HomeScreen),
        matching: find.text('חטיף בוטנים'),
      );

      await tester.pumpWidget(_host(profile));
      await _settle(tester);
      expect(onHome, findsOneWidget);

      await tester.pumpWidget(
          _host(profile.copyWith(selectedAllergenIds: {'peanut'})));
      await _settle(tester);
      expect(onHome, findsNothing);
    });

    testWidgets('scan history screen shows the verdict for the profile it is '
        'given', (tester) async {
      await ScanHistoryService.record(peanutBar, base);

      await tester.pumpWidget(const MaterialApp(
        home: ScanHistoryScreen(
          userProfile: UserProfile(selectedAllergenIds: {'peanut'}),
        ),
      ));
      await tester.pumpAndSettle();
      expect(_badge(tester, find.byType(ScanHistoryScreen)),
          AllergenStatus.avoid);

      await tester.pumpWidget(const MaterialApp(
        home: ScanHistoryScreen(userProfile: UserProfile()),
      ));
      await tester.pumpAndSettle();
      expect(_badge(tester, find.byType(ScanHistoryScreen)),
          AllergenStatus.safe);
    });

    testWidgets('an entry saved before #641 shows grey on all three surfaces',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'scan_history': jsonEncode([
          {
            'product_id': 'p-old',
            'name_he': 'מוצר ישן',
            'status': 'safe',
            'scanned_at': '2026-01-01T12:00:00.000Z',
          },
        ]),
      });

      await tester.pumpWidget(_host(base));
      await _settle(tester);
      expect(_homeFeed(tester).single.status, AllergenStatus.unchecked);
      expect(_scanRow(tester).single.status, AllergenStatus.unchecked);

      await tester.pumpWidget(const MaterialApp(
        home: ScanHistoryScreen(userProfile: base),
      ));
      await tester.pumpAndSettle();
      expect(_badge(tester, find.byType(ScanHistoryScreen)),
          AllergenStatus.unchecked);
      expect(find.text('בטוח'), findsNothing);
    });
  });

  group('server refresh (#641)', () {
    testWidgets('MainContainer refreshes every entry in one request',
        (tester) async {
      final milkDrink = Product(
        id: 'p-milk',
        nameHe: 'משקה חלב',
        verified: true,
        allergens: [
          ProductAllergen(
            allergenId: 'milk',
            allergenNameHe: 'חלב',
            severity: 'contains',
          ),
        ],
      );
      await ScanHistoryService.record(peanutBar, base);
      await ScanHistoryService.record(milkDrink, base);
      final calls = <List<String>>[];
      Future<List<Product>> fetch(List<String> ids) async {
        calls.add(ids);
        return [
          _copy(peanutBar, verified: false),
          _copy(milkDrink, verified: false),
        ];
      }

      await tester.pumpWidget(_host(base, fetch: fetch));
      await _settle(tester);

      expect(calls, hasLength(1));
      expect(calls.single, containsAll(['p-peanut', 'p-milk']));
      expect(_homeFeed(tester).map((a) => a.status),
          everyElement(AllergenStatus.unchecked));
    });

    testWidgets('offline, MainContainer keeps the verdict from the saved '
        'allergens', (tester) async {
      await ScanHistoryService.record(peanutBar, base);

      await tester.pumpWidget(_host(
        base.copyWith(selectedAllergenIds: {'peanut'}),
        fetch: (_) async => throw Exception('offline'),
      ));
      await _settle(tester);

      expect(_homeFeed(tester).single.status, AllergenStatus.avoid);
      expect(_scanRow(tester).single.status, AllergenStatus.avoid);
    });

    testWidgets('ScanHistoryScreen shows refreshed data', (tester) async {
      await ScanHistoryService.record(peanutBar, base);

      await tester.pumpWidget(MaterialApp(
        home: ScanHistoryScreen(
          userProfile: const UserProfile(),
          fetchProductsByIds: (_) async => [
            _copy(peanutBar, nameHe: 'חטיף בוטנים חדש', verified: false),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('חטיף בוטנים חדש'), findsOneWidget);
      expect(_badge(tester, find.byType(ScanHistoryScreen)),
          AllergenStatus.unchecked);
    });
  });
}
