import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/e2e/manual_clock.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/search_screen.dart';
import 'package:app/services/product_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../integration_test/support/fixtures/e2e_fixtures.dart';
import '../../integration_test/support/pages/search_page.dart';

/// The product the test searches for. It is also on the list shown before
/// typing, which is what made SET-01 tap a stale row (#530).
const _target = E2eProducts.noAllergens;

/// Another product on the list shown before typing.
const _other = E2eProducts.noImage;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget host(ProductService service) => AppServicesScope(
        services: E2EAppServices(clock: ManualClock(E2EAppServices.defaultNow)),
        child: MaterialApp(
          locale: const Locale('he'),
          supportedLocales: const [Locale('he')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: SearchScreenContent(
            userProfile: const UserProfile(),
            allergens: const [],
            onProfileUpdated: (_) {},
            productService: service,
            isRemovedBarcode: (_) async => false,
          ),
        ),
      );

  // #530: `enterText` does not pump a frame, so right after it the tree still
  // shows the list from before typing. `SearchPage.search` must pump first,
  // then wait for the typed query's rows. No pumpAndSettle: the focused
  // field's cursor blinks.
  testWidgets(
      'SearchPage.search returns the typed query\'s rows, not the rows listed '
      'before typing', (tester) async {
    final service = _DelayedProductService();
    final search = SearchPage(tester);
    await tester.pumpWidget(host(service));
    // The initial (empty-query) load starts after the first frame.
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }
    expect(search.builtNames, [_other.nameHe, _target.nameHe]);

    await search.search(_target.nameHe);

    expect(service.answered, ['', _target.nameHe]);
    expect(search.builtNames, [_target.nameHe]);
    expect(find.byType(SearchLoadingSkeleton), findsNothing);
  });
}

/// Answers the empty query at once with two rows, and any typed query after
/// 500 ms with only [_target], so the rows shown before typing stay on screen
/// while the typed query is in flight.
class _DelayedProductService extends ProductService {
  _DelayedProductService()
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  /// The queries answered so far, in order.
  final List<String> answered = <String>[];

  @override
  Future<List<Product>> searchProducts(
    String query, {
    int page = 0,
    int limit = 20,
  }) async {
    if (query.isEmpty) {
      answered.add(query);
      return [
        Product(id: _other.id, nameHe: _other.nameHe),
        Product(id: _target.id, nameHe: _target.nameHe),
      ];
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));
    answered.add(query);
    return [Product(id: _target.id, nameHe: _target.nameHe)];
  }
}
