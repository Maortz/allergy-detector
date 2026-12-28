import 'package:flutter/material.dart';
import '../core/app_services.dart';
import '../core/app_services_scope.dart';
import '../models/product_verdict.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

class HelpCenterScreen extends StatelessWidget {
  final VoidCallback? onContactTap;

  /// Opens the AI-powered feedback assistant (issue #337). The entry is
  /// omitted when null or when the assistant is not configured
  /// ([assistantAvailable]).
  final VoidCallback? onReportIssueTap;

  const HelpCenterScreen({
    super.key,
    this.onContactTap,
    this.onReportIssueTap,
  });

  /// The assistant needs `GEMINI_API_KEY` and `GITHUB_ISSUE_TOKEN` at build
  /// time. The store build gets neither, because anyone can read them out of
  /// an APK, so there the entry is hidden instead of leading to a "not
  /// configured" screen (#707).
  static bool assistantAvailable(AppServices services) =>
      services.isIssueAiConfigured && services.isGitHubIssueConfigured;

  static const List<_HelpItem> _faqs = [
    _HelpItem(
      question: 'איך סורקים מוצר?',
      answer:
          'פתח את לשונית הסריקה, יישר את הברקוד בתוך המסגרת והמתן לקריאה אוטומטית.',
    ),
    _HelpItem(
      question: 'איך מעדכנים את רשימת האלרגיות שלי?',
      answer:
          'גש להגדרות ← נהל אלרגיות, ובחר או הסר אלרגנים מהרשימה. השינויים נשמרים מיידית.',
    ),
    // Grey = DD-20 unchecked (#640, #675); copy from ProductVerdict.
    _HelpItem(
      question: 'מה המשמעות של צבעי הסטטוס?',
      answer:
          'ירוק = בטוח, כתום = ייתכנו עקבות (זהירות), אדום = מכיל אלרגן שסימנת והאפליקציה ממליצה להימנע, '
          'אפור = ${ProductVerdict.uncheckedLabel}: ${ProductVerdict.uncheckedPageNote}.',
    ),
    _HelpItem(
      question: 'המוצר שחיפשתי לא נמצא — מה לעשות?',
      answer:
          'אפשר להוסיף מוצר חדש ממסך הסריקה. תרומתך תעזור לכלל הקהילה.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final showAssistant = onReportIssueTap != null &&
        assistantAvailable(AppServicesScope.of(context));
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: colorScheme.surface,
        appBar: AppBar(
          // Glossary detail bar (#573, as #484/#559): `titleSm` (the spec's
          // `titleMedium`) in onSurface; right-aligned by the theme (DD-15).
          title: Text(
            'מרכז עזרה',
            style: AppTypography.titleSm.copyWith(color: colorScheme.onSurface),
          ),
          backgroundColor: colorScheme.surfaceContainer,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        body: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            Text(
              'שאלות נפוצות',
              style: AppTypography.h3.copyWith(color: colorScheme.onSurface),
            ),
            const SizedBox(height: AppSpacing.md),
            ..._faqs.map((item) => _FaqTile(item: item)),
            if (showAssistant) ...[
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                onPressed: onReportIssueTap,
                icon: const Icon(Icons.smart_toy_outlined),
                label: const Text('דווח על תקלה או הצעה'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
            if (onContactTap != null) ...[
              const SizedBox(height: AppSpacing.lg),
              OutlinedButton.icon(
                onPressed: onContactTap,
                icon: const Icon(Icons.support_agent),
                label: const Text('פנה אלינו'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colorScheme.primary,
                  padding: const EdgeInsets.symmetric(
                    vertical: AppSpacing.md,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HelpItem {
  final String question;
  final String answer;

  const _HelpItem({required this.question, required this.answer});
}

class _FaqTile extends StatelessWidget {
  final _HelpItem item;

  const _FaqTile({required this.item});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Material(
        color: colorScheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(12),
        ),
        child: ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          title: Text(
            item.question,
            style: AppTypography.labelBold.copyWith(
              color: colorScheme.onSurface,
            ),
          ),
          iconColor: colorScheme.primary,
          collapsedIconColor: colorScheme.onSurfaceVariant,
          childrenPadding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.md,
          ),
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                item.answer,
                style: AppTypography.bodyMd.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
