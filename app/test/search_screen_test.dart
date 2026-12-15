import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/core/app_keys.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/e2e/manual_clock.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/screens/search_screen.dart';
import 'package:app/services/product_service.dart';
import 'package:app/services/search_cache.dart';
import 'package:app/widgets/skeleton_box.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // #189 — the active-search loading state must render a shimmer skeleton
  // (4 product-card-shaped rows of SkeletonBox blocks) instead of a centered
  // CircularProgressIndicator. SearchScreenContent builds its ProductService
  // inline from Supabase.instance.client (not injectable), so the loading view
  // is extracted into the public SearchLoadingSkeleton widget and exercised
  // here directly — this is the exact widget rendered on the _isLoading path.
  Widget wrap(Widget child) => MaterialApp(
        locale: const Locale('he'),
        supportedLocales: const [Locale('he')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: child),
      );

  testWidgets('loading state renders shimmer skeleton rows, no spinner',
      (tester) async {
    await tester.pumpWidget(wrap(const SearchLoadingSkeleton()));

    // No spinner anywhere in the initial-load path.
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // Shimmer blocks are present.
    expect(find.byType(SkeletonBox), findsWidgets);
  });

  testWidgets('loading state renders exactly 4 skeleton rows', (tester) async {
    await tester.pumpWidget(wrap(const SearchLoadingSkeleton()));

    expect(find.byType(SearchLoadingSkeletonRow), findsNWidgets(4));
  });

  // #262 — the active-search overlay "+" FAB used to push a bare CommunityScreen
  // (broken/dark duplicate of the Community tab). It must instead invoke the
  // host-supplied onAddProductTap callback (→ AddProductWizard) and never push
  // CommunityScreen.
  group('overlay "+" FAB (#262)', () {
    setUpAll(() async {
      // SearchScreenContent builds ProductService(Supabase.instance.client) in a
      // field initializer, so the client must exist before the widget is built.
      // Supabase.initialize does not hit the network; a fake URL/key is fine,
      // but its gotrue local storage reads SharedPreferences — mock it.
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
        url: 'http://localhost:54321',
        publishableKey: 'test-anon-key',
      );
    });

    testWidgets('"+" calls onAddProductTap and does not push CommunityScreen',
        (tester) async {
      var addTaps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: SearchScreenContent(
            userProfile: const UserProfile(),
            allergens: const [],
            onProfileUpdated: (_) {},
            onAddProductTap: () => addTaps++,
          ),
        ),
      );
      // Let the post-frame product load fire (and fail against the fake URL)
      // without pumpAndSettle, which would hang on the load retry/timers.
      await tester.pump();

      final fab = find.byIcon(Icons.add);
      expect(fab, findsOneWidget);

      await tester.tap(fab);
      await tester.pump();

      expect(addTaps, 1);
      expect(find.byType(CommunityScreen), findsNothing);
    });
  });

  // #523 — the offline fallback shows the cached list, which already holds
  // every page that was loaded when it was saved. Scrolling it must not fetch
  // page 1 again and append rows the list already has. "נסה שוב" refetches
  // from page 0 and turns paging back on.
  group('load more after the offline fallback (#523)', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    final field = find.byKey(const ValueKey<String>(AppKeys.searchField));
    final offlineBanner = find.text('מצב לא מקוון - מציג תוצאות שמורות');

    /// Every product matching 'abc' on the server: two full pages of 20.
    final matching = [for (var i = 0; i < 40; i++) _product('מוצר $i')];

    Widget host(ProductService service) => MaterialApp(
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
          ),
        );

    /// Lets responses, the SharedPreferences-backed SearchCache and the
    /// resulting setState run. No pumpAndSettle: the focused field's cursor
    /// blinks and the loading skeleton shimmers.
    Future<void> flush(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
    }

    /// Rows the result list is built with (its `itemCount`).
    int shownRowCount(WidgetTester tester) {
      final list = tester.widget<ListView>(find.byType(ListView));
      return (list.childrenDelegate as SliverChildBuilderDelegate).childCount!;
    }

    /// Answers every pending load-more call the way a server that is back
    /// online would: page n holds rows n*20 .. n*20+19 of [matching].
    void answerLoadMore(_ControlledProductService service) {
      final pending = service.calls
          .where((c) => c.page > 0 && !c.completer.isCompleted)
          .toList();
      for (final c in pending) {
        c.completer.complete(matching.skip(c.page * 20).take(20).toList());
      }
    }

    /// Caches all 40 matching rows, searches 'abc' and fails the request, so
    /// the offline fallback shows the cached list.
    Future<void> showCachedFallback(
      WidgetTester tester,
      _ControlledProductService service,
    ) async {
      await SearchCache.save('abc', matching);
      await tester.pumpWidget(host(service));
      await tester.pump();
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, 'abc');
      await tester.pump();
      service.fail('abc', const SocketException('Connection refused'));
      await flush(tester);
      expect(offlineBanner, findsOneWidget);
      expect(shownRowCount(tester), 40);
    }

    testWidgets('scrolling the cached list does not append duplicate pages',
        (tester) async {
      final service = _ControlledProductService();
      await showCachedFallback(tester, service);

      // Connectivity is back; the user scrolls to the end before tapping
      // "נסה שוב". Any load-more request is answered by the server.
      for (var i = 0; i < 3; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -10000));
        await tester.pump();
        answerLoadMore(service);
        await flush(tester);
      }

      expect(shownRowCount(tester), 40);
      final saved = await SearchCache.load('abc');
      expect(saved, hasLength(40));
      expect({for (final p in saved!) p.id}, hasLength(40));
      expect(service.calls.where((c) => c.page > 0), isEmpty);
    });

    testWidgets('retry refetches page 0 and paging works again',
        (tester) async {
      final service = _ControlledProductService();
      await showCachedFallback(tester, service);

      await tester.tap(find.text('נסה שוב'));
      await tester.pump();
      expect(service.calls.last.query, 'abc');
      expect(service.calls.last.page, 0);
      service.answer('abc', matching.take(20).toList());
      await flush(tester);
      expect(offlineBanner, findsNothing);
      expect(shownRowCount(tester), 20);

      await tester.drag(find.byType(ListView), const Offset(0, -10000));
      await tester.pump();
      final pageOne = service.calls.singleWhere((c) => c.page == 1);
      expect(pageOne.query, 'abc');
      answerLoadMore(service);
      await flush(tester);

      expect(shownRowCount(tester), 40);
      final saved = await SearchCache.load('abc');
      expect({for (final p in saved!) p.id}, hasLength(40));
    });
  });

  // #512 — focusing the field must not reload the unfiltered list, and a late
  // older response must never overwrite newer results.
  group('request ordering (#512)', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    final field = find.byKey(const ValueKey<String>(AppKeys.searchField));

    Widget host(ProductService service) => MaterialApp(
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
          ),
        );

    /// Lets responses, the SharedPreferences-backed SearchCache and the
    /// resulting setState run. No pumpAndSettle: the focused field's cursor
    /// blinks and the loading skeleton shimmers.
    Future<void> flush(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
    }

    testWidgets('focusing the empty field does not reload the list',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      service.answer('', [_product('כל המוצרים')]);
      await flush(tester);
      expect(service.queries, ['']);

      await tester.showKeyboard(field);
      await flush(tester);

      expect(service.queries, ['']);
    });

    testWidgets('typing after the initial load sends only the typed query',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      service.answer('', [_product('כל המוצרים')]);
      await flush(tester);

      await tester.enterText(field, 'abc');
      await tester.pump();

      expect(service.queries, ['', 'abc']);
    });

    testWidgets('a late initial load does not overwrite the typed results',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      // The initial '' load is still in flight when the user types.
      await tester.enterText(field, 'abc');
      await tester.pump();

      service.answer('abc', [_product('התאמה')]);
      await flush(tester);
      expect(find.text('התאמה'), findsOneWidget);

      service.answer('', [_product('כל המוצרים')]);
      await flush(tester);

      expect(find.text('התאמה'), findsOneWidget);
      expect(find.text('כל המוצרים'), findsNothing);
    });

    testWidgets('late failure of an older request does not show an error',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      await tester.enterText(field, 'abc');
      await tester.pump();

      service.answer('abc', [_product('התאמה')]);
      await flush(tester);
      service.fail('', const SocketException('Connection refused'));
      await flush(tester);

      expect(find.text('התאמה'), findsOneWidget);
      expect(find.text('שגיאה בטעינת תוצאות'), findsNothing);
    });

    // Two typed queries in flight, answered out of order: the common case
    // while typing. Pins the latest-request guards in `_search`.
    testWidgets('a late response to an older typed query is dropped',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, 'a');
      await tester.pump();
      await tester.enterText(field, 'ab');
      await tester.pump();
      expect(service.queries, ['', 'a', 'ab']);

      service.answer('ab', [_product('תוצאה חדשה')]);
      await flush(tester);
      expect(find.text('תוצאה חדשה'), findsOneWidget);

      service.answer('a', [_product('תוצאה ישנה')]);
      await flush(tester);

      expect(find.text('תוצאה חדשה'), findsOneWidget);
      expect(find.text('תוצאה ישנה'), findsNothing);
    });

    testWidgets(
        'a late failure of an older typed query does not show its cached rows',
        (tester) async {
      // A fresh cache entry for the older query, so its failure path would
      // serve cached rows and the offline banner if it were not dropped.
      await SearchCache.save('a', [_product('שמור ישן')]);
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, 'a');
      await tester.pump();
      await tester.enterText(field, 'ab');
      await tester.pump();

      service.answer('ab', [_product('תוצאה חדשה')]);
      await flush(tester);
      service.fail('a', const SocketException('Connection refused'));
      await flush(tester);

      expect(find.text('תוצאה חדשה'), findsOneWidget);
      expect(find.text('שמור ישן'), findsNothing);
      expect(find.text('מצב לא מקוון - מציג תוצאות שמורות'), findsNothing);
      expect(find.text('שגיאה בטעינת תוצאות'), findsNothing);
    });

    testWidgets('retry re-requests the same query', (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, 'abc');
      await tester.pump();
      service.fail('abc', const SocketException('Connection refused'));
      await flush(tester);
      expect(find.text('שגיאה בטעינת תוצאות'), findsOneWidget);

      await tester.tap(find.text('נסה שוב'));
      await tester.pump();

      expect(service.queries.where((q) => q == 'abc'), hasLength(2));
    });

    testWidgets('clearing the query reloads the unfiltered list',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, 'abc');
      await tester.pump();
      service.answer('abc', [_product('התאמה')]);
      await flush(tester);

      await tester.enterText(field, '');
      await tester.pump();

      expect(service.queries, ['', 'abc', '']);
    });

    testWidgets('late load-more page of an old query is dropped',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, 'abc');
      await tester.pump();
      // A full page (20 rows) so _hasMore is true and load-more can fire.
      service.answer('abc', [for (var i = 0; i < 20; i++) _product('מוצר $i')]);
      await flush(tester);

      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pump();
      final pageOne = service.calls.singleWhere((c) => c.page == 1);
      expect(pageOne.query, 'abc');

      await tester.enterText(field, 'xyz');
      await tester.pump();
      service.answer('xyz', [_product('חדש')]);
      await flush(tester);
      pageOne.completer.complete([_product('מאוחר')]);
      await flush(tester);

      expect(find.text('חדש'), findsOneWidget);
      expect(find.text('מאוחר'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });

  // #521 — appending a load-more page re-saves the whole list under the query.
  // It must keep page 0's fetch time, so loading more never extends how long
  // the earlier pages are served from the cache.
  group('load-more cache TTL (#521)', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    final field = find.byKey(const ValueKey<String>(AppKeys.searchField));
    final firstFetch = E2EAppServices.defaultNow;

    Widget host(ProductService service, ManualClock clock) => AppServicesScope(
          services: E2EAppServices(clock: clock),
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
            ),
          ),
        );

    /// Lets responses, the SharedPreferences-backed SearchCache and the
    /// resulting setState run. No pumpAndSettle: the focused field's cursor
    /// blinks.
    Future<void> flush(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
    }

    /// Searches 'abc' at [firstFetch] and answers with a full first page, so
    /// load-more can fire. Returns after page 0 is shown and cached.
    Future<void> searchFullPage(
      WidgetTester tester,
      _ControlledProductService service,
    ) async {
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, 'abc');
      await tester.pump();
      service.answer('abc', [for (var i = 0; i < 20; i++) _product('מוצר $i')]);
      await flush(tester);
    }

    /// Scrolls to the end and answers the page-1 request with [page].
    Future<void> loadMore(
      WidgetTester tester,
      _ControlledProductService service,
      List<Product> page,
    ) async {
      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pump();
      final pageOne = service.calls.singleWhere((c) => c.page == 1);
      expect(pageOne.query, 'abc');
      pageOne.completer.complete(page);
      await flush(tester);
    }

    testWidgets('a loaded page is cached but expires with the first page',
        (tester) async {
      final clock = ManualClock(firstFetch);
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service, clock));
      await tester.pump();
      await searchFullPage(tester, service);

      clock.advance(const Duration(minutes: 29));
      await loadMore(tester, service, [_product('עמוד שני')]);

      final beforeExpiry = await SearchCache.load(
        'abc',
        now: firstFetch.add(const Duration(minutes: 29)),
      );
      expect(beforeExpiry, hasLength(21));
      final afterExpiry = await SearchCache.load(
        'abc',
        now: firstFetch.add(const Duration(minutes: 31)),
      );
      expect(afterExpiry, isNull);
    });

    testWidgets('an empty next page writes nothing to the cache',
        (tester) async {
      final clock = ManualClock(firstFetch);
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service, clock));
      await tester.pump();
      await searchFullPage(tester, service);
      // Drop page 0's entry so any write by load-more would show up.
      await SearchCache.clear();

      clock.advance(const Duration(minutes: 29));
      await loadMore(tester, service, const []);

      expect(await SearchCache.load('abc', now: firstFetch), isNull);
    });

    testWidgets('a page loaded after the first page expired is not cached',
        (tester) async {
      final clock = ManualClock(firstFetch);
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service, clock));
      await tester.pump();
      await searchFullPage(tester, service);

      clock.advance(const Duration(minutes: 31));
      await loadMore(tester, service, [_product('עמוד שני')]);

      // Still only page 0, stored at its own fetch time.
      expect(await SearchCache.load('abc', now: firstFetch), hasLength(20));
    });

    testWidgets('a page loaded onto offline rows is not cached',
        (tester) async {
      final savedAt = firstFetch.subtract(const Duration(minutes: 5));
      await SearchCache.save(
        'abc',
        [for (var i = 0; i < 20; i++) _product('שמור $i')],
        now: savedAt,
      );
      final clock = ManualClock(firstFetch);
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service, clock));
      await tester.pump();
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, 'abc');
      await tester.pump();
      service.fail('abc', const SocketException('Connection refused'));
      await flush(tester);
      expect(find.text('מצב לא מקוון - מציג תוצאות שמורות'), findsOneWidget);

      // Scroll to the end. Whether page 1 is requested here depends on #523
      // (it turns paging off for offline rows), so answer it only if it was
      // requested: the test must hold with and without that change.
      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pump();
      for (final c in service.calls.where((c) => c.page > 0).toList()) {
        c.completer.complete([_product('עמוד שני')]);
      }
      await flush(tester);

      // Still only the cached rows, stored at their own save time.
      expect(await SearchCache.load('abc', now: savedAt), hasLength(20));
    });
  });
}

/// One recorded `searchProducts` call whose response the test controls.
class _Call {
  _Call(this.query, this.page);
  final String query;
  final int page;
  final Completer<List<Product>> completer = Completer<List<Product>>();
}

/// Fake [ProductService] that answers only when the test completes a call,
/// so tests can make responses arrive in any order (#512).
class _ControlledProductService extends ProductService {
  _ControlledProductService()
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  final List<_Call> calls = <_Call>[];

  List<String> get queries => [for (final c in calls) c.query];

  /// Page-0 calls for [query] that have not been answered yet.
  Iterable<_Call> _pending(String query) => calls.where(
      (c) => c.query == query && c.page == 0 && !c.completer.isCompleted);

  void answer(String query, List<Product> results) {
    for (final c in _pending(query).toList()) {
      c.completer.complete(results);
    }
  }

  void fail(String query, Object error) {
    for (final c in _pending(query).toList()) {
      c.completer.completeError(error);
    }
  }

  @override
  Future<List<Product>> searchProducts(
    String query, {
    int page = 0,
    int limit = 20,
  }) {
    final call = _Call(query, page);
    calls.add(call);
    return call.completer.future;
  }
}

Product _product(String name) => Product(id: name, nameHe: name);
