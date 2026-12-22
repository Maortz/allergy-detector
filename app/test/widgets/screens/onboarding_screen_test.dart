import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/screens/onboarding_screen.dart';
import 'package:app/screens/onboarding_step_2_screen.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/theme/app_typography.dart';
import 'package:app/theme/app_colors.dart';
import 'package:app/theme/app_gradients.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/widgets/allergen_card.dart';
import '../../helpers/test_fixtures.dart';

void main() {
  void useTallSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  group('OnboardingScreen Widget Tests', () {
    late UserProfile testProfile;
    late List<Allergen> testAllergens;

    setUp(() {
      testProfile = const UserProfile(
        selectedAllergenIds: {},
        hasCompletedOnboarding: false,
      );
      testAllergens = TestFixtures.sampleAllergens;
    });

    Widget createWidgetUnderTest({
      UserProfile? profile,
      ValueChanged<UserProfile>? onProfileUpdated,
    }) {
      return MaterialApp(
        home: OnboardingScreen(
          allergens: testAllergens,
          userProfile: profile ?? testProfile,
          onProfileUpdated: onProfileUpdated ?? (_) {},
        ),
      );
    }

    testWidgets('displays welcome message in Hebrew', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text('ברוכים הבאים ל-SafeBite'), findsOneWidget);
    });

    testWidgets('welcome headline uses titleLg token (22pt SemiBold)', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      final headline = tester.widget<Text>(
        find.text('ברוכים הבאים ל-SafeBite'),
      );

      expect(headline.style?.fontSize, AppTypography.titleLg.fontSize);
      expect(headline.style?.fontWeight, AppTypography.titleLg.fontWeight);
    });

    testWidgets('displays description text in Hebrew', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(
        find.text('בחרו את האלרגנים שאתם רוצים להימנע מהם ואנחנו נוודא שתמיד תדעו מה בטוח לאכול.'),
        findsOneWidget,
      );
    });

    testWidgets('description text uses bodySm token (14pt Regular)', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      final description = tester.widget<Text>(
        find.text('בחרו את האלרגנים שאתם רוצים להימנע מהם ואנחנו נוודא שתמיד תדעו מה בטוח לאכול.'),
      );

      expect(description.style?.fontSize, AppTypography.bodySm.fontSize);
      expect(description.style?.fontWeight, AppTypography.bodySm.fontWeight);
    });

    testWidgets('displays step indicator in Hebrew', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text('שלב 1 מתוך 2'), findsOneWidget);
    });

    testWidgets('displays allergen selection count in Hebrew', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text('בחרו אלרגנים (0 נבחרו)'), findsOneWidget);
    });

    testWidgets('displays allergen grid with Hebrew labels', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text('גלוטן'), findsOneWidget);
      expect(find.text('חלב'), findsOneWidget);
    });

    testWidgets('displays continue button in Hebrew', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text('המשך'), findsOneWidget);
    });

    testWidgets('displays disclaimer text in Hebrew', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(
        find.text('בלחיצה על המשך, אתם מאשרים כי המידע המוצג באפליקציה אינו מהווה תחליף לייעוץ רפואי'),
        findsOneWidget,
      );
    });

    testWidgets('continue button is disabled when no allergens selected', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      final button = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'המשך'),
      );

      expect(button.onPressed, isNull);
    });

    testWidgets('displays all allergen options', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.byType(SliverGrid), findsOneWidget);
      expect(find.byType(AllergenCard), findsWidgets);
    });

    testWidgets('continue button is enabled when allergens selected', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest(
        profile: const UserProfile(
          selectedAllergenIds: {'1'},
          hasCompletedOnboarding: false,
        ),
      ));

      final button = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'המשך'),
      );

      expect(button.onPressed, isNotNull);
    });

    testWidgets('tapping continue navigates to OnboardingStep2Screen', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest(
        profile: const UserProfile(
          selectedAllergenIds: {'1'},
          hasCompletedOnboarding: false,
        ),
      ));

      await tester.tap(find.text('המשך'));
      await tester.pumpAndSettle();

      expect(find.byType(OnboardingStep2Screen), findsOneWidget);
    });

    testWidgets('displays progress indicator', (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('hero banner is a full-bleed 192 pt band (§4.4)',
        (tester) async {
      useTallSurface(tester);
      await tester.pumpWidget(createWidgetUnderTest());

      final hero = find.byKey(kOnboardingHeroKey);
      expect(hero, findsOneWidget);
      // useTallSurface: 800 wide; the band spans the full width, no margin.
      expect(tester.getSize(hero), const Size(800, 192));
    });

    group('intro placement by text scale (#454)', () {
      const phone = Size(360, 800);
      const headline = 'ברוכים הבאים ל-SafeBite';

      Future<void> pumpOnPhoneAt(WidgetTester tester, double scale) async {
        tester.view.physicalSize = phone;
        tester.view.devicePixelRatio = 1.0;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(createWidgetUnderTest());
      }

      Finder scrollableAbove(String text) => find.ancestor(
            of: find.text(text),
            matching: find.byType(Scrollable),
          );

      void expectFooterOnScreen(WidgetTester tester) {
        expect(tester.takeException(), isNull);
        expect(
          tester.getBottomLeft(find.text('המשך')).dy,
          lessThanOrEqualTo(phone.height),
        );
      }

      testWidgets('intro is fixed above the scrolling grid at 1.0x (spec)',
          (tester) async {
        await pumpOnPhoneAt(tester, 1.0);

        expect(scrollableAbove(headline), findsNothing);
        expect(scrollableAbove('שלב 1 מתוך 2'), findsNothing);
        expect(
          find.ancestor(
            of: find.byType(AllergenCard).first,
            matching: find.byType(Scrollable),
          ),
          findsOneWidget,
        );
        expectFooterOnScreen(tester);
      });

      testWidgets('intro stays fixed without overflow at the threshold scale',
          (tester) async {
        await pumpOnPhoneAt(tester, kOnboardingFixedIntroMaxTextScale);

        expect(scrollableAbove(headline), findsNothing);
        expectFooterOnScreen(tester);
      });

      testWidgets('intro scrolls with the grid at 2.0x; CTA stays on-screen',
          (tester) async {
        await pumpOnPhoneAt(tester, 2.0);

        expect(scrollableAbove(headline), findsOneWidget);
        expectFooterOnScreen(tester);
      });
    });
  });

  group('OnboardingScreen V-Art (OB1–OB4)', () {
    final allergens = <Allergen>[
      const Allergen(id: 'peanuts', nameHe: 'בוטנים', nameEn: 'peanuts'),
      const Allergen(id: 'milk', nameHe: 'חלב', nameEn: 'milk'),
      const Allergen(id: 'eggs', nameHe: 'ביצים', nameEn: 'eggs'),
    ];

    Widget buildSubject() {
      return MaterialApp(
        home: OnboardingScreen(
          allergens: allergens,
          userProfile: const UserProfile(),
          onProfileUpdated: (_) {},
        ),
      );
    }

    testWidgets('OB1: renders SafeBite brand header with close icon at correct RTL positions', (tester) async {
      useTallSurface(tester);
      await tester.pumpWidget(buildSubject());

      expect(find.text('SafeBite'), findsOneWidget);
      expect(find.byIcon(Icons.close), findsOneWidget);

      final brandX = tester.getCenter(find.text('SafeBite')).dx;
      final closeX = tester.getCenter(find.byIcon(Icons.close)).dx;
      expect(brandX, lessThan(closeX));
    });

    for (final (name, buildTheme, base, primary)
        in <(String, ThemeData Function(), Color, Color)>[
      ('light', buildAppTheme, AppColors.primaryContainer, AppColors.primary),
      (
        'dark',
        buildDarkAppTheme,
        AppDarkColors.primaryContainer,
        AppDarkColors.primary,
      ),
    ]) {
      testWidgets(
          'OB2: hero is the brand gradient band, no image asset '
          '($name, #468)', (tester) async {
        useTallSurface(tester);
        final theme = buildTheme();
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: OnboardingScreen(
            allergens: allergens,
            userProfile: const UserProfile(),
            onProfileUpdated: (_) {},
          ),
        ));

        final hero = find.byKey(kOnboardingHeroKey);
        expect(hero, findsOneWidget);

        final fill = tester.widget<ColoredBox>(
          find.descendant(of: hero, matching: find.byType(ColoredBox)),
        );
        expect(fill.color, base);

        final band = tester.widget<DecoratedBox>(
          find.descendant(of: hero, matching: find.byType(DecoratedBox)),
        );
        final gradient = (band.decoration as BoxDecoration).gradient;
        expect(gradient, isA<LinearGradient>());
        expect(gradient, AppGradients.heroScrim(theme.colorScheme));
        expect(gradient!.colors.last, primary);

        // No photo, no placeholder icon (the 1x1 asset is gone).
        expect(find.byType(Image), findsNothing);
        expect(find.byIcon(Icons.shield_outlined), findsNothing);
      });
    }

    testWidgets('OB3: shows the consent-on-tap disclaimer copy', (tester) async {
      useTallSurface(tester);
      await tester.pumpWidget(buildSubject());

      expect(
        find.text('בלחיצה על המשך, אתם מאשרים כי המידע המוצג באפליקציה אינו מהווה תחליף לייעוץ רפואי'),
        findsOneWidget,
      );
      expect(find.textContaining('המידע מבוסס על נתונים גולמיים'), findsNothing);
    });

    testWidgets('OB4: continue button is 48pt tall with radius-12 corners', (tester) async {
      useTallSurface(tester);
      await tester.pumpWidget(buildSubject());

      final continueText = find.text('המשך');
      expect(continueText, findsOneWidget);

      final sizedBox = tester.widget<SizedBox>(
        find.ancestor(of: continueText, matching: find.byType(SizedBox)).first,
      );
      expect(sizedBox.height, 48);

      final button = tester.widget<ElevatedButton>(find.byType(ElevatedButton));
      final shape = button.style!.shape!.resolve({}) as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(12));
    });
  });
}