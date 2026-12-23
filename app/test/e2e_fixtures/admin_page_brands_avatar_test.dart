import 'package:app/models/brand.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/admin_brands_screen.dart';
import 'package:app/services/brand_service.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/widgets/brand_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../integration_test/support/pages/admin_page.dart';
import '../../integration_test/support/suite_c/suite_c_data.dart';

/// #564: E2E ADM-03 (avatar) asserts the brands screen's brand-bar avatar
/// through [AdminPage.brandsBarAvatar]. These host-side checks pin what that
/// assertion sees: the admin's initial when the route hands the profile over,
/// the person icon when it does not (the regression it guards), and never the
/// avatar of the shell's brand bar on the route below.
void main() {
  /// Mirrors the E2E route: a shell with its own brand bar (another name),
  /// then the brands screen pushed above it.
  Future<void> pushBrandsOverShell(
    WidgetTester tester, {
    UserProfile? profile,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            appBar: BrandAppBar(profile: UserProfile(displayName: 'דנה')),
            body: SizedBox.shrink(),
          ),
        ),
      ),
    );
    final shell = tester.element(find.byType(Scaffold));
    Navigator.of(shell).push(
      MaterialPageRoute<void>(
        builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: AdminBrandsScreen.testable(
            brandService: _FakeBrandService(),
            profile: profile,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inAvatar(AdminPage a, Finder matching) =>
      find.descendant(of: a.brandsBarAvatar, matching: matching);

  testWidgets('with the profile handed over, the avatar shows the initial', (
    tester,
  ) async {
    await pushBrandsOverShell(
      tester,
      profile: const UserProfile(
        displayName: SuiteCData.adminDisplayName,
        isAdmin: true,
      ),
    );
    final a = AdminPage(tester);
    expect(a.brandsBarAvatar, findsOneWidget);
    expect(
      inAvatar(a, find.text(SuiteCData.adminDisplayInitial)),
      findsOneWidget,
    );
    expect(inAvatar(a, find.byIcon(Icons.person)), findsNothing);
  });

  testWidgets(
    'without the profile, the avatar falls back to the person icon, so '
    'ADM-03 (avatar) fails',
    (tester) async {
      await pushBrandsOverShell(tester);
      final a = AdminPage(tester);
      expect(a.brandsBarAvatar, findsOneWidget);
      expect(
        inAvatar(a, find.text(SuiteCData.adminDisplayInitial)),
        findsNothing,
      );
      expect(inAvatar(a, find.byIcon(Icons.person)), findsOneWidget);
    },
  );

  test('the expected initial is the display name initial', () {
    expect(
      const UserProfile(
        displayName: SuiteCData.adminDisplayName,
      ).displayInitial,
      SuiteCData.adminDisplayInitial,
    );
  });
}

class _FakeBrandService extends BrandService {
  _FakeBrandService() : super(_FakeSupabaseClient());

  @override
  Future<List<Brand>> fetchBrands() async => const [
    Brand(id: 'b1', name: 'תנובה'),
  ];
}

class _FakeSupabaseClient extends Fake implements SupabaseClient {}
