import 'package:flutter/material.dart';

/// Shared brand gradients for the Clinical Clarity RTL design system.
///
/// Built from the active [ColorScheme], so light and dark themes follow
/// automatically. Never hard-code their colours.
class AppGradients {
  AppGradients._();

  /// Top-to-bottom brand scrim: transparent at the top, `primary` at 60 % in
  /// the middle, solid `primary` at the bottom.
  ///
  /// Painted over the photo of the community hub "עזרו לקהילה" hero card
  /// (community-hub.md §4.4) and over the `primaryContainer` fill of the
  /// onboarding hero band (onboarding-allergen-selection.md §4.4, #468).
  static LinearGradient heroScrim(ColorScheme colorScheme) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          colorScheme.primary.withValues(alpha: 0.60),
          colorScheme.primary,
        ],
      );
}
