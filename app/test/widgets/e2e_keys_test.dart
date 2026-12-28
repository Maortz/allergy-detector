import 'package:app/core/app_keys.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/core/e2e_config.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/allergen_declaration.dart';
import 'package:app/models/pending_review.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/admin_navigation_drawer.dart';
import 'package:app/screens/ai_feedback_screen.dart';
import 'package:app/screens/community_review_screen.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/feedback_screen.dart';
import 'package:app/screens/onboarding_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/search_screen.dart';
import 'package:app/services/device_context_service.dart';
import 'package:app/services/product_service.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/widgets/bottom_nav_bar.dart';
import 'package:app/widgets/e2e_target.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/test_fixtures.dart';

/// Issue #430: stable Keys + Semantics identifiers for E2E suites.
Finder k(String id) => find.byKey(ValueKey<String>(id));

/// The semantics tree of the first view as text, with the per-pump
/// `SemanticsNode#<id>` numbers stripped so two pumps can be compared.
String _semanticsSnapshot(WidgetTester tester) {
  final root = tester.binding.renderViews.first.owner!.semanticsOwner!
      .rootSemanticsNode!;
  return root.toStringDeep().replaceAll(RegExp(r'#\d+'), '');
}

class _FakeProductService extends ProductService {
  _FakeProductService()
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  @override
  Future<List<Product>> searchProducts(
    String query, {
    int page = 0,
    int limit = 20,
  }) async =>
      const [Product(id: 'p1', nameHe: 'מוצר')];
}

class _StubDeviceContextService extends DeviceContextService {
  @override
  Future<DeviceContext> gather() async => DeviceContext.unknown;
}

