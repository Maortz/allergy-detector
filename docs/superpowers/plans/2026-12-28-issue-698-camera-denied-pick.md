# Issue #698: A Refused Camera Is Explained When Picking a Photo — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking. Run ONE shell command per Bash call: never chain with `&&`, `;` or pipes. `flutter` / `dart` run from `<repo>/app` (use `env -C <repo>/app ...`). Never commit `.claude/jobs/`. Never merge, never force-push.

**Branch:** `agent/issue-698-camera-denied-pick` is already created from an up-to-date `master` and checked out, with this plan committed on it. Execution starts at Task 1.

**Goal:** Choosing "מצלמה" while the camera permission is off no longer does nothing: the add-product wizard (step 2) and the report form both show a Hebrew message with "פתח הגדרות" (the app's settings page), any other picker error shows a general Hebrew message, nothing the user entered is lost, and the gallery keeps working.

**Architecture:** A pure classification `PhotoPickFailure.fromError` (`app/lib/services/photo_pick_failure.dart`) maps a picker error to `cameraDenied` (the plugin's `PlatformException` code `camera_access_denied`) or `other`. One shared helper `pickPhoto` (`app/lib/utils/photo_pick.dart`) shows the existing source sheet (`showPhotoSourcePicker`), calls `ImagePicker.pickImage`, and on a failure shows an `AppToast.error` (with a "פתח הגדרות" `SnackBarAction` for a refused camera, calling `openAppSettings` from `permission_handler`, the package the scanner already uses through `ScannerService.openSettings`). The two screens only swap their pick bodies to one `pickPhoto(...)` call.

**Tech Stack:** Flutter / Dart, `image_picker` 1.2 (`ImagePickerPlatform` fake in tests), `permission_handler` 11.3 (`openAppSettings`), `flutter_test`.

**Spec:** GitHub issue #698 (acceptance criteria below); `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-2-photos.md` §5 ("Camera permission denied" row, currently "TBD") and §7.10; `docs/superpowers/specs/2026-05-19-stitch-screens/report-issue.md` §5.3 and §7.3.

Issue #698 acceptance criteria:
- Both screens handle a failed pick in one shared place
- A refused camera shows a Hebrew message with an action that opens the app's settings
- Any other picker error shows a general Hebrew message and keeps everything the user typed
- The gallery still works while the camera is refused
- Widget tests for both screens with a picker that throws `camera_access_denied`

Out of scope (issue): the scanner's own permission states; recovering a photo after Android kills the app. Also out of scope: the profile avatar pick in `profile_edit_sheet.dart` (same pattern, not named in the issue; mention it in the PR as a possible follow-up, do not change it).

## Global Constraints

- All UI copy is hard-coded Hebrew, RTL only (no LTR variants). Exact strings (the only new copy):
  - camera refused: `גישה למצלמה נדחתה. אפשר לאשר אותה בהגדרות המכשיר או לבחור תמונה מהגלריה.`
  - settings action: `פתח הגדרות` (same label as the scanner's denied card)
  - any other error: `אירעה שגיאה בבחירת התמונה. אפשר לנסות שוב.`
- The refused-camera code is exactly `camera_access_denied` (`image_picker_android` `ImagePickerDelegate.finishWithError("camera_access_denied", …)`; iOS uses the same code).
- Colors/typography only via `AppToast` (it already uses theme tokens); no new colors, sizes or widgets.
- Business logic out of widgets; `context.mounted` / `mounted` checked after every `await` before touching context or state.
- No new dependencies (`permission_handler` and `image_picker_platform_interface` are already in `pubspec.yaml`).
- No golden changes: the toast appears only after a failed pick, which no golden renders. Do not run `--update-goldens`.
- Shared-file discipline (open PRs #740, #741 edit `add_product_screen.dart` heavily; #740 rewrites `add_product_photo_upload_test.dart`): in `add_product_screen.dart` change only the `_pickPhoto` body and the one `photo_source_picker.dart` import line; put all new tests in NEW test files; do not touch `add_product_photo_upload_test.dart` or `feedback_test.dart`.

## Review Focus

1. The screen is closed while the camera app is open, and the pick then fails → no toast on a dead context, no `setState` after dispose, no exception. Pinned in Task 1 (`a failure after the screen is gone shows nothing`).
2. "פתח הגדרות" cannot open the settings (web / plugin missing / `PlatformException`) → the tap is swallowed and logged, never an uncaught async error. Pinned in Task 1 (`a settings page that fails to open is swallowed`).
3. The gallery itself fails (iOS `photo_access_denied`, a broken file) → the general message, never the camera copy. Pinned in Task 1 (`a gallery error shows the general message without the settings action`).
4. The user cancels the source sheet → no picker call, no toast, nothing changes. Pinned in Task 1 (`cancelling the sheet picks nothing and says nothing`).
5. A failed label pick must not wipe the front photo or the typed product name. Pinned in Task 2 (`any other picker error says so and keeps the name and the other photo`).

---

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `app/lib/services/photo_pick_failure.dart` | Create | `PhotoPickFailure` enum + `fromError` classification (pure Dart) |
| `app/lib/utils/photo_pick.dart` | Create | `PhotoPickMessages` copy + `pickPhoto(...)`: source sheet, pick, failure toast |
| `app/test/helpers/fake_image_picker.dart` | Create | `FakeImagePicker` (`ImagePickerPlatform` fake with per-source errors) shared by the new tests |
| `app/test/unit/services/photo_pick_failure_test.dart` | Create | classification tests |
| `app/test/utils/photo_pick_test.dart` | Create | helper widget tests |
| `app/lib/screens/add_product_screen.dart` | Modify | `_pickPhoto` body (lines ~677-691) + import line 32 only |
| `app/lib/screens/feedback_screen.dart` | Modify | `_pickImage` body (lines ~142-156) + import line 14 only |
| `app/test/widgets/screens/photo_pick_failure_screens_test.dart` | Create | wizard + report-form widget tests with a throwing picker |
| `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-2-photos.md` | Modify | §5 rows + new §7.11 |
| `docs/superpowers/specs/2026-05-19-stitch-screens/report-issue.md` | Modify | §5.3 rows + new §7.8 |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Modify | row 7 (add-product step 2) and row 18 (Report Issue) V-Spec cells only |

---

### Task 1: Shared failure classification and `pickPhoto` helper

**Files:**
- Create: `app/lib/services/photo_pick_failure.dart`
- Create: `app/lib/utils/photo_pick.dart`
- Create: `app/test/helpers/fake_image_picker.dart`
- Test: `app/test/unit/services/photo_pick_failure_test.dart`
- Test: `app/test/utils/photo_pick_test.dart`

**Interfaces:**
- Produces:
  - `enum PhotoPickFailure { cameraDenied, other; static const String cameraAccessDeniedCode = 'camera_access_denied'; static PhotoPickFailure fromError(Object error); }`
  - `abstract final class PhotoPickMessages { static const String cameraDenied; static const String openSettings; static const String failed; }` (values in Global Constraints)
  - `Future<XFile?> pickPhoto(BuildContext context, {required ImagePicker picker, required double maxDimension, required int imageQuality, Future<bool> Function() openSettings = openAppSettings})`
  - test helper `class FakeImagePicker extends ImagePickerPlatform` with `FakeImagePicker({Object? cameraError, Object? galleryError})`, `final List<(ImageSource, double?, int?)> calls` (source, `options.maxWidth`, `options.imageQuality`), `Completer<XFile?>? pending`, and `static FakeImagePicker install(FakeImagePicker picker)` (sets `ImagePickerPlatform.instance`, restores the previous one with `addTearDown`). A successful pick returns `XFile.fromData(Uint8List(0), name: '${source.name}.jpg', path: '${source.name}.jpg')` (so `camera.jpg` / `gallery.jpg`). When `pending` is set, `getImageFromSource` records the call and returns `pending!.future` instead.

- [ ] **Step 1: Write the test helper `app/test/helpers/fake_image_picker.dart`**

```dart
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

/// An image picker whose camera or gallery can fail (#698). Records each
/// pick's source, max width and quality.
class FakeImagePicker extends ImagePickerPlatform {
  FakeImagePicker({this.cameraError, this.galleryError});

  final Object? cameraError;
  final Object? galleryError;
  final List<(ImageSource, double?, int?)> calls = [];

  /// When set, picks wait on this instead of returning at once.
  Completer<XFile?>? pending;

  /// Installs [picker] for this test and restores the previous one after it.
  static FakeImagePicker install(FakeImagePicker picker) {
    final previous = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = picker;
    addTearDown(() => ImagePickerPlatform.instance = previous);
    return picker;
  }

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    calls.add((source, options.maxWidth, options.imageQuality));
    final waiting = pending;
    if (waiting != null) return waiting.future;
    final error = source == ImageSource.camera ? cameraError : galleryError;
    if (error != null) throw error;
    return XFile.fromData(
      Uint8List(0),
      name: '${source.name}.jpg',
      path: '${source.name}.jpg',
    );
  }
}
```

- [ ] **Step 2: Write the failing classification test `app/test/unit/services/photo_pick_failure_test.dart`**

```dart
import 'package:app/services/photo_pick_failure.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('camera_access_denied is a refused camera', () {
    expect(
      PhotoPickFailure.fromError(PlatformException(
        code: 'camera_access_denied',
        message: 'The user did not allow camera access.',
      )),
      PhotoPickFailure.cameraDenied,
    );
    expect(PhotoPickFailure.cameraAccessDeniedCode, 'camera_access_denied');
  });

  test('other platform codes and other errors are general failures', () {
    expect(
      PhotoPickFailure.fromError(PlatformException(code: 'photo_access_denied')),
      PhotoPickFailure.other,
    );
    expect(
      PhotoPickFailure.fromError(PlatformException(code: 'no_available_camera')),
      PhotoPickFailure.other,
    );
    expect(
      PhotoPickFailure.fromError(const FormatException('bad')),
      PhotoPickFailure.other,
    );
  });
}
```

- [ ] **Step 3: Write the failing helper tests `app/test/utils/photo_pick_test.dart`**

Harness (top of `main`): `late FakeImagePicker picker; XFile? picked; var opened = 0; late Future<bool> Function() openSettings;` reset in `setUp` (`picked = null; opened = 0; openSettings = () async { opened++; return true; };`). `Future<void> pumpApp(WidgetTester tester)` pumps a `MaterialApp(locale: const Locale('he'), supportedLocales: const [Locale('he')], localizationsDelegates: GlobalMaterialLocalizations.delegates, home: Scaffold(body: Builder(builder: (context) => Center(child: TextButton(onPressed: () async { picked = await pickPhoto(context, picker: ImagePicker(), maxDimension: 1600, imageQuality: 85, openSettings: () => openSettings()); }, child: const Text('pick'))))))`. `Future<void> choose(WidgetTester tester, String option)` taps `'pick'`, pumps, taps `find.text(option)` (`'מצלמה'` / `'גלריה'`) and settles with `pump()`, `pump(500 ms)`, `pump(500 ms)` (never `pumpAndSettle`). Each test starts with `picker = FakeImagePicker.install(FakeImagePicker(...))`.

Tests and their assertions:

```dart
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

testWidgets('a gallery error shows the general message without the '
    'settings action', (tester) async {
  picker = FakeImagePicker.install(FakeImagePicker(
    galleryError: PlatformException(code: 'photo_access_denied'),
  ));
  await pumpApp(tester);
  await choose(tester, 'גלריה');

  expect(find.text(PhotoPickMessages.failed), findsOneWidget);
  expect(find.byType(SnackBarAction), findsNothing);
});

testWidgets('the gallery works while the camera is refused, at the given '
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
  picker.pending!.completeError(PlatformException(code: 'camera_access_denied'));
  await tester.pump();

  expect(tester.takeException(), isNull);
  expect(picked, isNull);
  expect(find.byType(SnackBar), findsNothing);
});
```

Imports: `dart:async`, `package:app/utils/photo_pick.dart`, `package:flutter/material.dart`, `package:flutter/services.dart`, `package:flutter_localizations/flutter_localizations.dart`, `package:flutter_test/flutter_test.dart`, `package:image_picker/image_picker.dart`, `../helpers/fake_image_picker.dart`. (`image_picker` re-exports `XFile` / `ImageSource`; do not also import `image_picker_platform_interface` here, to avoid an ambiguous-import error.)

- [ ] **Step 4: Run the new tests to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/services/photo_pick_failure_test.dart`
Expected: FAIL — compile error, `photo_pick_failure.dart` not found.

Run: `env -C <repo>/app flutter test test/utils/photo_pick_test.dart`
Expected: FAIL — compile error, `photo_pick.dart` not found.

- [ ] **Step 5: Implement `app/lib/services/photo_pick_failure.dart`**

`enum PhotoPickFailure { cameraDenied, other; ... }` with doc comments (`cameraDenied`: the camera permission is off, Android / iOS `image_picker` report `camera_access_denied` (#698); `other`: any other picker error). `static PhotoPickFailure fromError(Object error)` returns `cameraDenied` only for `error is PlatformException && error.code == cameraAccessDeniedCode`, else `other`. Import only `package:flutter/services.dart` (`show PlatformException`).

- [ ] **Step 6: Implement `app/lib/utils/photo_pick.dart`**

Imports: `dart:async`, `package:flutter/material.dart`, `package:image_picker/image_picker.dart`, `package:permission_handler/permission_handler.dart` (`show openAppSettings`), `../services/photo_pick_failure.dart`, `app_toast.dart`, `photo_source_picker.dart`.

`PhotoPickMessages` holds the three Global-Constraints strings verbatim (`cameraDenied`, `openSettings`, `failed`).

`pickPhoto` doc: shows the camera/gallery sheet (gallery only on web) and picks a photo at most `maxDimension` px on its longest edge; returns null when cancelled or failed; a failure is told here, in one place for every screen (#698): a refused camera offers the app's settings, any other error a general message; nothing else on the screen changes. Body, in order:

```dart
final source = await showPhotoSourcePicker(context);
if (source == null || !context.mounted) return null;
try {
  return await picker.pickImage(
    source: source,
    maxWidth: maxDimension,
    maxHeight: maxDimension,
    imageQuality: imageQuality,
  );
} on Exception catch (e) {
  debugPrint('pickPhoto: ${source.name} pick failed: $e');
  if (context.mounted) {
    _showFailure(context, PhotoPickFailure.fromError(e), openSettings);
  }
  return null;
}
```

Private `void _showFailure(BuildContext context, PhotoPickFailure failure, Future<bool> Function() openSettings)` uses an exhaustive `switch (failure)`: `cameraDenied` → `AppToast.error(context, PhotoPickMessages.cameraDenied, action: SnackBarAction(label: PhotoPickMessages.openSettings, onPressed: () => unawaited(_openSettings(openSettings))))`; `other` → `AppToast.error(context, PhotoPickMessages.failed)`. Private `Future<void> _openSettings(Future<bool> Function() openSettings)` awaits it inside `try` / `on Exception catch (e)` → `debugPrint`.

- [ ] **Step 7: Run the Task 1 tests to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/photo_pick_failure_test.dart`
Expected: PASS (2 tests).

Run: `env -C <repo>/app flutter test test/utils/photo_pick_test.dart`
Expected: PASS (7 tests).

- [ ] **Step 8: Commit** (one `git add` per call is fine; list the files explicitly)

```
git -C <repo> add app/lib/services/photo_pick_failure.dart app/lib/utils/photo_pick.dart app/test/helpers/fake_image_picker.dart app/test/unit/services/photo_pick_failure_test.dart app/test/utils/photo_pick_test.dart
git -C <repo> commit -m "feat(photos): one shared pick that explains a refused camera (#698)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Both screens pick through `pickPhoto`

**Files:**
- Modify: `app/lib/screens/add_product_screen.dart` — import line 32 and `_pickPhoto` (lines ~677-691) only
- Modify: `app/lib/screens/feedback_screen.dart` — import line 14 and `_pickImage` (lines ~142-156) only
- Test: `app/test/widgets/screens/photo_pick_failure_screens_test.dart` (new)

**Interfaces:**
- Consumes: `pickPhoto`, `PhotoPickMessages` (Task 1); `FakeImagePicker` (Task 1 test helper); existing `AddProductWizardState.goToStepForTest`, `selectPhotoForTest`, `photosForTest`, `labelPhotoLabel`; `ProductPhotoSlot.front/.label`, `.maxDimension`, `ProductPhotoSlot.imageQuality`; `AppKeys.wizardName`, `AppKeys.wizardPhotoLabel`.
- Produces: nothing new.

- [ ] **Step 1: Write the failing screen tests `app/test/widgets/screens/photo_pick_failure_screens_test.dart`**

Shared helpers in the file: `settle(tester)` = `pump()`, `pump(500 ms)`, `pump(500 ms)`; `dismissToast(tester)` = `ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first)).removeCurrentSnackBar(); await tester.pump();` (so the floating toast never covers a tile before the next tap); `const _denied = 'camera_access_denied';`.

Wizard group (`AddProductWizard photo pick failures (#698)`): `pumpWizard` pumps `MaterialApp(localizationsDelegates: GlobalMaterialLocalizations.delegates, supportedLocales: const [Locale('he')], locale: const Locale('he'), home: AddProductWizard(allergens: TestFixtures.sampleAllergens, brands: const ['תנובה']))` and returns `tester.state<AddProductWizardState>(find.byType(AddProductWizard))`; `goTo(step)` = `state.goToStepForTest(step)` + `settle`; `tapKey(key)` = `ensureVisible`, `pump`, `tap`, `settle` (copy the pattern from `add_product_photo_upload_test.dart` lines 178-225; do not import or edit that file).

```dart
testWidgets('a refused camera on the label photo explains it and offers '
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
  expect(find.widgetWithText(SnackBarAction, PhotoPickMessages.openSettings),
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

testWidgets('any other picker error says so and keeps the name and the '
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
  expect(state.photosForTest.photo(ProductPhotoSlot.front)?.name, 'front.jpg');
  expect(state.photosForTest.photo(ProductPhotoSlot.label), isNull);

  await dismissToast(tester);
  await goTo(tester, state, 1);
  expect(find.text('מוצר בדיקה'), findsOneWidget);
});
```

Report-form group (`FeedbackScreen photo pick failures (#698)`): `pumpForm` pumps `MaterialApp(locale: const Locale('he'), supportedLocales: const [Locale('he')], localizationsDelegates: GlobalMaterialLocalizations.delegates, home: FeedbackScreen(productId: 'p1', productName: 'חטיף בוטנים', productBarcode: '7290001234567', productImageUrl: null, onSubmit: (type, message, image) async {}))`; `tapZone(tester)` = `ensureVisible(find.text('צלם תמונה של תווית המוצר'))`, `pump`, `tap`, `pump`.

```dart
testWidgets('a refused camera explains it, keeps the text, and the gallery '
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
  expect(find.widgetWithText(SnackBarAction, PhotoPickMessages.openSettings),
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

testWidgets('any other picker error shows the general message and keeps '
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
```

Imports: `dart:typed_data`, `package:app/core/app_keys.dart`, `package:app/screens/add_product_screen.dart`, `package:app/screens/feedback_screen.dart`, `package:app/services/product_photo_uploads.dart`, `package:app/utils/photo_pick.dart`, `package:flutter/material.dart`, `package:flutter/services.dart`, `package:flutter_localizations/flutter_localizations.dart`, `package:flutter_test/flutter_test.dart`, `package:image_picker/image_picker.dart`, `../../helpers/fake_image_picker.dart`, `../../helpers/test_fixtures.dart`.

- [ ] **Step 2: Run the screen tests to verify they fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/photo_pick_failure_screens_test.dart`
Expected: FAIL — the camera tests fail with the uncaught `PlatformException(camera_access_denied …)` / `no_available_camera` and the Hebrew messages are not found (the bug).

- [ ] **Step 3: Wire the wizard**

In `app/lib/screens/add_product_screen.dart`: replace the import `import '../utils/photo_source_picker.dart';` with `import '../utils/photo_pick.dart';` (same position). Replace the body of `_pickPhoto(ProductPhotoSlot slot)` with:

```dart
final file = await pickPhoto(
  context,
  picker: _imagePicker,
  maxDimension: slot.maxDimension,
  imageQuality: ProductPhotoSlot.imageQuality,
);
if (file == null || !mounted) return;
setState(() => _photos.select(slot, file));
```

Extend its doc comment with one line: "A failed pick (a refused camera, #698) is told by `pickPhoto` and changes nothing." Touch nothing else in the file.

- [ ] **Step 4: Wire the report form**

In `app/lib/screens/feedback_screen.dart`: replace `import '../utils/photo_source_picker.dart';` with `import '../utils/photo_pick.dart';`. Replace the body of `_pickImage()` with a `pickPhoto(context, picker: _picker, maxDimension: _imageMaxDimension, imageQuality: _imageQuality)` call, keeping the existing #582 comment above it, then `if (file != null && mounted) setState(() => _selectedImage = file);`. Touch nothing else.

- [ ] **Step 5: Run the screen tests to verify they pass**

Run: `env -C <repo>/app flutter test test/widgets/screens/photo_pick_failure_screens_test.dart`
Expected: PASS (4 tests).

- [ ] **Step 6: Run the existing pick tests (no regression)**

Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_photo_upload_test.dart`
Expected: PASS (unchanged file; `picker.calls` still `(ImageSource.gallery, 1600.0, 1600.0, 85)` / `(ImageSource.camera, 2400.0, 2400.0, 85)`).

Run: `env -C <repo>/app flutter test test/feedback_test.dart`
Expected: PASS.

- [ ] **Step 7: Commit**

```
git -C <repo> add app/lib/screens/add_product_screen.dart app/lib/screens/feedback_screen.dart app/test/widgets/screens/photo_pick_failure_screens_test.dart
git -C <repo> commit -m "fix(photos): a refused camera is explained in the wizard and the report form (#698)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Specs and tracker (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-2-photos.md` (§5 table line 173; new §7.11 after §7.10)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/report-issue.md` (§5.3 table; new §7.8 at the end)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 7 and row 18 V-Spec cells only)

**Interfaces:** none (docs).

Shared hotspot check done while planning: `index.md` is also changed by open PRs #740 (rows 8, 9, the "step-4 — submit loading + error" row, a new summary row) and #741 (the "step-4 — submit loading + error" row). Neither touches rows 7 or 18, but row 7 sits directly above row 8, so a merge with #740 may show a conflict on adjacent lines; resolve by keeping both rows' text. No a11y files, DD numbers or goldens change.

- [ ] **Step 1: Step-2 spec §5**

Replace the line
`| Camera permission denied | OS denies camera/gallery access | OS permission dialog; on permanent denial show app-level error toast (TBD) |`
with these two rows:

```
| Camera permission denied | "מצלמה" chosen while the camera permission is off (the picker fails with `camera_access_denied`) | Error toast "גישה למצלמה נדחתה. אפשר לאשר אותה בהגדרות המכשיר או לבחור תמונה מהגלריה." with the action "פתח הגדרות" (opens the app's settings page); the tile and everything entered stay as they were; "גלריה" still works (§7.11, #698) |
| Pick failed | Any other picker error (camera or gallery) | Error toast "אירעה שגיאה בבחירת התמונה. אפשר לנסות שוב."; the tile and everything entered stay as they were (§7.11, #698) |
```

- [ ] **Step 2: Step-2 spec §7.11**

Insert after the last §7.10 bullet ("**Stitch art.** …") and before the `---` that precedes "## Resolved cross-screen note":

```
### 7.11 Failed picks (#698)

- **Refused camera.** When the camera permission is off, the picker fails with `camera_access_denied` (Android asks at most twice, then refuses silently). The wizard shows the error toast "גישה למצלמה נדחתה. אפשר לאשר אותה בהגדרות המכשיר או לבחור תמונה מהגלריה." with the action "פתח הגדרות", which opens the app's settings page (`openAppSettings`, the same package the scanner's denied card uses). The gallery keeps working.
- **Other errors.** Any other picker error shows "אירעה שגיאה בבחירת התמונה. אפשר לנסות שוב.".
- **Nothing is lost.** A failed pick leaves the slot, the other photo and the typed fields unchanged.
- **One place.** Both photo screens (this step and the report form, `report-issue.md` §7.8) pick through `pickPhoto` in `app/lib/utils/photo_pick.dart`; the failure is classified by `PhotoPickFailure` in `app/lib/services/photo_pick_failure.dart`.
- **Stitch art.** None; the toast is the app's existing `AppToast.error`.
```

- [ ] **Step 3: Report-issue spec §5.3 and §7.8**

In the §5.3 table, after the row `| Tapped | Camera/gallery picker opens |` add:

```
| Camera refused | Error toast "גישה למצלמה נדחתה. אפשר לאשר אותה בהגדרות המכשיר או לבחור תמונה מהגלריה." + action "פתח הגדרות" (app settings); the zone stays empty, the text and chip stay; the gallery still works (§7.8) |
| Pick failed | Error toast "אירעה שגיאה בבחירת התמונה. אפשר לנסות שוב."; nothing else changes (§7.8) |
```

Append at the end of the file:

```

### 7.8 Failed picks (#698)

The form picks through the shared `pickPhoto` (`app/lib/utils/photo_pick.dart`), as add-product step 2 does (`add-product-step-2-photos.md` §7.11). A refused camera (`camera_access_denied`) shows the error toast with "פתח הגדרות"; any other picker error shows the general message. The chip, the details text and any photo already chosen stay as they were.
```

- [ ] **Step 4: `index.md` row 7 (add-product step 2) V-Spec**

Replace `to the \`product-photos\` bucket (§7.10)) |` (unique, row 7) with:
`to the \`product-photos\` bucket (§7.10); 2026-12-28 #698: a refused camera shows "גישה למצלמה נדחתה…" with "פתח הגדרות" (app settings), any other picker error a general message; nothing entered is lost and the gallery still works (§5, §7.11); no golden change) |`

Code / V-Art cells unchanged (V-Art: the toast has no Stitch art).

- [ ] **Step 5: `index.md` row 18 (Report Issue) V-Spec**

Replace `` (migration `20261223000000_add_report_images.sql`)) | `` (unique, row 18) with:
`` (migration `20261223000000_add_report_images.sql`); 2026-12-28 #698: a refused camera shows "גישה למצלמה נדחתה…" with "פתח הגדרות", any other picker error a general message; the form keeps its input and the gallery still works (§5.3, §7.8); no golden change) | ``

- [ ] **Step 6: Check no local paths leaked into docs**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 7: Commit**

```
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-2-photos.md docs/superpowers/specs/2026-05-19-stitch-screens/report-issue.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(specs): failed photo picks on step 2 and the report form (#698)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Full verification

- [ ] **Step 1:** `env -C <repo>/app flutter pub get` — Expected: "Got dependencies!" (no change to `pubspec.lock`).
- [ ] **Step 2:** `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!` (watch for an unused `photo_source_picker.dart` import and `use_build_context_synchronously`).
- [ ] **Step 3:** `env -C <repo>/app flutter test --exclude-tags golden` — Expected: all tests pass.
- [ ] **Step 4:** Goldens: none change (no golden renders a failed pick). Optional sanity check of the two affected screens only: `env -C <repo>/app flutter test --tags golden test/goldens/add_product_golden_test.dart` and, as a separate call, `env -C <repo>/app flutter test --tags golden test/goldens/report_issue_golden_test.dart` — Expected: PASS on Linux with Flutter 3.47.7. Never run `--update-goldens` for this issue; if a golden fails, stop and investigate (the change must not alter any frame).
- [ ] **Step 5:** `git -C <repo> status --short` — Expected: clean apart from the untracked `.claude/jobs/` (never add it).

---

### Task 5: Drift check (A7)

- [ ] **Step 1:** `git -C <repo> fetch origin`
- [ ] **Step 2:** `git -C <repo> log origin/master..HEAD --oneline` — Expected: only this branch's commits (plan, Task 1, Task 2, Task 3). If any commit is not from this plan (foreign commits from a concurrent agent), STOP: do not push; report `STOPPED foreign commits on branch`.

---

### Task 6: Push and PR (A8)

- [ ] **Step 1:** `git -C <repo> push -u origin agent/issue-698-camera-denied-pick`
- [ ] **Step 2:** Create the PR (one call; body via `--body`):

`gh pr create --base master --repo Maortz/allergy-detector --head agent/issue-698-camera-denied-pick --title "fix(photos): a refused camera is explained when picking a photo (#698)" --body "<body>"`

Body:

```
Closes #698

## Summary
- New shared `pickPhoto` (`app/lib/utils/photo_pick.dart`): source sheet + `ImagePicker.pickImage`, and the one place a failed pick is told. A refused camera (`camera_access_denied`) shows "גישה למצלמה נדחתה. אפשר לאשר אותה בהגדרות המכשיר או לבחור תמונה מהגלריה." with "פתח הגדרות" (`openAppSettings`, as the scanner); any other error "אירעה שגיאה בבחירת התמונה. אפשר לנסות שוב.".
- `PhotoPickFailure.fromError` (`app/lib/services/photo_pick_failure.dart`) classifies the error, out of the widgets.
- Add-product step 2 (`_pickPhoto`) and the report form (`_pickImage`) now call `pickPhoto`; nothing typed or picked is lost and the gallery keeps working.
- Specs: step-2 §5/§7.11, report-issue §5.3/§7.8, `index.md` rows 7 and 18.
- Not changed: the profile avatar pick in `profile_edit_sheet.dart` has the same pattern but is not in this issue (possible follow-up).

## Tests
- `test/unit/services/photo_pick_failure_test.dart`, `test/utils/photo_pick_test.dart` (helper: denied, other, gallery error, cancel, settings failing to open, screen gone mid-pick).
- `test/widgets/screens/photo_pick_failure_screens_test.dart`: both screens with a picker that throws `camera_access_denied` and another error.
- `flutter analyze lib test`: <paste result>
- `flutter test --exclude-tags golden`: <paste result>
- Goldens: none changed.

## Expected conflicts
- #740 / #741 edit `add_product_screen.dart`; this PR changes only the `_pickPhoto` body and the `photo_source_picker.dart` → `photo_pick.dart` import line, so conflicts should be none or trivial.
- #740 rewrites `add_product_photo_upload_test.dart`; this PR does not touch it (new tests are in new files).
- `index.md`: #740 edits row 8, directly below the row 7 edited here, so an adjacent-line conflict is possible; keep both texts.
- #734 changes `feedback_service.dart` only; no overlap with `feedback_screen.dart`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Replace the two `<paste result>` placeholders with the real outputs from Task 4 before running the command.

---

### Task 7: Issue hand-off (A9)

- [ ] **Step 1:** `gh issue comment 698 --repo Maortz/allergy-detector --body "Fixed in <PR URL>: a refused camera now shows a Hebrew message with \"פתח הגדרות\", other picker errors a general message, in both the add-product wizard and the report form."`
- [ ] **Step 2:** `gh issue edit 698 --repo Maortz/allergy-detector --remove-label agent-in-progress`
