import 'package:app/theme/app_colors.dart';
import 'package:app/widgets/scan_mode_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late int taps;

  setUp(() => taps = 0);

  Widget host() => MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: AppColors.primary)
              .copyWith(primary: AppColors.primary),
        ),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Center(child: ScanModeBadge(onPressed: () => taps++)),
          ),
        ),
      );

  testWidgets('renders a 16 pt qr_code icon on a 28x28 primary tile',
      (tester) async {
    await tester.pumpWidget(host());
    final icon = tester.widget<Icon>(find.byIcon(Icons.qr_code));
    expect(icon.size, 16);
    final tile = find
        .ancestor(
          of: find.byIcon(Icons.qr_code),
          matching: find.byType(DecoratedBox),
        )
        .first;
    expect(tester.getSize(tile), const Size(28, 28));
    final deco = tester.widget<DecoratedBox>(tile).decoration as BoxDecoration;
    expect(deco.color, AppColors.primary);
    expect(deco.borderRadius, BorderRadius.circular(8));
  });

  testWidgets('tap target is 48x48 and carries the tooltip', (tester) async {
    await tester.pumpWidget(host());
    expect(tester.getSize(find.byType(ScanModeBadge)), const Size(48, 48));
    expect(find.byTooltip('סריקת ברקוד'), findsOneWidget);
  });

  testWidgets('tap calls onPressed once', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.byType(ScanModeBadge));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('meets the Android tap-target guideline', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host());
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });
}
