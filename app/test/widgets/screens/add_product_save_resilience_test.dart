// Issue #703: the add-product save always ends, can be left after a short
// wait, and a retry after a lost answer never saves the product twice.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:app/core/app_keys.dart';
import 'package:app/models/product.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/services/add_product_save_controller.dart';
import 'package:app/services/product_photo_service.dart';
import 'package:app/services/product_photo_uploads.dart';
import 'package:app/services/product_service.dart';
import 'package:app/services/save_timeouts.dart';
import 'package:app/widgets/add_product_save_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/test_fixtures.dart';

SupabaseClient _offlineClient({http.Client? httpClient}) => SupabaseClient(
      'http://localhost',
      'anon-key',
      httpClient: httpClient,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );

enum _Answer {
  normal,
  lost,
  held,
  timeout,
  duplicate,

  /// The brand lookup passes its time limit: the save is never sent.
  brandTimeout,

  /// The brand lookup never answers (until [_ServerProductService.held]
  /// completes it): the save is never sent.
  brandHeld,
}

/// A fake server for addProduct: it saves by request id like
/// add_product_with_allergens' p_request_id (#703), then answers per [answers].
/// Like [ProductService.addProduct], it calls onSaveSent only for the answers
/// that reach the save.
class _ServerProductService extends ProductService {
  _ServerProductService(this.answers) : super(_offlineClient());

  final List<_Answer> answers;
  final Map<String, Product> saved = {};
  final List<String?> requestIds = [];
  final List<Completer<Product>> held = [];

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
    requestIds.add(requestId);
    final answer = answers.isEmpty ? _Answer.normal : answers.removeAt(0);
    if (answer == _Answer.brandTimeout) {
      throw TimeoutException('brand lookup', const Duration(seconds: 15));
    }
    if (answer == _Answer.brandHeld) {
      final completer = Completer<Product>();
      held.add(completer);
      return completer.future;
    }
    onSaveSent?.call();
    if (answer == _Answer.duplicate) {
      throw const PostgrestException(message: 'duplicate key', code: '23505');
    }
    final product = saved.putIfAbsent(requestId ?? 'none-${saved.length}',
        () => Product(id: 'p-${saved.length + 1}', nameHe: nameHe));
    switch (answer) {
      case _Answer.lost:
        throw http.ClientException(
            'Connection closed before full header was received');
      case _Answer.timeout:
        throw AddProductNoAnswerException(const Duration(seconds: 15));
      case _Answer.held:
        final completer = Completer<Product>();
        held.add(completer);
        return completer.future;
      case _Answer.normal:
      case _Answer.duplicate:
      case _Answer.brandTimeout:
      case _Answer.brandHeld:
        return product;
    }
  }
}

/// Uploads per photo name: a queued [Completer] holds the upload, a queued
/// error fails it, nothing queued succeeds.
class _ScriptedUploader implements ProductPhotoUploader {
  final Map<String, List<Object>> scripts = {};
  final List<String> attempts = [];

  @override
  Future<String> upload(XFile photo) {
    attempts.add(photo.name);
    final queue = scripts[photo.name];
    final script = (queue == null || queue.isEmpty) ? null : queue.removeAt(0);
    if (script is Completer<String>) return script.future;
    if (script != null) return Future<String>.error(script);
    return Future.value('f0000000-0000-4000-8000-000000000000/${photo.name}');
  }
}

/// Records every request and never answers.
class _SilentHttpClient extends http.BaseClient {
  final List<http.Request> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requests.add(request as http.Request);
    return Completer<http.StreamedResponse>().future;
  }
}

XFile _photo(String name) =>
    XFile.fromData(Uint8List(0), name: name, path: name);

final _uuidV4 = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

