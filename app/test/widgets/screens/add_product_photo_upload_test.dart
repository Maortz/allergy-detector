import 'dart:io';
import 'dart:typed_data';

import 'package:app/core/app_keys.dart';
import 'package:app/models/product.dart';
import 'package:app/models/product_verdict.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/services/product_photo_service.dart';
import 'package:app/services/product_photo_uploads.dart';
import 'package:app/services/product_service.dart';
import 'package:app/services/report_image_bytes.dart';
import 'package:app/widgets/photo_upload_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/test_fixtures.dart';

const _folder = 'f0000000-0000-4000-8000-000000000000';

/// Records `photo.name` per upload attempt. Throws the next queued error of
/// that name from [failures], one per attempt; otherwise returns
/// `<folder>/<name>`.
class _RecordingUploader implements ProductPhotoUploader {
  _RecordingUploader({Map<String, List<Object>>? failures})
      : failures = failures ?? {};

  final Map<String, List<Object>> failures;
  final List<String> attempts = [];

  @override
  Future<String> upload(XFile photo) async {
    attempts.add(photo.name);
    final queued = failures[photo.name];
    if (queued != null && queued.isNotEmpty) throw queued.removeAt(0);
    return '$_folder/${photo.name}';
  }
}

/// Records each addProduct call's photo links; throws the queued [failures],
/// one per call.
class _RecordingProductService extends ProductService {
  _RecordingProductService({List<Object>? failures})
      : failures = failures ?? [],
        super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  final List<Object> failures;
  int calls = 0;
  String? lastImageUrl;
  String? lastLabelPhotoPath;

  @override
  Future<Product> addProduct({
    required String nameHe,
    String? brandName,
    String? barcode,
    String? ingredients,
    bool isKosher = false,
    List<String> containAllergenIds = const [],
    List<String> mayContainAllergenIds = const [],
    String? imageUrl,
    String? labelPhotoPath,
    String? requestId,
    void Function()? onSaveSent,
  }) async {
    calls++;
    lastImageUrl = imageUrl;
    lastLabelPhotoPath = labelPhotoPath;
    if (failures.isNotEmpty) throw failures.removeAt(0);
    return Product(id: 'new-id', nameHe: nameHe);
  }
}

/// Records each pick's source and size options; returns an empty photo.
class _FakePicker extends ImagePickerPlatform {
  final List<(ImageSource, double?, double?, int?)> calls = [];

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    calls.add(
      (source, options.maxWidth, options.maxHeight, options.imageQuality),
    );
    final n = calls.length;
    return XFile.fromData(
      Uint8List(0),
      name: 'picked-$n.jpg',
      path: 'picked-$n.jpg',
    );
  }
}

XFile _photo(String name) =>
    XFile.fromData(Uint8List(0), name: name, path: name);

const _successTitle = 'המוצר נוסף בהצלחה!';
const _summaryHeading = AddProductWizardState.summaryHeading;

