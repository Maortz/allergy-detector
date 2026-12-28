@Tags(<String>['golden'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/services/product_photo_service.dart';
import 'package:app/services/product_photo_uploads.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import 'support/golden_fakes.dart';
import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';
import 'support/golden_hosts.dart';

/// Add Product wizard — specs `add-product-step-1-barcode.md` (§7.6
/// validation, §7.8 camera unavailable), `add-product-step-2-photos.md` (§5
/// upload error), `add-product-step-3-contains.md` (catalog error),
/// `add-product-step-4-may-contain.md` (§7.10 summary, its submit
/// loading/error, #687); Stitch step 1
/// `ffdb6626d62944548656cee7494af945` (host renders the camera-unavailable
/// variant `7734213045d84db5b5dc405bb1d6b0b1`), validation
/// `29acef0c7ce74c4c892fa13b4befb8c7`, step 2
/// `bbda540783f94818b581f4d7dd8f7811`, upload error
/// `b455aadb1abc4f5cbec0f02430ca3899`, step 3
/// `0161b2a94e354831baac041620b68d6d`, step 4
/// `723494ade01f454e96e9ae22524ca7cb`, submit loading
/// `853093faac694925980a7d6ca03d3560`, submit error
/// `a525e35fa2ac4c18a79fe876e179453d`. The step-4 photo error (#648) has no
/// Stitch art: it follows the step-4 submit error
/// (`a525e35fa2ac4c18a79fe876e179453d`). The summary has no Stitch art
/// (#687); its submit states follow the step-4 submit art
/// (`853093faac694925980a7d6ca03d3560`, `a525e35fa2ac4c18a79fe876e179453d`).
/// Wizard chrome per DD-5. Host: direct.
void main() {
  setUp(goldenAppSetUp);

  Widget wizard({
    List<Allergen> allergens = GoldenFixtures.catalog,
    GoldenProductService? service,
    ProductPhotoUploader? uploader,
  }) =>
      AddProductWizard(
        allergens: allergens,
        brands: GoldenFixtures.brandNames,
        productService: service ?? GoldenProductService(),
        photoUploader: uploader,
        onRetryCatalog: () {},
      );

  AddProductWizardState wizardOf(WidgetTester t) =>
      t.state<AddProductWizardState>(find.byType(AddProductWizard));
  final Finder nameField = find.byKey(const ValueKey<String>(AppKeys.wizardName));
  final Finder submit = find.byKey(const ValueKey<String>(AppKeys.wizardSubmit));
  final Finder confirm =
      find.byKey(const ValueKey<String>(AppKeys.wizardConfirmLabel));

  Future<void> goTo(WidgetTester t, int step) async {
    wizardOf(t).goToStepForTest(step);
    await settleGolden(t);
  }

  /// The summary (#687) with the label comparison confirmed.
  Future<void> confirmOnSummary(WidgetTester t) async {
    await goTo(t, AddProductWizardState.summaryStep);
    await t.ensureVisible(confirm);
    await t.pump();
    await t.tap(confirm);
    await settleGolden(t);
  }

  /// Step 3 with milk + eggs marked "contains" (first group, on-screen at
  /// both sizes).
  Future<void> pickContains(WidgetTester t) async {
    await goTo(t, 3);
    await t.tap(
      find.byKey(ValueKey<String>(AppKeys.wizardContainsAllergen('a-milk'))),
    );
    await t.tap(
      find.byKey(ValueKey<String>(AppKeys.wizardContainsAllergen('a-eggs'))),
    );
    await settleGolden(t);
    expect(wizardOf(t).containsAllergenIds, <String>{'a-milk', 'a-eggs'});
  }

  /// Fills the product name on step 1, then submits from the summary.
  Future<void> submitFromSummary(WidgetTester t) async {
    await t.enterText(nameField, 'חטיף אורז מלא');
    FocusManager.instance.primaryFocus?.unfocus();
    await confirmOnSummary(t);
    await t.ensureVisible(submit);
    await t.pump();
    await t.tap(submit);
  }

  /// Fills the name, puts a front photo in step 2's slot (no picker), and
  /// submits from the summary, where the photo upload runs first (#648).
  Future<void> selectFrontAndSubmit(WidgetTester t) async {
    await t.enterText(nameField, 'חטיף אורז מלא');
    FocusManager.instance.primaryFocus?.unfocus();
    wizardOf(t).selectPhotoForTest(
      ProductPhotoSlot.front,
      XFile.fromData(Uint8List(0), name: 'front.jpg', path: 'front.jpg'),
    );
    await confirmOnSummary(t);
    await t.ensureVisible(submit);
    await t.pump();
    await t.tap(submit);
  }

  goldenCases('add_product', <GoldenCase>[
    GoldenCase('step1', wizard),
    GoldenCase(
      'step1_validation',
      wizard,
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await t.enterText(nameField, 'x');
        await t.enterText(nameField, '');
        FocusManager.instance.primaryFocus?.unfocus();
        await settleGolden(t);
      },
    ),
    GoldenCase('step2', wizard, arrange: (t) => goTo(t, 2)),
    GoldenCase(
      'step2_upload_error',
      () => wizard(uploader: const FailingPhotoUploader()),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await selectFrontAndSubmit(t);
        await settleGolden(t);
        await goTo(t, 2);
      },
    ),
    GoldenCase('step3', wizard, arrange: pickContains),
    GoldenCase(
      'step3_catalog_error',
      () => wizard(allergens: const <Allergen>[]),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) => goTo(t, 3),
    ),
    GoldenCase(
      'step4',
      wizard,
      arrange: (t) async {
        await pickContains(t);
        await goTo(t, 4);
      },
    ),
    GoldenCase(
      'summary',
      wizard,
      arrange: (t) async {
        await pickContains(t); // milk + eggs: contains
        await goTo(t, 4);
        final gluten = find.byKey(
            ValueKey<String>(AppKeys.wizardMayContainAllergen('a-gluten')));
        await t.ensureVisible(gluten);
        await t.pump();
        await t.tap(gluten);
        await goTo(t, AddProductWizardState.summaryStep);
      },
    ),
    GoldenCase(
      'summary_empty',
      wizard,
      variants: GoldenVariant.phoneThemes,
      arrange: (t) => goTo(t, AddProductWizardState.summaryStep),
    ),
    GoldenCase(
      'summary_submitting',
      () => wizard(service: GoldenProductService(addPending: true)),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await submitFromSummary(t);
        await pumpGoldenFrame(t); // spinner never settles
      },
    ),
    GoldenCase(
      'summary_submit_error',
      () => wizard(
        service: GoldenProductService(
          addError: const SocketException('Connection refused'),
        ),
      ),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await submitFromSummary(t);
        await settleGolden(t);
        await t.ensureVisible(
          find.text('אין חיבור לאינטרנט. בדוק את החיבור ונסה שוב.'),
        );
        await settleGolden(t);
      },
    ),
    GoldenCase(
      'summary_photo_error',
      () => wizard(uploader: const FailingPhotoUploader()),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await selectFrontAndSubmit(t);
        await settleGolden(t);
        await t.ensureVisible(
          find.text(AddProductWizardState.photoUploadFailedMessage),
        );
        await settleGolden(t);
      },
    ),
  ]);
}
