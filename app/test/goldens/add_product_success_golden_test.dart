@Tags(<String>['golden'])
library;

import 'package:app/screens/add_product_success_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Add Product success — spec `add-product-success.md`, Stitch screen
/// `7f85b05267594677827497af62b8de1e`. Host: direct.
void main() {
  setUp(goldenAppSetUp);

  goldenCases('add_product_success', <GoldenCase>[
    // divergence: #474 app bar shows stale brand "בטיחות מזון" (DD-8).
    // divergence: #477 centred title (DD-15).
    GoldenCase(
      'default',
      () => AddProductSuccessScreen(onReturnToCommunity: () {}),
    ),
  ]);
}
