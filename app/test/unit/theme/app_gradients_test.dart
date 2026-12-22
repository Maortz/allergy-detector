import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/theme/app_colors.dart';
import 'package:app/theme/app_gradients.dart';

void main() {
  // Plain ColorSchemes (not buildAppTheme) keep these pure: no google_fonts
  // load, so a plain `test()` is safe.
  group('AppGradients.heroScrim (community-hub §4.4)', () {
    test('runs top to bottom: transparent, primary 60 %, primary', () {
      const scheme = ColorScheme.light(primary: AppColors.primary);
      final gradient = AppGradients.heroScrim(scheme);

      expect(gradient.begin, Alignment.topCenter);
      expect(gradient.end, Alignment.bottomCenter);
      expect(gradient.stops, isNull);
      expect(gradient.colors, [
        Colors.transparent,
        AppColors.primary.withValues(alpha: 0.60),
        AppColors.primary,
      ]);
    });

    test('follows the dark-theme primary', () {
      const scheme = ColorScheme.dark(primary: AppDarkColors.primary);
      final gradient = AppGradients.heroScrim(scheme);

      expect(gradient.colors[1], AppDarkColors.primary.withValues(alpha: 0.60));
      expect(gradient.colors.last, AppDarkColors.primary);
    });

    test('is value-equal for the same scheme', () {
      const scheme = ColorScheme.light(primary: AppColors.primary);
      expect(AppGradients.heroScrim(scheme), AppGradients.heroScrim(scheme));
    });
  });
}
