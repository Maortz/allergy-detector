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
import 'package:app/screens/feedback_screen.dart';
import 'package:app/screens/search_screen.dart';
import 'package:app/services/product_service.dart';
import 'package:app/services/removed_barcode_check.dart';
import 'package:app/services/search_cache.dart';
import 'package:app/utils/gtin.dart';
import 'package:app/utils/search_query.dart';
import 'package:app/widgets/barcode_not_found_sheet.dart';
import 'package:app/widgets/scan_mode_badge.dart';
import 'package:app/widgets/skeleton_box.dart';

import 'helpers/recording_feedback_service.dart';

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

  // #471 — active-search chrome (AS1–AS5): the app-bar title, a scan badge in
  // the field that returns to the scanner, a subtitle for a typed query, and
  // no "+" FAB or "show only safe" switch.
  group('active-search chrome (#471)', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    const subtitlePrefix = 'מציג תוצאות עבור';
    final field = find.byKey(const ValueKey<String>(AppKeys.searchField));

    Widget host(
      ProductService service, {
      TransitionBuilder? builder,
    }) =>
        MaterialApp(
          locale: const Locale('he'),
          supportedLocales: const [Locale('he')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: builder,
          home: SearchScreenContent(
            userProfile: const UserProfile(),
            allergens: const [],
            onProfileUpdated: (_) {},
            productService: service,
            isRemovedBarcode: (_) async => false,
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

    /// Pumps [host] and answers the initial unfiltered load.
    Future<void> showInitialList(
      WidgetTester tester,
      _ControlledProductService service, {
      TransitionBuilder? builder,
    }) async {
      await tester.pumpWidget(host(service, builder: builder));
      await tester.pump();
      service.answer('', [_product('כל המוצרים')]);
      await flush(tester);
    }

    testWidgets('title is חיפוש מוצרים, no FAB, no safe-only switch',
        (tester) async {
      final service = _ControlledProductService();
      await showInitialList(tester, service);
      expect(find.text('חיפוש מוצרים'), findsOneWidget);
      expect(find.text('גלאי אלרגנים'), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(find.byType(SwitchListTile), findsNothing);
      expect(find.text('הצג רק מוצרים בטוחים'), findsNothing);
    });

    testWidgets('scan badge sits inside the search field', (tester) async {
      final service = _ControlledProductService();
      await showInitialList(tester, service);
      expect(
        find.descendant(of: field, matching: find.byType(ScanModeBadge)),
        findsOneWidget,
      );
    });

    testWidgets('scan badge pops back to the screen that pushed search',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('he'),
          supportedLocales: const [Locale('he')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  const Text('סורק'),
                  TextButton(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => SearchScreenContent(
                          userProfile: const UserProfile(),
                          allergens: const [],
                          onProfileUpdated: (_) {},
                          productService: service,
                          isRemovedBarcode: (_) async => false,
                        ),
                      ),
                    ),
                    child: const Text('פתח חיפוש'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('פתח חיפוש'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      service.answer('', [_product('כל המוצרים')]);
      await flush(tester);
      expect(find.byType(SearchScreenContent), findsOneWidget);

      await tester.tap(find.byType(ScanModeBadge));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(SearchScreenContent), findsNothing);
      expect(find.text('סורק'), findsOneWidget);
    });

    testWidgets('scan badge on a root route does nothing', (tester) async {
      final service = _ControlledProductService();
      await showInitialList(tester, service);
      await tester.tap(find.byType(ScanModeBadge));
      await tester.pump();
      expect(find.byType(SearchScreenContent), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('subtitle quotes the trimmed query', (tester) async {
      final service = _ControlledProductService();
      await showInitialList(tester, service);
      await tester.enterText(field, '  במבה ');
      await tester.pump(searchDebounce);
      service.answer('במבה', [_product('במבה קלאסית')]);
      await flush(tester);
      expect(
        find.text('מציג תוצאות עבור "במבה" בהתאם לפרופיל האלרגיות שלך'),
        findsOneWidget,
      );
    });

    testWidgets('no subtitle for the unfiltered initial list', (tester) async {
      final service = _ControlledProductService();
      await showInitialList(tester, service);
      expect(find.text('כל המוצרים'), findsOneWidget);
      expect(find.textContaining(subtitlePrefix), findsNothing);
    });

    testWidgets('clearing the query hides the subtitle', (tester) async {
      final service = _ControlledProductService();
      await showInitialList(tester, service);
      await tester.enterText(field, 'abc');
      await tester.pump(searchDebounce);
      service.answer('abc', [_product('התאמה')]);
      await flush(tester);
      expect(find.textContaining(subtitlePrefix), findsOneWidget);

      await tester.enterText(field, '');
      await tester.pump(searchDebounce);
      service.answer('', [_product('כל המוצרים')]);
      await flush(tester);
      expect(find.textContaining(subtitlePrefix), findsNothing);
    });

    testWidgets('no subtitle in the no-results state', (tester) async {
      final service = _ControlledProductService();
      await showInitialList(tester, service);
      await tester.enterText(field, 'xyz');
      await tester.pump(searchDebounce);
      service.answer('xyz', const []);
      await flush(tester);
      expect(find.text('לא נמצאו תוצאות'), findsOneWidget);
      expect(find.textContaining(subtitlePrefix), findsNothing);
    });

    testWidgets('long subtitle wraps without overflow at 2x text',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const query = 'קרקר כוסמין מלא אורגני ללא תוספת סוכר';
      final service = _ControlledProductService();
      await showInitialList(
        tester,
        service,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
      );
      await tester.enterText(field, query);
      await tester.pump(searchDebounce);
      service.answer(query, [_product('קרקר')]);
      await flush(tester);
      expect(find.textContaining(subtitlePrefix), findsOneWidget);
      expect(tester.takeException(), isNull);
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
            isRemovedBarcode: (_) async => false,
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
      await tester.pump(searchDebounce);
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
            isRemovedBarcode: (_) async => false,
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
      await tester.pump(searchDebounce);

      expect(service.queries, ['', 'abc']);
    });

    testWidgets('a late initial load does not overwrite the typed results',
        (tester) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(host(service));
      await tester.pump();
      // The initial '' load is still in flight when the user types.
      await tester.enterText(field, 'abc');
      await tester.pump(searchDebounce);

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
      await tester.pump(searchDebounce);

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
      await tester.pump(searchDebounce);
      await tester.enterText(field, 'ab');
      await tester.pump(searchDebounce);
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
      await tester.pump(searchDebounce);
      await tester.enterText(field, 'ab');
      await tester.pump(searchDebounce);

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
      await tester.pump(searchDebounce);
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
      await tester.pump(searchDebounce);
      service.answer('abc', [_product('התאמה')]);
      await flush(tester);

      await tester.enterText(field, '');
      await tester.pump(searchDebounce);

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
      await tester.pump(searchDebounce);
      // A full page (20 rows) so _hasMore is true and load-more can fire.
      service.answer('abc', [for (var i = 0; i < 20; i++) _product('מוצר $i')]);
      await flush(tester);

      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pump();
      final pageOne = service.calls.singleWhere((c) => c.page == 1);
      expect(pageOne.query, 'abc');

      await tester.enterText(field, 'xyz');
      await tester.pump(searchDebounce);
      service.answer('xyz', [_product('חדש')]);
      await flush(tester);
      pageOne.completer.complete([_product('מאוחר')]);
      await flush(tester);

      expect(find.text('חדש'), findsOneWidget);
      expect(find.text('מאוחר'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });

  // #706 — the filter level runs on the device after each page. The screen
  // says how many loaded matches it hides, reveals them for this search only,
  // and keeps loading pages until the visible rows fill the screen.
  group('hidden results (#706)', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    final field = find.byKey(const ValueKey<String>(AppKeys.searchField));
    const noMatch = 'אין מוצרים העונים על המסנן';
    const oneHidden = 'מוצר אחד מוסתר לפי רמת סינון המוצרים';
    const twentyHidden = '20 מוצרים מוסתרים לפי רמת סינון המוצרים';

    /// Allergic to peanuts, default filter level ("בטוח חלקית").
    const peanuts = UserProfile(selectedAllergenIds: {'a-peanuts'});
    const peanutsSafeOnly = UserProfile(
      selectedAllergenIds: {'a-peanuts'},
      productFilterLevel: ProductFilterLevel.safeOnly,
    );
    const peanutsShowAll = UserProfile(
      selectedAllergenIds: {'a-peanuts'},
      productFilterLevel: ProductFilterLevel.showAll,
    );

    /// A full page of matches that a peanut-allergic profile must avoid.
    final hiddenPage = [
      for (var i = 0; i < 20; i++) _withPeanuts('במבה בוטנים $i'),
    ];

    /// A short (last) page of safe matches.
    final safePage = [for (var i = 0; i < 5; i++) _checked('במבה בטוחה $i')];

    /// Case A rows: one hidden avoid product and one visible product.
    final caseA = [_withPeanuts('במבה קלאסית'), _product('במבה מתוקה')];

    Widget host(
      ProductService service,
      UserProfile profile, {
      List<UserProfile>? updates,
      TransitionBuilder? builder,
    }) =>
        MaterialApp(
          locale: const Locale('he'),
          supportedLocales: const [Locale('he')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: builder,
          home: SearchScreenContent(
            userProfile: profile,
            allergens: const [],
            onProfileUpdated: (p) => updates?.add(p),
            productService: service,
            isRemovedBarcode: (_) async => false,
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

    /// Pumps [host], answers the initial unfiltered load and types [query].
    /// The page-0 request for [query] is left pending.
    Future<void> searchFor(
      WidgetTester tester,
      _ControlledProductService service,
      UserProfile profile,
      String query, {
      List<UserProfile>? updates,
      TransitionBuilder? builder,
    }) async {
      await tester.pumpWidget(
        host(service, profile, updates: updates, builder: builder),
      );
      await tester.pump();
      service.answer('', const []);
      await flush(tester);
      await tester.enterText(field, query);
      await tester.pump(searchDebounce);
    }

    /// A screen tall enough that every row of cases B to D is built.
    void tallView(WidgetTester tester) {
      tester.view.physicalSize = const Size(800, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    /// Rows the result list is built with (its `itemCount`).
    int shownRowCount(WidgetTester tester) {
      final list = tester.widget<ListView>(find.byType(ListView));
      return (list.childrenDelegate as SliverChildBuilderDelegate).childCount!;
    }

    testWidgets('case A: a hidden avoid product is counted and one tap shows it',
        (tester) async {
      final updates = <UserProfile>[];
      final service = _ControlledProductService();
      await searchFor(tester, service, peanuts, 'במבה', updates: updates);
      service.answer('במבה', caseA);
      await flush(tester);

      expect(find.text('במבה מתוקה'), findsOneWidget);
      expect(find.text('במבה קלאסית'), findsNothing);
      expect(find.text(oneHidden), findsOneWidget);

      await tester.tap(find.text('הצג'));
      await tester.pump();
      expect(find.text('במבה קלאסית'), findsOneWidget);
      expect(find.text('להימנע'), findsOneWidget);
      expect(
        find.text('מוצג גם מוצר אחד שרמת סינון המוצרים מסתירה'),
        findsOneWidget,
      );
      expect(updates, isEmpty);
      expect(service.pagesFor('במבה'), [0]);

      await tester.tap(find.text('הסתר'));
      await tester.pump();
      expect(find.text('במבה קלאסית'), findsNothing);
    });

    testWidgets(
        'case B: an all-hidden first page loads the next page without scrolling',
        (tester) async {
      tallView(tester);
      final service = _ControlledProductService();
      await searchFor(tester, service, peanuts, 'במבה');
      service.answer('במבה', hiddenPage);
      await flush(tester);

      expect(service.pagesFor('במבה'), [0, 1]);
      expect(find.byType(SearchLoadingSkeleton), findsOneWidget);
      expect(find.text(noMatch), findsNothing);
      expect(find.text(twentyHidden), findsOneWidget);

      service.answerPage('במבה', 1, safePage);
      await flush(tester);
      for (var i = 0; i < 5; i++) {
        expect(find.text('במבה בטוחה $i'), findsOneWidget);
      }
      expect(shownRowCount(tester), 5);
      expect(service.pagesFor('במבה'), [0, 1]);
      expect(find.text(twentyHidden), findsOneWidget);
    });

    testWidgets(
        'case C: two visible rows do not fill the screen, so the next page loads',
        (tester) async {
      tallView(tester);
      final service = _ControlledProductService();
      await searchFor(tester, service, peanuts, 'במבה');
      service.answer('במבה', [
        for (var i = 0; i < 18; i++) _withPeanuts('במבה בוטנים $i'),
        _product('במבה מתוקה'),
        _product('במבה נוגט'),
      ]);
      await flush(tester);
      expect(service.pagesFor('במבה'), [0, 1]);

      service.answerPage('במבה', 1, safePage);
      await flush(tester);
      expect(shownRowCount(tester), 7);
      for (var i = 0; i < 5; i++) {
        expect(find.text('במבה בטוחה $i'), findsOneWidget);
      }
      expect(
        find.text('18 מוצרים מוסתרים לפי רמת סינון המוצרים'),
        findsOneWidget,
      );
    });

    testWidgets('case D: safe-only finds checked products behind an unchecked page',
        (tester) async {
      tallView(tester);
      final service = _ControlledProductService();
      await searchFor(tester, service, peanutsSafeOnly, 'במבה');
      service.answer('במבה', [for (var i = 0; i < 20; i++) _product('במבה $i')]);
      await flush(tester);
      expect(service.pagesFor('במבה'), [0, 1]);

      service.answerPage('במבה', 1, safePage);
      await flush(tester);
      for (var i = 0; i < 5; i++) {
        expect(find.text('במבה בטוחה $i'), findsOneWidget);
      }
      expect(find.text(twentyHidden), findsOneWidget);
    });

    testWidgets('control: show all, a full first page requests nothing more',
        (tester) async {
      final service = _ControlledProductService();
      await searchFor(tester, service, peanutsShowAll, 'במבה');
      service.answer('במבה', hiddenPage);
      await flush(tester);

      expect(service.pagesFor('במבה'), [0]);
      expect(shownRowCount(tester), 20);
      expect(find.textContaining('רמת סינון המוצרים'), findsNothing);
    });

    testWidgets('the no-match message appears only after the last page',
        (tester) async {
      final service = _ControlledProductService();
      await searchFor(tester, service, peanuts, 'במבה');
      service.answer('במבה', hiddenPage);
      await flush(tester);
      expect(find.text(noMatch), findsNothing);

      service.answerPage('במבה', 1, const []);
      await flush(tester);
      expect(find.text(noMatch), findsOneWidget);
      expect(find.text(twentyHidden), findsOneWidget);

      await tester.tap(find.text('הצג'));
      await tester.pump();
      expect(shownRowCount(tester), 20);
    });

    testWidgets(
        'offline: a saved search with only hidden rows says the filter hides them',
        (tester) async {
      await SearchCache.save('במבה', [_withPeanuts('במבה קלאסית')]);
      final service = _ControlledProductService();
      await searchFor(tester, service, peanuts, 'במבה');
      service.fail('במבה', const SocketException('Connection refused'));
      await flush(tester);

      expect(find.text('המסנן מסתיר את כל המוצרים השמורים'), findsOneWidget);
      expect(find.text('אין מוצרים שמורים תואמים'), findsNothing);
      expect(find.text(oneHidden), findsOneWidget);

      await tester.tap(find.text('הצג'));
      await tester.pump();
      expect(find.text('במבה קלאסית'), findsOneWidget);
      expect(find.text('מצב לא מקוון - מציג תוצאות שמורות'), findsOneWidget);
      expect(service.calls.where((c) => c.page > 0), isEmpty);
    });

    testWidgets('#512: a late next page of an older query is dropped',
        (tester) async {
      final service = _ControlledProductService();
      await searchFor(tester, service, peanuts, 'במבה');
      service.answer('במבה', hiddenPage);
      await flush(tester);
      expect(service.pagesFor('במבה'), [0, 1]);

      await tester.enterText(field, 'ביסלי');
      await tester.pump(searchDebounce);
      service.answer('ביסלי', [_checked('ביסלי גריל')]);
      await flush(tester);
      service.answerPage('במבה', 1, [_checked('מאוחר')]);
      await flush(tester);

      expect(find.text('מאוחר'), findsNothing);
      expect(find.text('ביסלי גריל'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(service.pagesFor('במבה'), [0, 1]);
      expect(service.pagesFor('ביסלי'), [0]);
    });

    testWidgets('a failed next page with no visible rows offers retry',
        (tester) async {
      final service = _ControlledProductService();
      await searchFor(tester, service, peanuts, 'במבה');
      service.answer('במבה', hiddenPage);
      await flush(tester);
      service.failPage(
          'במבה', 1, const SocketException('Connection refused'));
      await flush(tester);

      expect(find.text('שגיאה בטעינת תוצאות'), findsOneWidget);
      expect(
        find.text('אין חיבור לאינטרנט. בדוק את החיבור ונסה שוב.'),
        findsOneWidget,
      );
      expect(find.text(noMatch), findsNothing);
      await flush(tester);
      await flush(tester);
      expect(service.pagesFor('במבה'), [0, 1]);

      await tester.tap(find.text('נסה שוב'));
      await tester.pump();
      expect(service.pagesFor('במבה'), [0, 1, 1]);
      service.answerPage('במבה', 1, safePage);
      await flush(tester);
      expect(find.text('במבה בטוחה 0'), findsOneWidget);
    });

    testWidgets('a failed next page under visible rows offers retry at the end',
        (tester) async {
      tallView(tester);
      final service = _ControlledProductService();
      await searchFor(tester, service, peanuts, 'במבה');
      service.answer('במבה', [
        for (var i = 0; i < 18; i++) _withPeanuts('במבה בוטנים $i'),
        _product('במבה מתוקה'),
        _product('במבה נוגט'),
      ]);
      await flush(tester);
      expect(service.pagesFor('במבה'), [0, 1]);
      service.failPage(
          'במבה', 1, const SocketException('Connection refused'));
      await flush(tester);

      // The two visible rows stay, with the retry row after them.
      expect(find.text('במבה מתוקה'), findsOneWidget);
      expect(find.text('במבה נוגט'), findsOneWidget);
      expect(shownRowCount(tester), 3);
      expect(find.text('שגיאה בטעינת תוצאות'), findsOneWidget);
      expect(
        find.text('אין חיבור לאינטרנט. בדוק את החיבור ונסה שוב.'),
        findsOneWidget,
      );
      await flush(tester);
      await flush(tester);
      expect(service.pagesFor('במבה'), [0, 1]);

      await tester.tap(find.text('נסה שוב'));
      await tester.pump();
      expect(service.pagesFor('במבה'), [0, 1, 1]);
      expect(find.text('שגיאה בטעינת תוצאות'), findsNothing);
      service.answerPage('במבה', 1, safePage);
      await flush(tester);
      expect(shownRowCount(tester), 7);
      expect(find.text('במבה בטוחה 0'), findsOneWidget);
      expect(find.text('שגיאה בטעינת תוצאות'), findsNothing);
    });

    testWidgets('a new query hides the revealed rows again', (tester) async {
      final service = _ControlledProductService();
      await searchFor(tester, service, peanuts, 'במבה');
      service.answer('במבה', caseA);
      await flush(tester);
      await tester.tap(find.text('הצג'));
      await tester.pump();
      expect(find.text('במבה קלאסית'), findsOneWidget);

      await tester.enterText(field, 'במב');
      await tester.pump(searchDebounce);
      service.answer('במב', caseA);
      await flush(tester);

      expect(find.text('במבה קלאסית'), findsNothing);
      expect(find.text(oneHidden), findsOneWidget);
    });

    testWidgets('notice wraps at 2x text on a narrow phone', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final service = _ControlledProductService();
      await searchFor(
        tester,
        service,
        peanuts,
        'במבה',
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
      );
      service.answer('במבה', caseA);
      await flush(tester);

      expect(find.text(oneHidden), findsOneWidget);
      expect(tester.takeException(), isNull);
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
              isRemovedBarcode: (_) async => false,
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
      await tester.pump(searchDebounce);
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
      await tester.pump(searchDebounce);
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

  // #509 — a result card's "דווח בעיה" button stores the report through
  // FeedbackService: success only after a stored row, error toast and stay on
  // the form otherwise.
  group('search-result report button (#509)', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    const submitLabel = 'שלח דיווח לבדיקה';
    const successHeadline = 'הדיווח נשלח בהצלחה!';
    const errorToast = 'שגיאה בשליחת המשוב. נסה שנית.';

    /// Shows one result row and opens its report form. No pumpAndSettle:
    /// the focused search field's cursor blinks.
    Future<void> openReport(
      WidgetTester tester,
      RecordingFeedbackService feedback,
    ) async {
      final service = _ControlledProductService();
      await tester.pumpWidget(MaterialApp(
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
          feedbackService: feedback,
        ),
      ));
      await tester.pump();
      service.answer('', [_product('במבה')]);
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }
      await tester.tap(find.text('דווח בעיה'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(FeedbackScreen), findsOneWidget);
    }

    Future<void> tapSubmit(WidgetTester tester) async {
      await tester.ensureVisible(find.text(submitLabel));
      await tester.tap(find.text(submitLabel));
      await tester.pump();
    }

    testWidgets('submit stores one report for the tapped product',
        (tester) async {
      final feedback = RecordingFeedbackService();
      await openReport(tester, feedback);

      await tester.enterText(
        find.descendant(
          of: find.byType(FeedbackScreen),
          matching: find.byType(TextField),
        ),
        'חסר רכיב',
      );
      await tapSubmit(tester);
      await tester.pump(const Duration(seconds: 1));

      expect(feedback.calls.single, (
        productId: 'במבה',
        type: 'allergens_wrong',
        message: 'חסר רכיב',
      ));
      expect(find.text(successHeadline), findsOneWidget);
      expect(find.byType(FeedbackScreen), findsNothing);
    });

    testWidgets('a failed insert shows the error toast and keeps the form',
        (tester) async {
      final feedback = RecordingFeedbackService()..error = Exception('offline');
      await openReport(tester, feedback);

      await tapSubmit(tester);
      await tester.pump(const Duration(milliseconds: 100));

      expect(feedback.calls, hasLength(1));
      expect(find.text(errorToast), findsOneWidget);
      expect(find.byType(FeedbackScreen), findsOneWidget);
      expect(find.text(successHeadline), findsNothing);
    });
  });

  // #701 — the field waits 300 ms after the last keystroke, a typed valid
  // barcode is looked up like a scan and, when unknown, offers to add it.
  group('search by brand or barcode (#701)', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    final field = find.byKey(const ValueKey<String>(AppKeys.searchField));
    final addButton = find.widgetWithText(
      FilledButton,
      BarcodeNotFoundSheet.addProductLabel,
    );

    Widget host(
      ProductService service, {
      UserProfile profile = const UserProfile(),
      Future<void> Function(String)? onAddProduct,
      Future<bool> Function(String)? isRemovedBarcode,
    }) =>
        MaterialApp(
          locale: const Locale('he'),
          supportedLocales: const [Locale('he')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: SearchScreenContent(
            userProfile: profile,
            allergens: const [],
            onProfileUpdated: (_) {},
            productService: service,
            isRemovedBarcode: isRemovedBarcode ?? (_) async => false,
            onAddProduct: onAddProduct,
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

    /// Pumps [host] and answers the initial unfiltered load.
    Future<void> start(
      WidgetTester tester,
      _ControlledProductService service, {
      UserProfile profile = const UserProfile(),
      Future<void> Function(String)? onAddProduct,
      Future<bool> Function(String)? isRemovedBarcode,
    }) async {
      await tester.pumpWidget(
        host(
          service,
          profile: profile,
          onAddProduct: onAddProduct,
          isRemovedBarcode: isRemovedBarcode,
        ),
      );
      await tester.pump();
      service.answer('', const []);
      await flush(tester);
    }

    /// Types [text], waits the pause and answers [query] with [results].
    Future<void> search(
      WidgetTester tester,
      _ControlledProductService service,
      String text,
      String query,
      List<Product> results,
    ) async {
      await tester.enterText(field, text);
      await tester.pump(searchDebounce);
      service.answer(query, results);
      await flush(tester);
    }

    testWidgets('the hint is "חפש מוצר, מותג או ברקוד"', (tester) async {
      final service = _ControlledProductService();
      await start(tester, service);
      expect(find.text('חפש מוצר, מותג או ברקוד'), findsOneWidget);
    });

    testWidgets('a request goes out 300 ms after the last keystroke, not for '
        'every letter', (tester) async {
      final service = _ControlledProductService();
      await start(tester, service);

      await tester.enterText(field, 'a');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(field, 'ab');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(field, 'abc');
      await tester.pump(const Duration(milliseconds: 299));
      expect(service.queries, ['']);

      await tester.pump(const Duration(milliseconds: 1));
      expect(service.queries, ['', 'abc']);
    });

    testWidgets('leaving during the pause sends nothing', (tester) async {
      final service = _ControlledProductService();
      await start(tester, service);

      await tester.enterText(field, 'abc');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(searchDebounce);

      expect(service.queries, ['']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a next page that lands during the pause pages nothing more',
        (tester) async {
      final service = _ControlledProductService();
      await start(tester, service);
      await search(
        tester,
        service,
        'abc',
        'abc',
        [for (var i = 0; i < 20; i++) _product('מוצר $i')],
      );
      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await tester.pump();
      expect(service.pagesFor('abc'), [0, 1]);

      // Page 1 of "abc" answers while "abcd" waits for the pause: the rows
      // are hidden behind the skeleton, so no further page of "abc" loads.
      await tester.enterText(field, 'abcd');
      await tester.pump();
      service.answerPage(
        'abc',
        1,
        [for (var i = 20; i < 40; i++) _product('מוצר $i')],
      );
      await flush(tester);
      expect(service.pagesFor('abc'), [0, 1]);

      await tester.pump(searchDebounce);
      expect(service.pagesFor('abc'), [0, 1]);
      expect(service.pagesFor('abcd'), [0]);
    });

    group('during the pause (AS6)', () {
      const subtitlePrefix = 'מציג תוצאות עבור';
      final rows = [for (var i = 0; i < 3; i++) _product('מוצר $i')];

      testWidgets('the previous rows and subtitle give way to the skeleton',
          (tester) async {
        final service = _ControlledProductService();
        await start(tester, service);
        await search(tester, service, 'abc', 'abc', rows);
        expect(find.text('מוצר 0'), findsOneWidget);
        expect(find.textContaining(subtitlePrefix), findsOneWidget);

        await tester.enterText(field, 'abcd');
        await tester.pump();
        expect(service.queries, ['', 'abc']);
        expect(find.byType(SearchLoadingSkeleton), findsOneWidget);
        expect(find.text('מוצר 0'), findsNothing);
        expect(find.textContaining(subtitlePrefix), findsNothing);

        await tester.pump(searchDebounce);
        service.answer('abcd', [_product('מוצר חדש')]);
        await flush(tester);
        expect(find.text('מוצר חדש'), findsOneWidget);
        expect(find.textContaining('"abcd"'), findsOneWidget);
      });

      testWidgets('an empty result is not reported for the new text',
          (tester) async {
        final service = _ControlledProductService();
        await start(tester, service);
        await search(tester, service, 'xyz', 'xyz', const []);
        expect(find.text('לא נמצאו תוצאות'), findsOneWidget);

        await tester.enterText(field, 'xyzw');
        await tester.pump();
        expect(find.text('לא נמצאו תוצאות'), findsNothing);
        expect(find.byType(SearchLoadingSkeleton), findsOneWidget);

        await tester.pump(searchDebounce);
        service.answer('xyzw', const []);
        await flush(tester);
        expect(find.text('לא נמצאו תוצאות'), findsOneWidget);
      });

      testWidgets('typing back to the shown query brings its rows back '
          'without a request', (tester) async {
        final service = _ControlledProductService();
        await start(tester, service);
        await search(tester, service, 'abc', 'abc', rows);

        await tester.enterText(field, 'abcd');
        await tester.pump();
        await tester.enterText(field, 'abc');
        await tester.pump();
        expect(find.byType(SearchLoadingSkeleton), findsNothing);
        expect(find.text('מוצר 0'), findsOneWidget);
        expect(find.textContaining('"abc"'), findsOneWidget);

        await tester.pump(searchDebounce);
        expect(service.queries, ['', 'abc']);
      });
    });

    testWidgets('a typed unknown barcode offers to add the product with that '
        'barcode', (tester) async {
      final added = <String>[];
      final service = _ControlledProductService();
      await start(
        tester,
        service,
        onAddProduct: (b) async => added.add(b),
      );
      await search(
        tester,
        service,
        ' 7290000066318 ',
        '7290000066318',
        const [],
      );

      expect(find.text(BarcodeNotFoundSheet.title), findsOneWidget);
      expect(find.text(BarcodeNotFoundSheet.body), findsOneWidget);
      expect(addButton, findsOneWidget);
      expect(find.text('לא נמצאו תוצאות'), findsNothing);

      await tester.tap(addButton);
      await flush(tester);

      expect(added, ['7290000066318']);
      // Searched again after the wizard, so a product just added is listed.
      expect(service.queries.where((q) => q == '7290000066318'), hasLength(2));
    });

    testWidgets('a barcode pasted after an empty result is not offered before '
        'its lookup ends', (tester) async {
      Future<void> onAddProduct(String _) async {}
      final service = _ControlledProductService();
      await start(tester, service, onAddProduct: onAddProduct);
      await search(tester, service, 'xyz', 'xyz', const []);
      expect(find.text('לא נמצאו תוצאות'), findsOneWidget);

      // During the pause the rows still belong to "xyz". Rebuild the screen
      // (as a parent rebuild would) so it reads the new field text.
      await tester.enterText(field, '7290000066318');
      await tester.pumpWidget(host(service, onAddProduct: onAddProduct));
      expect(find.text(BarcodeNotFoundSheet.title), findsNothing);
      expect(addButton, findsNothing);

      // The lookup is in flight.
      await tester.pump(searchDebounce);
      expect(service.queries.last, '7290000066318');
      expect(find.text(BarcodeNotFoundSheet.title), findsNothing);
      expect(addButton, findsNothing);

      service.answer('7290000066318', const []);
      await flush(tester);
      expect(find.text(BarcodeNotFoundSheet.title), findsOneWidget);
      expect(addButton, findsOneWidget);
    });

    testWidgets('a new barcode typed after an unknown one is not offered '
        'during the pause', (tester) async {
      final added = <String>[];
      Future<void> onAddProduct(String b) async => added.add(b);
      final service = _ControlledProductService();
      await start(tester, service, onAddProduct: onAddProduct);
      await search(
        tester,
        service,
        '7290000066318',
        '7290000066318',
        const [],
      );
      expect(addButton, findsOneWidget);

      await tester.enterText(field, '4006381333931');
      await tester.pumpWidget(host(service, onAddProduct: onAddProduct));
      expect(find.text(BarcodeNotFoundSheet.title), findsNothing);
      expect(addButton, findsNothing);
      expect(added, isEmpty);
    });

    testWidgets('an in-store code explains itself and offers no add',
        (tester) async {
      final service = _ControlledProductService();
      await start(tester, service, onAddProduct: (_) async {});
      await search(
        tester,
        service,
        '2000000000008',
        '2000000000008',
        const [],
      );

      expect(find.text(BarcodeProblem.inStore.message), findsOneWidget);
      expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);
    });

    testWidgets('without onAddProduct the barcode state has no add button',
        (tester) async {
      final service = _ControlledProductService();
      await start(tester, service);
      await search(
        tester,
        service,
        '7290000066318',
        '7290000066318',
        const [],
      );

      expect(find.text(BarcodeNotFoundSheet.title), findsOneWidget);
      expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);
    });

    testWidgets('a found barcode lists its product', (tester) async {
      final service = _ControlledProductService();
      await start(tester, service, onAddProduct: (_) async {});
      await search(
        tester,
        service,
        '7290000066318',
        '7290000066318',
        [_product('במבה')],
      );

      expect(find.text('במבה'), findsOneWidget);
      expect(find.text(BarcodeNotFoundSheet.title), findsNothing);
    });

    testWidgets('text that is not a valid barcode keeps the generic empty '
        'state', (tester) async {
      final service = _ControlledProductService();
      await start(tester, service, onAddProduct: (_) async {});
      await search(
        tester,
        service,
        '7290000066319',
        '7290000066319',
        const [],
      );

      expect(find.text('לא נמצאו תוצאות'), findsOneWidget);
      expect(find.text(BarcodeNotFoundSheet.title), findsNothing);
    });

    testWidgets('a barcode hidden by the filter level does not offer to add '
        'it', (tester) async {
      final service = _ControlledProductService();
      await start(
        tester,
        service,
        profile: const UserProfile(selectedAllergenIds: {'a-peanuts'}),
        onAddProduct: (_) async {},
      );
      await search(
        tester,
        service,
        '7290000066318',
        '7290000066318',
        [
          Product(
            id: 'p',
            nameHe: 'במבה',
            allergens: [
              ProductAllergen(
                allergenId: 'a-peanuts',
                allergenNameHe: 'בוטנים',
                severity: 'contains',
              ),
            ],
          ),
        ],
      );

      expect(find.text('אין מוצרים העונים על המסנן'), findsOneWidget);
      expect(addButton, findsNothing);
    });

    // #745 — a typed barcode with no live product asks whether a removed
    // product holds it, like the Scan tab (#713).
    group('removed barcode (#745)', () {
      const a = '7290000066318';
      const b = '4006381333931';

      testWidgets("#745: a removed product's barcode says so and offers no add",
          (tester) async {
        final removed = _ControlledRemovedCheck();
        final service = _ControlledProductService();
        await start(tester, service,
            onAddProduct: (_) async {}, isRemovedBarcode: removed.call);
        await search(tester, service, a, a, const []);

        // The check is in flight: nothing is offered yet.
        expect(removed.barcodes, [a]);
        expect(find.byType(SearchLoadingSkeleton), findsOneWidget);
        expect(addButton, findsNothing);

        removed.answer(a, true);
        await flush(tester);
        expect(find.text(BarcodeNotFoundSheet.removedTitle), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.removedBody), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.title), findsNothing);
        expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);
      });

      testWidgets('#745: a barcode that is not removed still offers to add',
          (tester) async {
        final removed = _ControlledRemovedCheck();
        final service = _ControlledProductService();
        await start(tester, service,
            onAddProduct: (_) async {}, isRemovedBarcode: removed.call);
        await search(tester, service, a, a, const []);
        removed.answer(a, false);
        await flush(tester);

        expect(find.text(BarcodeNotFoundSheet.title), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.body), findsOneWidget);
        expect(addButton, findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.removedTitle), findsNothing);
      });

      testWidgets(
          '#745: a failed removed check shows the error state and retry '
          'checks again', (tester) async {
        final removed = _ControlledRemovedCheck();
        final service = _ControlledProductService();
        await start(tester, service,
            onAddProduct: (_) async {}, isRemovedBarcode: removed.call);
        await search(tester, service, a, a, const []);
        removed.fail(a, Exception('boom'));
        await flush(tester);

        expect(find.text('שגיאה בטעינת תוצאות'), findsOneWidget);
        expect(find.text('שגיאה לא צפויה. נסה שוב.'), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.title), findsNothing);
        expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);

        await tester.tap(find.text('נסה שוב'));
        await flush(tester);
        expect(service.queries.where((q) => q == a), hasLength(2));
        service.answer(a, const []);
        await flush(tester);
        expect(removed.barcodes, [a, a]);
        removed.answer(a, false);
        await flush(tester);
        expect(addButton, findsOneWidget);
      });

      testWidgets('#745: a removed check with no answer in time shows the '
          'error state', (tester) async {
        final removed = _ControlledRemovedCheck();
        final service = _ControlledProductService();
        await start(tester, service,
            onAddProduct: (_) async {}, isRemovedBarcode: removed.call);
        await search(tester, service, a, a, const []);

        await tester.pump(RemovedBarcodeCheck.defaultTimeout);
        await flush(tester);
        expect(find.text('שגיאה בטעינת תוצאות'), findsOneWidget);
        expect(find.text('הבקשה ארכה יותר מדי זמן. נסה שוב.'), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.addProductLabel), findsNothing);
      });

      testWidgets('#745: a late removed answer for an older query is dropped',
          (tester) async {
        final removed = _ControlledRemovedCheck();
        final service = _ControlledProductService();
        await start(tester, service,
            onAddProduct: (_) async {}, isRemovedBarcode: removed.call);
        await search(tester, service, a, a, const []);
        expect(removed.barcodes, [a]);

        await search(tester, service, b, b, const []);
        expect(removed.barcodes, [a, b]);

        // A's answer arrives after B was asked: ignored.
        removed.answer(a, true);
        await flush(tester);
        expect(find.byType(SearchLoadingSkeleton), findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.removedTitle), findsNothing);

        removed.answer(b, false);
        await flush(tester);
        expect(find.text(BarcodeNotFoundSheet.title), findsOneWidget);
        expect(addButton, findsOneWidget);
        expect(find.text(BarcodeNotFoundSheet.removedTitle), findsNothing);
      });

      testWidgets('#745: a superseded barcode is not checked', (tester) async {
        final removed = _ControlledRemovedCheck();
        final service = _ControlledProductService();
        await start(tester, service,
            onAddProduct: (_) async {}, isRemovedBarcode: removed.call);

        await tester.enterText(field, a);
        await tester.pump(searchDebounce);
        await tester.enterText(field, b);
        await tester.pump(searchDebounce);
        expect(service.queries, ['', a, b]);

        service.answer(a, const []);
        await flush(tester);
        expect(removed.barcodes, isEmpty);

        service.answer(b, [_product('במבה')]);
        await flush(tester);
        expect(find.text('במבה'), findsOneWidget);
        expect(removed.barcodes, isEmpty);
      });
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

  /// Pages requested for [query], in call order.
  List<int> pagesFor(String query) =>
      [for (final c in calls) if (c.query == query) c.page];

  /// Unanswered calls for page [page] of [query].
  Iterable<_Call> _pendingPage(String query, int page) => calls.where((c) =>
      c.query == query && c.page == page && !c.completer.isCompleted);

  void answerPage(String query, int page, List<Product> results) {
    for (final c in _pendingPage(query, page).toList()) {
      c.completer.complete(results);
    }
  }

  void failPage(String query, int page, Object error) {
    for (final c in _pendingPage(query, page).toList()) {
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

/// Fake removed check (#745) that answers only when the test completes a
/// call, so tests can make answers arrive late or out of order.
class _ControlledRemovedCheck {
  final List<String> barcodes = <String>[];
  final Map<String, List<Completer<bool>>> _pending = {};

  Future<bool> call(String barcode) {
    barcodes.add(barcode);
    final completer = Completer<bool>();
    (_pending[barcode] ??= <Completer<bool>>[]).add(completer);
    return completer.future;
  }

  void answer(String barcode, bool removed) {
    for (final c in _pending.remove(barcode) ?? const <Completer<bool>>[]) {
      c.complete(removed);
    }
  }

  void fail(String barcode, Object error) {
    for (final c in _pending.remove(barcode) ?? const <Completer<bool>>[]) {
      c.completeError(error);
    }
  }
}

Product _product(String name) => Product(id: name, nameHe: name);

/// Checked, and contains peanuts: Avoid for a peanut-allergic profile.
Product _withPeanuts(String name) => Product(
      id: name,
      nameHe: name,
      verified: true,
      allergens: [
        ProductAllergen(
          allergenId: 'a-peanuts',
          allergenNameHe: 'בוטנים',
          severity: 'contains',
        ),
      ],
    );

/// Checked, no allergen: Safe.
Product _checked(String name) =>
    Product(id: name, nameHe: name, verified: true);
