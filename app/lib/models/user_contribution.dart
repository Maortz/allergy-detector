/// Trusted confirmations a revision needs before it can be accepted
/// (community-verification design 4.3: two different trusted accounts).
const int kTrustedConfirmationsToCheck = 2;

/// The state of one of the user's own product revisions.
///
/// Mirrors `product_revisions.state` (#645): `pending` | `accepted` |
/// `rejected` | `superseded`. `accepted` is shown as [approved].
enum ContributionStatus {
  pending,
  approved,
  rejected,
  superseded;

  /// Parses the Supabase wire value; an unknown value falls back to [pending]
  /// (a row that exists but whose state we can't read is, at worst, still
  /// awaiting a decision).
  static ContributionStatus fromWire(String? value) => switch (value) {
        'accepted' => ContributionStatus.approved,
        'rejected' => ContributionStatus.rejected,
        'superseded' => ContributionStatus.superseded,
        _ => ContributionStatus.pending,
      };

  /// Hebrew label for the status pill. A superseded revision was neither
  /// accepted nor rejected by voters, so it reads "הוחלף" (replaced).
  String get labelHe => switch (this) {
        ContributionStatus.pending => 'ממתין לאישור',
        ContributionStatus.approved => 'אושר',
        ContributionStatus.rejected => 'נדחה',
        ContributionStatus.superseded => 'הוחלף',
      };
}

/// What a revision does: adds a new product or corrects an existing one.
///
/// Mirrors `product_revisions.kind` (#645): `create` | `edit`.
enum ContributionKind {
  create,
  edit;

  /// Parses the Supabase wire value; anything but `edit` is a [create].
  static ContributionKind fromWire(String? value) =>
      value == 'edit' ? ContributionKind.edit : ContributionKind.create;

  /// Hebrew label shown before the contribution's time.
  String get labelHe => switch (this) {
        ContributionKind.create => 'מוצר חדש',
        ContributionKind.edit => 'תיקון',
      };
}

/// How the user voted on someone else's revision.
///
/// Mirrors `revision_votes.vote` (#645): `confirm` | `reject`.
enum ReviewVote {
  confirm,
  reject;

  /// Parses the Supabase wire value; anything but `reject` is a [confirm].
  static ReviewVote fromWire(String? value) =>
      value == 'reject' ? ReviewVote.reject : ReviewVote.confirm;

  /// Hebrew label for the vote pill.
  String get labelHe => switch (this) {
        ReviewVote.confirm => 'אישרת',
        ReviewVote.reject => 'דחית',
      };
}

/// Hebrew relative-time label for [timestamp] relative to [now]
/// (defaults to `DateTime.now()`). RTL-first copy, e.g. "לפני שעתיים".
///
/// Shared by the user's reviews / contributions cards so both render dates the
/// same way `ScanHistoryEntry` does.
String relativeTimeHe(DateTime timestamp, [DateTime? now]) {
  final reference = now ?? DateTime.now();
  final diff = reference.difference(timestamp);

  if (diff.isNegative) return 'זה עתה';
  if (diff.inMinutes < 1) return 'זה עתה';
  if (diff.inMinutes < 60) {
    final m = diff.inMinutes;
    return m == 1 ? 'לפני דקה' : 'לפני $m דקות';
  }
  if (diff.inHours < 24) {
    final h = diff.inHours;
    if (h == 1) return 'לפני שעה';
    if (h == 2) return 'לפני שעתיים';
    return 'לפני $h שעות';
  }
  final d = diff.inDays;
  if (d == 1) return 'אתמול';
  if (d == 2) return 'שלשום';
  if (d < 7) return 'לפני $d ימים';
  final w = d ~/ 7;
  if (w == 1) return 'לפני שבוע';
  if (w == 2) return 'לפני שבועיים';
  if (w < 5) return 'לפני $w שבועות';
  final mo = d ~/ 30;
  if (mo <= 1) return 'לפני חודש';
  if (mo == 2) return 'לפני חודשיים';
  if (mo < 12) return 'לפני $mo חודשים';
  final y = d ~/ 365;
  return y == 1 ? 'לפני שנה' : 'לפני $y שנים';
}

