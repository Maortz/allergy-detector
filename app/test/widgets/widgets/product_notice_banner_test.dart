// Issue #656: the removed / discontinued notice of the product page.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/models/product.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/widgets/product_notice_banner.dart';

Widget _wrap(Widget child, {ThemeData? theme}) => MaterialApp(
      theme: theme ?? buildAppTheme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: child),
      ),
    );

void main() {
  group('ProductNotice (#656)', () {
    test('ProductNotice.of picks removed over discontinued', () {
      expect(
        ProductNotice.of(const Product(
          id: '1',
          nameHe: 'x',
          isArchived: true,
          isDiscontinued: true,
        )),
        ProductNotice.removed,
      );
      expect(
        ProductNotice.of(
          const Product(id: '1', nameHe: 'x', isDiscontinued: true),
        ),
        ProductNotice.discontinued,
      );
      expect(ProductNotice.of(const Product(id: '1', nameHe: 'x')), isNull);
    });

    for (final notice in ProductNotice.values) {
      testWidgets('shows the title, body and icon: ${notice.name}',
          (tester) async {
        await tester.pumpWidget(_wrap(ProductNoticeBanner(notice: notice)));
        expect(find.text(notice.title), findsOneWidget);
        expect(find.text(notice.body), findsOneWidget);
        expect(find.byIcon(notice.icon), findsOneWidget);
      });
    }

    testWidgets('works in dark theme', (tester) async {
      await tester.pumpWidget(_wrap(
        const ProductNoticeBanner(notice: ProductNotice.removed),
        theme: buildDarkAppTheme(),
      ));
      expect(find.text(ProductNotice.removed.title), findsOneWidget);
    });
  });
}
