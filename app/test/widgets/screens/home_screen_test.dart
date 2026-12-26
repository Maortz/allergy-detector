import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/screens/home_screen.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/allergen_catalog_status.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/widgets/skeleton_box.dart';
import 'package:app/theme/app_colors.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/widgets/allergen_chip.dart';
import '../../helpers/test_fixtures.dart';

// Explicit sample feed for the filter tests (the mock fallback was removed in
// #261 — callers now always supply real activity).
const _sampleActivity = [
  RecentActivity(
    name: 'חלב שולו 5%',
    brand: 'שולו',
    time: 'לפני 2 שעות',
    status: AllergenStatus.safe,
  ),
  RecentActivity(
    name: 'לחם מחמצת',
    brand: 'לחמייה',
    time: 'אתמול',
    status: AllergenStatus.caution,
  ),
  RecentActivity(
    name: 'שוקולד מריר',
    brand: 'פרלינה',
    time: 'לפני 3 ימים',
    status: AllergenStatus.avoid,
  ),
];

void main() {
  group('HomeScreen Widget Tests', () {
    late UserProfile testProfile;
    late List<Allergen> testAllergens;

    setUp(() {
      testProfile = TestFixtures.sampleProfile;
      testAllergens = TestFixtures.sampleAllergens;
    });

    Widget createWidgetUnderTest({
      int navIndex = 0,
      VoidCallback? onScanTap,
      ValueChanged<int>? onNavIndexChanged,
      ValueChanged<UserProfile>? onProfileUpdated,
      UserProfile? profile,
      List<RecentActivity>? recentActivity,
      bool isLoading = false,
      ThemeData? theme,
      List<Allergen>? allergens,
      AllergenCatalogStatus catalogStatus = AllergenCatalogStatus.ready,
      VoidCallback? onRetryCatalog,
    }) {
      return MaterialApp(
        theme: theme,
        home: Scaffold(
          body: HomeScreen(
            userProfile: profile ?? testProfile,
            allergens: allergens ?? testAllergens,
            onProfileUpdated: onProfileUpdated ?? (_) {},
            onScanTap: onScanTap ?? () {},
            currentNavIndex: navIndex,
            onNavIndexChanged: onNavIndexChanged ?? (_) {},
            recentActivity: recentActivity,
            isLoading: isLoading,
            catalogStatus: catalogStatus,
            onRetryCatalog: onRetryCatalog,
          ),
        ),
      );
    }

    testWidgets('displays greeting based on time of day', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      final hour = DateTime.now().hour;
      String expectedGreeting;
      if (hour < 5) {
        expectedGreeting = 'ערב טוב';
      } else if (hour < 12) {
        expectedGreeting = 'בוקר טוב';
      } else if (hour < 17) {
        expectedGreeting = 'צהריים טובים';
      } else {
        expectedGreeting = 'ערב טוב';
      }

      expect(find.text('$expectedGreeting!'), findsOneWidget);
    });

    testWidgets('greets "שלום, משתמש" when no display name is set (HD1)',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text('שלום, משתמש'), findsOneWidget);
    });

    testWidgets('greets the display name with "שלום," (HD1)', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest(
        profile: testProfile.copyWith(displayName: 'דניאל'),
      ));
      expect(find.text('שלום, דניאל'), findsOneWidget);
      expect(find.text('דניאל'), findsNothing);
    });

    testWidgets(
        'status, count label and chips sit in the white hero card (HD2-HD4)',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest(theme: buildAppTheme()));
      final card = find.byKey(HomeScreen.heroCardKey);
      expect(card, findsOneWidget);
      for (final text in [
        'הפרופיל שלך פעיל',
        'ניטור פעיל של 2 אלרגנים',
        'גלוטן',
        'חלב',
      ]) {
        expect(find.descendant(of: card, matching: find.text(text)),
            findsOneWidget);
      }
      // The greeting stays above the card (code + art).
      expect(find.descendant(of: card, matching: find.text('שלום, משתמש')),
          findsNothing);

      final deco = tester.widget<Container>(card).decoration! as BoxDecoration;
      final theme = buildAppTheme();
      expect(deco.color, theme.colorScheme.surfaceContainerLowest);
      expect(deco.color, isNot(AppColorsExt.light().safeBackground));
      expect(deco.borderRadius, BorderRadius.circular(12));
      expect(deco.border, isNotNull);
      expect(deco.boxShadow, isNotEmpty);
    });

    testWidgets('count label counts rendered chips, not unknown ids (HD4)',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest(
        profile: testProfile.copyWith(selectedAllergenIds: {'1', '2', 'missing'}),
      ));
      expect(find.byType(AllergenChip), findsNWidgets(2));
      expect(find.text('ניטור פעיל של 2 אלרגנים'), findsOneWidget);
    });

    testWidgets('single allergen reads "אלרגן אחד" (HD4)', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest(
        profile: testProfile.copyWith(selectedAllergenIds: {'1'}),
      ));
      expect(find.text('ניטור פעיל של אלרגן אחד'), findsOneWidget);
    });

    testWidgets('no allergens: no count label, empty copy instead (HD4)',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest(
        profile: testProfile.copyWith(selectedAllergenIds: <String>{}),
      ));
      expect(find.textContaining('ניטור פעיל'), findsNothing);
      expect(find.text('לא נבחרו אלרגנים'), findsOneWidget);
    });

    testWidgets('selected allergens, catalog unavailable: says so and offers "נסה שוב" (#692)',
        (tester) async {
      var retries = 0;
      await tester.pumpWidget(createWidgetUnderTest(
        allergens: const [],
        catalogStatus: AllergenCatalogStatus.unavailable,
        onRetryCatalog: () => retries++,
      ));
      final card = find.byKey(HomeScreen.heroCardKey);
      expect(find.descendant(of: card, matching: find.byKey(HomeScreen.catalogUnavailableKey)),
          findsOneWidget);
      expect(find.text('לא ניתן לטעון את רשימת האלרגנים'), findsOneWidget);
      expect(find.text('האלרגנים שבחרת שמורים במכשיר ויוצגו כאן כשהחיבור יחזור.'), findsOneWidget);
      expect(find.text('הפרופיל שלך פעיל'), findsOneWidget);
      expect(find.text('לא נבחרו אלרגנים'), findsNothing);
      expect(find.byKey(HomeScreen.selectionNotInCatalogKey), findsNothing);
      // Tap by text: `TextButton.icon` may build a private TextButton subclass,
      // which `find.widgetWithText(TextButton, …)` (exact type) does not match.
      await tester.tap(find.text('נסה שוב'));
      expect(retries, 1);
    });

    testWidgets('without a retry callback the unavailable state has no button (#692)',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest(
        allergens: const [],
        catalogStatus: AllergenCatalogStatus.unavailable,
      ));
      expect(find.byKey(HomeScreen.catalogUnavailableKey), findsOneWidget);
      expect(find.text('נסה שוב'), findsNothing);
    });

    testWidgets('selected allergens, catalog loading: chip skeleton, never "לא נבחרו אלרגנים" (#692)',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest(
        allergens: const [],
        catalogStatus: AllergenCatalogStatus.loading,
      ));
      expect(find.byKey(HomeScreen.catalogLoadingKey), findsOneWidget);
      expect(find.text('הפרופיל שלך פעיל'), findsOneWidget);
      expect(find.text('לא נבחרו אלרגנים'), findsNothing);
      expect(find.byKey(HomeScreen.catalogUnavailableKey), findsNothing);
    });

    testWidgets('nothing selected reads "לא נבחרו אלרגנים" even when the catalog is unavailable (#692)',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest(
        profile: testProfile.copyWith(selectedAllergenIds: <String>{}),
        allergens: const [],
        catalogStatus: AllergenCatalogStatus.unavailable,
      ));
      expect(find.text('לא נבחרו אלרגנים'), findsOneWidget);
      expect(find.byKey(HomeScreen.catalogUnavailableKey), findsNothing);
    });

    testWidgets(
        'selected ids missing from a loaded catalog: "no longer available", no retry, '
        'never "לא נבחרו אלרגנים" (#692, #695)', (tester) async {
      var retries = 0;
      await tester.pumpWidget(createWidgetUnderTest(
        profile: testProfile.copyWith(selectedAllergenIds: {'missing'}),
        catalogStatus: AllergenCatalogStatus.ready,
        onRetryCatalog: () => retries++,
      ));
      final card = find.byKey(HomeScreen.heroCardKey);
      expect(
          find.descendant(
              of: card, matching: find.byKey(HomeScreen.selectionNotInCatalogKey)),
          findsOneWidget);
      expect(find.text('האלרגנים שבחרת אינם זמינים עוד'), findsOneWidget);
      expect(find.text('אפשר לבחור אותם מחדש ב"נהל אלרגיות".'), findsOneWidget);
      expect(find.text('הפרופיל שלך פעיל'), findsOneWidget);
      expect(find.text('לא נבחרו אלרגנים'), findsNothing);
      expect(find.byKey(HomeScreen.catalogUnavailableKey), findsNothing);
      expect(find.text('לא ניתן לטעון את רשימת האלרגנים'), findsNothing);
      expect(find.text('נסה שוב'), findsNothing);
      expect(retries, 0);
    });

    testWidgets(
        'quick-scan band: primaryContainer, photo_camera, forward chevron (HD5)',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest(theme: buildAppTheme()));
      final band = find.byKey(HomeScreen.quickScanBandKey);
      expect(
          find.descendant(of: band, matching: find.byIcon(Icons.photo_camera)),
          findsOneWidget);
      expect(
          find.descendant(of: band, matching: find.byIcon(Icons.chevron_right)),
          findsOneWidget);
      expect(find.byIcon(Icons.qr_code_scanner), findsNothing);
      expect(find.byIcon(Icons.arrow_forward_ios), findsNothing);
      final deco = tester.widget<Container>(band).decoration! as BoxDecoration;
      expect(deco.color, buildAppTheme().colorScheme.primaryContainer);
    });

    testWidgets('displays safety status card with Hebrew text', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text('הפרופיל שלך פעיל'), findsOneWidget);
    });

    testWidgets('displays quick scan card with Hebrew text', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text('סריקה מהירה'), findsOneWidget);
      expect(find.text('בדוק מוצר חדש עכשיו'), findsOneWidget);
    });

    testWidgets('displays recent activity section with Hebrew text', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text('פעילות אחרונה'), findsOneWidget);
    });

    testWidgets('no longer renders the mock statistics section', (tester) async {
      // The hardcoded bento-grid statistics block was removed in #135 (mock
      // data has no real backing). Guard that it stays gone.
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text('סטטיסטיקות'), findsNothing);
      expect(find.text('סריקות היום'), findsNothing);
      expect(find.text('בטוחים'), findsNothing);
    });



    testWidgets('calls onScanTap when quick scan card is tapped', (tester) async {
      bool scanTapped = false;

      await tester.pumpWidget(createWidgetUnderTest(
        onScanTap: () => scanTapped = true,
      ));

      await tester.tap(find.text('סריקה מהירה'));
      await tester.pump();

      expect(scanTapped, isTrue);
    });

    testWidgets('displays selected allergens in safety status card', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text('גלוטן'), findsOneWidget);
      expect(find.text('חלב'), findsOneWidget);
    });

    group('recent activity respects productFilterLevel (#41)', () {
      // Explicit sample feed items (supplied via recentActivity):
      //   safe    → 'חלב שולו 5%'
      //   caution → 'לחם מחמצת'
      //   avoid   → 'שוקולד מריר'

      testWidgets('showAll shows every item (no hiding)', (tester) async {
        await tester.pumpWidget(createWidgetUnderTest(
          recentActivity: _sampleActivity,
          profile: testProfile.copyWith(
            productFilterLevel: ProductFilterLevel.showAll,
          ),
        ));

        expect(find.text('חלב שולו 5%'), findsOneWidget);
        expect(find.text('לחם מחמצת'), findsOneWidget);
        expect(find.text('שוקולד מריר'), findsOneWidget);
        expect(find.text('אין מוצרים העונים על המסנן'), findsNothing);
      });

      testWidgets('cautionAndAbove hides the avoid item', (tester) async {
        await tester.pumpWidget(createWidgetUnderTest(
          recentActivity: _sampleActivity,
          profile: testProfile.copyWith(
            productFilterLevel: ProductFilterLevel.cautionAndAbove,
          ),
        ));

        expect(find.text('חלב שולו 5%'), findsOneWidget);
        expect(find.text('לחם מחמצת'), findsOneWidget);
        expect(find.text('שוקולד מריר'), findsNothing);
      });

      testWidgets('safeOnly hides caution + avoid items', (tester) async {
        await tester.pumpWidget(createWidgetUnderTest(
          recentActivity: _sampleActivity,
          profile: testProfile.copyWith(
            productFilterLevel: ProductFilterLevel.safeOnly,
          ),
        ));

        expect(find.text('חלב שולו 5%'), findsOneWidget);
        expect(find.text('לחם מחמצת'), findsNothing);
        expect(find.text('שוקולד מריר'), findsNothing);
      });

      testWidgets('re-renders when the profile updates to a stricter level',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest(
          recentActivity: _sampleActivity,
          profile: testProfile.copyWith(
            productFilterLevel: ProductFilterLevel.showAll,
          ),
        ));
        expect(find.text('שוקולד מריר'), findsOneWidget);

        // Parent updates the profile — IndexedStack would rebuild children.
        await tester.pumpWidget(createWidgetUnderTest(
          recentActivity: _sampleActivity,
          profile: testProfile.copyWith(
            productFilterLevel: ProductFilterLevel.safeOnly,
          ),
        ));

        expect(find.text('חלב שולו 5%'), findsOneWidget);
        expect(find.text('לחם מחמצת'), findsNothing);
        expect(find.text('שוקולד מריר'), findsNothing);
      });
    });

    group('Tier 2 state variants', () {
      testWidgets('empty recentActivity renders the no-scans empty state',
          (tester) async {
        await tester.pumpWidget(
          createWidgetUnderTest(recentActivity: const []),
        );

        expect(find.text('טרם סרקת מוצרים'), findsOneWidget);
        expect(find.text('הסריקות שתבצע יופיעו כאן'), findsOneWidget);
        // The mock fallback rows are gone.
        expect(find.text('חלב שולו 5%'), findsNothing);
      });

      testWidgets('isLoading renders shimmer skeletons', (tester) async {
        await tester.pumpWidget(createWidgetUnderTest(isLoading: true));

        expect(find.byType(SkeletonBox), findsAtLeastNWidgets(1));
        // Loading masks both the safety card and the activity rows.
        expect(find.text('הפרופיל שלך פעיל'), findsNothing);
        expect(find.text('חלב שולו 5%'), findsNothing);
        expect(find.byKey(HomeScreen.heroCardKey), findsOneWidget);
        expect(
            find.descendant(
                of: find.byKey(HomeScreen.heroCardKey),
                matching: find.byType(SkeletonBox)),
            findsAtLeastNWidgets(1));
        expect(find.text('שלום, משתמש'), findsOneWidget); // greeting stays visible
      });

      testWidgets(
          'activity present but filtered out renders the filter empty state',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest(
          profile: testProfile.copyWith(
            productFilterLevel: ProductFilterLevel.safeOnly,
          ),
          recentActivity: const [
            RecentActivity(
              name: 'במבה',
              brand: 'אסם',
              time: 'היום',
              status: AllergenStatus.avoid,
            ),
          ],
        ));

        expect(find.text('אין מוצרים העונים על המסנן'), findsOneWidget);
        // Distinct from the no-scans state.
        expect(find.text('טרם סרקת מוצרים'), findsNothing);
      });
    });

    testWidgets('renders under the dark theme without exception (#291)',
        (tester) async {
      await tester.pumpWidget(
        createWidgetUnderTest(theme: buildDarkAppTheme()),
      );

      expect(tester.takeException(), isNull);
      // Greeting + quick-scan CTA still render under dark theme.
      expect(find.text('סריקה מהירה'), findsOneWidget);
    });
  });
}
