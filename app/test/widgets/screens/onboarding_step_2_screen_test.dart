import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/screens/onboarding_step_2_screen.dart';
import 'package:app/models/user_profile.dart';

void main() {
  Widget buildSubject({
    UserProfile? profile,
    ValueChanged<UserProfile>? onUpdated,
  }) {
    return MaterialApp(
      home: OnboardingStep2Screen(
        userProfile: profile ?? const UserProfile(selectedAllergenIds: {'1'}),
        onProfileUpdated: onUpdated ?? (_) {},
      ),
    );
  }

  testWidgets('shows headline', (tester) async {
    await tester.pumpWidget(buildSubject());
    expect(find.text('כמעט סיימנו!'), findsOneWidget);
  });

  testWidgets('finish button is disabled when name is empty', (tester) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();
    final btn = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'סיים'),
    );
    expect(btn.onPressed, isNull);
  });

  testWidgets('finish button is enabled after typing a name', (tester) async {
    await tester.pumpWidget(buildSubject());
    await tester.enterText(find.byType(TextField).first, 'ישראל ישראלי');
    await tester.pump();
    final btn = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'סיים'),
    );
    expect(btn.onPressed, isNotNull);
  });

  testWidgets('tapping finish emits profile with hasCompletedOnboarding true', (tester) async {
    UserProfile? emitted;
    await tester.pumpWidget(buildSubject(onUpdated: (p) => emitted = p));
    await tester.enterText(find.byType(TextField).first, 'ישראל ישראלי');
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'סיים'));
    await tester.pump();
    expect(emitted, isNotNull);
    expect(emitted!.hasCompletedOnboarding, isTrue);
    expect(emitted!.displayName, 'ישראל ישראלי');
  });

  testWidgets('shows no notification block (#682)', (tester) async {
    await tester.pumpWidget(buildSubject());
    expect(find.text('אפשר התראות'), findsNothing);
    expect(find.text('התראות חכמות'), findsNothing);
    expect(find.textContaining('התראות'), findsNothing);
    expect(find.byIcon(Icons.notifications_active), findsNothing);
    expect(find.byIcon(Icons.notifications_none), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('still collects the name', (tester) async {
    await tester.pumpWidget(buildSubject());
    expect(find.text('מה השם שלך?'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('finish stays disabled for a whitespace-only name',
      (tester) async {
    await tester.pumpWidget(buildSubject());
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    final btn = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'סיים'),
    );
    expect(btn.onPressed, isNull);
  });

  testWidgets('prefilled name enables finish and is emitted trimmed',
      (tester) async {
    UserProfile? emitted;
    await tester.pumpWidget(buildSubject(
      profile: const UserProfile(
        selectedAllergenIds: {'1'},
        displayName: '  דנה  ',
      ),
      onUpdated: (p) => emitted = p,
    ));
    await tester.tap(find.widgetWithText(ElevatedButton, 'סיים'));
    await tester.pump();
    expect(emitted?.displayName, 'דנה');
    expect(emitted?.hasCompletedOnboarding, isTrue);
  });

  testWidgets('shows step counter', (tester) async {
    await tester.pumpWidget(buildSubject());
    expect(find.text('שלב 2 מתוך 2'), findsOneWidget);
  });
}
