import 'package:flutter/material.dart';

import '../models/user_contribution.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

/// Small status pill for a user's contribution row: approved (green),
/// pending (caution), rejected (avoid), superseded (neutral grey: replaced,
/// neither accepted nor rejected by voters). Reuses the app's semantic status
/// palette so it reads consistently with [StatusBadge].
class ContributionStatusPill extends StatelessWidget {
  final ContributionStatus status;

  const ContributionStatusPill({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final (background, foreground, icon) = switch (status) {
      ContributionStatus.approved => (
          context.colors.safeBackground,
          context.colors.safeText,
          Icons.check_circle,
        ),
      ContributionStatus.pending => (
          context.colors.cautionBackground,
          context.colors.cautionText,
          Icons.schedule,
        ),
      ContributionStatus.rejected => (
          context.colors.avoidBackground,
          context.colors.avoidText,
          Icons.cancel,
        ),
      ContributionStatus.superseded => (
          colorScheme.surfaceContainerHigh,
          colorScheme.onSurfaceVariant,
          Icons.swap_horiz,
        ),
    };

    return _Pill(
      background: background,
      foreground: foreground,
      icon: icon,
      label: status.labelHe,
    );
  }
}

/// The user's vote on someone else's revision in "ביקורות שלי": confirmed
/// (green, "אישרת") or rejected (avoid, "דחית").
class ReviewVotePill extends StatelessWidget {
  final ReviewVote vote;

  const ReviewVotePill({super.key, required this.vote});

  @override
  Widget build(BuildContext context) {
    final (background, foreground, icon) = switch (vote) {
      ReviewVote.confirm => (
          context.colors.safeBackground,
          context.colors.safeText,
          Icons.thumb_up,
        ),
      ReviewVote.reject => (
          context.colors.avoidBackground,
          context.colors.avoidText,
          Icons.thumb_down,
        ),
    };

    return _Pill(
      background: background,
      foreground: foreground,
      icon: icon,
      label: vote.labelHe,
    );
  }
}

/// The shared pill layout: icon + bold label on a tinted rounded background.
class _Pill extends StatelessWidget {
  final Color background;
  final Color foreground;
  final IconData icon;
  final String label;

  const _Pill({
    required this.background,
    required this.foreground,
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: foreground.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: foreground, size: 14),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppTypography.labelSmBold.copyWith(color: foreground),
          ),
        ],
      ),
    );
  }
}