/// One of the current user's votes on someone else's product revision — a row
/// of the `my_votes()` server function (#650), with the product it targets.
///
/// Backs `MyReviewsScreen`; carries the [vote], the rejection [reason] and
/// when the user voted. The user's own proposals are contributions, not
/// reviews, and are not listed here.
class MyReview {
  final String id;
  final String productId;
  final String productName;
  final String? brandName;
  final String? imageUrl;
  final ReviewVote vote;
  final String? reason;
  final DateTime votedAt;

  const MyReview({
    required this.id,
    required this.productId,
    required this.productName,
    this.brandName,
    this.imageUrl,
    required this.vote,
    this.reason,
    required this.votedAt,
  });

  /// Builds a [MyReview] from a `my_votes()` row.
  factory MyReview.fromJson(Map<String, dynamic> json) {
    final reason = (json['reason'] as String?)?.trim();
    return MyReview(
      id: json['vote_id'] as String,
      productId: json['product_id'] as String,
      productName: json['product_name_he'] as String? ?? 'מוצר ללא שם',
      brandName: json['brand_name_he'] as String?,
      imageUrl: json['image_url'] as String?,
      vote: ReviewVote.fromWire(json['vote'] as String?),
      reason: (reason == null || reason.isEmpty) ? null : reason,
      votedAt: DateTime.parse(json['voted_at'] as String),
    );
  }
}

/// One product revision the current user proposed — a row of the
/// `my_contributions()` server function (#650): a new product or a
/// correction, with its state and, while it waits, what it still needs.
///
/// Backs `ContributionHistoryScreen`.
class ProductContribution {
  final String id;
  final String productId;
  final ContributionKind kind;
  final String productName;
  final String? brandName;
  final String? imageUrl;
  final ContributionStatus status;
  final DateTime submittedAt;

  /// Whether the product has a barcode after this revision's changes.
  final bool hasBarcode;

  /// Whether the product has a label photo after this revision's changes.
  final bool hasLabelPhoto;

  /// Confirmations from trusted accounts (the ones that can decide).
  final int trustedConfirmations;

  const ProductContribution({
    required this.id,
    required this.productId,
    this.kind = ContributionKind.create,
    required this.productName,
    this.brandName,
    this.imageUrl,
    required this.status,
    required this.submittedAt,
    this.hasBarcode = true,
    this.hasLabelPhoto = true,
    this.trustedConfirmations = 0,
  });

  /// Builds a [ProductContribution] from a `my_contributions()` row.
  factory ProductContribution.fromJson(Map<String, dynamic> json) {
    return ProductContribution(
      id: json['revision_id'] as String,
      productId: json['product_id'] as String,
      kind: ContributionKind.fromWire(json['kind'] as String?),
      productName: json['product_name_he'] as String? ?? 'מוצר ללא שם',
      brandName: json['brand_name_he'] as String?,
      imageUrl: json['image_url'] as String?,
      status: ContributionStatus.fromWire(json['state'] as String?),
      submittedAt: DateTime.parse(json['created_at'] as String),
      hasBarcode: json['has_barcode'] as bool? ?? false,
      hasLabelPhoto: json['has_label_photo'] as bool? ?? false,
      trustedConfirmations:
          (json['trusted_confirmations'] as num?)?.toInt() ?? 0,
    );
  }

  /// What a waiting revision still needs before it can be accepted
  /// (design 4.3: a barcode, a label photo and two trusted confirmations),
  /// in display order. Empty unless [status] is [ContributionStatus.pending].
  List<String> get missing {
    if (status != ContributionStatus.pending) return const [];
    final needed = kTrustedConfirmationsToCheck - trustedConfirmations;
    return [
      if (!hasBarcode) 'ברקוד',
      if (!hasLabelPhoto) 'תמונת תווית',
      if (needed == 1) 'אישור אחד',
      if (needed >= 2) '$needed אישורים',
    ];
  }

  /// The "חסר: ..." line for a waiting revision, or `null` when nothing is
  /// missing or the revision is no longer waiting.
  String? get missingLabelHe {
    final parts = missing;
    return parts.isEmpty ? null : 'חסר: ${parts.join(', ')}';
  }
}
