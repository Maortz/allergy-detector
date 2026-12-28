import 'dart:async';

import 'package:app/utils/photo_pick.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import '../helpers/fake_image_picker.dart';

void main() {
  late FakeImagePicker picker;
  XFile? picked;
  var opened = 0;
  late Future<bool> Function() openSettings;

  setUp(() {
    picked = null;
    opened = 0;
    openSettings = () async {
      opened++;
      return true;
    };
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('he'),
        supportedLocales: const [Locale('he')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () async {
                  picked = await pickPhoto(
                    context,
                    picker: ImagePicker(),
                    maxDimension: 1600,
                    imageQuality: 85,
                    openSettings: () => openSettings(),
                  );
                },
                child: const Text('pick'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> choose(WidgetTester tester, String option) async {
    await tester.tap(find.text('pick'));
    await tester.pump();
    // Let the source sheet slide in before tapping a tile.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text(option));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('a refused camera explains it and offers the app settings',
      (tester) async {
    picker = FakeImagePicker.install(FakeImagePicker(
      cameraError: PlatformException(code: 'camera_access_denied'),
    ));
    await pumpApp(tester);
    await choose(tester, 'מצלמה');

    expect(picked, isNull);
    expect(find.text(PhotoPickMessages.cameraDenied), findsOneWidget);
    final action =
        find.widgetWithText(SnackBarAction, PhotoPickMessages.openSettings);
    expect(action, findsOneWidget);
    await tester.tap(action);
    await tester.pump();
    expect(opened, 1);
  });

  testWidgets('any other camera error shows the general message only',
      (tester) async {
    picker = FakeImagePicker.install(FakeImagePicker(
      cameraError: PlatformException(code: 'no_available_camera'),
    ));
    await pumpApp(tester);
    await choose(tester, 'מצלמה');

    expect(picked, isNull);
    expect(find.text(PhotoPickMessages.failed), findsOneWidget);
    expect(find.text(PhotoPickMessages.cameraDenied), findsNothing);
    expect(find.byType(SnackBarAction), findsNothing);
  });

  testWidgets(
      'a gallery error shows the general message without the '
      'settings action', (tester) async {
    picker = FakeImagePicker.install(FakeImagePicker(
      galleryError: PlatformException(code: 'photo_access_denied'),
    ));
    await pumpApp(tester);
    await choose(tester, 'גלריה');

    expect(find.text(PhotoPickMessages.failed), findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing);
  });

  testWidgets(
      'the gallery works while the camera is refused, at the given '
      'size', (tester) async {
    picker = FakeImagePicker.install(FakeImagePicker(
      cameraError: PlatformException(code: 'camera_access_denied'),
    ));
    await pumpApp(tester);
    await choose(tester, 'גלריה');

    expect(picked?.name, 'gallery.jpg');
    expect(picker.calls, [(ImageSource.gallery, 1600.0, 85)]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('cancelling the sheet picks nothing and says nothing',
      (tester) async {
    picker = FakeImagePicker.install(FakeImagePicker());
    await pumpApp(tester);
    await tester.tap(find.text('pick'));
    await tester.pump();
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(picked, isNull);
    expect(picker.calls, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a settings page that fails to open is swallowed',
      (tester) async {
    picker = FakeImagePicker.install(FakeImagePicker(
      cameraError: PlatformException(code: 'camera_access_denied'),
    ));
    openSettings = () async => throw PlatformException(code: 'unavailable');
    await pumpApp(tester);
    await choose(tester, 'מצלמה');
    await tester.tap(
        find.widgetWithText(SnackBarAction, PhotoPickMessages.openSettings));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('a failure after the screen is gone shows nothing',
      (tester) async {
    picker = FakeImagePicker.install(FakeImagePicker())
      ..pending = Completer<XFile?>();
    await pumpApp(tester);
    await choose(tester, 'מצלמה');
    await tester.pumpWidget(const SizedBox());
    picker.pending!
        .completeError(PlatformException(code: 'camera_access_denied'));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(picked, isNull);
    expect(find.byType(SnackBar), findsNothing);
  });
}
