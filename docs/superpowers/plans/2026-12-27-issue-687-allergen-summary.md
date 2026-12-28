# Issue #687: Summary Before Sending a New Product's Allergens — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Adding a product never states "contains none of the allergens" by accident: after step 4 a summary lists every catalog allergen as contains / may contain / not on the label, says plainly when nothing was marked, and sends only after the user confirms they compared the list with the label. An allergen is in one group only.

**Architecture:** A pure-Dart value class `AllergenDeclaration` (`app/lib/models/`) owns the step-3/step-4 picks and the one-group-per-allergen rule, and groups the catalog for the summary. A stateless `AllergenDeclarationSummary` widget renders the three groups. `AddProductWizard` keeps its four numbered steps and adds a fifth internal stage, the summary (`summaryStep = 5`, subtitle "סיכום ואישור" instead of "שלב N מתוך 4", progress stays at 100%); step 4's primary button becomes "המשך", and the submit, its loading/error/photo banners and a required confirmation checkbox move to the summary.

**Tech Stack:** Flutter / Dart, `flutter_test`, golden tests (`test/goldens`, Flutter 3.47.7 on Linux), `integration_test` (E2E Suite C).

**Spec:** Issue #687 (acceptance criteria quoted under Global Constraints); `docs/superpowers/specs/2026-12-24-community-verification-design.md` §4.2 ("so 'not mentioned' can never be read as 'absent'"); `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-3-contains.md` §7.6; `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-4-may-contain.md`.

**Branch:** `agent/issue-687-allergen-summary` is already created from an up-to-date `master` and holds this plan's commit. Execution starts at Task 1. `<repo>` below is the repository root.

## Global Constraints

- Issue #687 acceptance criteria, verbatim:
  - After step 4, a summary shows the whole catalog in three groups: contains, may contain, and **not on the label**
  - Nothing is sent until the user confirms that they compared the list with the label
  - With nothing selected, the summary says clearly that the product will be saved as containing none of the allergens
  - From the summary the user can go back and change a choice; nothing already entered is lost
  - An allergen is in one group only: marking it "contains" in step 3 after marking it "may contain" in step 4 removes the second mark (today it is sent in both lists)
  - A product without allergens can still be added
  - `add-product-step-3-contains.md` §7.6 and `add-product-step-4-may-contain.md` describe the new behavior
  - Unit, widget, golden and accessibility tests; E2E Suite C passes the summary
