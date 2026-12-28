import 'package:flutter/material.dart';

import '../services/add_product_save_controller.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

/// The add-product save's status line (#703): what the save is doing and,
/// once [onStopWaiting] is given (after a short wait), a "הפסקת המתנה"
/// button. Blue tip-card style: this is information, not an error. It has no
/// spinner of its own; the submit button keeps the only one.
class AddProductSaveStatus extends StatelessWidget {
  const AddProductSaveStatus({
    super.key,
    required this.phase,
    this.onStopWaiting,
  });

  static const String uploadingPhotosLabel = 'מעלים את התמונות…';
  static const String savingLabel = 'שומרים את המוצר…';
  static const String stopWaitingHint =
      'זה לוקח יותר זמן מהרגיל. אפשר להפסיק לחכות, והפרטים והתמונות יישארו כאן.';
  static const String stopWaitingLabel = 'הפסקת המתנה';

  /// What the save is doing; [AddProductSavePhase.idle] shows nothing.
  final AddProductSavePhase phase;

  /// Stops waiting for the save; null hides the offer.
  final VoidCallback? onStopWaiting;

  @override
  Widget build(BuildContext context) {
    if (phase == AddProductSavePhase.idle) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    final uploading = phase == AddProductSavePhase.uploadingPhotos;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: context.colors.primaryTint,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  uploading
                      ? Icons.cloud_upload_outlined
                      : Icons.cloud_sync_outlined,
                  size: 20,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    uploading ? uploadingPhotosLabel : savingLabel,
                    style: AppTypography.bodySm.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            if (onStopWaiting != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                stopWaitingHint,
                style: AppTypography.bodyXs.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: onStopWaiting,
                  child: const Text(stopWaitingLabel),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
