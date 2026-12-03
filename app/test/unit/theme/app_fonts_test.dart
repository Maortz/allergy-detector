import 'package:flutter_test/flutter_test.dart';
import 'package:app/theme/app_fonts.dart';
import 'package:app/theme/app_typography.dart';

void main() {
  group('Hebrew fallback (issue #429)', () {
    testWidgets('AppTypography.all lists every token', (tester) async {
      expect(AppTypography.all.keys, <String>[
        'h1', 'h2', 'h3', 'titleMd', 'titleStrong', 'titleLg', 'bodyLg',
        'bodyMd', 'labelMd', 'bodySm', 'labelBold', 'bodyMdBold', 'bodyXs',
        'labelSm', 'labelSmBold', 'labelSmRegular', 'brandInitial',
      ]);
    });

    testWidgets('every AppTypography style falls back to Noto Sans Hebrew',
        (tester) async {
      for (final MapEntry(key: name, value: style)
          in AppTypography.all.entries) {
        expect(style.fontFamilyFallback, AppFonts.fallback, reason: name);
      }
      expect(AppFonts.fallback, <String>['NotoSansHebrew']);
    });

    testWidgets('copyWith keeps the Hebrew fallback', (tester) async {
      expect(
        AppTypography.bodyMd.copyWith(fontSize: 40).fontFamilyFallback,
        AppFonts.fallback,
      );
    });
  });
}
