import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_fonts.dart';

class AppTypography {
  AppTypography._();

  static TextStyle get h1 => _publicSans(
    fontSize: 30, fontWeight: FontWeight.w700, height: 38 / 30,
  );
  static TextStyle get h2 => _publicSans(
    fontSize: 24, fontWeight: FontWeight.w600, height: 32 / 24,
  );
  static TextStyle get h3 => _publicSans(
    fontSize: 20, fontWeight: FontWeight.w600, height: 28 / 20,
  );
  // SemiBold 16 pt Public Sans — detail-bar / wizard app-bar title. This is the
  // token the specs call `AppTypography.titleMedium` (_components-glossary
  // #app-bar); named `titleSm` to sit below [titleMd] (18) and [titleLg] (22).
  // Issue #479.
  static TextStyle get titleSm => _publicSans(
    fontSize: 16, fontWeight: FontWeight.w600, height: 24 / 16,
  );
  static TextStyle get titleMd => _publicSans(
    fontSize: 18, fontWeight: FontWeight.w600, height: 28 / 18,
  );
  // Bold 18 pt Public Sans heading (e.g. add-product step-4 section title) —
  // distinct from [titleMd]'s SemiBold weight. See add-product-step-4 §4.1.
  static TextStyle get titleStrong => _publicSans(
    fontSize: 18, fontWeight: FontWeight.w700, height: 24 / 18,
  );
  // SemiBold 22 pt Public Sans heading — onboarding welcome headline per
  // onboarding-allergen-selection §4.2. Sits between [h2] (24) and [h3] (20);
  // distinct from [titleMd]'s 18 pt. Issue #237.
  static TextStyle get titleLg => _publicSans(
    fontSize: 22, fontWeight: FontWeight.w600, height: 30 / 22,
  );
  static TextStyle get bodyLg => _inter(
    fontSize: 18, fontWeight: FontWeight.w400, height: 28 / 18,
  );
  static TextStyle get bodyMd => _inter(
    fontSize: 16, fontWeight: FontWeight.w400, height: 24 / 16,
  );
  // 16 pt Inter Medium — e.g. the onboarding brand-header "SafeBite" text
  // (onboarding-allergen-selection §4.1). Distinct from [bodyMd] (Regular w400).
  static TextStyle get labelMd => _inter(
    fontSize: 16, fontWeight: FontWeight.w500, height: 24 / 16,
  );
  static TextStyle get bodySm => _inter(
    fontSize: 14, fontWeight: FontWeight.w400, height: 20 / 14,
  );
  static TextStyle get labelBold => _inter(
    fontSize: 14, fontWeight: FontWeight.w600, height: 20 / 14,
  );
  /// [bodyMd] at semibold weight — e.g. empty/error state titles (StateView).
  static TextStyle get bodyMdBold => _inter(
    fontSize: 16, fontWeight: FontWeight.w600, height: 24 / 16,
  );
  // 13 pt Inter Regular body — sub-instruction copy too small for [bodySm]
  // (14 pt). See add-product-step-4 §4.1.
  static TextStyle get bodyXs => _inter(
    fontSize: 13, fontWeight: FontWeight.w400, height: 18 / 13,
  );
  static TextStyle get labelSm => _inter(
    fontSize: 12, fontWeight: FontWeight.w500, height: 16 / 12,
  );
  // 12 pt Inter weight variants of [labelSm] used by the step-progress footer
  // (percent label is SemiBold, "שלב X מתוך Y" is Regular).
  static TextStyle get labelSmBold => _inter(
    fontSize: 12, fontWeight: FontWeight.w600, height: 16 / 12,
  );
  static TextStyle get labelSmRegular => _inter(
    fontSize: 12, fontWeight: FontWeight.w400, height: 16 / 12,
  );
  // 22 pt Inter SemiBold — initial-letter brand-logo fallback chip.
  // See admin-trusted-brands §7.4 / TB7 (the only 22 pt size in the system).
  static TextStyle get brandInitial => _inter(
    fontSize: 22, fontWeight: FontWeight.w600, height: 28 / 22,
  );

  /// Every token above, keyed by getter name. Used by theme-wide tests and by
  /// the test bootstrap to preload every bundled font variant. New tokens must
  /// be added here too.
  static Map<String, TextStyle> get all => <String, TextStyle>{
    'h1': h1,
    'h2': h2,
    'h3': h3,
    'titleSm': titleSm,
    'titleMd': titleMd,
    'titleStrong': titleStrong,
    'titleLg': titleLg,
    'bodyLg': bodyLg,
    'bodyMd': bodyMd,
    'labelMd': labelMd,
    'bodySm': bodySm,
    'labelBold': labelBold,
    'bodyMdBold': bodyMdBold,
    'bodyXs': bodyXs,
    'labelSm': labelSm,
    'labelSmBold': labelSmBold,
    'labelSmRegular': labelSmRegular,
    'brandInitial': brandInitial,
  };

  // Public Sans / Inter load from bundled assets (issue #429). Neither has
  // Hebrew glyphs, so each style chains to the bundled Noto Sans Hebrew. The
  // fallback must be applied after the google_fonts call: google_fonts
  // overwrites `fontFamilyFallback` on the style it returns.
  static TextStyle _publicSans({
    required double fontSize,
    required FontWeight fontWeight,
    required double height,
  }) =>
      GoogleFonts.publicSans(
        fontSize: fontSize, fontWeight: fontWeight, height: height,
      ).copyWith(fontFamilyFallback: AppFonts.fallback);

  static TextStyle _inter({
    required double fontSize,
    required FontWeight fontWeight,
    required double height,
  }) =>
      GoogleFonts.inter(
        fontSize: fontSize, fontWeight: fontWeight, height: height,
      ).copyWith(fontFamilyFallback: AppFonts.fallback);
}