- Out of scope (issue): the correction flow (#652) and the review screen (#649). No server/RPC change.
- Hebrew copy (fixed by this plan; use these strings exactly, as `static const` fields so tests reference them):
  - `AddProductWizardState.summarySubtitle = 'סיכום ואישור'`
  - `AddProductWizardState.summaryHeading = 'האם הרשימה תואמת לתווית?'`
  - `AddProductWizardState.summaryIntro = 'כך יישמר המוצר. השוו כל אלרגן לרשימת הרכיבים ולתיבת האלרגנים שעל האריזה.'`
  - `AddProductWizardState.summaryConfirmLabel = 'השוויתי את הרשימה לתווית שעל האריזה, והיא נכונה'`
  - `AllergenDeclarationSummary.containsTitle = 'מכיל'`
  - `AllergenDeclarationSummary.mayContainTitle = 'עלול להכיל'`
  - `AllergenDeclarationSummary.notOnLabelTitle = 'לא מופיע בתווית'`
  - `AllergenDeclarationSummary.notOnLabelNote = 'המוצר יישמר כמוצר שאינו מכיל אותם.'`
  - `AllergenDeclarationSummary.nothingMarkedNote = 'לא סימנתם אף אלרגן. המוצר יישמר כמוצר שאינו מכיל אף אחד מהאלרגנים ברשימה.'`
  - `AllergenDeclarationSummary.emptyGroup = 'אין'`
  - `AllergenDeclarationSummary.editLabel = 'שינוי'`
  - Existing strings kept: step-4 primary "המשך", summary submit "סיום ושליחה" + `Icons.send`, "חזרה".
- Staff-level standards: business logic (marks, exclusivity, grouping) lives in `AllergenDeclaration`, not in widgets; `const` constructors wherever possible; no new controllers or listeners (nothing to dispose); colours, text styles and spacing only from `AppColors` / `context.colors` / `colorScheme`, `AppTypography`, `AppSpacing`; never green for "not on the label" (green means checked, design §4.1).
- RTL only. Never add LTR variants of goldens, a11y checks or tests.
- Maintainer rules: ONE shell command per Bash call, no `&&` / `;` / pipes chaining; `flutter`/`dart` run from `app/` (use `env -C <repo>/app ...`); never merge, never force-push. Every commit message ends with the footer line `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Never write an absolute local path in any committed or published text (plans, specs, PR body, issue comments): write `<repo>` or `$HOME/...`.

## Review Focus

1. **"May contain" then "contains" for the same allergen** — the user marks milk on step 4, goes back to step 3 and marks it "contains": it must appear once, under "מכיל", and be sent only in the contains list. Pinned in Task 1 (model) and Task 3 (`marking "contains" after "may contain" keeps one mark and sends it once`).
2. **Confirm, then go back and change something** — a confirmation given for an older list must not carry over. Every step change clears it. Pinned in Task 3 (`an edit link returns to its step ... must be given again`).
3. **Tapping "סיום ושליחה" before confirming** — must send nothing (button disabled, `_submit` also guards). Pinned in Task 3 (`nothing is sent until the label comparison is confirmed`).
4. **A failed send, then retry on the summary** — the user stays on the summary with the confirmation still ticked and the banner shown; retry sends once. Pinned by the updated `add_product_submit_test.dart` / `add_product_photo_upload_test.dart` cases in Task 3 and ADD-04 in Task 6.
5. **Empty catalog reaching the summary** (catalog reload failed) — must show the catalog error and no submit, never "contains none". Pinned in Task 3 (`an empty catalog shows the catalog error on the summary and no submit`).

## Shared-file risks (open PRs at plan time)

- **PR #737** (#713) edits `app/lib/screens/add_product_screen.dart`: it inserts `_showRemovedBarcode` directly above `_nextStep()` and a `_barcodeRemoved` guard in `_submit()` after the barcode-problem guard; it also edits `add_product_barcode_validation_test.dart` (fake service only), `golden_fakes.dart`, `ux_fixtures.dart`, and row 6 of `index.md`. This plan changes `_nextStep`/`_prevStep` and the start of `_submit()`, so expect a textual conflict there in whichever PR merges second: keep both changes (their guard and our confirmation guard). Our `index.md` edits are rows 8, 9 and the §4 table; row 7 sits between, so git should merge cleanly.
- **PR #726** edits `app/lib/core/app_keys.dart` in the search section only; our additions go in the add-product wizard section.
- **PR #719** edits `docs/testing/goldens.md` line 68 (Contact); we edit lines 60 and 81.
- No open PR edits `ux_guidelines_test.dart`, `ux_known_issues.dart`, `add_product_golden_test.dart`, Suite C files or the add-product golden images. No DD number is needed.

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `app/lib/models/allergen_declaration.dart` | Create | `AllergenMark` enum + immutable `AllergenDeclaration` (picks, exclusivity, grouping) |
| `app/test/unit/models/allergen_declaration_test.dart` | Create | Unit tests for the model |
| `app/lib/core/app_keys.dart` | Modify | `wizardConfirmLabel`, `wizardSummaryGroup(mark)`, `wizardSummaryEdit(mark)` |
| `app/lib/widgets/allergen_declaration_summary.dart` | Create | Read-only three-group summary + "nothing marked" note |
| `app/lib/screens/add_product_screen.dart` | Modify | Declaration state, summary stage, step-4 "המשך", submit moved to the summary |
| `app/test/widgets/screens/add_product_summary_test.dart` | Create | Widget tests for the summary flow |
| `app/test/widgets/screens/add_product_submit_test.dart`, `add_product_photo_upload_test.dart`, `add_product_screen_test.dart`, `add_product_wizard_chrome_test.dart`, `add_product_barcode_validation_test.dart`, `app/test/add_product_test.dart`, `app/test/widgets/e2e_keys_test.dart` | Modify | Submit now lives on the summary |
| `app/test/goldens/add_product_golden_test.dart` + `app/test/goldens/images/add_product__*` | Modify | step-4 CTA, summary states |
| `app/test/a11y/ux_guidelines_test.dart`, `app/test/a11y/full_allergen_catalog_layout_test.dart` | Modify | Summary a11y + 14-allergen layout |
| `app/integration_test/support/pages/add_product_page.dart`, `app/integration_test/suite_c_test.dart`, `app/integration_test/support/suite_c/suite_c_shots.dart` | Modify | Suite C goes through the summary |
| `docs/testing/e2e-suite-c.md`, `docs/testing/goldens.md` | Modify | Case table, golden inventory |
| `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-3-contains.md`, `add-product-step-4-may-contain.md`, `_components-glossary.md`, `index.md` | Modify | A6 spec updates |

---

### Task 1: `AllergenDeclaration` model

**Files:**
- Create: `app/lib/models/allergen_declaration.dart`
- Test: `app/test/unit/models/allergen_declaration_test.dart`

**Interfaces:**
- Consumes: `Allergen` (`app/lib/models/allergen.dart`).
- Produces:
  ```dart
  enum AllergenMark { contains, mayContain, notOnLabel }

  final class AllergenDeclaration {
    const AllergenDeclaration.empty();            // contains = mayContain = const <String>{}
    final Set<String> contains;                   // unmodifiable
    final Set<String> mayContain;                 // unmodifiable, never overlaps contains
    bool get isEmpty;
    AllergenMark markOf(String allergenId);
    AllergenDeclaration toggleContains(String allergenId);   // marking clears a may-contain mark
    AllergenDeclaration toggleMayContain(String allergenId); // no-op for a "contains" id
    Map<AllergenMark, List<Allergen>> group(Iterable<Allergen> catalog);
  }
  ```

- [ ] **Step 1: Write the failing test** — `app/test/unit/models/allergen_declaration_test.dart`:

```dart
import 'package:app/models/allergen.dart';
import 'package:app/models/allergen_declaration.dart';
import 'package:flutter_test/flutter_test.dart';

const _milk = Allergen(id: 'milk', nameHe: 'חלב');
const _eggs = Allergen(id: 'eggs', nameHe: 'ביצים');
const _soy = Allergen(id: 'soy', nameHe: 'סויה');
const _catalog = [_milk, _eggs, _soy];

void main() {
  group('AllergenDeclaration (#687)', () {
    test('starts empty: every allergen is "not on the label"', () {
      const d = AllergenDeclaration.empty();
      expect(d.isEmpty, isTrue);
      expect(d.markOf('milk'), AllergenMark.notOnLabel);
    });

    test('toggleContains marks and unmarks', () {
      final d = const AllergenDeclaration.empty().toggleContains('milk');
      expect(d.contains, {'milk'});
      expect(d.markOf('milk'), AllergenMark.contains);
      expect(d.isEmpty, isFalse);
      expect(d.toggleContains('milk').contains, isEmpty);
    });

    test('toggleMayContain marks and unmarks', () {
      final d = const AllergenDeclaration.empty().toggleMayContain('eggs');
      expect(d.mayContain, {'eggs'});
      expect(d.markOf('eggs'), AllergenMark.mayContain);
      expect(d.toggleMayContain('eggs').mayContain, isEmpty);
    });

    test('marking "contains" after "may contain" keeps only "contains"', () {
      final d = const AllergenDeclaration.empty()
          .toggleMayContain('milk')
          .toggleContains('milk');
      expect(d.contains, {'milk'});
      expect(d.mayContain, isEmpty);
    });

    test('"may contain" cannot be added to a "contains" allergen', () {
      final d = const AllergenDeclaration.empty()
          .toggleContains('milk')
          .toggleMayContain('milk');
      expect(d.contains, {'milk'});
      expect(d.mayContain, isEmpty);
    });

    test('toggling returns a new value and leaves the old one unchanged', () {
      const before = AllergenDeclaration.empty();
      before.toggleContains('milk');
      expect(before.isEmpty, isTrue);
    });

    test('the sets cannot be changed from outside', () {
      final d = const AllergenDeclaration.empty().toggleContains('milk');
      expect(() => d.contains.add('eggs'), throwsUnsupportedError);
      expect(() => d.mayContain.add('eggs'), throwsUnsupportedError);
    });

    test('group puts every catalog allergen in exactly one group, in catalog order', () {
      final d = const AllergenDeclaration.empty()
          .toggleContains('soy')
          .toggleMayContain('eggs');
      final groups = d.group(_catalog);
      expect(groups.keys, AllergenMark.values);
      expect(groups[AllergenMark.contains], [_soy]);
      expect(groups[AllergenMark.mayContain], [_eggs]);
      expect(groups[AllergenMark.notOnLabel], [_milk]);
    });

    test('group of an empty declaration lists the whole catalog as not on the label', () {
      final groups = const AllergenDeclaration.empty().group(_catalog);
      expect(groups[AllergenMark.contains], isEmpty);
      expect(groups[AllergenMark.mayContain], isEmpty);
      expect(groups[AllergenMark.notOnLabel], _catalog);
    });

    test('group ignores marked ids that are not in the catalog', () {
      final groups = const AllergenDeclaration.empty()
          .toggleContains('gone')
          .group(_catalog);
      expect(groups[AllergenMark.contains], isEmpty);
      expect(groups[AllergenMark.notOnLabel], _catalog);
    });
  });
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `env -C <repo>/app flutter test test/unit/models/allergen_declaration_test.dart`
Expected: FAIL (compile error: `allergen_declaration.dart` not found).

- [ ] **Step 3: Implement `app/lib/models/allergen_declaration.dart`**

Pure Dart (import only `allergen.dart`). A private generative constructor `AllergenDeclaration._(Set<String> contains, Set<String> mayContain)` wraps both sets in `Set.unmodifiable`. `group` returns a map with all three `AllergenMark.values` keys (in enum order), each list in catalog iteration order. Doc comments: the class explains that an allergen has at most one mark and that "not on the label" is what the server records as `absent` (#646), with a pointer to design §4.2.

- [ ] **Step 4: Run the test to verify it passes**

Run: `env -C <repo>/app flutter test test/unit/models/allergen_declaration_test.dart`
Expected: PASS (10 tests).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/models/allergen_declaration.dart app/test/unit/models/allergen_declaration_test.dart
git -C <repo> commit -m "feat(add-product): one mark per allergen in a declaration model (#687)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```
(Run `git add` and `git commit` as two separate tool calls.)

---

### Task 2: E2E keys and the `AllergenDeclarationSummary` widget

**Files:**
- Modify: `app/lib/core/app_keys.dart` (add-product wizard section, after `wizardMayContainAllergen`)
- Create: `app/lib/widgets/allergen_declaration_summary.dart`

**Interfaces:**
- Consumes: Task 1 (`AllergenDeclaration`, `AllergenMark`), `allergenIconFor(Allergen)` from `app/lib/utils/allergen_icons.dart`, `E2ETarget` from `app/lib/widgets/e2e_target.dart`.
- Produces:
  ```dart
  // AppKeys
  static const String wizardConfirmLabel = 'wizard.summary.confirm';
  static String wizardSummaryGroup(String mark) => 'wizard.summary.$mark';      // mark = AllergenMark.name
  static String wizardSummaryEdit(String mark) => 'wizard.summary.$mark.edit';

  // Widget
  class AllergenDeclarationSummary extends StatelessWidget {
    const AllergenDeclarationSummary({
      super.key,
      required AllergenDeclaration declaration,
      required List<Allergen> catalog,          // display order (step 3/4 category order)
      required VoidCallback? onEditContains,    // null = edit link disabled
      required VoidCallback? onEditMayContain,
    });
    static const String containsTitle, mayContainTitle, notOnLabelTitle,
        notOnLabelNote, nothingMarkedNote, emptyGroup, editLabel; // copy in Global Constraints
  }
  ```

This task has no test of its own: the widget is exercised through the wizard in Task 3 (`add_product_summary_test.dart`) and by goldens / a11y checks in Tasks 4–5. It ends when `flutter analyze` is clean.

- [ ] **Step 1: Add the three keys to `AppKeys`** (exact values above). Also extend the `wizardStep` doc comment: `/// [step] 1..4, or 5 for the summary before sending (#687).`

- [ ] **Step 2: Implement `AllergenDeclarationSummary`**

Layout (a `Column`, `crossAxisAlignment: stretch`):
1. If `declaration.isEmpty`: a note box first — `padding: EdgeInsets.all(AppSpacing.md)`, `color: context.colors.cautionBackground`, radius 8, a `Row` with `Icon(Icons.info, size: 16, color: context.colors.cautionText)`, `SizedBox(width: AppSpacing.sm)`, `Expanded(Text(nothingMarkedNote, style: AppTypography.bodySm.copyWith(color: context.colors.cautionText)))`; then `SizedBox(height: AppSpacing.md)`.
2. For each `mark` in `AllergenMark.values`, a group card from `declaration.group(catalog)[mark]`, separated by `SizedBox(height: AppSpacing.md)`. Each card is wrapped in `E2ETarget(id: AppKeys.wizardSummaryGroup(mark.name))` and is a `Container` with `padding: EdgeInsets.all(AppSpacing.md)`, `color: colorScheme.surfaceContainerLowest`, radius 12, `Border.all(color: colorScheme.outlineVariant)`, holding:
   - a header `Row`: `Expanded(Semantics(header: true, child: Text(title, style: AppTypography.labelBold.copyWith(color: titleColor))))` and, for `contains` / `mayContain` only, `E2ETarget(id: AppKeys.wizardSummaryEdit(mark.name), child: TextButton(onPressed: onEdit, child: Text(editLabel, semanticsLabel: '$editLabel: $title')))`.
     Title / colour per mark: `contains` → `containsTitle`, `context.colors.avoidText`; `mayContain` → `mayContainTitle`, `context.colors.cautionText`; `notOnLabel` → `notOnLabelTitle`, `colorScheme.onSurface`.
   - for `notOnLabel` only: `Text(notOnLabelNote, style: AppTypography.bodySm.copyWith(color: colorScheme.onSurfaceVariant))` under the header (`AppSpacing.xs` gap).
   - `SizedBox(height: AppSpacing.sm)`, then either `Text(emptyGroup, bodySm, onSurfaceVariant)` for an empty group, or `Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: [one pill per allergen])`.
3. Pill: a private `const _SummaryPill({required Allergen allergen, required AllergenMark mark})`, styled like the product-details read-only chip: `padding: EdgeInsets.symmetric(horizontal: AppSpacing.pillH, vertical: AppSpacing.chipV)`, radius 20, 1 pt border, `Row(mainAxisSize: MainAxisSize.min)` with `Icon(allergenIconFor(allergen), size: 16, color: fg)`, `SizedBox(width: AppSpacing.unit)`, `Flexible(child: Text(allergen.nameHe, style: AppTypography.labelBold.copyWith(color: fg)))`. Colours (bg, border, fg): `contains` → `chipDetectedBg`, `chipDetectedBorder`, `chipDetectedFg`; `mayContain` → `chipCautionBg`, `chipCautionBorder`, `chipCautionFg`; `notOnLabel` → `uncheckedBackground`, `colorScheme.outlineVariant`, `uncheckedText` (neutral grey, never green).

- [ ] **Step 3: Analyze**

Run: `env -C <repo>/app flutter analyze lib`
Expected: `No issues found!`

- [ ] **Step 4: Commit**

```bash
git -C <repo> add app/lib/core/app_keys.dart app/lib/widgets/allergen_declaration_summary.dart
git -C <repo> commit -m "feat(add-product): allergen summary widget and its E2E keys (#687)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: The wizard's summary stage

**Files:**
- Create: `app/test/widgets/screens/add_product_summary_test.dart`
- Modify: `app/lib/screens/add_product_screen.dart`
- Modify (submit moved): `app/test/widgets/screens/add_product_submit_test.dart`, `app/test/widgets/screens/add_product_photo_upload_test.dart`, `app/test/widgets/screens/add_product_screen_test.dart`, `app/test/widgets/screens/add_product_wizard_chrome_test.dart`, `app/test/widgets/screens/add_product_barcode_validation_test.dart`, `app/test/add_product_test.dart`, `app/test/widgets/e2e_keys_test.dart`

**Interfaces:**
- Consumes: Tasks 1–2.
- Produces (on `AddProductWizardState`): `static const int summaryStep = 5;`, the four `summary*` copy constants (Global Constraints), `goToStepForTest(int step)` accepting `summaryStep`, and `containsAllergenIds` / `mayContainAllergenIds` now backed by the declaration. The summary body is wrapped by the existing `E2ETarget(id: AppKeys.wizardStep(_currentStep))`, so it is `AppKeys.wizardStep(5)`.

- [ ] **Step 1: Write the failing widget tests** — `app/test/widgets/screens/add_product_summary_test.dart`:

```dart
import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/allergen_declaration.dart';
import 'package:app/models/product.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/services/product_service.dart';
import 'package:app/widgets/allergen_declaration_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/test_fixtures.dart';

/// Records what each addProduct call would have stored.
class _RecordingProductService extends ProductService {
  _RecordingProductService()
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  int calls = 0;
  List<String>? lastContains;
  List<String>? lastMayContain;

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
  }) async {
    calls++;
    lastContains = containAllergenIds;
    lastMayContain = mayContainAllergenIds;
    return Product(id: 'new-id', nameHe: nameHe);
  }
}

// TestFixtures.sampleAllergens: 1 גלוטן, 2 חלב, 3 ביצים, 4 אגוזים, 5 סויה.
void main() {
  late _RecordingProductService service;
  setUp(() => service = _RecordingProductService());

  Future<AddProductWizardState> pumpWizard(
    WidgetTester tester, {
    List<Allergen> allergens = TestFixtures.sampleAllergens,
  }) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('he')],
      locale: const Locale('he'),
      home: AddProductWizard(
        allergens: allergens,
        brands: const ['תנובה'],
        productService: service,
      ),
    ));
    await tester.enterText(
        find.byKey(const ValueKey<String>(AppKeys.wizardName)), 'מוצר בדיקה');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    return tester.state<AddProductWizardState>(find.byType(AddProductWizard));
  }

  Future<void> goTo(WidgetTester tester, AddProductWizardState state, int step) async {
    state.goToStepForTest(step);
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey<String>(key));
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder inGroup(AllergenMark mark, String text) => find.descendant(
        of: find.byKey(ValueKey<String>(AppKeys.wizardSummaryGroup(mark.name))),
        matching: find.text(text),
      );

  bool submitEnabled(WidgetTester tester) => tester
      .widget<ButtonStyleButton>(find
          .descendant(
            of: find.byKey(const ValueKey<String>(AppKeys.wizardSubmit)),
            matching: find.bySubtype<ButtonStyleButton>(),
          )
          .first)
      .enabled;

  const summary = AddProductWizardState.summaryStep;

  testWidgets('step 4 continues to the summary and sends nothing (#687)', (tester) async {
    final state = await pumpWizard(tester);
    await goTo(tester, state, 4);
    expect(find.text('סיום ושליחה'), findsNothing);

    await tapKey(tester, AppKeys.wizardContinue);

    expect(find.byKey(ValueKey<String>(AppKeys.wizardStep(summary))), findsOneWidget);
    expect(find.text(AddProductWizardState.summarySubtitle), findsOneWidget);
    expect(find.text('שלב 4 מתוך 4'), findsNothing);
    expect(find.text('100% הושלם'), findsOneWidget);
    expect(find.text(AddProductWizardState.summaryHeading), findsOneWidget);
    expect(find.text(AddProductWizardState.summaryIntro), findsOneWidget);
    expect(service.calls, 0);
  });

  testWidgets('every catalog allergen is in exactly one group', (tester) async {
    final state = await pumpWizard(tester);
    await goTo(tester, state, 3);
    await tapKey(tester, AppKeys.wizardContainsAllergen('2'));
    await goTo(tester, state, 4);
    await tapKey(tester, AppKeys.wizardMayContainAllergen('3'));
    await goTo(tester, state, summary);

    expect(inGroup(AllergenMark.contains, 'חלב'), findsOneWidget);
    expect(inGroup(AllergenMark.mayContain, 'ביצים'), findsOneWidget);
    for (final name in ['גלוטן', 'אגוזים', 'סויה']) {
      expect(inGroup(AllergenMark.notOnLabel, name), findsOneWidget, reason: name);
    }
    for (final a in TestFixtures.sampleAllergens) {
      expect(
        find.descendant(
            of: find.byType(AllergenDeclarationSummary), matching: find.text(a.nameHe)),
        findsOneWidget,
        reason: a.nameHe,
      );
    }
    expect(find.text(AllergenDeclarationSummary.nothingMarkedNote), findsNothing);
    expect(find.text(AllergenDeclarationSummary.notOnLabelNote), findsOneWidget);
  });

  testWidgets('with nothing marked the summary says the product will contain none, '
      'and it can still be sent', (tester) async {
    final state = await pumpWizard(tester);
    await goTo(tester, state, summary);

    expect(find.text(AllergenDeclarationSummary.nothingMarkedNote), findsOneWidget);
    expect(inGroup(AllergenMark.contains, AllergenDeclarationSummary.emptyGroup), findsOneWidget);
    expect(inGroup(AllergenMark.mayContain, AllergenDeclarationSummary.emptyGroup), findsOneWidget);
    for (final a in TestFixtures.sampleAllergens) {
      expect(inGroup(AllergenMark.notOnLabel, a.nameHe), findsOneWidget, reason: a.nameHe);
    }

    await tapKey(tester, AppKeys.wizardConfirmLabel);
    await tapKey(tester, AppKeys.wizardSubmit);

    expect(service.calls, 1);
    expect(service.lastContains, isEmpty);
    expect(service.lastMayContain, isEmpty);
    expect(find.text('המוצר נוסף בהצלחה!'), findsOneWidget);
  });

  testWidgets('nothing is sent until the label comparison is confirmed', (tester) async {
    final state = await pumpWizard(tester);
    await goTo(tester, state, summary);

    expect(find.text(AddProductWizardState.summaryConfirmLabel), findsOneWidget);
    expect(submitEnabled(tester), isFalse);
    await tester.tap(find.byKey(const ValueKey<String>(AppKeys.wizardSubmit)),
        warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(service.calls, 0);

    await tapKey(tester, AppKeys.wizardConfirmLabel);
    expect(submitEnabled(tester), isTrue);
  });

  testWidgets('an edit link returns to its step with every choice kept, and the '
      'confirmation must be given again', (tester) async {
    final state = await pumpWizard(tester);
    await goTo(tester, state, 3);
    await tapKey(tester, AppKeys.wizardContainsAllergen('2'));
    await goTo(tester, state, 4);
    await tapKey(tester, AppKeys.wizardMayContainAllergen('3'));
    await goTo(tester, state, summary);
    await tapKey(tester, AppKeys.wizardConfirmLabel);
    expect(submitEnabled(tester), isTrue);

    await tapKey(tester, AppKeys.wizardSummaryEdit(AllergenMark.contains.name));
    expect(find.text('מהם האלרגנים במוצר?'), findsOneWidget);
    expect(state.containsAllergenIds, {'2'});
    expect(state.mayContainAllergenIds, {'3'});

    await tapKey(tester, AppKeys.wizardContainsAllergen('1'));
    await tapKey(tester, AppKeys.wizardContinue); // → step 4
    await tapKey(tester, AppKeys.wizardContinue); // → summary
    expect(inGroup(AllergenMark.contains, 'גלוטן'), findsOneWidget);
    expect(inGroup(AllergenMark.contains, 'חלב'), findsOneWidget);
    expect(submitEnabled(tester), isFalse);

    await tapKey(tester, AppKeys.wizardSummaryEdit(AllergenMark.mayContain.name));
    expect(find.text('האם יש חשש לעקבות?'), findsOneWidget);
  });

  testWidgets('"חזרה" and system back from the summary return to step 4', (tester) async {
    final state = await pumpWizard(tester);
    await goTo(tester, state, summary);

    await tapKey(tester, AppKeys.wizardBack);
    expect(find.text('שלב 4 מתוך 4'), findsOneWidget);

    await tapKey(tester, AppKeys.wizardContinue);
    expect(find.text(AddProductWizardState.summarySubtitle), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('שלב 4 מתוך 4'), findsOneWidget);
  });

  testWidgets('marking "contains" after "may contain" keeps one mark and sends it once (#687)',
      (tester) async {
    final state = await pumpWizard(tester);
    await goTo(tester, state, 4);
    await tapKey(tester, AppKeys.wizardMayContainAllergen('2'));
    expect(state.mayContainAllergenIds, {'2'});
    await goTo(tester, state, 3);
    await tapKey(tester, AppKeys.wizardContainsAllergen('2'));
    expect(state.containsAllergenIds, {'2'});
    expect(state.mayContainAllergenIds, isEmpty);

    await goTo(tester, state, summary);
    expect(inGroup(AllergenMark.contains, 'חלב'), findsOneWidget);
    expect(inGroup(AllergenMark.mayContain, 'חלב'), findsNothing);
    await tapKey(tester, AppKeys.wizardConfirmLabel);
    await tapKey(tester, AppKeys.wizardSubmit);

    expect(service.lastContains, ['2']);
    expect(service.lastMayContain, isEmpty);
  });

  testWidgets('an empty catalog shows the catalog error on the summary and no submit',
      (tester) async {
    final state = await pumpWizard(tester, allergens: const []);
    await goTo(tester, state, summary);

    expect(find.text('טעינת רשימת האלרגנים נכשלה. נסה שוב.'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>(AppKeys.wizardSubmit)), findsNothing);
    expect(find.byType(AllergenDeclarationSummary), findsNothing);
  });
}
```

- [ ] **Step 2: Run to verify they fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_summary_test.dart`
Expected: FAIL (compile errors: `summaryStep`, `summarySubtitle` … undefined).

