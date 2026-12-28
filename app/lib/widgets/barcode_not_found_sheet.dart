import 'package:flutter/material.dart';

import '../core/app_keys.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import 'e2e_target.dart';

/// What the user chose on the barcode-not-found sheet.
enum BarcodeNotFoundAction { addProduct, scanAgain }

/// Shows the barcode-not-found sheet (search-scan.md §7.9, #643) and resolves
/// to the chosen action.
///
/// Dismissing the sheet (barrier tap, swipe down, system back) counts as
/// [BarcodeNotFoundAction.scanAgain]. [canAddProduct] false hides the
/// "הוספת המוצר" action for hosts that cannot open the wizard. [message]
/// replaces the body, e.g. to explain an in-store code (#679). [heading]
/// replaces the title, e.g. for a removed product's barcode (#713).
Future<BarcodeNotFoundAction> showBarcodeNotFoundSheet(
  BuildContext context, {
  required String barcode,
  bool canAddProduct = true,
  String message = BarcodeNotFoundSheet.body,
  String heading = BarcodeNotFoundSheet.title,
}) async {
  final action = await showModalBottomSheet<BarcodeNotFoundAction>(
    context: context,
    showDragHandle: true,
    // Sized to its content, not capped at 9/16 of the screen: the default cap
    // clips the two actions on short screens.
    isScrollControlled: true,
    builder: (_) => BarcodeNotFoundSheet(
      barcode: barcode,
      canAddProduct: canAddProduct,
      message: message,
      heading: heading,
    ),
  );
  return action ?? BarcodeNotFoundAction.scanAgain;
}

/// Body of the barcode-not-found sheet: says the product is missing, shows the
/// scanned barcode and offers "הוספת המוצר" and "סריקה נוספת".
class BarcodeNotFoundSheet extends StatelessWidget {
  const BarcodeNotFoundSheet({
    super.key,
    required this.barcode,
    this.canAddProduct = true,
    this.message = body,
    this.heading = title,
  });

  static const String title = 'מוצר לא נמצא במאגר';
  static const String body = 'אפשר להוסיף את המוצר למאגר, והקהילה תבדוק אותו.';
  static const String barcodeLabel = 'ברקוד';
  static const String addProductLabel = 'הוספת המוצר';
  static const String scanAgainLabel = 'סריקה נוספת';

  /// A removed product's barcode (#713).
  static const String removedTitle = 'המוצר הוסר מהמאגר';

  /// A removed product's barcode (#713).
  static const String removedBody = 'אי אפשר להוסיף שוב מוצר שהוסר מהמאגר.';

  /// The barcode the catalog lacks.
  final String barcode;

  /// Whether to offer "הוספת המוצר".
  final bool canAddProduct;

  /// The explanation under the barcode; [body] unless the host has a more
  /// specific one (an in-store code, #679).
  final String message;

  /// The sheet's title; [title] unless the barcode belongs to a removed
  /// product (#713).
  final String heading;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Built by the root Navigator, outside the screen's Directionality.
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        // Scrolls on very short screens or large text scales.
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.search_off,
                  size: 48,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  heading,
                  textAlign: TextAlign.center,
                  style: AppTypography.h3.copyWith(
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  barcodeLabel,
                  textAlign: TextAlign.center,
                  style: AppTypography.labelSm.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  barcode,
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.ltr,
                  style: AppTypography.labelBold.copyWith(
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: AppTypography.bodySm.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (canAddProduct) ...[
                  E2ETarget(
                    id: AppKeys.scanNotFoundAddProduct,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text(addProductLabel),
                      onPressed: () => Navigator.of(
                        context,
                      ).pop(BarcodeNotFoundAction.addProduct),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                E2ETarget(
                  id: AppKeys.scanNotFoundScanAgain,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text(scanAgainLabel),
                    onPressed: () => Navigator.of(
                      context,
                    ).pop(BarcodeNotFoundAction.scanAgain),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