const _localizations = [
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

void main() {
  group('E2ETarget', () {
    Widget target() => const MaterialApp(
      home: Center(
        child: E2ETarget(
          id: 'x.y',
          child: SizedBox(width: 40, height: 20),
        ),
      ),
    );

    testWidgets('exposes a ValueKey; semantics identifier only in E2E mode',
        (tester) async {
      await tester.pumpWidget(target());
      expect(find.byKey(const ValueKey<String>('x.y')), findsOneWidget);
      expect(
        find.bySemanticsIdentifier('x.y'),
        E2EConfig.enabled ? findsOneWidget : findsNothing,
      );
    });

    testWidgets(
      'leaves the production semantics tree unchanged',
      (tester) async {
        final handle = tester.ensureSemantics();

        Widget app(Widget button) => MaterialApp(
          home: Center(child: button),
        );
        final button = ElevatedButton(
          onPressed: () {},
          child: const Text('כפתור'),
        );

        await tester.pumpWidget(app(button));
        final bare = _semanticsSnapshot(tester);

        await tester.pumpWidget(app(E2ETarget(id: 'x.y', child: button)));
        final wrapped = _semanticsSnapshot(tester);
        handle.dispose();

        expect(wrapped, bare);
      },
      skip: E2EConfig.enabled,
    );

    testWidgets('does not change layout', (tester) async {
      await tester.pumpWidget(target());
      final keyed = find.byKey(const ValueKey<String>('x.y'));
      expect(tester.getSize(keyed), const Size(40, 20));
      expect(
        tester.getTopLeft(keyed),
        tester.getTopLeft(find.byType(SizedBox).last),
      );
    });

    test('AppKeys ids are stable', () {
      expect(AppKeys.productStatus('avoid'), 'product.status.avoid');
      expect(AppKeys.wizardStep(3), 'wizard.step.3');
      expect(AppKeys.navScan, 'nav.scan');
    });
  });

  group('flow widgets carry E2E keys', () {
    testWidgets('nav', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: BottomNavBar(currentIndex: 0, onTap: (_) {}),
          ),
        ),
      );
      expect(k(AppKeys.navHome), findsOneWidget);
      expect(k(AppKeys.navScan), findsOneWidget);
      expect(k(AppKeys.navCommunity), findsOneWidget);
      expect(k(AppKeys.navFavorites), findsOneWidget);
      expect(
        find.bySemanticsIdentifier(AppKeys.navScan),
        E2EConfig.enabled ? findsOneWidget : findsNothing,
      );
    });

    testWidgets('onboarding', (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: OnboardingScreen(
            allergens: TestFixtures.sampleAllergens,
            userProfile: const UserProfile(),
            onProfileUpdated: (_) {},
          ),
        ),
      );
      expect(k(AppKeys.onboardingAllergen('1')), findsOneWidget);
      expect(k(AppKeys.onboardingContinue), findsOneWidget);

      // OnboardingScreen copies the profile into state in initState, so the
      // selection is made by tapping the keyed card (as an E2E suite would).
      await tester.tap(k(AppKeys.onboardingAllergen('1')));
      await tester.pump();
      await tester.tap(k(AppKeys.onboardingContinue));
      await tester.pumpAndSettle();
      expect(k(AppKeys.onboardingFinish), findsOneWidget);
    });

    testWidgets('drawers', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: DrawerUserScreen(onDestinationSelected: (_) {})),
      );
      expect(k(AppKeys.userDrawerRow('scanHistory')), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdminNavigationDrawer(
              onDestinationSelected: (_) {},
              onLogout: () {},
            ),
          ),
        ),
      );
      expect(k(AppKeys.adminDrawerRow('dashboard')), findsOneWidget);
    });

    testWidgets('product status, favorite and report', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        MaterialApp(
          home: ProductDetailsScreen(
            product: TestFixtures.sampleProduct,
            userProfile: TestFixtures.sampleProfile,
          ),
        ),
      );
      await tester.pump();
      expect(k(AppKeys.productStatus('avoid')), findsOneWidget);
      expect(k(AppKeys.productFavorite), findsOneWidget);
      await tester.scrollUntilVisible(k(AppKeys.productReport), 200);
      expect(k(AppKeys.productReport), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: ProductDetailsScreen(
            product: TestFixtures.createProduct(verified: true),
            userProfile: TestFixtures.sampleProfile,
          ),
        ),
      );
      await tester.pump();
      expect(k(AppKeys.productStatus('safe')), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: ProductDetailsScreen(
            product: TestFixtures.createProduct(),
            userProfile: TestFixtures.sampleProfile,
          ),
        ),
      );
      await tester.pump();
      expect(k(AppKeys.productStatus('unchecked')), findsOneWidget);
    });

    testWidgets('search', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        MaterialApp(
          home: SearchScreenContent(
            userProfile: const UserProfile(),
            allergens: const <Allergen>[],
            onProfileUpdated: (_) {},
            productService: _FakeProductService(),
            isRemovedBarcode: (_) async => false,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(k(AppKeys.searchField), findsOneWidget);
      expect(k(AppKeys.searchResultRow('p1')), findsOneWidget);
    });

    testWidgets('wizard', (tester) async {
      await tester.pumpWidget(
        AppServicesScope(
          services: E2EAppServices(),
          child: MaterialApp(
            localizationsDelegates: _localizations,
            home: AddProductWizard(
              allergens: TestFixtures.sampleAllergens,
              brands: const ['תנובה'],
            ),
          ),
        ),
      );
      expect(k(AppKeys.wizardStep(1)), findsOneWidget);
      expect(k(AppKeys.wizardBarcode), findsOneWidget);
      expect(k(AppKeys.wizardName), findsOneWidget);
      expect(k(AppKeys.wizardBrand), findsOneWidget);
      expect(k(AppKeys.wizardContinue), findsOneWidget);

      final state = tester.state<AddProductWizardState>(
        find.byType(AddProductWizard),
      );
      state.goToStepForTest(3);
      await tester.pump();
      expect(k(AppKeys.wizardStep(3)), findsOneWidget);
      expect(k(AppKeys.wizardContainsAllergen('1')), findsOneWidget);
      expect(k(AppKeys.wizardBack), findsOneWidget);

      state.goToStepForTest(4);
      await tester.pump();
      expect(k(AppKeys.wizardMayContainAllergen('1')), findsOneWidget);
      expect(k(AppKeys.wizardContinue), findsOneWidget);
      expect(k(AppKeys.wizardSubmit), findsNothing);

      state.goToStepForTest(AddProductWizardState.summaryStep);
      await tester.pump();
      expect(k(AppKeys.wizardStep(AddProductWizardState.summaryStep)), findsOneWidget);
      for (final mark in AllergenMark.values) {
        expect(k(AppKeys.wizardSummaryGroup(mark.name)), findsOneWidget, reason: mark.name);
      }
      expect(k(AppKeys.wizardSummaryEdit(AllergenMark.contains.name)), findsOneWidget);
      expect(k(AppKeys.wizardSummaryEdit(AllergenMark.mayContain.name)), findsOneWidget);
      expect(k(AppKeys.wizardConfirmLabel), findsOneWidget);
      expect(k(AppKeys.wizardSubmit), findsOneWidget);
    });

    testWidgets('community review', (tester) async {
      const gluten = Allergen(id: '1', nameHe: 'גלוטן', emoji: '🌾');
      await tester.pumpWidget(
        const MaterialApp(
          home: CommunityReviewScreen(
            queue: [
              PendingReview(
                id: 'a',
                productId: 'p-a',
                productName: 'מוצר',
                brandName: 'EcoNature',
                categoryLabel: 'חלב ומשקאות',
                contributorNote: 'המידע מעודכן.',
                allergenReports: [
                  AllergenReport(
                    allergen: gluten,
                    status: AllergenReportStatus.contains,
                  ),
                ],
              ),
            ],
          ),
        ),
      );
      expect(k(AppKeys.reviewApprove), findsOneWidget);
      expect(k(AppKeys.reviewReject), findsOneWidget);
    });

    testWidgets('feedback', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('he'),
          supportedLocales: const [Locale('he')],
          localizationsDelegates: _localizations,
          home: FeedbackScreen(
            productId: 'p1',
            productName: 'חטיף בוטנים',
            productBarcode: '7290001234567',
            productImageUrl: null,
            onSubmit: (_, _, _) async {},
          ),
        ),
      );
      expect(k(AppKeys.feedbackSubmit), findsOneWidget);
    });

    testWidgets('AI feedback', (tester) async {
      await tester.pumpWidget(
        AppServicesScope(
          services: E2EAppServices(),
          child: MaterialApp(
            theme: buildAppTheme(),
            home: AiFeedbackScreen(
              deviceContextService: _StubDeviceContextService(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(k(AppKeys.aiFeedbackInput), findsOneWidget);
      expect(k(AppKeys.aiFeedbackSend), findsOneWidget);

      for (final text in ['הכפתור לא עובד', 'במסך הסריקה']) {
        await tester.enterText(
          find.descendant(
            of: k(AppKeys.aiFeedbackInput),
            matching: find.byType(TextField),
          ),
          text,
        );
        await tester.tap(k(AppKeys.aiFeedbackSend));
        await tester.pumpAndSettle();
      }
      expect(k(AppKeys.aiFeedbackCreateIssue), findsOneWidget);
    });
  });
}
