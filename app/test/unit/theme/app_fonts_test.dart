import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:app/theme/app_fonts.dart';
import 'package:app/theme/app_typography.dart';

void main() {
  group('Hebrew fallback (issue #429)', () {
    testWidgets('AppTypography.all lists every token', (tester) async {
      expect(AppTypography.all.keys, <String>[
        'h1', 'h2', 'h3', 'titleSm', 'titleMd', 'titleStrong', 'titleLg',
        'bodyLg', 'bodyMd', 'labelMd', 'bodySm', 'labelBold', 'bodyMdBold',
        'bodyXs', 'labelSm', 'labelSmBold', 'labelSmRegular', 'brandInitial',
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

  group('bundled fonts (issue #429)', () {
    // Measures synchronously with no pump: passes only if the bootstrap
    // already awaited every font load.
    testWidgets('Hebrew renders with real glyphs in every style',
        (tester) async {
      const hebrew = 'שלום עולם'; // 9 chars; FlutterTest boxes are 1em each
      for (final MapEntry(key: name, value: style)
          in AppTypography.all.entries) {
        final boxWidth = hebrew.length * style.fontSize!;
        expect(_width(hebrew, style), lessThan(boxWidth * 0.75), reason: name);
      }
    });

    testWidgets('Latin renders in the bundled Public Sans / Inter',
        (tester) async {
      for (final MapEntry(key: name, value: style)
          in AppTypography.all.entries) {
        final boxWidth = 'Hello'.length * style.fontSize!;
        expect(_width('Hello', style), lessThan(boxWidth * 0.75),
            reason: name);
      }
    });

    testWidgets('test bootstrap disables google_fonts runtime fetching',
        (tester) async {
      expect(GoogleFonts.config.allowRuntimeFetching, isFalse);
    });

    testWidgets('every AppTypography variant has a bundled google_fonts file',
        (tester) async {
      const weightNames = <int, String>{
        400: 'Regular', 500: 'Medium', 600: 'SemiBold', 700: 'Bold',
      };
      final assets = (await tester.runAsync(
        () => AssetManifest.loadFromAssetBundle(rootBundle),
      ))!.listAssets();
      for (final MapEntry(key: name, value: style)
          in AppTypography.all.entries) {
        // google_fonts names the loaded family `<Family>_<variant>`.
        final family = style.fontFamily!.split('_').first;
        final weight = weightNames[style.fontWeight!.value];
        expect(assets,
            contains('assets/fonts/google_fonts/$family-$weight.ttf'),
            reason: name);
      }
    });

    testWidgets('Hebrew fallback and OFL license files are bundled',
        (tester) async {
      final assets = (await tester.runAsync(
        () => AssetManifest.loadFromAssetBundle(rootBundle),
      ))!.listAssets();
      expect(assets, containsAll(AppFonts.hebrewFontAssets));
      expect(assets, containsAll(<String>[
        'assets/fonts/google_fonts/PublicSans-OFL.txt',
        'assets/fonts/google_fonts/Inter-OFL.txt',
        'assets/fonts/noto_sans_hebrew/OFL.txt',
      ]));
    });
  });

  group('AppFonts.configure (issue #429)', () {
    testWidgets('disables google_fonts runtime fetching', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = true;
      addTearDown(() => GoogleFonts.config.allowRuntimeFetching = false);
      AppFonts.configure();
      expect(GoogleFonts.config.allowRuntimeFetching, isFalse);
    });

    testWidgets('registers the OFL license of every bundled family',
        (tester) async {
      AppFonts.configure();
      final entries = (await tester.runAsync(
        () => LicenseRegistry.licenses.toList(),
      ))!;
      final packages = {for (final e in entries) ...e.packages};
      expect(packages,
          containsAll(<String>['Public Sans', 'Inter', 'Noto Sans Hebrew']));
      final noto = entries.firstWhere(
          (e) => e.packages.contains('Noto Sans Hebrew'));
      expect(noto.paragraphs.map((p) => p.text).join('\n'),
          contains('SIL Open Font License'));
    });
  });
}

double _width(String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.rtl,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}
