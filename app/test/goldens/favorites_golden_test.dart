@Tags(<String>['golden'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Favorites tab — no standalone spec (◐; DD-2 tab 4 = Favorites, glossary
/// bottom-nav); Stitch list `1a06439f518f4a25b919c322a25bc5c2`, empty
/// `426bcc95dca14bf0ae93c4500a1f306c`. Host: real `MainContainer`, tab 3.
void main() {
  setUp(goldenAppSetUp);

  goldenCases('favorites', <GoldenCase>[
    // divergence: #469 shell app bar lacks brand text + avatar (DD-8).
    GoldenCase(
      'list',
      () => goldenMainContainer(GoldenFixtures.activeUser),
      prepare: () => GoldenFixtures.seedFavorites(goldenNow),
      arrange: (t) => openMainTab(t, 3),
    ),
    // divergence: #375 empty-state copy/icon differ from the art (V-Art ⚠ in tracker).
    GoldenCase(
      'empty',
      () => goldenMainContainer(GoldenFixtures.activeUser),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) => openMainTab(t, 3),
    ),
  ]);
}
