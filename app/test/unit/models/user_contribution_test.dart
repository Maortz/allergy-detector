import 'package:flutter_test/flutter_test.dart';
import 'package:app/models/user_contribution.dart';

void main() {
  group('ContributionStatus.fromWire (product_revisions.state)', () {
    test('maps revision states', () {
      expect(
          ContributionStatus.fromWire('pending'), ContributionStatus.pending);
      expect(
          ContributionStatus.fromWire('accepted'), ContributionStatus.approved);
      expect(
          ContributionStatus.fromWire('rejected'), ContributionStatus.rejected);
      expect(ContributionStatus.fromWire('superseded'),
          ContributionStatus.superseded);
    });

    test('falls back to pending for unknown / null', () {
      expect(ContributionStatus.fromWire(null), ContributionStatus.pending);
      expect(ContributionStatus.fromWire('???'), ContributionStatus.pending);
    });

    test('Hebrew labels', () {
      expect(ContributionStatus.values.map((s) => s.labelHe),
          ['ממתין לאישור', 'אושר', 'נדחה', 'הוחלף']);
    });
  });

  test('ContributionKind and ReviewVote map wire values and labels', () {
    expect(ContributionKind.fromWire('edit'), ContributionKind.edit);
    expect(ContributionKind.fromWire('create'), ContributionKind.create);
    expect(ContributionKind.create.labelHe, 'מוצר חדש');
    expect(ContributionKind.edit.labelHe, 'תיקון');
    expect(ReviewVote.fromWire('reject'), ReviewVote.reject);
    expect(ReviewVote.fromWire('confirm'), ReviewVote.confirm);
    expect(ReviewVote.confirm.labelHe, 'אישרת');
    expect(ReviewVote.reject.labelHe, 'דחית');
  });

  group('ProductContribution', () {
    test('fromJson hydrates a my_contributions row', () {
      final c = ProductContribution.fromJson({
        'revision_id': 'r1',
        'product_id': 'p1',
        'kind': 'edit',
        'state': 'pending',
        'created_at': '2026-06-14T09:00:00Z',
        'product_name_he': 'לחם',
        'brand_name_he': 'מאפיה',
        'image_url': null,
        'has_barcode': true,
        'has_label_photo': false,
        'trusted_confirmations': 1,
      });
      expect(c.id, 'r1');
      expect(c.productId, 'p1');
      expect(c.kind, ContributionKind.edit);
      expect(c.status, ContributionStatus.pending);
      expect(c.productName, 'לחם');
      expect(c.brandName, 'מאפיה');
      expect(c.hasBarcode, isTrue);
      expect(c.hasLabelPhoto, isFalse);
      expect(c.trustedConfirmations, 1);
      expect(c.submittedAt.toUtc(), DateTime.utc(2026, 6, 14, 9));
    });

    test('fromJson falls back for a missing name and flags', () {
      final c = ProductContribution.fromJson({
        'revision_id': 'r2',
        'product_id': 'p2',
        'kind': 'create',
        'state': 'accepted',
        'created_at': '2026-06-14T09:00:00Z',
        'product_name_he': null,
        'has_barcode': null,
        'has_label_photo': null,
        'trusted_confirmations': null,
      });
      expect(c.productName, 'מוצר ללא שם');
      expect(c.hasBarcode, isFalse);
      expect(c.trustedConfirmations, 0);
    });

    ProductContribution pending(
            {bool barcode = true,
            bool photo = true,
            int trusted = 0,
            ContributionStatus status = ContributionStatus.pending}) =>
        ProductContribution(
            id: 'x',
            productId: 'p',
            productName: 'מוצר',
            status: status,
            submittedAt: DateTime.utc(2026),
            hasBarcode: barcode,
            hasLabelPhoto: photo,
            trustedConfirmations: trusted);

    test('a waiting product lists everything it still needs', () {
      expect(pending(barcode: false, photo: false).missingLabelHe,
          'חסר: ברקוד, תמונת תווית, 2 אישורים');
      expect(pending(trusted: 1).missingLabelHe, 'חסר: אישור אחד');
      expect(pending(photo: false, trusted: 2).missingLabelHe,
          'חסר: תמונת תווית');
    });

    test('missingLabelHe is null when nothing is missing or not waiting', () {
      expect(pending(trusted: 3).missingLabelHe, isNull);
      expect(
          pending(photo: false, status: ContributionStatus.approved)
              .missingLabelHe,
          isNull);
      expect(
          pending(barcode: false, status: ContributionStatus.superseded)
              .missing,
          isEmpty);
    });
  });

  group('MyReview.fromJson', () {
    test('hydrates a my_votes row', () {
      final r = MyReview.fromJson({
        'vote_id': 'v1',
        'revision_id': 'r1',
        'product_id': 'p1',
        'kind': 'create',
        'revision_state': 'pending',
        'vote': 'reject',
        'reason': '  התווית שונה  ',
        'voted_at': '2026-06-14T09:00:00Z',
        'product_name_he': 'יוגורט סויה',
        'brand_name_he': 'טבעי',
        'image_url': 'http://x/i.png',
      });
      expect(r.id, 'v1');
      expect(r.productId, 'p1');
      expect(r.vote, ReviewVote.reject);
      expect(r.reason, 'התווית שונה');
      expect(r.productName, 'יוגורט סויה');
      expect(r.brandName, 'טבעי');
      expect(r.imageUrl, 'http://x/i.png');
      expect(r.votedAt.toUtc(), DateTime.utc(2026, 6, 14, 9));
    });

    test('a blank reason is null and a missing name falls back', () {
      final r = MyReview.fromJson({
        'vote_id': 'v2',
        'product_id': 'p2',
        'vote': 'confirm',
        'reason': '   ',
        'voted_at': '2026-06-14T09:00:00Z',
        'product_name_he': null,
      });
      expect(r.vote, ReviewVote.confirm);
      expect(r.reason, isNull);
      expect(r.productName, 'מוצר ללא שם');
    });
  });

  group('relativeTimeHe', () {
    final now = DateTime(2026, 6, 14, 12);

    test('renders Hebrew relative labels', () {
      expect(relativeTimeHe(now, now), 'זה עתה');
      expect(relativeTimeHe(now.subtract(const Duration(minutes: 1)), now),
          'לפני דקה');
      expect(relativeTimeHe(now.subtract(const Duration(hours: 2)), now),
          'לפני שעתיים');
      expect(relativeTimeHe(now.subtract(const Duration(days: 1)), now),
          'אתמול');
      expect(relativeTimeHe(now.subtract(const Duration(days: 14)), now),
          'לפני שבועיים');
    });

    test('future timestamps clamp to "זה עתה"', () {
      expect(relativeTimeHe(now.add(const Duration(hours: 1)), now), 'זה עתה');
    });
  });
}
