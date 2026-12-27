import 'package:flutter/material.dart';

import '../models/product.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

/// A notice the product page shows under the status indicator for a product
/// an admin moderated (#656): removed from the database, or discontinued by
/// the manufacturer.
enum ProductNotice {
  removed(
    Icons.block,
    'המוצר הוסר מהמאגר',
    'הוא לא מופיע בחיפוש ובסריקה, ואין לסמוך על המידע שבו. קראו את התווית על האריזה.',
  ),
  discontinued(
    Icons.info_outline,
    'המוצר הופסק',
    'היצרן הפסיק לייצר אותו, וייתכן שעדיין יש אותו בחנויות. קראו את התווית על האריזה.',
  );

  const ProductNotice(this.icon, this.title, this.body);

  final IconData icon;
  final String title;
  final String body;

  /// The notice for [product]: removed (archived) wins over discontinued;
  /// `null` for a product with neither.
  static ProductNotice? of(Product product) {
    if (product.isArchived) return removed;
    if (product.isDiscontinued) return discontinued;
    return null;
  }
}

/// Full-width neutral banner with the [notice]'s icon, title and body.
class ProductNoticeBanner extends StatelessWidget {
  const ProductNoticeBanner({super.key, required this.notice});

  final ProductNotice notice;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsetsDirectional.fromSTEB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          0,
        ),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(notice.icon, size: 20, color: colorScheme.onSurfaceVariant),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    notice.title,
                    style: AppTypography.labelBold.copyWith(
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    notice.body,
                    style: AppTypography.bodyXs.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
