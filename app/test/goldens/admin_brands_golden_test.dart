@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:app/screens/admin_brands_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fakes.dart';
import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Manage Trusted Brands — spec `admin-trusted-brands.md` (§5.3 empty, §5.9
/// denied / TB11), Stitch screen `59e6d26de9a64bec9123ec396aae32fc` (empty:
/// `ccda9e77c2ba455a8538b30f7b2a97c0`). Host: `AdminBrandsScreen.testable`
/// (existing seam).
void main() {
  setUp(goldenAppSetUp);

  Widget brands(GoldenBrandService service, {bool isAdmin = true}) =>
      AdminBrandsScreen.testable(
        brandService: service,
        isAdmin: isAdmin,
        profile: GoldenFixtures.adminUser,
      );

  goldenCases('admin_brands', <GoldenCase>[
    // divergence: #481 cramped phone rows (brand bar + add button fixed).
    GoldenCase(
      'populated',
      () => brands(GoldenBrandService(brands: GoldenFixtures.brands)),
    ),
    GoldenCase(
      'empty',
      () => brands(GoldenBrandService()),
      variants: GoldenVariant.phoneThemes,
    ),
    GoldenCase(
      'loading',
      () => brands(GoldenBrandService(fetchPending: true)),
      variants: GoldenVariant.phoneThemes,
      settle: false,
    ),
    GoldenCase(
      'load_error',
      () => brands(
        GoldenBrandService(
          fetchError: const SocketException('Connection refused'),
        ),
      ),
      variants: GoldenVariant.phoneThemes,
    ),
    GoldenCase(
      'denied',
      () => brands(
        GoldenBrandService(brands: GoldenFixtures.brands),
        isAdmin: false,
      ),
      variants: GoldenVariant.phoneThemes,
    ),
  ]);
}
