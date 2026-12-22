import 'package:app/models/brand.dart';
import 'package:app/screens/admin_brands_screen.dart';
import 'package:app/services/brand_service.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../integration_test/support/pages/admin_page.dart';

const _added = 'E2E-C adm03';

void main() {
  Future<_FakeBrandService> openAddBrandSheet(WidgetTester tester) async {
    final service = _FakeBrandService();
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: AdminBrandsScreen.testable(brandService: service),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AdminPage.addBrandButton));
    await tester.pumpAndSettle();
    expect(find.text(AdminPage.brandNameHint), findsOneWidget);
    return service;
  }

  // #587: the sheet's save button is disabled while the name is empty and is
  // rebuilt enabled only on the next frame. `enterText` pumps no frame, so
  // ADM-03 tapped the still-disabled button and never saw "המותג נשמר".
  testWidgets('a tap in the frame of enterText hits the disabled save button',
      (tester) async {
    final service = await openAddBrandSheet(tester);
    await tester.enterText(
        find.widgetWithText(TextField, AdminPage.brandNameHint), _added);
    await tester.tap(find.text(AdminPage.saveBrandButton));
    await tester.pumpAndSettle();
    expect(service.saved, isEmpty);
    expect(find.text(AdminPage.brandSaved), findsNothing);
  });

  testWidgets(
      'AdminPage.fillBrandNameAndSave saves the brand, shows the saved toast '
      'and reloads the list', (tester) async {
    final service = await openAddBrandSheet(tester);
    await AdminPage(tester).fillBrandNameAndSave(_added);
    await tester.pumpAndSettle();
    expect(service.saved.map((b) => b.name), [_added]);
    expect(service.saved.single.id, isNull, reason: 'a new brand has no id');
    expect(find.text(AdminPage.brandSaved), findsOneWidget);
    expect(find.text(AdminPage.brandNameHint), findsNothing,
        reason: 'the sheet closed');
    expect(service.fetchCount, 2, reason: 'initial load + reload after save');
    expect(find.text(_added), findsOneWidget);
  });
}

class _FakeBrandService extends BrandService {
  _FakeBrandService() : super(_FakeSupabaseClient());

  final List<Brand> _brands = [const Brand(id: 'b1', name: 'תנובה')];
  final List<Brand> saved = [];
  int fetchCount = 0;

  @override
  Future<List<Brand>> fetchBrands() async {
    fetchCount++;
    return List.of(_brands);
  }

  @override
  Future<Brand> saveBrand(Brand brand) async {
    saved.add(brand);
    final stored = brand.copyWith(id: 'b${_brands.length + 1}');
    _brands.add(stored);
    return stored;
  }
}

class _FakeSupabaseClient extends Fake implements SupabaseClient {}