- [ ] **Step 3: Change `app/lib/screens/add_product_screen.dart`**

1. Imports: add `'../models/allergen_declaration.dart'` and `'../widgets/allergen_declaration_summary.dart'`.
2. Constants next to `_totalSteps`: `static const int summaryStep = 5;` with a doc comment (the summary is not a numbered step: the subtitle reads `summarySubtitle`, progress stays full), plus the four copy constants from Global Constraints, each with a one-line doc comment ending `(#687)`.
3. State: replace `_selectedContains` / `_selectedMayContain` with `AllergenDeclaration _declaration = const AllergenDeclaration.empty();` and add `bool _labelConfirmed = false;` (doc: cleared on every step change, so a confirmation always belongs to the list on screen). The test getters become `containsAllergenIds => _declaration.contains` and `mayContainAllergenIds => _declaration.mayContain`.
4. Navigation: add `void _goToStep(int step)` that `setState`s `_currentStep = step` and `_labelConfirmed = false`. `_nextStep` advances while `_currentStep < summaryStep`; `_prevStep` and `goToStepForTest` go through `_goToStep`.
5. `_hasUnsavedData`: replace the two set checks with `!_declaration.isEmpty`.
6. `_onBackPressed` doc: "a failure's error banner is only built on the summary".
7. `_submit()`: first line `if (!_labelConfirmed) return;` (comment: the button is disabled too; #687). Send `_declaration.contains.toList()` / `_declaration.mayContain.toList()`.
8. App bar subtitle: `_currentStep == summaryStep ? summarySubtitle : 'שלב $_currentStep מתוך $_totalSteps'`. `_WizardProgress(currentStep: _currentStep > _totalSteps ? _totalSteps : _currentStep, …)`.
9. `_buildStep`: `case summaryStep: return _buildSummary();`.
10. Step-3 grid tap: `_declaration = _declaration.toggleContains(allergen.id); _submitError = null;`. Step-4 grid: `isLocked = _declaration.contains.contains(id)`, `isSelected = _declaration.mayContain.contains(id)`, tap → `_declaration = _declaration.toggleMayContain(allergen.id)`.
11. `_buildStep4`: remove the photo/submit banners; the footer's primary button becomes the same `E2ETarget(id: AppKeys.wizardContinue)` + `ElevatedButton.icon(onPressed: _nextStep, icon: Icon(Icons.chevron_right, size: 18), label: Text('המשך'))` as step 3; "חזרה" calls `_prevStep`. Replace the stale "#13 no-op" comment above `_buildStep4` with one saying step 4 continues to the summary (#687).
12. New `Widget _buildSummary()` (doc: spec step-4 §7.10):

```dart
  Widget _buildSummary() {
    final colorScheme = Theme.of(context).colorScheme;
    if (widget.allergens.isEmpty) return _buildEmptyCatalog();
    final groups = groupAllergensByCategory(widget.allergens);
    final ordered = [
      for (final category in kAllergenCategoryOrder) ...?groups[category],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // heading: summaryHeading, titleStrong / onSurface, right-aligned
        // intro: summaryIntro, bodyXs / onSurfaceVariant, AppSpacing.xs below heading
        const SizedBox(height: AppSpacing.lg),
        AllergenDeclarationSummary(
          declaration: _declaration,
          catalog: ordered,
          onEditContains: _isSubmitting ? null : () => _goToStep(3),
          onEditMayContain: _isSubmitting ? null : () => _goToStep(4),
        ),
        const SizedBox(height: AppSpacing.md),
        E2ETarget(
          id: AppKeys.wizardConfirmLabel,
          child: CheckboxListTile(
            value: _labelConfirmed,
            onChanged: _isSubmitting
                ? null
                : (value) => setState(() => _labelConfirmed = value ?? false),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            title: Text(summaryConfirmLabel,
                style: AppTypography.bodyMd.copyWith(color: colorScheme.onSurface)),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        // the photo / submit banners moved here verbatim from _buildStep4
        // footer Row: "חזרה" (wizardBack, onPressed: _isSubmitting ? null : _prevStep)
        // + the former step-4 "סיום ושליחה" button (wizardSubmit, send icon, spinner,
        //   labelBold) with onPressed: _isSubmitting || !_labelConfirmed ? null : _submit
      ],
    );
  }
```

13. `_WizardProgress` doc: the summary shows the full bar with "הושלם".

- [ ] **Step 4: Run the new tests**

Run: `env -C <repo>/app flutter test test/widgets/screens/add_product_summary_test.dart`
Expected: PASS (8 tests).

- [ ] **Step 5: Update the existing tests that submitted from step 4**

`app/test/widgets/screens/add_product_submit_test.dart`:
- Add `import 'package:app/core/app_keys.dart';`.
- Below `goToStep4`, add:
  ```dart
  // Step 1 → the summary (#687) with the label comparison confirmed, so
  // "סיום ושליחה" is enabled.
  Future<void> goToSummary(WidgetTester tester, {String name = 'מוצר בדיקה'}) async {
    await goToStep4(tester, name: name);
    final next = find.widgetWithText(ElevatedButton, 'המשך');
    await tester.ensureVisible(next);
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();
    final confirm = find.byKey(const ValueKey<String>(AppKeys.wizardConfirmLabel));
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
  }
  ```
- In every test except `step 4 renders the may-contain sub-instruction`, replace `await goToStep4(tester` with `await goToSummary(tester`.
- Replace each `find.text('שלב 4 מתוך 4')` with `find.text(AddProductWizardState.summarySubtitle)`, except in `system back still steps back from step 4 after a failed submit`: rename it `system back steps back from the summary after a failed submit` and change its final expectation from `'שלב 3 מתוך 4'` to `'שלב 4 מתוך 4'`.
- Rename `... shows its error on step 4 (#554)` → `... on the summary (#554)` and `'$label shows the no-session error and stays on step 4'` → `'... stays on the summary'`; update the #554 comment ("Stepping back to step 4 mid-submit would hide a failure's error banner (built on the summary)").
- In the last test (catalog UUID), between the step-3 "המשך" and the submit, add the step-4 "המשך" tap and the confirmation tap (same four lines each as in `goToSummary`).

`app/test/widgets/screens/add_product_photo_upload_test.dart`:
- Replace `const _step4Heading = 'האם יש חשש לעקבות?';` with `const _summaryHeading = AddProductWizardState.summaryHeading;` and both uses of `_step4Heading`.
- Inside the `AddProductWizard photos (#648)` group, after `goTo`, add:
  ```dart
  /// The summary (#687) with the label comparison confirmed.
  Future<void> toSummary(WidgetTester tester, AddProductWizardState state) async {
    await goTo(tester, state, AddProductWizardState.summaryStep);
    await tapKey(tester, AppKeys.wizardConfirmLabel);
  }
  ```
- Replace every `await goTo(tester, state, 4);` with `await toSummary(tester, state);` (all occurrences in the file). In test names and the PR #697 comment, "step-4 banner" → "summary banner".

`app/test/widgets/screens/add_product_screen_test.dart` — replace test `S4-8 step 4 primary CTA is "סיום ושליחה" with a send icon` with two tests:
```dart
    testWidgets('S4-8 step 4 continues with "המשך" + chevron_right (#687)', (tester) async {
      await tester.pumpWidget(wrapWizard(allergens: catalog));
      await advanceToStep4(tester);
      final cta = find.widgetWithText(ElevatedButton, 'המשך');
      expect(cta, findsOneWidget);
      expect(find.descendant(of: cta, matching: find.byIcon(Icons.chevron_right)), findsOneWidget);
      expect(find.text('סיום ושליחה'), findsNothing);
    });

    testWidgets('the summary submit is "סיום ושליחה" with a send icon (#687)', (tester) async {
      await tester.pumpWidget(wrapWizard(allergens: catalog));
      await advanceToStep4(tester);
      final next = find.widgetWithText(ElevatedButton, 'המשך');
      await tester.ensureVisible(next);
      await tester.tap(next);
      await tester.pump();
      final cta = find.widgetWithText(ElevatedButton, 'סיום ושליחה');
      expect(cta, findsOneWidget);
      expect(find.descendant(of: cta, matching: find.byIcon(Icons.send)), findsOneWidget);
    });
```

`app/test/widgets/screens/add_product_wizard_chrome_test.dart` — test `step-4 submit label is Inter SemiBold 14 pt on one line`: rename to `summary submit label is Inter SemiBold 14 pt on one line` and use `_state(tester).goToStepForTest(AddProductWizardState.summaryStep);`. Update the file doc comment ("one-line summary submit label").

`app/test/widgets/screens/add_product_barcode_validation_test.dart`:
- Add `import 'package:app/core/app_keys.dart';` if missing.
- Rename `continueToStep4` → `continueToSummary`: loop 4 times instead of 3, then ensureVisible + `pumpAndSettle` + tap `find.byKey(const ValueKey<String>(AppKeys.wizardConfirmLabel))` + `pumpAndSettle`. Update its three call sites.
- Replace `find.text('שלב 4 מתוך 4')` with `find.text(AddProductWizardState.summarySubtitle)`.

`app/test/add_product_test.dart` — test `Step 3 tap advances to step 4 with may contain grid`: the comment becomes `// Step 4 spec (S4-3, S4-9, #687): heading + "המשך" to the summary + back button.` and `expect(find.text('סיום ושליחה'), findsOneWidget);` becomes:
```dart
    expect(find.text('המשך'), findsOneWidget);
    expect(find.text('סיום ושליחה'), findsNothing);
```

`app/test/widgets/e2e_keys_test.dart` — test `wizard`: replace `expect(k(AppKeys.wizardSubmit), findsOneWidget);` with:
```dart
      expect(k(AppKeys.wizardContinue), findsOneWidget);
      expect(k(AppKeys.wizardSubmit), findsNothing);

      state.goToStepForTest(AddProductWizardState.summaryStep);
      await tester.pump();
      expect(k(AppKeys.wizardStep(AddProductWizardState.summaryStep)), findsOneWidget);
      for (final mark in AllergenMark.values) {
        expect(k(AppKeys.wizardSummaryGroup(mark.name)), findsOneWidget, reason: mark.name);
      }
      expect(k(AppKeys.wizardSummaryEdit(AllergenMark.contains.name)), findsOneWidget);
      expect(k(AppKeys.wizardSummaryEdit(AllergenMark.mayContain.name)), findsOneWidget);
      expect(k(AppKeys.wizardConfirmLabel), findsOneWidget);
      expect(k(AppKeys.wizardSubmit), findsOneWidget);
```
and add `import 'package:app/models/allergen_declaration.dart';`.

- [ ] **Step 6: Run the wizard tests**

Run each (one command per call):
- `env -C <repo>/app flutter test test/widgets/screens/add_product_submit_test.dart`
- `env -C <repo>/app flutter test test/widgets/screens/add_product_photo_upload_test.dart`
- `env -C <repo>/app flutter test test/widgets/screens/add_product_screen_test.dart`
- `env -C <repo>/app flutter test test/widgets/screens/add_product_wizard_chrome_test.dart`
- `env -C <repo>/app flutter test test/widgets/screens/add_product_barcode_validation_test.dart`
- `env -C <repo>/app flutter test test/add_product_test.dart`
- `env -C <repo>/app flutter test test/widgets/e2e_keys_test.dart`

Expected: all PASS.

- [ ] **Step 7: Analyze**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 8: Commit**

```bash
git -C <repo> add app/lib/screens/add_product_screen.dart app/test/widgets/screens/add_product_summary_test.dart app/test/widgets/screens/add_product_submit_test.dart app/test/widgets/screens/add_product_photo_upload_test.dart app/test/widgets/screens/add_product_screen_test.dart app/test/widgets/screens/add_product_wizard_chrome_test.dart app/test/widgets/screens/add_product_barcode_validation_test.dart app/test/add_product_test.dart app/test/widgets/e2e_keys_test.dart
git -C <repo> commit -m "fix(add-product): confirm every allergen on a summary before sending (#687)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Goldens

**Files:**
- Modify: `app/test/goldens/add_product_golden_test.dart`
- Images (`app/test/goldens/images/`): regenerate `add_product__step4__{light,dark}__{phone,wide}.png` (CTA is now "המשך"); delete `add_product__step4_{submitting,submit_error,photo_error}__{light,dark}__phone.png`; add `add_product__summary__{light,dark}__{phone,wide}.png`, `add_product__summary_empty__{light,dark}__phone.png`, `add_product__summary_{submitting,submit_error,photo_error}__{light,dark}__phone.png`.
- Modify: `docs/testing/goldens.md` lines 60 and 81.

- [ ] **Step 1: Edit the golden test**

- Doc comment: replace "`add-product-step-4-may-contain.md` (§5 submit loading/error)" with "`add-product-step-4-may-contain.md` (§7.10 summary, its submit loading/error, #687)", and add: "The summary has no Stitch art (#687); its submit states follow the step-4 submit art (`853093faac694925980a7d6ca03d3560`, `a525e35fa2ac4c18a79fe876e179453d`)."
- Add `final Finder confirm = find.byKey(const ValueKey<String>(AppKeys.wizardConfirmLabel));` and a helper:
  ```dart
  /// The summary (#687) with the label comparison confirmed.
  Future<void> confirmOnSummary(WidgetTester t) async {
    await goTo(t, AddProductWizardState.summaryStep);
    await t.ensureVisible(confirm);
    await t.pump();
    await t.tap(confirm);
    await settleGolden(t);
  }
  ```
- `submitFromStep4` → `submitFromSummary` and `selectFrontAndSubmit`: replace `await goTo(t, 4);` with `await confirmOnSummary(t);` (doc comments: "submits from the summary").
- Rename cases `step4_submitting` → `summary_submitting`, `step4_submit_error` → `summary_submit_error`, `step4_photo_error` → `summary_photo_error` (arrange bodies otherwise unchanged).
- Add, after the `step4` case:
  ```dart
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
  ```

- [ ] **Step 2: Check the toolchain**

Run: `env -C <repo>/app flutter --version`
Expected: Flutter 3.47.7 on Linux. If not, STOP this task and report (goldens may only be regenerated with 3.47.7, `docs/testing/goldens.md`).

- [ ] **Step 3: Run the goldens before updating (expected failures)**

Run: `env -C <repo>/app flutter test test/goldens/add_product_golden_test.dart`
Expected: FAIL only for `step4` (4 variants, CTA changed) and the new `summary*` cases (no baseline). Any other failing case is an unexplained diff: investigate, do not update.

- [ ] **Step 4: Remove the replaced baselines**

Run: `git -C <repo> rm app/test/goldens/images/add_product__step4_submitting__light__phone.png app/test/goldens/images/add_product__step4_submitting__dark__phone.png app/test/goldens/images/add_product__step4_submit_error__light__phone.png app/test/goldens/images/add_product__step4_submit_error__dark__phone.png app/test/goldens/images/add_product__step4_photo_error__light__phone.png app/test/goldens/images/add_product__step4_photo_error__dark__phone.png`

- [ ] **Step 5: Regenerate this file's goldens**

Run: `env -C <repo>/app flutter test --update-goldens test/goldens/add_product_golden_test.dart`

- [ ] **Step 6: Check exactly the expected images changed**

Run: `git -C <repo> status --short app/test/goldens/images`
Expected: modified `add_product__step4__*` (4), deleted `add_product__step4_{submitting,submit_error,photo_error}__*` (6), new `add_product__summary*` (12). Nothing else. Open the `summary` and `summary_empty` light-phone PNGs with the Read tool and check: three groups, red/amber/grey pills, the "nothing marked" note on the empty one, RTL layout, no overflow stripes.

- [ ] **Step 7: Run the goldens again**

Run: `env -C <repo>/app flutter test test/goldens/add_product_golden_test.dart`
Expected: PASS (34 tests).

- [ ] **Step 8: Update `docs/testing/goldens.md`**

Line 60 becomes:
`- **Add product wizard** (`add_product_golden_test.dart`, 34): `add_product__{step1,step1_validation,step2,step2_upload_error,step3,step3_catalog_error,step4,summary,summary_empty,summary_submitting,summary_submit_error,summary_photo_error}` (#687: the submit states moved to the summary).`
Line 81: add 6 to both numbers (`226 tests (222 goldens …` → `232 tests (228 goldens …`).

- [ ] **Step 9: Commit**

```bash
git -C <repo> add app/test/goldens/add_product_golden_test.dart app/test/goldens/images docs/testing/goldens.md
git -C <repo> commit -m "test(goldens): add-product summary states, step 4 continues (#687)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 5: Accessibility checks

**Files:**
- Modify: `app/test/a11y/ux_guidelines_test.dart` (after the `add-product-step-4-may-contain` entry)
- Modify: `app/test/a11y/full_allergen_catalog_layout_test.dart`

- [ ] **Step 1: Add the summary to the UX suite**

In `ux_guidelines_test.dart`, add below `_wizardStep`:
```dart
/// The summary (#687) with milk "contains" and eggs "may contain", so the
/// red and amber pills are checked too.
UxArrange _wizardSummaryMarked() => (tester) async {
  final state = tester.state<AddProductWizardState>(find.byType(AddProductWizard));
  state.goToStepForTest(3);
  await tester.pump();
  final milk = find.byKey(ValueKey<String>(AppKeys.wizardContainsAllergen('2')));
  await tester.ensureVisible(milk);
  await tester.pump();
  await tester.tap(milk);
  state.goToStepForTest(4);
  await tester.pump();
  final eggs = find.byKey(ValueKey<String>(AppKeys.wizardMayContainAllergen('3')));
  await tester.ensureVisible(eggs);
  await tester.pump();
  await tester.tap(eggs);
  state.goToStepForTest(AddProductWizardState.summaryStep);
};
```
and two screens after `add-product-step-4-may-contain`:
```dart
  UxScreen(
    'add-product-summary',
    _wizard,
    arrange: _wizardSummaryMarked(),
  ),
  UxScreen(
    'add-product-summary-empty',
    _wizard,
    arrange: _wizardStep(AddProductWizardState.summaryStep),
  ),
```
No `skips`. If the contrast check fails, first verify the token pair (`chipDetectedFg`/`chipDetectedBg`, `chipCautionFg`/`chipCautionBg`, `uncheckedText`/`uncheckedBackground`, `cautionText`/`cautionBackground`, `avoidText` on `surfaceContainerLowest`) is asserted in `test/unit/theme/app_colors_contrast_test.dart`; only a measurement artefact as described in #453 may take `skips: const [uxContrastArtefact]` (existing constant; add nothing to `ux_known_issues.dart`). A real contrast failure is fixed in the widget.

- [ ] **Step 2: Add the 14-allergen summary layout check**

In `full_allergen_catalog_layout_test.dart`, add imports `package:app/core/app_keys.dart` and `package:app/models/allergen_declaration.dart`, and inside `main()` after the `for (final screen in _screens)` loop:
```dart
  // #687: the summary lists all 14 allergens without overflow at 320 dp and
  // at large text, each once, under "לא מופיע בתווית" when nothing is marked.
  final summary = UxScreen(
    'add-product-summary',
    _wizard,
    arrange: _wizardStep(AddProductWizardState.summaryStep),
  );
  group(summary.name, () {
    for (final check in const [UxCheck.narrow320, UxCheck.textScale130, UxCheck.textScale200]) {
      testWidgets('${summary.name} [light] ${check.description}', (tester) async {
        expect(await uxViolations(tester, summary, check, UxTheme.light), isEmpty);
      });
    }

    testWidgets('${summary.name}: every allergen is listed once, not on the label, at 320 dp, 2.0x text',
        (tester) async {
      await pumpUxScreen(tester, summary,
          theme: UxTheme.light, size: const Size(320, 640), textScale: 2.0);
      final notOnLabel = find.byKey(
          ValueKey<String>(AppKeys.wizardSummaryGroup(AllergenMark.notOnLabel.name)));
      for (final a in E2eAppCatalog.allergens) {
        expect(find.descendant(of: notOnLabel, matching: find.text(a.nameHe)),
            findsOneWidget, reason: a.nameHe);
      }
    });
  });
```
Update the file doc comment: "the four screens that show the allergen grid, and the add-product summary (#687)".

- [ ] **Step 3: Run**

- `env -C <repo>/app flutter test test/a11y/ux_guidelines_test.dart`
- `env -C <repo>/app flutter test test/a11y/full_allergen_catalog_layout_test.dart`

Expected: PASS.

- [ ] **Step 4: Commit**

```bash
git -C <repo> add app/test/a11y/ux_guidelines_test.dart app/test/a11y/full_allergen_catalog_layout_test.dart
git -C <repo> commit -m "test(a11y): the add-product summary meets the UX guidelines (#687)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 6: E2E Suite C goes through the summary

**Files:**
- Modify: `app/integration_test/support/pages/add_product_page.dart`
- Modify: `app/integration_test/suite_c_test.dart`
- Modify: `app/integration_test/support/suite_c/suite_c_shots.dart`
- Modify: `docs/testing/e2e-suite-c.md` (ADD-01, ADD-04, ADD-05 rows)

**Interfaces (page object, new):**
```dart
Finder get summary;                                  // step(AddProductWizardState.summaryStep)
Future<void> openSummary();                          // continueTo(AddProductWizardState.summaryStep)
Future<void> confirmLabel();                         // tapKey(AppKeys.wizardConfirmLabel)
bool summaryLists(AllergenMark mark, String nameHe); // text under AppKeys.wizardSummaryGroup(mark.name)
Future<void> confirmAndSubmit();                     // openSummary, confirmLabel, submit
```
`submit()` stays `tapKey(AppKeys.wizardSubmit)`; its doc becomes: "On the summary, taps 'סיום ושליחה'. Never settles: the in-flight spinner animates." Update the class doc to name the summary (`add-product-step-4-may-contain.md` §7.10). Import `package:app/models/allergen_declaration.dart`.

- [ ] **Step 1: Shots** — add after `add01Step4` (and to `all` right after `add01Step4`):
```dart
  static const add01Summary = E2eShot(
    id: 'ADD-01-summary',
    screen: 'add-product-step-4-may-contain',
    description: 'Summary before sending: peanut contains, milk may contain, '
        'the rest not on the label; submit disabled until confirmed (#687)',
  );
```
`add04OfflineError.description` → `'Backend down at submit: inline offline error, still on the summary'`.

- [ ] **Step 2: Page object** — add the members above.

- [ ] **Step 3: Suite C cases** (`import 'package:app/models/allergen_declaration.dart';`)
- ADD-01 (full wizard): replace `await w.submit();` with
  ```dart
      await w.openSummary();
      expect(w.summaryLists(AllergenMark.contains, E2eAllergens.peanuts.nameHe), isTrue);
      expect(w.summaryLists(AllergenMark.mayContain, E2eAllergens.dairy.nameHe), isTrue);
      expect(w.summaryLists(AllergenMark.notOnLabel, E2eAllergens.sesame.nameHe), isTrue);
      expect(w.summaryLists(AllergenMark.mayContain, E2eAllergens.peanuts.nameHe), isFalse);
      expect(w.isEnabled(AppKeys.wizardSubmit), isFalse,
          reason: 'nothing is sent before the label comparison is confirmed (#687)');
      await takeShot(tester, SuiteCShots.add01Summary);
      await w.confirmLabel();
      expect(w.isEnabled(AppKeys.wizardSubmit), isTrue);
      await w.submit();
  ```
- ADD-01 (review queue), ADD-06, MYR-01: `await w.submit();` → `await w.confirmAndSubmit();`.
- ADD-04: rename to `'ADD-04 backend down at submit: inline error, still on the summary, retry inserts exactly one row'`; first `await w.submit();` → `await w.confirmAndSubmit();`; `expect(w.step(4), findsOneWidget);` → `expect(w.summary, findsOneWidget);`; the retry `await w.submit();` stays.
- ADD-05 (lookup offline): `await w.submit();` → `await w.confirmAndSubmit();`; `expect(w.step(4), findsOneWidget);` → `expect(w.summary, findsOneWidget);`.

- [ ] **Step 4: `docs/testing/e2e-suite-c.md`** — ADD-01 row: append "; the summary lists peanut under מכיל, milk under עלול להכיל and sesame under לא מופיע בתווית, and the submit stays disabled until the label confirmation (#687)". ADD-04 row: "still step 4" → "still on the summary". ADD-05 row: append "; the error shows on the summary (#687)".

- [ ] **Step 5: Analyze and run the host-side manifest**

- `env -C <repo>/app flutter analyze lib test integration_test` → `No issues found!`
- `env -C <repo>/app flutter test test/e2e_fixtures/suite_c_manifest_test.dart` → PASS.

- [ ] **Step 6: Run Suite C on web when a local stack can be started**

Only with a scratch stack (a shared stack's data is wiped): from the repo root, `SUPABASE_WORKDIR=<scratch copy of supabase/> scripts/e2e/run.sh web suite_c_test.dart`. Expected: every ADD-* case passes. If Docker / the Supabase CLI is not available here, do not improvise: record "Suite C not run locally (no stack); covered by the nightly" in the PR body.

- [ ] **Step 7: Commit**

```bash
git -C <repo> add app/integration_test/support/pages/add_product_page.dart app/integration_test/suite_c_test.dart app/integration_test/support/suite_c/suite_c_shots.dart docs/testing/e2e-suite-c.md
git -C <repo> commit -m "test(e2e): Suite C confirms the allergen summary before sending (#687)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 7 (A6): Specs and the tracker

**Files:** `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-3-contains.md`, `add-product-step-4-may-contain.md`, `_components-glossary.md`, `index.md`.

- [ ] **Step 1: Step 3 spec**
- §5 row "Chip selected": append " Marking an allergen here removes its Step-4 "may contain" mark: an allergen is in one group only (#687)."
- §7 item 6 becomes:
  `6. **Zero allergens — revised (#687).** The user may still continue from Step 3 with zero selections (some products contain none of the listed allergens); Continue stays enabled. Since #646 every allergen that is not marked is stored as `absent` with the submitter's confirmation, so zero selections must never be sent silently: Step 4 no longer sends, and the summary (`add-product-step-4-may-contain.md` §7.10) lists every allergen as "מכיל" / "עלול להכיל" / "לא מופיע בתווית", says plainly when nothing is marked, and sends only after the user confirms they compared the list with the label.`

- [ ] **Step 2: Step 4 spec**
- §1, last paragraph → "Step 4 does not send (#687). Its primary button "המשך" opens the summary (§7.10), where the user checks every allergen against the label and submits with "סיום ושליחה"."
- §2 "Navigation / submit area", §3 "Submit button" row, §4 "Submit button" and "Navigation footer (canonical)": add a leading note "Since #687 this button lives on the summary (§7.10); step 4's primary button is "המשך" with `chevron_right`."
- §5: rows "Submit tapped (valid)" / "Submit tapped (error)" → prefix "On the summary (§7.10):"; row "Zero selected" → "'המשך' remains enabled; the summary states that nothing is marked (§7.10)"; add row `| Continue tapped | User taps "המשך" | Opens the summary (§7.10); nothing is sent |`.
- §6 "On submission": first line "From the summary (§7.10), after the label confirmation: …"; `mayContainAllergenIds` bullet → "never overlaps step 3: marking "contains" removes the "may contain" mark (`AllergenDeclaration`, #687)."
- Append a new section:

```markdown
### 7.10 Summary before sending — resolved (#687)

Since #646 the submit records every allergen that is not marked as `absent`, and the submitter's own confirmation counts as the first of the two a green product needs (community-verification design §4.2: "not mentioned" must never be read as "absent"). So step 4 does not send; "המשך" opens a summary.

- **Chrome:** wizard chrome (DD-5) with the subtitle "סיכום ואישור" instead of "שלב N מתוך 4"; progress stays full ("100% הושלם"). Not a numbered step. E2E id `wizard.step.5`.
- **Heading** "האם הרשימה תואמת לתווית?" (`titleStrong`) and intro "כך יישמר המוצר. השוו כל אלרגן לרשימת הרכיבים ולתיבת האלרגנים שעל האריזה." (`bodyXs`).
- **Nothing marked:** an amber note (`cautionBackground` / `cautionText`, `info` icon): "לא סימנתם אף אלרגן. המוצר יישמר כמוצר שאינו מכיל אף אחד מהאלרגנים ברשימה."
- **Three groups**, every catalog allergen in exactly one, in the step-3/4 category order (`AllergenDeclarationSummary`): "מכיל" (`avoidText` title, glossary Variant B pills), "עלול להכיל" (`cautionText`, Variant D pills), "לא מופיע בתווית" (neutral grey pills, never green) with the line "המוצר יישמר כמוצר שאינו מכיל אותם.". An empty group reads "אין". "מכיל" and "עלול להכיל" have a "שינוי" link back to step 3 / step 4.
- **One group per allergen:** marking "contains" on step 3 removes a "may contain" mark; a "contains" allergen stays locked on step 4.
- **Confirmation:** checkbox "השוויתי את הרשימה לתווית שעל האריזה, והיא נכונה". "סיום ושליחה" (`send`) is disabled until it is ticked. Any step change clears it, so a confirmation always belongs to the list on screen.
- **Footer:** "חזרה" (to step 4) + "סיום ושליחה". The loading state, the submit-error banner and the photo banner (step-2 §7.10) are shown here; system back and the ✕ are ignored while sending (#554).
- **Empty catalog:** the catalog error state, no submit.
- **Art:** no Stitch screen; goldens `add_product__summary*`.
```

- [ ] **Step 3: Glossary `#wizard-chrome`** — in "Footer nav row", replace "On step 4 the label is the step's submit verb." with "Step 4 continues to the summary before sending (step-4 spec §7.10, #687), whose primary button is the submit verb "סיום ושליחה"." In the app-bar bullet, after "or the step's name" add "(the summary: "סיכום ואישור")".

- [ ] **Step 4: `index.md`** (change only these rows)
- Row 8 V-Spec: after `V-Art ✓ 2026-06-15 independently confirmed` add `; 2026-12-27 #687: marking an allergen "contains" clears its step-4 "may contain" mark (one group per allergen); §7.6 revised: zero selections stay valid and are confirmed on the summary`. Row 8 V-Art: before ` | \`0161b2a94e354831baac041620b68d6d\` |` add `; #687 no step-3 visual change`.
- Row 9 V-Spec: after `saves nothing (step-2 §7.10)` add `; 2026-12-27 #687: step 4 no longer sends — "המשך" (\`chevron_right\`) opens the summary (§7.10), which holds the submit, its loading/error/photo banners and the required label confirmation`. Row 9 V-Art: before ` | \`723494ade01f454e96e9ae22524ca7cb\` |` add `; #687 footer CTA "המשך" (the art's send CTA now lives on the summary, which has no Stitch art), \`add_product__step4__*\` regenerated, \`add_product__step4_{submitting,submit_error,photo_error}\` replaced by \`add_product__summary_{submitting,submit_error,photo_error}\``.
- §4 row "add-product step-4 — submit loading + error": in its Code column after `a failed submit's error banner is shown)` add `; #687: these states moved to the summary (step-4 §7.10)`; in its V-Art column replace `(step4_submitting, step4_submit_error)` with `(summary_submitting, summary_submit_error; step4_* until #687)`.
- Insert directly below that row:
  `| add-product — summary before sending | \`add-product-step-4-may-contain.md §7.10\` | ✗ | ◐ | ✓ (#687: every catalog allergen under "מכיל" / "עלול להכיל" / "לא מופיע בתווית", the "nothing marked" note, "שינוי" links to steps 3/4, required label confirmation before "סיום ושליחה"; \`AllergenDeclaration\`, \`AllergenDeclarationSummary\`) | ✓ | — · golden: \`add_product_golden_test.dart\` (\`summary\`, \`summary_empty\`, \`summary_submitting\`, \`summary_submit_error\`, \`summary_photo_error\`) | — |`

- [ ] **Step 5: Path check**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 6: Re-run the Suite C manifest** (it reads `index.md`)

Run: `env -C <repo>/app flutter test test/e2e_fixtures/suite_c_manifest_test.dart`
Expected: PASS.

- [ ] **Step 7: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-3-contains.md docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-4-may-contain.md docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(spec): the add-product summary before sending (#687)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 8: Full verification

- [ ] `env -C <repo>/app flutter pub get` → succeeds.
- [ ] `env -C <repo>/app flutter analyze lib test` → `No issues found!`
- [ ] `env -C <repo>/app flutter analyze integration_test` → `No issues found!`
- [ ] `env -C <repo>/app flutter test --exclude-tags golden` → all pass. Note the count for the PR body.
- [ ] `env -C <repo>/app flutter test test/goldens/add_product_golden_test.dart` → 34 pass.
- [ ] `git -C <repo> status --short` → clean (everything committed). If a step changed files, commit them with the footer.

### Task 9 (A7): Drift check

- [ ] `git -C <repo> fetch origin`
- [ ] `git -C <repo> log origin/master..HEAD --oneline` → only this branch's commits (the plan + Tasks 1–7). A foreign commit → STOP and report `STOPPED foreign commits on branch`.

### Task 10 (A8): Push and open the PR

- [ ] `git -C <repo> push -u origin agent/issue-687-allergen-summary`
- [ ] Write the body to a scratch file, then `gh pr create --base master --repo Maortz/allergy-detector --title "fix(add-product): confirm every allergen on a summary before sending (#687)" --body-file <scratch file>`. Body:
  - `Closes #687`
  - Summary: the declaration model (one group per allergen), the summary stage (three groups, "nothing marked" note, edit links, required label confirmation), step 4 continues instead of sending, spec updates (step-3 §7.6, step-4 §7.10, glossary, index).
  - Results: `flutter analyze` (0 issues), `flutter test --exclude-tags golden` (count), add-product goldens (34 pass), Suite C web run or "not run locally (no stack)".
  - Goldens: regenerated `add_product__step4__{light,dark}__{phone,wide}`; removed `add_product__step4_{submitting,submit_error,photo_error}__{light,dark}__phone`; added `add_product__summary__{light,dark}__{phone,wide}`, `add_product__summary_empty__{light,dark}__phone`, `add_product__summary_{submitting,submit_error,photo_error}__{light,dark}__phone`. Before/after: GitHub's image diff on the Files tab.
  - Risk note: PR #737 edits the same area of `add_product_screen.dart` (`_nextStep`, `_submit`); whoever merges second keeps both guards.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
  - No absolute local paths in the body.

### Task 11 (A9): Hand back the issue

- [ ] `gh issue comment 687 --repo Maortz/allergy-detector --body "Implemented in #<PR number>: a summary after step 4 lists every allergen as contains / may contain / not on the label and sends only after the label confirmation."`
- [ ] `gh issue edit 687 --repo Maortz/allergy-detector --remove-label agent-in-progress`
