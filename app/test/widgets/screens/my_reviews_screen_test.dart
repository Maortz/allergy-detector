import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/models/user_contribution.dart';
import 'package:app/screens/my_reviews_screen.dart';
import 'package:app/widgets/contribution_status_pill.dart';

void main() {
  MyReview review(String id, String name, ReviewVote vote, {String? reason}) =>
      MyReview(
        id: id,
        productId: 'p$id',
        productName: name,
        brandName: 'מותג $id',
        vote: vote,
        reason: reason,
        votedAt: DateTime(2026, 6, 14, 9),
      );

  Widget host(Widget child) => MaterialApp(home: child);

  testWidgets('renders the populated review list', (tester) async {
    await tester.pumpWidget(host(MyReviewsScreen(
      loadReviews: () async => [
        review('a', 'משקה שיבולת שועל', ReviewVote.reject,
            reason: 'התווית שונה.'),
        review('b', 'חטיף בוטנים', ReviewVote.confirm),
      ],
    )));
    await tester.pump();

    expect(find.text('משקה שיבולת שועל'), findsOneWidget);
    expect(find.text('חטיף בוטנים'), findsOneWidget);
    expect(find.text('התווית שונה.'), findsOneWidget);
    expect(find.byType(ReviewVotePill), findsNWidgets(2));
    expect(find.text('דחית'), findsOneWidget);
    expect(find.text('אישרת'), findsOneWidget);
    expect(find.byType(ContributionStatusPill), findsNothing);
  });

  testWidgets('shows the empty state when there are no reviews',
      (tester) async {
    await tester.pumpWidget(host(MyReviewsScreen(
      loadReviews: () async => const [],
    )));
    await tester.pump();

    expect(find.text('עדיין לא כתבת ביקורות'), findsOneWidget);
    expect(find.byType(ReviewVotePill), findsNothing);
  });

  testWidgets('shows an error state with retry on load failure',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(host(MyReviewsScreen(
      loadReviews: () async {
        calls++;
        if (calls == 1) throw Exception('boom');
        return [review('a', 'מוצר', ReviewVote.confirm)];
      },
    )));
    await tester.pump();

    expect(find.text('טעינת הביקורות נכשלה'), findsOneWidget);

    await tester.tap(find.text('נסה שוב'));
    await tester.pump();
    await tester.pump();

    expect(find.text('מוצר'), findsOneWidget);
    expect(find.text('טעינת הביקורות נכשלה'), findsNothing);
  });
}
