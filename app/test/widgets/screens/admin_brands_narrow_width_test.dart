import 'package:app/screens/admin_brands_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../a11y/ux_fixtures.dart';
import '../../helpers/ux_guidelines.dart';

/// Issue #455: the admin brands bento (search + stats) and brand rows
/// overflowed horizontally at 1.0x text on 320, 360 and even 390 dp phones.
/// The UX suite only checks 320 dp at 1.0x, so the wider phones are pinned
/// here.
void main() {
  const screen = UxScreen('admin-trusted-brands', _build);

  for (final width in <double>[320, 360, 390]) {
    testWidgets('no overflow at ${width.toInt()} dp wide, 1.0x text',
        (tester) async {
      await pumpUxScreen(
        tester,
        screen,
        theme: UxTheme.light,
        size: Size(width, 800),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('תנובה'), findsOneWidget);
      expect(find.byType(Switch), findsNWidgets(2));
    });
  }
}

Widget _build() => AdminBrandsScreen.testable(brandService: UxFakeBrandService());
