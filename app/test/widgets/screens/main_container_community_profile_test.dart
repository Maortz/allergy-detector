import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/screens/main_container.dart';

/// Issue #476: [MainContainer] hands the signed-in profile to the Community
/// tab, which forwards it to the review terminal screens' brand-bar avatar
/// (that hop is pinned in `community_screen_test.dart`).
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Community tab receives the user profile', (tester) async {
    const profile = UserProfile(
      hasCompletedOnboarding: true,
      displayName: 'דניאל',
    );
    await tester.pumpWidget(MaterialApp(
      home: MainContainer(
        userProfile: profile,
        allergens: const [],
        onProfileUpdated: (_) {},
      ),
    ));
    await tester.pump();

    final community = tester.widget<CommunityScreen>(
        find.byType(CommunityScreen, skipOffstage: false));
    expect(community.userProfile, same(profile));
  });
}