void main() {
  const success = 'המוצר נוסף בהצלחה!';

  const brand = 'תנובה';

  Future<AddProductWizardState> pumpWizard(
    WidgetTester tester,
    ProductService service, {
    ProductPhotoUploader? uploader,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('he')],
        locale: const Locale('he'),
        home: AddProductWizard(
          allergens: TestFixtures.sampleAllergens,
          brands: const [brand],
          productService: service,
          photoUploader: uploader,
        ),
      ),
    );
    return tester.state<AddProductWizardState>(find.byType(AddProductWizard));
  }

  /// Picks [brand] on step 1, so the save looks the brand up first.
  Future<void> selectBrand(WidgetTester tester) async {
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text(brand).last);
    await tester.pumpAndSettle();
  }

  Future<void> enterName(WidgetTester tester, [String name = 'מוצר בדיקה']) async {
    await tester.enterText(
      find.byKey(const ValueKey<String>(AppKeys.wizardName)),
      name,
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
  }

  /// Goes to the summary before sending (#687) and ticks the label
  /// confirmation, so "סיום ושליחה" is enabled.
  Future<void> openSubmit(
    WidgetTester tester,
    AddProductWizardState state,
  ) async {
    state.goToStepForTest(AddProductWizardState.summaryStep);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final confirm =
        find.byKey(const ValueKey<String>(AppKeys.wizardConfirmLabel));
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pump();
  }

  Future<void> tapSubmit(WidgetTester tester) async {
    final submit = find.byKey(const ValueKey<String>(AppKeys.wizardSubmit));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pump();
    await tester.pump();
  }

  /// Taps "הפסקת המתנה", scrolled into view: the status line pushes it below
  /// the test viewport.
  Future<void> tapStop(WidgetTester tester) async {
    final stop = find.text(AddProductSaveStatus.stopWaitingLabel);
    await tester.ensureVisible(stop);
    await tester.tap(stop);
    await tester.pump();
  }

  IconButton closeButton(WidgetTester tester) =>
      tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.close));

  group('add-product save on a weak connection (#703)', () {
    testWidgets(
        'a save that never answers can be left after a short wait, keeping '
        'the input', (tester) async {
      final service = _ServerProductService([_Answer.held, _Answer.normal]);
      final state = await pumpWizard(tester, service);
      await enterName(tester);
      await openSubmit(tester, state);
      await tapSubmit(tester);

      expect(find.text(AddProductSaveStatus.savingLabel), findsOneWidget);
      expect(find.text(AddProductSaveStatus.stopWaitingLabel), findsNothing);
      expect(closeButton(tester).onPressed, isNull);

      await tester.pump(AddProductSaveController.defaultStopWaitingAfter);
      expect(find.text(AddProductSaveStatus.stopWaitingLabel), findsOneWidget);
      await tapStop(tester);

      expect(
        find.text(AddProductWizardState.stoppedWaitingMessage),
        findsOneWidget,
      );
      expect(closeButton(tester).onPressed, isNotNull);
      expect(find.text(AddProductWizardState.summarySubtitle), findsOneWidget);

      // The first attempt's answer arrives late: it opens nothing.
      service.held.single.complete(service.saved.values.single);
      await tester.pumpAndSettle();
      expect(find.text(success), findsNothing);

      // The retry returns the product the first attempt saved.
      await tapSubmit(tester);
      await tester.pumpAndSettle();
      expect(find.text(success), findsOneWidget);
      expect(service.requestIds, hasLength(2));
      expect(service.requestIds.first, isNotNull);
      expect(service.requestIds.last, service.requestIds.first);
      expect(service.saved, hasLength(1));
    });

    testWidgets('leaving after stopping ignores the late answer',
        (tester) async {
      final service = _ServerProductService([_Answer.held]);
      final state = await pumpWizard(tester, service);
      await enterName(tester);
      await openSubmit(tester, state);
      await tapSubmit(tester);
      await tester.pump(AddProductSaveController.defaultStopWaitingAfter);
      await tapStop(tester);
      expect(closeButton(tester).onPressed, isNotNull);

      // The test host has the wizard as `home`, which the ✕ cannot pop, so
      // close it by unmounting it.
      await tester.pumpWidget(const SizedBox());
      expect(find.byType(AddProductWizard), findsNothing);

      service.held.single.complete(service.saved.values.single);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text(success), findsNothing);
    });

    testWidgets(
        'a lost answer: the retry ends on the success screen and nothing is '
        'saved twice', (tester) async {
      final service = _ServerProductService([_Answer.lost, _Answer.normal]);
      final state = await pumpWizard(tester, service);
      await enterName(tester);
      await openSubmit(tester, state);
      await tapSubmit(tester);
      expect(
        find.text('אין חיבור לאינטרנט. בדוק את החיבור ונסה שוב.'),
        findsOneWidget,
      );

      // The user edits the name before retrying: the same request id is
      // sent, so the first saved product is returned.
      state.goToStepForTest(1);
      await tester.pump();
      await enterName(tester, 'שם אחר');
      await openSubmit(tester, state);
      await tapSubmit(tester);
      await tester.pumpAndSettle();

      expect(find.text(success), findsOneWidget);
      expect(service.requestIds[0], isNotNull);
      expect(service.requestIds[1], service.requestIds[0]);
      expect(service.saved, hasLength(1));
    });

    testWidgets(
        'a save past its time limit says the connection is weak and keeps '
        'everything', (tester) async {
      final service = _ServerProductService([_Answer.timeout]);
      final state = await pumpWizard(tester, service);
      await enterName(tester);
      await openSubmit(tester, state);
      await tapSubmit(tester);

      expect(
        find.text(AddProductWizardState.weakConnectionMessage),
        findsOneWidget,
      );
      expect(closeButton(tester).onPressed, isNotNull);
      expect(find.text(AddProductWizardState.summarySubtitle), findsOneWidget);

      state.goToStepForTest(1);
      await tester.pump();
      expect(find.text('מוצר בדיקה'), findsOneWidget);
    });

    testWidgets(
        'the retry banners say that a change made now does not reach a '
        'product that was already saved (PR #741 review)', (tester) async {
      for (final message in [
        AddProductWizardState.weakConnectionMessage,
        AddProductWizardState.stoppedWaitingMessage,
      ]) {
        expect(message, contains('ייתכן שהמוצר כבר נשמר'));
        expect(message, contains('לא יעדכן אותו בשינויים שתעשה עכשיו'));
      }
      // Stopped or timed out before the save was sent (during the photo
      // upload or the brand lookup), nothing was sent (PR #741 review).
      for (final message in [
        AddProductWizardState.stoppedWaitingForPhotosMessage,
        AddProductWizardState.stoppedWaitingNotSentMessage,
        AddProductWizardState.notSentTimeoutMessage,
      ]) {
        expect(message, contains('המוצר עוד לא נשלח'));
        expect(message, isNot(contains('ייתכן שהמוצר כבר נשמר')));
      }

      final service = _ServerProductService([_Answer.timeout, _Answer.normal]);
      final state = await pumpWizard(tester, service);
      await enterName(tester);
      await openSubmit(tester, state);
      await tapSubmit(tester);
      expect(
        find.text(AddProductWizardState.weakConnectionMessage),
        findsOneWidget,
      );

      // The first attempt did commit. The user corrects the name anyway: as
      // the banner said, the retry returns the product the first attempt
      // saved, unchanged.
      state.goToStepForTest(1);
      await tester.pump();
      await enterName(tester, 'שם מתוקן');
      await openSubmit(tester, state);
      await tapSubmit(tester);
      await tester.pumpAndSettle();

      expect(find.text(success), findsOneWidget);
      expect(service.saved.values.single.nameHe, 'מוצר בדיקה');
    });

    testWidgets('a barcode that belongs to someone else still says it exists',
        (tester) async {
      final service = _ServerProductService([_Answer.duplicate]);
      final state = await pumpWizard(tester, service);
      await enterName(tester);
      await openSubmit(tester, state);
      await tapSubmit(tester);

      expect(find.text('מוצר עם הברקוד הזה כבר קיים'), findsOneWidget);
    });

    testWidgets('the real ProductService gives up on an RPC that never answers',
        (tester) async {
      final network = _SilentHttpClient();
      final service = ProductService(
        _offlineClient(httpClient: network),
        ensureSession: () async {},
      );
      final state = await pumpWizard(tester, service);
      await enterName(tester);
      await openSubmit(tester, state);
      await tapSubmit(tester);

      await tester.pump(const SaveTimeouts().request + const Duration(seconds: 1));
      await tester.pump();

      expect(
        find.text(AddProductWizardState.weakConnectionMessage),
        findsOneWidget,
      );
      expect(closeButton(tester).onPressed, isNotNull);
      final request = network.requests.single;
      expect(request.url.path, '/rest/v1/rpc/add_product_with_allergens');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['p_request_id'], matches(_uuidV4));
    });

    group('a brand lookup that never answers (PR #741 review)', () {
      testWidgets(
          'the real ProductService says the product was not sent, never that '
          'it may be saved', (tester) async {
        final network = _SilentHttpClient();
        final service = ProductService(
          _offlineClient(httpClient: network),
          ensureSession: () async {},
        );
        final state = await pumpWizard(tester, service);
        await enterName(tester);
        await selectBrand(tester);
        await openSubmit(tester, state);
        await tapSubmit(tester);

        await tester
            .pump(const SaveTimeouts().request + const Duration(seconds: 1));
        await tester.pump();

        expect(
          find.text(AddProductWizardState.notSentTimeoutMessage),
          findsOneWidget,
        );
        expect(
          find.text(AddProductWizardState.weakConnectionMessage),
          findsNothing,
        );
        expect(closeButton(tester).onPressed, isNotNull);
        expect(network.requests.single.url.path, '/rest/v1/brands');
      });

      testWidgets(
          'stopping while the real ProductService looks the brand up says '
          'the product was not sent', (tester) async {
        final network = _SilentHttpClient();
        final service = ProductService(
          _offlineClient(httpClient: network),
          ensureSession: () async {},
        );
        final state = await pumpWizard(tester, service);
        await enterName(tester);
        await selectBrand(tester);
        await openSubmit(tester, state);
        await tapSubmit(tester);

        await tester.pump(AddProductSaveController.defaultStopWaitingAfter);
        await tapStop(tester);

        expect(
          find.text(AddProductWizardState.stoppedWaitingNotSentMessage),
          findsOneWidget,
        );
        expect(
          find.text(AddProductWizardState.stoppedWaitingMessage),
          findsNothing,
        );
        expect(network.requests.single.url.path, '/rest/v1/brands');

        // Let the dropped attempt's brand lookup time out, so no timer is
        // left pending when the test ends.
        await tester
            .pump(const SaveTimeouts().request + const Duration(seconds: 1));
      });

      testWidgets(
          'stopping after the save was sent still says it may be saved',
          (tester) async {
        final service = _ServerProductService([_Answer.held]);
        final state = await pumpWizard(tester, service);
        await enterName(tester);
        await selectBrand(tester);
        await openSubmit(tester, state);
        await tapSubmit(tester);
        await tester.pump(AddProductSaveController.defaultStopWaitingAfter);
        await tapStop(tester);

        expect(
          find.text(AddProductWizardState.stoppedWaitingMessage),
          findsOneWidget,
        );
        expect(
          find.text(AddProductWizardState.stoppedWaitingNotSentMessage),
          findsNothing,
        );
      });

      testWidgets(
          'after stopping during the brand lookup, the retry saves the '
          'corrected name', (tester) async {
        final service =
            _ServerProductService([_Answer.brandHeld, _Answer.normal]);
        final state = await pumpWizard(tester, service);
        await enterName(tester);
        await selectBrand(tester);
        await openSubmit(tester, state);
        await tapSubmit(tester);
        await tester.pump(AddProductSaveController.defaultStopWaitingAfter);
        await tapStop(tester);
        expect(
          find.text(AddProductWizardState.stoppedWaitingNotSentMessage),
          findsOneWidget,
        );
        expect(service.saved, isEmpty);

        state.goToStepForTest(1);
        await tester.pump();
        await enterName(tester, 'שם מתוקן');
        await openSubmit(tester, state);
        await tapSubmit(tester);
        await tester.pumpAndSettle();

        expect(find.text(success), findsOneWidget);
        expect(service.saved.values.single.nameHe, 'שם מתוקן');
      });

      testWidgets(
          'a brand lookup past its time limit: the retry saves the corrected '
          'name', (tester) async {
        final service =
            _ServerProductService([_Answer.brandTimeout, _Answer.normal]);
        final state = await pumpWizard(tester, service);
        await enterName(tester);
        await selectBrand(tester);
        await openSubmit(tester, state);
        await tapSubmit(tester);
        expect(
          find.text(AddProductWizardState.notSentTimeoutMessage),
          findsOneWidget,
        );

        state.goToStepForTest(1);
        await tester.pump();
        await enterName(tester, 'שם מתוקן');
        await openSubmit(tester, state);
        await tapSubmit(tester);
        await tester.pumpAndSettle();

        expect(find.text(success), findsOneWidget);
        expect(service.saved.values.single.nameHe, 'שם מתוקן');
      });
    });

    for (final slot in ProductPhotoSlot.values) {
      testWidgets(
          'stopping while the ${slot.name} photo uploads keeps the photos and '
          'uploads it again on retry', (tester) async {
        final held = Completer<String>();
        final uploader = _ScriptedUploader();
        uploader.scripts['${slot.name}.jpg'] = [held];
        final service = _ServerProductService([]);
        final state = await pumpWizard(tester, service, uploader: uploader);
        await enterName(tester);
        state
          ..selectPhotoForTest(ProductPhotoSlot.front, _photo('front.jpg'))
          ..selectPhotoForTest(ProductPhotoSlot.label, _photo('label.jpg'));
        await openSubmit(tester, state);
        await tapSubmit(tester);

        expect(
          find.text(AddProductSaveStatus.uploadingPhotosLabel),
          findsOneWidget,
        );
        await tester.pump(AddProductSaveController.defaultStopWaitingAfter);
        await tapStop(tester);

        // No save request was sent yet, so the banner says the product was
        // not sent, never that it may already be saved (PR #741 review).
        expect(
          find.text(AddProductWizardState.stoppedWaitingForPhotosMessage),
          findsOneWidget,
        );
        expect(
          find.text(AddProductWizardState.stoppedWaitingMessage),
          findsNothing,
        );
        expect(state.photosForTest.photo(ProductPhotoSlot.front), isNotNull);
        expect(state.photosForTest.photo(ProductPhotoSlot.label), isNotNull);
        expect(service.requestIds, isEmpty);

        held.completeError(TimeoutException('late'));
        await tester.pump();
        await tapSubmit(tester);
        await tester.pumpAndSettle();

        expect(find.text(success), findsOneWidget);
        expect(
          uploader.attempts.where((n) => n == '${slot.name}.jpg'),
          hasLength(2),
        );
        expect(service.saved, hasLength(1));
      });

      testWidgets(
          'a ${slot.name} upload past its time limit says the connection is '
          'weak', (tester) async {
        final uploader = _ScriptedUploader();
        uploader.scripts['${slot.name}.jpg'] = [TimeoutException('no answer')];
        final service = _ServerProductService([]);
        final state = await pumpWizard(tester, service, uploader: uploader);
        await enterName(tester);
        state
          ..selectPhotoForTest(ProductPhotoSlot.front, _photo('front.jpg'))
          ..selectPhotoForTest(ProductPhotoSlot.label, _photo('label.jpg'));
        await openSubmit(tester, state);
        await tapSubmit(tester);

        expect(
          find.text(AddProductWizardState.photoTimeoutMessage),
          findsOneWidget,
        );
        expect(
          find.text(AddProductWizardState.sendWithoutPhotoLabel),
          findsOneWidget,
        );
        expect(service.requestIds, isEmpty);
        final other = ProductPhotoSlot.values.firstWhere((s) => s != slot);
        expect(state.photosForTest.uploadedPath(other), isNotNull);
        expect(state.photosForTest.photo(ProductPhotoSlot.front), isNotNull);
        expect(state.photosForTest.photo(ProductPhotoSlot.label), isNotNull);
      });
    }
  });
}
