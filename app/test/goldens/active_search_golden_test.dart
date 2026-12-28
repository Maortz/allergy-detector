@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:app/core/app_keys.dart';
import 'package:app/models/product.dart';
import 'package:app/screens/search_screen.dart';
import 'package:app/utils/search_query.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fakes.dart';
import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Active search results — spec `active-search-results.md` (§5.1 loading,
/// §5.3 empty, §5.4 error), Stitch screen `45d081ae18b143ca8e15b12469468d9a`
/// (empty: `e504f73fec524b4ba013905f061a5768`; error:
/// `70dbaf144e6e42098f63fda967cd4102`; loading:
/// `039a3d7b5fb94e3ca509963e9589dd33`). Host: direct `SearchScreenContent`.
void main() {
  setUp(goldenAppSetUp);

  Widget search(GoldenProductService service) => SearchScreenContent(
        userProfile: GoldenFixtures.activeUser,
        allergens: GoldenFixtures.catalog,
        onProfileUpdated: (_) {},
        productService: service,
        isRemovedBarcode: (_) async => false,
      );

  goldenCases('active_search', <GoldenCase>[
    GoldenCase(
      'populated',
      () => search(
        GoldenProductService(
          results: <Product>[
            GoldenFixtures.avoidProduct,
            GoldenFixtures.cautionProduct,
            GoldenFixtures.safeProduct,
          ],
        ),
      ),
      arrange: (t) async {
        await t.enterText(
          find.byKey(const ValueKey<String>(AppKeys.searchField)),
          'חטיף',
        );
        await t.pump(searchDebounce);
        FocusManager.instance.primaryFocus?.unfocus();
        await settleGolden(t);
      },
    ),
    GoldenCase(
      'loading',
      () => search(GoldenProductService(searchPending: true)),
      variants: GoldenVariant.phoneThemes,
      settle: false,
    ),
    GoldenCase(
      'no_results',
      () => search(GoldenProductService()),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await t.enterText(
          find.byKey(const ValueKey<String>(AppKeys.searchField)),
          'קרקר כוסמין',
        );
        await t.pump(searchDebounce);
        FocusManager.instance.primaryFocus?.unfocus();
        await settleGolden(t);
      },
    ),
    GoldenCase(
      'error',
      () => search(
        GoldenProductService(
          searchError: const SocketException('Connection refused'),
        ),
      ),
      variants: GoldenVariant.phoneThemes,
    ),
  ]);
}
