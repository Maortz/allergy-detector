import 'package:flutter/material.dart';

/// Primary-blue `qr_code` badge that sits in the active-search field's
/// RTL-trailing suffix slot and switches back to scan mode
/// (`active-search-results.md` §4.1 / §7.4, AS3).
///
/// The visual is a 28×28 rounded tile; the tap target around it is 48×48 so
/// it meets the Android tap-target guideline.
class ScanModeBadge extends StatelessWidget {
  const ScanModeBadge({super.key, required this.onPressed});

  /// Called when the badge is tapped.
  final VoidCallback onPressed;

  static const double tapTargetSize = 48;
  static const double tileSize = 28;
  static const double iconSize = 16;
  static const double radius = 8;
  static const String tooltip = 'סריקת ברקוד';

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: SizedBox.square(
        dimension: tapTargetSize,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onPressed,
            customBorder: const CircleBorder(),
            child: Center(
              child: SizedBox.square(
                dimension: tileSize,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colorScheme.primary,
                    borderRadius: BorderRadius.circular(radius),
                  ),
                  child: Icon(
                    Icons.qr_code,
                    size: iconSize,
                    color: colorScheme.onPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
