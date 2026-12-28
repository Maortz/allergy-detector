import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app/core/app_services.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/models/product.dart';
import 'package:app/models/product_verdict.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/scan_history_screen.dart';
import 'package:app/screens/saved_products_screen.dart';
import 'package:app/screens/my_reviews_screen.dart';
import 'package:app/screens/help_center_screen.dart';
import 'package:app/screens/about_screen.dart';
import 'package:app/screens/app_preferences_screen.dart';
import 'package:app/screens/contribution_history_screen.dart';
import 'package:app/screens/help_tips_screen.dart';
import 'package:app/screens/scan_instructions_screen.dart';
import 'package:app/screens/active_discussion_screen.dart';
import 'package:app/screens/weekly_tip_screen.dart';
import 'package:app/models/user_profile.dart';

Widget _wrap(Widget child) => MaterialApp(home: child);

class _NoAi extends E2EAppServices {
  @override
  bool get isIssueAiConfigured => false;
}

class _NoGitHub extends E2EAppServices {
  @override
  bool get isGitHubIssueConfigured => false;
}

Widget _scoped(AppServices s, Widget child) =>
    AppServicesScope(services: s, child: MaterialApp(home: child));

void main() {
  group('ScanHistoryScreen', () {
    testWidgets('renders title and empty-state copy', (tester) async {
      // History is loaded async from ScanHistoryService (SharedPreferences);
      // an empty store resolves to the no-scans empty state.
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(_wrap(const ScanHistoryScreen(userProfile: UserProfile())));
      await tester.pumpAndSettle();
      expect(find.text('היסטוריית סריקה'), findsOneWidget);
      expect(find.text('אין סריקות עדיין'), findsOneWidget);
      expect(find.byIcon(Icons.history), findsOneWidget);
    });
  });

  group('SavedProductsScreen', () {
    testWidgets('renders empty-state copy when no favorites are saved',
        (tester) async {
      // SavedProductsScreen loads async from FavoritesService
      // (SharedPreferences); an empty store resolves to the empty state.
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(_wrap(const SavedProductsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('מוצרים שמורים'), findsOneWidget);
      expect(find.text('אין מוצרים שמורים'), findsOneWidget);
      expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
    });

    testWidgets('renders a tile per saved favorite', (tester) async {
      SharedPreferences.setMockInitialValues({
        'favorite_products': jsonEncode([
          {
            'product_id': 'p1',
            'name_he': 'חלב סויה',
            'brand_name_he': 'מותג א',
            'image_url': null,
            'added_at': '2026-06-01T10:00:00.000Z',
          },
          {
            'product_id': 'p2',
            'name_he': 'לחם ללא גלוטן',
            'brand_name_he': null,
            'image_url': null,
            'added_at': '2026-06-02T10:00:00.000Z',
          },
        ]),
      });
      await tester.pumpWidget(_wrap(const SavedProductsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('אין מוצרים שמורים'), findsNothing);
      expect(find.text('חלב סויה'), findsOneWidget);
      expect(find.text('מותג א'), findsOneWidget);
      expect(find.text('לחם ללא גלוטן'), findsOneWidget);
    });

    testWidgets('tapping a saved product navigates to ProductDetails',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'favorite_products': jsonEncode([
          {
            'product_id': 'p1',
            'name_he': 'חלב סויה',
            'brand_name_he': 'מותג א',
            'image_url': null,
            'added_at': '2026-06-01T10:00:00.000Z',
          },
        ]),
      });

      var resolvedId = '';
      await tester.pumpWidget(_wrap(SavedProductsScreen(
        productResolver: (id) async {
          resolvedId = id;
          return Product(
            id: id,
            nameHe: 'חלב סויה',
            brandNameHe: 'מותג א',
            allergens: const [],
          );
        },
      )));
      await tester.pumpAndSettle();

      await tester.tap(find.text('חלב סויה'));
      await tester.pumpAndSettle();

      // The injected resolver was asked for the tapped product id, and the
      // details screen (its title widget) is now on screen.
      expect(resolvedId, 'p1');
      expect(find.byType(ProductDetailsScreen), findsOneWidget);
    });
  });

  group('MyReviewsScreen', () {
    testWidgets('renders title and empty-state copy', (tester) async {
      // Reviews load async from MyReviewsService; an empty result resolves to
      // the no-reviews empty state.
      await tester.pumpWidget(
          _wrap(MyReviewsScreen(loadReviews: () async => const [])));
      await tester.pump();
      expect(find.text('ביקורות שלי'), findsOneWidget);
      expect(find.text('עדיין לא כתבת ביקורות'), findsOneWidget);
    });
  });

  group('HelpCenterScreen', () {
    testWidgets('renders FAQ section and questions', (tester) async {
      await tester.pumpWidget(_wrap(const HelpCenterScreen()));
      expect(find.text('מרכז עזרה'), findsOneWidget);
      expect(find.text('שאלות נפוצות'), findsOneWidget);
      expect(find.text('איך סורקים מוצר?'), findsOneWidget);
    });

    testWidgets('expanding a question reveals its answer', (tester) async {
      await tester.pumpWidget(_wrap(const HelpCenterScreen()));
      expect(
        find.textContaining('פתח את לשונית הסריקה'),
        findsNothing,
      );
      await tester.tap(find.text('איך סורקים מוצר?'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('פתח את לשונית הסריקה'),
        findsOneWidget,
      );
    });

    testWidgets('status-colour answer explains the grey unchecked state (#675)',
        (tester) async {
      await tester.pumpWidget(_wrap(const HelpCenterScreen()));
      await tester.tap(find.text('מה המשמעות של צבעי הסטטוס?'));
      await tester.pumpAndSettle();

      final answer = find.textContaining('ירוק = בטוח');
      expect(answer, findsOneWidget);
      final text = tester.widget<Text>(answer).data!;
      expect(text, contains('כתום = ייתכנו עקבות (זהירות)'));
      expect(
        text,
        contains('אדום = מכיל אלרגן שסימנת והאפליקציה ממליצה להימנע'),
      );
      expect(text, contains('אפור = ${ProductVerdict.uncheckedLabel}: '));
      expect(text, contains(ProductVerdict.uncheckedPageNote));
    });

    testWidgets('contact button calls onContactTap', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(HelpCenterScreen(onContactTap: () => tapped = true)),
      );
      await tester.tap(find.text('פנה אלינו'));
      expect(tapped, isTrue);
    });

    testWidgets('the AI entry shows and works when the assistant is configured',
        (tester) async {
      var tapped = false;
      await tester.pumpWidget(_scoped(
        E2EAppServices(),
        HelpCenterScreen(onReportIssueTap: () => tapped = true),
      ));
      expect(find.text('דווח על תקלה או הצעה'), findsOneWidget);
      await tester.tap(find.text('דווח על תקלה או הצעה'));
      expect(tapped, isTrue);
    });

    for (final (name, services) in [
      ('Gemini key', _NoAi()),
      ('GitHub token', _NoGitHub()),
    ]) {
      testWidgets('the AI entry is hidden without the $name (#707)',
          (tester) async {
        await tester.pumpWidget(_scoped(
          services,
          HelpCenterScreen(onReportIssueTap: () {}, onContactTap: () {}),
        ));
        expect(find.text('דווח על תקלה או הצעה'), findsNothing);
        expect(find.text('פנה אלינו'), findsOneWidget);
      });
    }
  });

  group('AboutScreen', () {
    testWidgets('renders app name, sections and the PackageInfo version',
        (tester) async {
      // Drive the real PackageInfo.fromPlatform() path with a mocked version
      // so the assertion fails if the widget ever reverts to a literal.
      PackageInfo.setMockInitialValues(
        appName: 'app',
        packageName: 'com.example.app',
        version: '9.8.7',
        buildNumber: '42',
        buildSignature: '',
      );

      await tester.pumpWidget(_wrap(const AboutScreen()));
      // Version row is omitted until PackageInfo resolves (async).
      expect(find.text('גרסה 9.8.7'), findsNothing);

      await tester.pumpAndSettle();

      expect(find.text('אודות'), findsOneWidget);
      expect(find.text(AboutScreen.appName), findsOneWidget);
      expect(find.text('גרסה 9.8.7'), findsOneWidget);
      expect(find.text('אודות האפליקציה'), findsOneWidget);
      expect(find.text('הצהרת אחריות'), findsOneWidget);
    });
  });

  group('AppPreferencesScreen', () {
    testWidgets('renders section headings', (tester) async {
      // Preferences load async from SharedPreferences; settle past the loader.
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(_wrap(const AppPreferencesScreen()));
      await tester.pumpAndSettle();
      expect(find.text('העדפות אפליקציה'), findsOneWidget);
      expect(find.text('התראות'), findsOneWidget);
      expect(find.text('נתונים'), findsOneWidget);
    });
  });

  group('ContributionHistoryScreen', () {
    testWidgets('renders title and empty-state copy', (tester) async {
      // Contributions load async from MyReviewsService; an empty result
      // resolves to the no-contributions empty state.
      await tester.pumpWidget(_wrap(
          ContributionHistoryScreen(loadContributions: () async => const [])));
      await tester.pump();
      expect(find.text('היסטוריית תרומות'), findsOneWidget);
      expect(find.text('עדיין לא תרמת לקהילה'), findsOneWidget);
      expect(find.byIcon(Icons.volunteer_activism), findsOneWidget);
    });
  });

  group('HelpTipsScreen', () {
    testWidgets('renders title and tip headings', (tester) async {
      await tester.pumpWidget(_wrap(const HelpTipsScreen()));
      expect(find.text('טיפים לבטיחות'), findsOneWidget);
      expect(
        find.text('בדוק תמיד את רשימת הרכיבים המלאה'),
        findsOneWidget,
      );
    });
  });

  group('ScanInstructionsScreen', () {
    testWidgets('renders title and numbered steps', (tester) async {
      await tester.pumpWidget(_wrap(const ScanInstructionsScreen()));
      expect(find.text('הוראות סריקה'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
      expect(find.text('פתח את לשונית הסריקה'), findsOneWidget);
    });
  });

  group('ActiveDiscussionScreen', () {
    testWidgets('renders title and badge', (tester) async {
      await tester.pumpWidget(_wrap(const ActiveDiscussionScreen()));
      expect(find.text('דיון פעיל'), findsNWidgets(2));
      expect(
        find.textContaining('תחליפי חלב חדשים'),
        findsOneWidget,
      );
    });
  });

  group('WeeklyTipScreen', () {
    testWidgets('renders title and bullets', (tester) async {
      await tester.pumpWidget(_wrap(const WeeklyTipScreen()));
      expect(find.text('טיפ השבוע'), findsNWidgets(2));
      expect(
        find.textContaining('איך לקרוא תוויות'),
        findsOneWidget,
      );
    });
  });
}
