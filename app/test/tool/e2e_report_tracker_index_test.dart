import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_report/tracker_index.dart';

const _sample = '''
| # | Stitch title | Slug | Dart file | Stitch | Spec | Code | V-Spec | V-Art | Screen ID |
|---|---|---|---|---|---|---|---|---|---|
| 1 | דף הבית | `home-dashboard` | `home_screen.dart` | ✓ | ✓ | ✓ | ✓ | ✓ (art `3a2bc2f1`) | `4cbae145a6a34837ab47bdec527b10df` |

| Slug | Source | Dart file | Stitch | Spec | Code | V-Spec | V-Art | Screen ID |
|---|---|---|---|---|---|---|---|---|
| `product-details-caution` | `product-details-safe §5` | `product_details.dart` | ✓ | ✓ | ✓ | ✓ | ✓ | `cc547da888234066a41c3f6b870f9109` |
| `_dialogs` D-1 wizard-exit | `_dialogs.md#d-1` | `utils/app_dialogs.dart` | ✓ | ✓ | ✓ | ✓ | ⚠ | `e04e8b6554954cf9b29b2e956db95e38` |
| `no-id-yet` | x | y | ✗ | ✓ | ✗ | — | — | — |
| `home-dashboard` | duplicate | z | ✓ | ✓ | ✓ | ✓ | ✓ | `00000000000000000000000000000000` |

| Item | Spec ref (parent §) | Stitch | Spec | Code | V-Spec | V-Art | Screen ID |
|---|---|---|---|---|---|---|---|
| active-search-results — empty | `active-search-results.md §5.3` | ✓ | ◐ | ✓ | ✓ | ⚠ | `e504f73fec524b4ba013905f061a5768` |
''';

void main() {
  final screens = parseTrackerIndex(_sample);

  test('reads the slug and the last-column screen ID', () {
    expect(screens['home-dashboard']!.screenId, '4cbae145a6a34837ab47bdec527b10df');
  });
  test('a slug in the first column (derived table) works', () {
    expect(screens['product-details-caution']!.screenId, 'cc547da888234066a41c3f6b870f9109');
  });
  test('only cells that are exactly one backticked kebab slug count', () {
    expect(screens.keys.toSet(), {'home-dashboard', 'product-details-caution', 'no-id-yet'});
  });
  test('the first row per slug wins', () {
    expect(screens['home-dashboard']!.screenId, isNot('00000000000000000000000000000000'));
  });
  test('a row without a screen ID has a null screenId', () {
    expect(screens['no-id-yet']!.screenId, isNull);
  });
  test('specFileName is <slug>.md', () {
    expect(screens['home-dashboard']!.specFileName, 'home-dashboard.md');
  });
  test('parses the real tracker', () {
    final real = parseTrackerIndex(
      File('../docs/superpowers/specs/2026-05-19-stitch-screens/index.md').readAsStringSync(),
    );
    expect(real['onboarding-allergen-selection']!.screenId, '565153749ead4760b7cb331cf3ae28a9');
    expect(real['product-details-caution']!.screenId, 'cc547da888234066a41c3f6b870f9109');
    expect(real.keys, contains('nav-drawer-admin'));
    expect(real.keys.where((k) => k.contains('.')), isEmpty);
  });
}
