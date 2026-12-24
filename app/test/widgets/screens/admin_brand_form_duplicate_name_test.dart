import 'package:app/models/brand.dart';
import 'package:app/screens/admin_brands_screen.dart';
import 'package:app/services/brand_service.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _duplicateMessage = 'מותג בשם הזה כבר קיים';
const _genericMessage = 'שגיאה בשמירת המותג';

/// `brands_name_he_unique_idx` (#505): saving a name that another brand has
/// (any case, any padding spaces) fails; the form says so on the name field.
class _FakeBrandService extends BrandService {
  _FakeBrandService() : super(_FakeSupabaseClient());

  Object? saveError;
  final List<Brand> saved = [];

  @override
  Future<List<Brand>> fetchBrands() async =>
      [const Brand(id: 'b1', name: 'תנובה')];

  @override
  Future<Brand> saveBrand(Brand brand) async {
    saved.add(brand);
    final error = saveError;
    if (error != null) throw error;
    return brand.copyWith(id: 'b2');
  }
}

class _FakeSupabaseClient extends Fake implements SupabaseClient {}

Future<_FakeBrandService> _openAddSheet(WidgetTester tester) async {
  final service = _FakeBrandService();
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: AdminBrandsScreen.testable(brandService: service),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('הוספת מותג חדש'));
  await tester.pumpAndSettle();
  return service;
}

Future<void> _enterNameAndSave(WidgetTester tester, String name) async {
  await tester.enterText(find.widgetWithText(TextField, 'הזן שם מותג'), name);
  await tester.pump();
  await tester.tap(find.text('שמור שינויים'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a duplicate name shows the Hebrew "already exists" error and '
      'keeps the sheet open', (tester) async {
    final service = await _openAddSheet(tester);
    service.saveError = const DuplicateBrandException();

    await _enterNameAndSave(tester, 'תנובה');

    expect(find.text(_duplicateMessage), findsOneWidget);
    expect(find.widgetWithText(TextField, 'הזן שם מותג'), findsOneWidget,
        reason: 'the sheet stays open so the admin can change the name');
    expect(find.text('המותג נשמר'), findsNothing);
    expect(find.text(_genericMessage), findsNothing,
        reason: 'a taken name is not a connection error');
    expect(find.widgetWithText(ElevatedButton, 'שמור שינויים'),
        findsOneWidget);
    expect(
      tester
          .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'שמור שינויים'))
          .onPressed,
      isNotNull,
      reason: 'saving is possible again',
    );
  });

  testWidgets('the error clears once the name changes and the new name '
      'saves', (tester) async {
    final service = await _openAddSheet(tester);
    service.saveError = const DuplicateBrandException();
    await _enterNameAndSave(tester, 'תנובה');
    expect(find.text(_duplicateMessage), findsOneWidget);

    service.saveError = null;
    await tester.enterText(
        find.widgetWithText(TextField, 'הזן שם מותג'), 'תנובה חדשה');
    await tester.pump();
    expect(find.text(_duplicateMessage), findsNothing);

    await tester.tap(find.text('שמור שינויים'));
    await tester.pumpAndSettle();

    expect(find.text('המותג נשמר'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'הזן שם מותג'), findsNothing);
    expect(service.saved.map((b) => b.name), ['תנובה', 'תנובה חדשה']);
  });

  testWidgets('any other save error still shows the generic toast',
      (tester) async {
    final service = await _openAddSheet(tester);
    service.saveError = Exception('network error');

    await _enterNameAndSave(tester, 'מותג חדש');

    expect(find.text(_genericMessage), findsOneWidget);
    expect(find.text(_duplicateMessage), findsNothing);
  });
}
