import 'package:flutter/material.dart';

import '../core/app_keys.dart';
import '../models/allergen.dart';
import '../models/allergen_declaration.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../utils/allergen_icons.dart';
import 'e2e_target.dart';

/// Read-only summary of a new product's allergens before sending (#687,
/// `add-product-step-4-may-contain.md` §7.10).
///
/// Every allergen of [catalog] appears in exactly one of three groups —
/// "מכיל", "עלול להכיל" and "לא מופיע בתווית" — so "not mentioned" is
/// never read as "absent" without the user seeing it (design §4.2). When
/// nothing is marked, a note says the product will be saved as containing
/// none of the allergens.
class AllergenDeclarationSummary extends StatelessWidget {
  const AllergenDeclarationSummary({
    super.key,
    required this.declaration,
    required this.catalog,
    required this.onEditContains,
    required this.onEditMayContain,
  });

  /// The user's marks from steps 3 and 4.
  final AllergenDeclaration declaration;

  /// The allergens to list, in display order (step 3/4 category order).
  final List<Allergen> catalog;

  /// Back to step 3; null disables the "שינוי" link.
  final VoidCallback? onEditContains;

  /// Back to step 4; null disables the "שינוי" link.
  final VoidCallback? onEditMayContain;

  /// Group title for "contains" (#687).
  static const String containsTitle = 'מכיל';

  /// Group title for "may contain" (#687).
  static const String mayContainTitle = 'עלול להכיל';

  /// Group title for allergens without a mark (#687).
  static const String notOnLabelTitle = 'לא מופיע בתווית';

  /// Line under [notOnLabelTitle]: what saving means for them (#687).
  static const String notOnLabelNote = 'המוצר יישמר כמוצר שאינו מכיל אותם.';

  /// Note shown when nothing is marked (#687).
  static const String nothingMarkedNote =
      'לא סימנתם אף אלרגן. המוצר יישמר כמוצר שאינו מכיל אף אחד מהאלרגנים ברשימה.';

  /// Text of an empty group (#687).
  static const String emptyGroup = 'אין';

  /// The edit link of the "contains" / "may contain" groups (#687).
  static const String editLabel = 'שינוי';

  @override
  Widget build(BuildContext context) {
    final groups = declaration.group(catalog);
    final children = <Widget>[];
    if (declaration.isEmpty) {
      children
        ..add(const _NothingMarkedNote())
        ..add(const SizedBox(height: AppSpacing.md));
    }
    for (final mark in AllergenMark.values) {
      if (mark != AllergenMark.values.first) {
        children.add(const SizedBox(height: AppSpacing.md));
      }
      children.add(_SummaryGroup(
        mark: mark,
        allergens: groups[mark]!,
        onEdit: switch (mark) {
          AllergenMark.contains => onEditContains,
          AllergenMark.mayContain => onEditMayContain,
          AllergenMark.notOnLabel => null,
        },
      ));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

/// Amber note: nothing was marked, so the product contains none (#687).
class _NothingMarkedNote extends StatelessWidget {
  const _NothingMarkedNote();

  @override
  Widget build(BuildContext context) {
    final appColors = context.colors;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: appColors.cautionBackground,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info, size: 16, color: appColors.cautionText),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              AllergenDeclarationSummary.nothingMarkedNote,
              style: AppTypography.bodySm.copyWith(color: appColors.cautionText),
            ),
          ),
        ],
      ),
    );
  }
}

/// One group card: title, optional "שינוי" link, and its pills.
class _SummaryGroup extends StatelessWidget {
  const _SummaryGroup({
    required this.mark,
    required this.allergens,
    required this.onEdit,
  });

  final AllergenMark mark;
  final List<Allergen> allergens;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final appColors = context.colors;
    final (title, titleColor) = switch (mark) {
      AllergenMark.contains => (
          AllergenDeclarationSummary.containsTitle,
          appColors.avoidText,
        ),
      AllergenMark.mayContain => (
          AllergenDeclarationSummary.mayContainTitle,
          appColors.cautionText,
        ),
      AllergenMark.notOnLabel => (
          AllergenDeclarationSummary.notOnLabelTitle,
          colorScheme.onSurface,
        ),
    };
    final mutedStyle =
        AppTypography.bodySm.copyWith(color: colorScheme.onSurfaceVariant);

    return E2ETarget(
      id: AppKeys.wizardSummaryGroup(mark.name),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colorScheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style:
                          AppTypography.labelBold.copyWith(color: titleColor),
                    ),
                  ),
                ),
                if (mark != AllergenMark.notOnLabel)
                  E2ETarget(
                    id: AppKeys.wizardSummaryEdit(mark.name),
                    child: TextButton(
                      onPressed: onEdit,
                      child: Text(
                        AllergenDeclarationSummary.editLabel,
                        semanticsLabel:
                            '${AllergenDeclarationSummary.editLabel}: $title',
                      ),
                    ),
                  ),
              ],
            ),
            if (mark == AllergenMark.notOnLabel) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(AllergenDeclarationSummary.notOnLabelNote, style: mutedStyle),
            ],
            const SizedBox(height: AppSpacing.sm),
            if (allergens.isEmpty)
              Text(AllergenDeclarationSummary.emptyGroup, style: mutedStyle)
            else
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final allergen in allergens)
                    _SummaryPill(allergen: allergen, mark: mark),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Read-only allergen pill, styled like the product-details chip:
/// red for "contains", amber for "may contain", neutral grey (never green)
/// for "not on the label".
class _SummaryPill extends StatelessWidget {
  const _SummaryPill({required this.allergen, required this.mark});

  final Allergen allergen;
  final AllergenMark mark;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final appColors = context.colors;
    final (bg, border, fg) = switch (mark) {
      AllergenMark.contains => (
          appColors.chipDetectedBg,
          appColors.chipDetectedBorder,
          appColors.chipDetectedFg,
        ),
      AllergenMark.mayContain => (
          appColors.chipCautionBg,
          appColors.chipCautionBorder,
          appColors.chipCautionFg,
        ),
      AllergenMark.notOnLabel => (
          appColors.uncheckedBackground,
          colorScheme.outlineVariant,
          appColors.uncheckedText,
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.pillH,
        vertical: AppSpacing.chipV,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(allergenIconFor(allergen), size: 16, color: fg),
          const SizedBox(width: AppSpacing.unit),
          Flexible(
            child: Text(
              allergen.nameHe,
              style: AppTypography.labelBold.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}
