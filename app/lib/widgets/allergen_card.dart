import 'package:flutter/material.dart';
import '../models/allergen.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

class AllergenCard extends StatelessWidget {
  final Allergen allergen;
  final bool isSelected;

  /// When `true` the card renders as a disabled chip (40% opacity icon+label,
  /// `lock` badge, no taps), per spec
  /// `add-product-step-4-may-contain.md §7.2` — used on step 4 for allergens
  /// already selected as "contains" in step 3.
  final bool locked;
  final VoidCallback? onTap;

  const AllergenCard({
    super.key,
    required this.allergen,
    this.isSelected = false,
    this.locked = false,
    this.onTap,
  });

  IconData _getIcon() {
    // Catalog IDs are UUIDs, so match on the English name first (populated for
    // every seeded allergen) and fall back to the id for any legacy slug usage.
    final key = '${allergen.nameEn ?? ''} ${allergen.id}'.toLowerCase();
    if (key.contains('shellfish') || key.contains('crustacean')) {
      return Icons.pool;
    } else if (key.contains('peanut')) {
      // DD-9 / spec S4-6: peanut → `park`.
      return Icons.park;
    } else if (key.contains('nut')) {
      return Icons.spa;
    } else if (key.contains('milk') || key.contains('dairy')) {
      return Icons.water_drop;
    } else if (key.contains('egg')) {
      return Icons.egg;
    } else if (key.contains('wheat') || key.contains('gluten')) {
      return Icons.grass;
    } else if (key.contains('soy')) {
      return Icons.eco;
    } else if (key.contains('fish')) {
      return Icons.set_meal;
    } else if (key.contains('sesame')) {
      return Icons.grain;
    }
    return Icons.warning_amber;
  }

  @override
  Widget build(BuildContext context) {
    // DD-13: unselected and selected both use surface bg; only border changes.
    // Icon and label colours are IDENTICAL in both states (spec §4 / S3-6).
    final colorScheme = Theme.of(context).colorScheme;
    final unselectedBorderColor = context.colors.borderSubtle;
    final selectedBorderColor = colorScheme.primary;

    final card = Container(
      // Glossary `#allergen-chip` Variant C: `EdgeInsets.all(8)`. The icon +
      // label column is centred, so roomy tiles render identically at any
      // padding; `md` (16) left the fixed-aspect grid tiles of a 320 dp phone
      // up to 1.5 px short (#455).
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isSelected ? selectedBorderColor : unselectedBorderColor,
          width: isSelected ? 2.0 : 1.5,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            _getIcon(),
            size: 24,
            color: colorScheme.outline, // unchanged across states
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            allergen.nameHe,
            style: AppTypography.labelBold.copyWith(
              color: colorScheme.onSurfaceVariant, // unchanged across states
            ),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );

    if (locked) {
      // Disabled-chip variant per `add-product-step-4-may-contain §7.2`:
      // 40% opacity icon+label, lock badge top-start, no taps.
      return IgnorePointer(
        ignoring: true,
        child: Tooltip(
          message: 'כבר סומן בשלב 3',
          child: Stack(
            // Fill the grid cell exactly like the unselected card; without an
            // explicit fit the (loose) Stack would let the non-positioned card
            // shrink to its intrinsic size, breaking grid alignment (#335).
            fit: StackFit.expand,
            children: [
              Opacity(opacity: 0.4, child: card),
              PositionedDirectional(
                top: 6,
                start: 6,
                child: Icon(
                  Icons.lock,
                  size: 14,
                  color: colorScheme.outline,
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Wrap selected card in Stack to add the check_circle badge (DD-13).
    if (isSelected) {
      return GestureDetector(
        onTap: onTap,
        child: Stack(
          // Fill the grid cell exactly like the unselected card. A bare Stack
          // is StackFit.loose, which hands the non-positioned card loose
          // constraints — it then collapses to its intrinsic content size, so
          // a selected card rendered smaller/mis-shaped than its neighbours
          // (#335). StackFit.expand forces it to match the cell.
          fit: StackFit.expand,
          children: [
            card,
            PositionedDirectional(
              top: 6,
              start: 6,
              child: Icon(
                Icons.check_circle,
                size: 18,
                color: colorScheme.primary,
              ),
            ),
          ],
        ),
      );
    }

    return GestureDetector(
      onTap: onTap,
      child: card,
    );
  }
}