void main() {
  group('PhotoUploadCard upload-error state (spec §5)', () {
    testWidgets('renders error icon, Hebrew copy, and a retry button',
        (tester) async {
      var retried = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PhotoUploadCard(
              label: 'חזית המוצר',
              imagePath: '/tmp/front.jpg',
              isError: true,
              onRetry: () => retried++,
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('העלאת התמונה נכשלה'), findsOneWidget);

      final retry = find.widgetWithText(TextButton, 'נסה שוב');
      expect(retry, findsOneWidget);
      // Error state hides the thumbnail/prompt copy.
      expect(find.text('חזית המוצר'), findsNothing);

      await tester.tap(retry);
      await tester.pump();
      expect(retried, 1);
    });

    // Issue #351 (Option C): a set error flag with no image present must fall
    // through to the empty/prompt state, not the error/retry tile.
    testWidgets('error flag with no imagePath renders the empty state',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PhotoUploadCard(
              label: 'חזית המוצר',
              imagePath: null,
              isError: true,
            ),
          ),
        ),
      );

      // No error UI — the stale flag is ignored without an image.
      expect(find.byIcon(Icons.error_outline), findsNothing);
      expect(find.text('העלאת התמונה נכשלה'), findsNothing);
      expect(find.widgetWithText(TextButton, 'נסה שוב'), findsNothing);
      // The empty upload prompt is shown instead.
      expect(find.text('חזית המוצר'), findsOneWidget);
      expect(find.byIcon(Icons.camera_alt), findsOneWidget);
    });
  });

  group('AddProductWizard photos (#648)', () {
    late ImagePickerPlatform previousPicker;
    late _FakePicker picker;
    late _RecordingUploader uploader;
    late _RecordingProductService service;

    setUp(() {
      previousPicker = ImagePickerPlatform.instance;
      picker = _FakePicker();
      ImagePickerPlatform.instance = picker;
      uploader = _RecordingUploader();
      service = _RecordingProductService();
    });

    tearDown(() => ImagePickerPlatform.instance = previousPicker);

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<AddProductWizardState> pumpWizard(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale('he')],
          locale: const Locale('he'),
          home: AddProductWizard(
            allergens: TestFixtures.sampleAllergens,
            brands: const ['תנובה'],
            productService: service,
            photoUploader: uploader,
          ),
        ),
      );
      return tester.state<AddProductWizardState>(find.byType(AddProductWizard));
    }

    Future<void> enterName(WidgetTester tester) async {
      await tester.enterText(
        find.byKey(const ValueKey<String>(AppKeys.wizardName)),
        'מוצר בדיקה',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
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

    /// The summary (#687) with the label comparison confirmed.
    Future<void> toSummary(WidgetTester tester, AddProductWizardState state) async {
      await goTo(tester, state, AddProductWizardState.summaryStep);
      await tapKey(tester, AppKeys.wizardConfirmLabel);
    }

    Future<void> selectBoth(AddProductWizardState state) async {
      state
        ..selectPhotoForTest(ProductPhotoSlot.front, _photo('front.jpg'))
        ..selectPhotoForTest(ProductPhotoSlot.label, _photo('label.jpg'));
    }

    testWidgets(
        'step 2 asks for the ingredient list and the allergen box, and says '
        'what stays unchecked', (tester) async {
      final state = await pumpWizard(tester);
      await goTo(tester, state, 2);

      expect(find.text(AddProductWizardState.frontPhotoLabel), findsOneWidget);
      expect(find.text(AddProductWizardState.frontPhotoHint), findsOneWidget);
      expect(find.text(AddProductWizardState.labelPhotoLabel), findsOneWidget);
      expect(find.text(AddProductWizardState.labelPhotoHint), findsOneWidget);
      expect(find.byIcon(Icons.receipt_long), findsOneWidget);
      expect(find.text(AddProductWizardState.uncheckedNote), findsOneWidget);
      expect(
        AddProductWizardState.uncheckedNote,
        contains(ProductVerdict.uncheckedLabel),
      );
    });

    testWidgets('each slot offers camera or gallery and picks at its size',
        (tester) async {
      final state = await pumpWizard(tester);
      await goTo(tester, state, 2);

      await tapKey(tester, AppKeys.wizardPhotoFront);
      expect(find.text('מצלמה'), findsOneWidget);
      expect(find.text('גלריה'), findsOneWidget);
      await tester.tap(find.text('גלריה'));
      await settle(tester);

      expect(picker.calls, [(ImageSource.gallery, 1600.0, 1600.0, 85)]);
      expect(find.byIcon(Icons.photo_camera), findsOneWidget);
      expect(state.photosForTest.photo(ProductPhotoSlot.front)?.name,
          'picked-1.jpg');

      await tapKey(tester, AppKeys.wizardPhotoLabel);
      await tester.tap(find.text('מצלמה'));
      await settle(tester);

      expect(picker.calls.last, (ImageSource.camera, 2400.0, 2400.0, 85));
      expect(state.photosForTest.photo(ProductPhotoSlot.label)?.name,
          'picked-2.jpg');
      expect(find.byIcon(Icons.photo_camera), findsNWidgets(2));
      expect(uploader.attempts, isEmpty, reason: 'nothing uploads on pick');
    });

    testWidgets('cancelling the source sheet picks nothing', (tester) async {
      final state = await pumpWizard(tester);
      await goTo(tester, state, 2);

      await tapKey(tester, AppKeys.wizardPhotoFront);
      expect(find.text('גלריה'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await settle(tester);

      expect(find.text('גלריה'), findsNothing);
      expect(picker.calls, isEmpty);
      expect(state.photosForTest.hasPhotos, isFalse);
    });

    testWidgets(
        'nothing uploads before submit; on submit front then label upload and '
        'both paths reach addProduct', (tester) async {
      final state = await pumpWizard(tester);
      await enterName(tester);
      await selectBoth(state);
      await toSummary(tester, state);
      expect(uploader.attempts, isEmpty);

      await tapKey(tester, AppKeys.wizardSubmit);

      expect(uploader.attempts, ['front.jpg', 'label.jpg']);
      expect(service.calls, 1);
      expect(service.lastImageUrl, '$_folder/front.jpg');
      expect(service.lastLabelPhotoPath, '$_folder/label.jpg');
      expect(find.text(_successTitle), findsOneWidget);
    });

    testWidgets('without photos nothing uploads and both links are null',
        (tester) async {
      final state = await pumpWizard(tester);
      await enterName(tester);
      await toSummary(tester, state);

      await tapKey(tester, AppKeys.wizardSubmit);

      expect(uploader.attempts, isEmpty);
      expect(service.calls, 1);
      expect(service.lastImageUrl, isNull);
      expect(service.lastLabelPhotoPath, isNull);
      expect(find.text(_successTitle), findsOneWidget);
    });

    testWidgets('a failed upload keeps the input, saves nothing and offers '
        'retry', (tester) async {
      uploader.failures['label.jpg'] = [
        const SocketException('Connection refused'),
      ];
      final state = await pumpWizard(tester);
      await enterName(tester);
      await selectBoth(state);
      await goTo(tester, state, 3);
      await tapKey(tester, AppKeys.wizardContainsAllergen('2'));
      expect(state.containsAllergenIds, {'2'});
      await toSummary(tester, state);

      await tapKey(tester, AppKeys.wizardSubmit);

      expect(service.calls, 0);
      expect(
        find.text(AddProductWizardState.photoUploadFailedMessage),
        findsOneWidget,
      );
      expect(find.text(_summaryHeading), findsOneWidget);
      expect(state.containsAllergenIds, {'2'});

      await tapKey(tester, AppKeys.wizardRetryPhotos);

      expect(uploader.attempts, ['front.jpg', 'label.jpg', 'label.jpg']);
      expect(service.calls, 1);
      expect(service.lastLabelPhotoPath, '$_folder/label.jpg');
      expect(find.text(_successTitle), findsOneWidget);
    });

    testWidgets('send without the photo drops only the failed one',
        (tester) async {
      uploader.failures['label.jpg'] = [
        const SocketException('Connection refused'),
      ];
      final state = await pumpWizard(tester);
      await enterName(tester);
      await selectBoth(state);
      await toSummary(tester, state);
      await tapKey(tester, AppKeys.wizardSubmit);
      expect(
        find.text(AddProductWizardState.photoUploadFailedMessage),
        findsOneWidget,
      );

      await tapKey(tester, AppKeys.wizardSendWithoutPhoto);

      expect(uploader.attempts, ['front.jpg', 'label.jpg']);
      expect(service.calls, 1);
      expect(service.lastImageUrl, '$_folder/front.jpg');
      expect(service.lastLabelPhotoPath, isNull);
      expect(find.text(_successTitle), findsOneWidget);
    });

    // PR #740 review: a step change clears the label confirmation, but the
    // photo banner stays (it follows the photo state). Its actions wait for
    // the confirmation, like "סיום ושליחה", instead of doing nothing.
    testWidgets(
        'after back and return the photo banner actions wait for the label '
        'confirmation again', (tester) async {
      uploader.failures['label.jpg'] = [
        const SocketException('Connection refused'),
      ];
      final state = await pumpWizard(tester);
      await enterName(tester);
      await selectBoth(state);
      await toSummary(tester, state);
      await tapKey(tester, AppKeys.wizardSubmit);
      expect(uploader.attempts, ['front.jpg', 'label.jpg']);

      await tapKey(tester, AppKeys.wizardBack);
      await tapKey(tester, AppKeys.wizardContinue);

      expect(find.text(_summaryHeading), findsOneWidget);
      expect(
        find.text(AddProductWizardState.photoUploadFailedMessage),
        findsOneWidget,
      );
      TextButton bannerAction(String key) => tester.widget<TextButton>(
            find.descendant(
              of: find.byKey(ValueKey<String>(key)),
              matching: find.byType(TextButton),
            ),
          );
      expect(bannerAction(AppKeys.wizardRetryPhotos).onPressed, isNull);
      expect(bannerAction(AppKeys.wizardSendWithoutPhoto).onPressed, isNull);

      // A tap on either disabled action changes nothing: no upload, no save,
      // and the failed photo is kept.
      await tapKey(tester, AppKeys.wizardSendWithoutPhoto);
      await tapKey(tester, AppKeys.wizardRetryPhotos);
      expect(uploader.attempts, ['front.jpg', 'label.jpg']);
      expect(service.calls, 0);
      expect(state.photosForTest.photo(ProductPhotoSlot.label)?.name,
          'label.jpg');

      await tapKey(tester, AppKeys.wizardConfirmLabel);
      expect(bannerAction(AppKeys.wizardRetryPhotos).onPressed, isNotNull);
      expect(bannerAction(AppKeys.wizardSendWithoutPhoto).onPressed, isNotNull);

      await tapKey(tester, AppKeys.wizardRetryPhotos);

      expect(uploader.attempts, ['front.jpg', 'label.jpg', 'label.jpg']);
      expect(service.calls, 1);
      expect(service.lastLabelPhotoPath, '$_folder/label.jpg');
      expect(find.text(_successTitle), findsOneWidget);
    });

    testWidgets('an unsupported image says so', (tester) async {
      uploader.failures['front.jpg'] = [
        const UnsupportedReportImageException('x'),
      ];
      final state = await pumpWizard(tester);
      await enterName(tester);
      await selectBoth(state);
      await toSummary(tester, state);

      await tapKey(tester, AppKeys.wizardSubmit);

      expect(service.calls, 0);
      expect(
        find.text(AddProductWizardState.photoUnsupportedMessage),
        findsOneWidget,
      );
      expect(
        find.text(AddProductWizardState.photoUploadFailedMessage),
        findsNothing,
      );
    });

    testWidgets('a failed save after the uploads does not upload again on '
        'retry', (tester) async {
      service.failures.add(const SocketException('Connection refused'));
      final state = await pumpWizard(tester);
      await enterName(tester);
      await selectBoth(state);
      await toSummary(tester, state);

      await tapKey(tester, AppKeys.wizardSubmit);
      expect(
        find.text('אין חיבור לאינטרנט. בדוק את החיבור ונסה שוב.'),
        findsOneWidget,
      );

      await tapKey(tester, AppKeys.wizardSubmit);

      expect(uploader.attempts, ['front.jpg', 'label.jpg']);
      expect(service.calls, 2);
      expect(service.lastImageUrl, '$_folder/front.jpg');
      expect(service.lastLabelPhotoPath, '$_folder/label.jpg');
      expect(find.text(_successTitle), findsOneWidget);
    });

    testWidgets('step 2 marks a failed photo and its retry uploads that photo '
        'only', (tester) async {
      uploader.failures['label.jpg'] = [
        const SocketException('Connection refused'),
      ];
      final state = await pumpWizard(tester);
      await enterName(tester);
      await selectBoth(state);
      await toSummary(tester, state);
      await tapKey(tester, AppKeys.wizardSubmit);

      await goTo(tester, state, 2);
      expect(find.text('העלאת התמונה נכשלה'), findsOneWidget);

      final retry = find.text('נסה שוב');
      await tester.ensureVisible(retry);
      await tester.pump();
      await tester.tap(retry);
      await settle(tester);

      expect(uploader.attempts, ['front.jpg', 'label.jpg', 'label.jpg']);
      expect(find.text('העלאת התמונה נכשלה'), findsNothing);
      expect(find.byIcon(Icons.photo_camera), findsNWidgets(2));
      expect(service.calls, 0);
    });

    // PR #697 review: the summary banner follows the photo state, so fixing
    // the photo on step 2 clears it instead of leaving a stale "failed" copy.
    testWidgets('a step-2 retry that succeeds clears the summary banner',
        (tester) async {
      uploader.failures['label.jpg'] = [
        const SocketException('Connection refused'),
      ];
      final state = await pumpWizard(tester);
      await enterName(tester);
      await selectBoth(state);
      await toSummary(tester, state);
      await tapKey(tester, AppKeys.wizardSubmit);
      expect(
        find.text(AddProductWizardState.photoUploadFailedMessage),
        findsOneWidget,
      );

      await goTo(tester, state, 2);
      final retry = find.text('נסה שוב');
      await tester.ensureVisible(retry);
      await tester.pump();
      await tester.tap(retry);
      await settle(tester);
      await toSummary(tester, state);

      expect(find.text(_summaryHeading), findsOneWidget);
      expect(
        find.text(AddProductWizardState.photoUploadFailedMessage),
        findsNothing,
      );
      expect(find.byKey(const ValueKey<String>(AppKeys.wizardSendWithoutPhoto)),
          findsNothing);

      await tapKey(tester, AppKeys.wizardSubmit);

      expect(uploader.attempts, ['front.jpg', 'label.jpg', 'label.jpg']);
      expect(service.calls, 1);
      expect(service.lastLabelPhotoPath, '$_folder/label.jpg');
      expect(find.text(_successTitle), findsOneWidget);
    });

    testWidgets('a step-2 retry that fails again keeps the summary banner',
        (tester) async {
      uploader.failures['label.jpg'] = [
        const SocketException('Connection refused'),
        const SocketException('Connection refused'),
      ];
      final state = await pumpWizard(tester);
      await enterName(tester);
      await selectBoth(state);
      await toSummary(tester, state);
      await tapKey(tester, AppKeys.wizardSubmit);

      await goTo(tester, state, 2);
      final retry = find.text('נסה שוב');
      await tester.ensureVisible(retry);
      await tester.pump();
      await tester.tap(retry);
      await settle(tester);
      expect(find.text('העלאת התמונה נכשלה'), findsOneWidget);
      await toSummary(tester, state);

      expect(
        find.text(AddProductWizardState.photoUploadFailedMessage),
        findsOneWidget,
      );
    });

    testWidgets('skipping the photos on step 2 clears the summary banner',
        (tester) async {
      uploader.failures['label.jpg'] = [
        const SocketException('Connection refused'),
      ];
      final state = await pumpWizard(tester);
      await enterName(tester);
      await selectBoth(state);
      await toSummary(tester, state);
      await tapKey(tester, AppKeys.wizardSubmit);
      expect(
        find.text(AddProductWizardState.photoUploadFailedMessage),
        findsOneWidget,
      );

      await goTo(tester, state, 2);
      final skip = find.text('דילוג והזנה ידנית');
      await tester.ensureVisible(skip);
      await tester.pump();
      await tester.tap(skip);
      await settle(tester);
      await toSummary(tester, state);

      expect(state.photosForTest.hasPhotos, isFalse);
      expect(
        find.text(AddProductWizardState.photoUploadFailedMessage),
        findsNothing,
      );

      await tapKey(tester, AppKeys.wizardSubmit);

      expect(service.calls, 1);
      expect(service.lastImageUrl, isNull);
      expect(service.lastLabelPhotoPath, isNull);
      expect(find.text(_successTitle), findsOneWidget);
    });

    testWidgets('replacing the failed photo on step 2 clears the summary banner',
        (tester) async {
      uploader.failures['label.jpg'] = [
        const SocketException('Connection refused'),
      ];
      final state = await pumpWizard(tester);
      await enterName(tester);
      await selectBoth(state);
      await toSummary(tester, state);
      await tapKey(tester, AppKeys.wizardSubmit);

      await goTo(tester, state, 2);
      state.selectPhotoForTest(ProductPhotoSlot.label, _photo('label-2.jpg'));
      await toSummary(tester, state);

      expect(
        find.text(AddProductWizardState.photoUploadFailedMessage),
        findsNothing,
      );
    });
  });
}
