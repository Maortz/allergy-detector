import 'dart:typed_data';

import 'package:app/core/app_keys.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/feedback_screen.dart';
import 'package:app/services/product_photo_uploads.dart';
import 'package:app/utils/photo_pick.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import '../../helpers/fake_image_picker.dart';
import '../../helpers/test_fixtures.dart';

const _denied = 'camera_access_denied';

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump(const Duration(milliseconds: 500));
}

/// Hides the floating toast so it never covers a tile before the next tap.
Future<void> dismissToast(WidgetTester tester) async {
  ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
      .removeCurrentSnackBar();
  await tester.pump();
}

void main() {
  group('AddProductWizard photo pick failures (#698)', () {
    Future<AddProductWizardState> pumpWizard(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale('he')],
          locale: const Locale('he'),
          home: AddProductWizard(
            allergens: TestFixtures.sampleAllergens,
            brands: const ['תנובה'],
          ),
        ),
      );
      return tester.state<AddProductWizardState>(find.byType(AddProductWizard));
    }

    Future<void> goTo(
      WidgetTester tester,
      AddProductWizardState state,
      int step,
    ) async {
      state.goToStepForTest(step);
      await settle(tester);
    }

    Future<void> tapKey(WidgetTester tester, String key) async {
      final finder = find.byKey(ValueKey<String>(key));
      await tester.ensureVisible(finder);
      await tester.pump();
      await tester.tap(finder);
      await settle(tester);
    }

    testWidgets(
        'a refused camera on the label photo explains it and offers '
        'the settings; the gallery still works', (tester) async {
      FakeImagePicker.install(FakeImagePicker(
        cameraError: PlatformException(code: _denied),
      ));
      final state = await pumpWizard(tester);
      await goTo(tester, state, 2);

      await tapKey(tester, AppKeys.wizardPhotoLabel);
      await tester.tap(find.text('מצלמה'));
      await settle(tester);

      expect(find.text(PhotoPickMessages.cameraDenied), findsOneWidget);
      expect(
          find.widgetWithText(SnackBarAction, PhotoPickMessages.openSettings),
          findsOneWidget);
      expect(state.photosForTest.photo(ProductPhotoSlot.label), isNull);
      expect(find.text(AddProductWizardState.labelPhotoLabel), findsOneWidget);

      await dismissToast(tester);
      await tapKey(tester, AppKeys.wizardPhotoLabel);
      await tester.tap(find.text('גלריה'));
      await settle(tester);

      expect(state.photosForTest.photo(ProductPhotoSlot.label)?.name,
          'gallery.jpg');
    });

    testWidgets(
        'any other picker error says so and keeps the name and the '
        'other photo', (tester) async {
      FakeImagePicker.install(FakeImagePicker(
        cameraError: PlatformException(code: 'no_available_camera'),
      ));
      final state = await pumpWizard(tester);
      await tester.enterText(
        find.byKey(const ValueKey<String>(AppKeys.wizardName)),
        'מוצר בדיקה',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await goTo(tester, state, 2);
      state.selectPhotoForTest(
        ProductPhotoSlot.front,
        XFile.fromData(Uint8List(0), name: 'front.jpg', path: 'front.jpg'),
      );
      await tester.pump();

      await tapKey(tester, AppKeys.wizardPhotoLabel);
      await tester.tap(find.text('מצלמה'));
      await settle(tester);

      expect(find.text(PhotoPickMessages.failed), findsOneWidget);
      expect(find.byType(SnackBarAction), findsNothing);
      expect(
          state.photosForTest.photo(ProductPhotoSlot.front)?.name, 'front.jpg');
      expect(state.photosForTest.photo(ProductPhotoSlot.label), isNull);

      await dismissToast(tester);
      await goTo(tester, state, 1);
      expect(find.text('מוצר בדיקה'), findsOneWidget);
    });
  });

  group('FeedbackScreen photo pick failures (#698)', () {
    Future<void> pumpForm(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('he'),
          supportedLocales: const [Locale('he')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: FeedbackScreen(
            productId: 'p1',
            productName: 'חטיף בוטנים',
            productBarcode: '7290001234567',
            productImageUrl: null,
            onSubmit: (type, message, image) async {},
          ),
        ),
      );
    }

    Future<void> tapZone(WidgetTester tester) async {
      final zone = find.text('צלם תמונה של תווית המוצר');
      await tester.ensureVisible(zone);
      await tester.pump();
      await tester.tap(zone);
      await tester.pump();
      // Let the source sheet slide in before tapping a tile.
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets(
        'a refused camera explains it, keeps the text, and the gallery '
        'still works', (tester) async {
      FakeImagePicker.install(FakeImagePicker(
        cameraError: PlatformException(code: _denied),
      ));
      await pumpForm(tester);
      await tester.enterText(find.byType(TextField), 'האריזה שונה');
      await tester.pump();

      await tapZone(tester);
      await tester.tap(find.text('מצלמה'));
      await settle(tester);

      expect(find.text(PhotoPickMessages.cameraDenied), findsOneWidget);
      expect(
          find.widgetWithText(SnackBarAction, PhotoPickMessages.openSettings),
          findsOneWidget);
      expect(find.text('האריזה שונה'), findsOneWidget);
      expect(find.byIcon(Icons.close), findsNothing); // no thumbnail

      await dismissToast(tester);
      await tapZone(tester);
      await tester.tap(find.text('גלריה'));
      await settle(tester);

      expect(find.byIcon(Icons.close), findsOneWidget); // thumbnail + clear
      expect(find.text('האריזה שונה'), findsOneWidget);
    });

    testWidgets(
        'any other picker error shows the general message and keeps '
        'the text', (tester) async {
      FakeImagePicker.install(FakeImagePicker(
        cameraError: PlatformException(code: 'no_available_camera'),
      ));
      await pumpForm(tester);
      await tester.enterText(find.byType(TextField), 'האריזה שונה');
      await tester.pump();

      await tapZone(tester);
      await tester.tap(find.text('מצלמה'));
      await settle(tester);

      expect(find.text(PhotoPickMessages.failed), findsOneWidget);
      expect(find.byType(SnackBarAction), findsNothing);
      expect(find.text('האריזה שונה'), findsOneWidget);
    });
  });
}
