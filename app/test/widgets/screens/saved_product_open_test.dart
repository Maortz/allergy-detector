import 'dart:async';

import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/favorites_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/saved_product_opener.dart';
import 'package:app/screens/saved_products_screen.dart';
import 'package:app/services/favorites_service.dart';
import 'package:app/services/saved_product_lookup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One screen that lists saved products, as the tests below drive it (#693).
class _Subject {
  const _Subject(this.name, this.build, this.emptyText);

  final String name;
  final Widget Function(ProductByIdLookup lookup) build;
  final String emptyText;
}

final _subjects = [
  _Subject(
    'FavoritesScreen',
    // The Scaffold shows the SnackBar; in the app it comes from MainContainer.
    (lookup) => MaterialApp(
      home: Scaffold(
        body: FavoritesScreen(
          userProfile: const UserProfile(),
          currentNavIndex: 3,
          onNavIndexChanged: (_) {},
          productResolver: lookup,
        ),
      ),
    ),
    'לא שמרת מוצרים עדיין',
  ),
  _Subject(
    'SavedProductsScreen',
    (lookup) => MaterialApp(home: SavedProductsScreen(productResolver: lookup)),
    'אין מוצרים שמורים',
  ),
];

Future<void> _seedSoyMilk() => FavoritesService.add(
      const Product(id: 'p1', nameHe: 'חלב סויה', brandNameHe: 'מותג א'),
    );

Future<void> _seedBread() => FavoritesService.add(
      const Product(id: 'p2', nameHe: 'לחם ללא גלוטן'),
    );

Product _found(String id) =>
    Product(id: id, nameHe: 'חלב סויה', allergens: const []);

Finder _row(String name) =>
    find.ancestor(of: find.text(name), matching: find.byType(InkWell)).first;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final subject in _subjects) {
    group(subject.name, () {
      testWidgets('a found product opens its details page', (tester) async {
        await _seedSoyMilk();
        await tester.pumpWidget(subject.build((id) async => _found(id)));
        await tester.pumpAndSettle();

        await tester.tap(_row('חלב סויה'));
        await tester.pumpAndSettle();

        expect(find.byType(ProductDetailsScreen), findsOneWidget);
      });

      testWidgets(
          'loading: the row shows a spinner and a second tap does not look up '
          'again', (tester) async {
        await _seedSoyMilk();
        final completer = Completer<Product?>();
        var calls = 0;
        await tester.pumpWidget(subject.build((_) {
          calls++;
          return completer.future;
        }));
        await tester.pumpAndSettle();

        final row = _row('חלב סויה');
        await tester.tap(row);
        await tester.pump();

        expect(
          find.descendant(
            of: row,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );

        await tester.tap(row);
        await tester.pump();
        expect(calls, 1);

        completer.complete(_found('p1'));
        await tester.pumpAndSettle();

        expect(find.byType(ProductDetailsScreen), findsOneWidget);
        expect(calls, 1);
      });

      testWidgets('a tap on another row while loading is ignored',
          (tester) async {
        await _seedSoyMilk();
        await _seedBread();
        final completer = Completer<Product?>();
        final ids = <String>[];
        await tester.pumpWidget(subject.build((id) {
          ids.add(id);
          return completer.future;
        }));
        await tester.pumpAndSettle();

        await tester.tap(_row('חלב סויה'));
        await tester.pump();
        await tester.tap(_row('לחם ללא גלוטן'));
        await tester.pump();

        expect(ids, ['p1']);

        completer.complete(null);
        await tester.pumpAndSettle();
      });

      testWidgets(
          'no connection: says it could not load, and retry opens the product',
          (tester) async {
        await _seedSoyMilk();
        var calls = 0;
        await tester.pumpWidget(subject.build((id) async {
          calls++;
          if (calls == 1) throw Exception('offline');
          return _found(id);
        }));
        await tester.pumpAndSettle();

        await tester.tap(_row('חלב סויה'));
        await tester.pumpAndSettle();

        expect(find.text(SavedProductOpenerText.unavailable), findsOneWidget);
        expect(find.byType(ProductDetailsScreen), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        await tester.tap(find.widgetWithText(SnackBarAction, 'נסה שוב'));
        await tester.pumpAndSettle();

        expect(find.byType(ProductDetailsScreen), findsOneWidget);
        expect(calls, 2);
      });

      testWidgets(
          'gone: says it is no longer in the catalog, and remove drops it',
          (tester) async {
        await _seedSoyMilk();
        await tester.pumpWidget(subject.build((_) async => null));
        await tester.pumpAndSettle();

        await tester.tap(_row('חלב סויה'));
        await tester.pumpAndSettle();

        expect(find.text(SavedProductOpenerText.gone), findsOneWidget);

        await tester.tap(find.widgetWithText(SnackBarAction, 'הסר ממועדפים'));
        await tester.pumpAndSettle();

        expect(find.text('חלב סויה'), findsNothing);
        expect(find.text(subject.emptyText), findsOneWidget);
        expect(await FavoritesService.isFavorite('p1'), isFalse);
      });

      testWidgets('leaving the screen while loading does nothing',
          (tester) async {
        await _seedSoyMilk();
        final completer = Completer<Product?>();
        await tester.pumpWidget(subject.build((_) => completer.future));
        await tester.pumpAndSettle();

        await tester.tap(_row('חלב סויה'));
        await tester.pump();

        await tester.pumpWidget(const SizedBox());
        completer.complete(null);
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.text(SavedProductOpenerText.gone), findsNothing);
      });
    });
  }

  // The toast moves to the parent Scaffold when "מוצרים שמורים" is popped,
  // so its "נסה שוב" can still be tapped after the screen is disposed.
  testWidgets(
      'SavedProductsScreen: retry on a toast left behind after popping the '
      'screen does nothing', (tester) async {
    await _seedSoyMilk();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => SavedProductsScreen(
                    productResolver: (_) async {
                      calls++;
                      throw Exception('offline');
                    },
                  ),
                ),
              ),
              child: const Text('open saved'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open saved'));
    await tester.pumpAndSettle();
    await tester.tap(_row('חלב סויה'));
    await tester.pumpAndSettle();
    expect(find.text(SavedProductOpenerText.unavailable), findsOneWidget);
    expect(calls, 1);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(find.byType(SavedProductsScreen), findsNothing);

    await tester.tap(find.widgetWithText(SnackBarAction, 'נסה שוב'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(calls, 1);
  });
}
