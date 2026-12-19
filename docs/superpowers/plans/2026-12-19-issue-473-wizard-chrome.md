# Issue #473 — Add Product wizard chrome (DD-5) Implementation Plan

**Goal:** The wizard's chrome matches `_components-glossary.md#wizard-chrome` / DD-5 on all four steps: app-bar title "הוספת מוצר חדש" in `AppTypography.titleSm` / `onSurface` with the step subtitle below it, right-aligned (DD-15); an RTL-trailing ✕ that exits; the step-1 brand dropdown on the bundled Inter font; a one-line "סיום ושליחה" step-4 submit in Inter SemiBold 14 pt; and step 3/4 allergen grids that keep their tile size on wide layouts.

**Architecture:** All edits in `app/lib/screens/add_product_screen.dart` plus one pure helper in `app/lib/utils/grid_layout.dart`:
- `AppBar`: `automaticallyImplyLeading: false`, `centerTitle: false`, a two-line `Column` title (title + "שלב N מתוך 4"), and an `actions` ✕ (`Icons.close`, tooltip `AddProductWizardState.wizardCloseTooltip`) wired to the existing `_maybeExitWizard` (D-1 confirm when dirty).
- "שלב N מתוך 4" moves out of `_WizardProgress` into the subtitle (the issue: "the step text sits in the progress row instead"); the progress row keeps the percent label, so the copy appears once.
- Stepping back stays as built in #328 for system back (`PopScope` → `_onBackPressed`) and the footer "חזרה" (steps 2-4); only the leading app-bar arrow goes, replaced by the glossary's ✕.
- Step-1 brand `DropdownButtonFormField`: `style: AppTypography.bodyMd` in `onSurface` (the Material default family renders with wide word gaps on the host).
- Step-4 submit: `textStyle: AppTypography.labelBold`; label wrapped in `FittedBox(scaleDown)` + `maxLines: 1` so it shrinks rather than wraps.
- Step 3/4 grids: `LayoutBuilder` + `wizardAllergenGridColumns(width)` = `(width / 240).floor().clamp(2, 6)` → 2 columns on phones, 4 at 1024 dp.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`, host goldens.

**Spec:** `_components-glossary.md#wizard-chrome`, `_design-decisions.md` DD-5 / DD-15, `add-product-step-1-barcode.md` §7 (S1-1, S1-10), `add-product-step-4-may-contain.md` §2/§4. Issue: https://github.com/Maortz/allergy-detector/issues/473

## Global Constraints

- Hebrew copy unchanged. Theme tokens only. No change to the theme-wide `centerTitle` (#477 owns it).
- Do not run `dart format` on whole files (the repo is not formatted with the current formatter).
- Regenerate only `add_product__*` and `dialog_wizard_exit__*` goldens (the D-1 golden opens over the wizard and now taps ✕). Every other golden must still pass unchanged.

## Conflict risks (open PRs, checked 2026-12-19)

- #552 (issue #550) adds a `profile` param to `AddProductWizard` and edits `_submit` and `add_product_submit_test.dart`; this plan edits the app bar, progress row, step 3/4 grids and the step-4 footer of the same file. Different hunks; if a rebase conflicts in the constructor or class header, keep both sides.
- #551 / #552 edit other `index.md` rows.

## Tasks

### Task 1 — Tests first
- [ ] New `app/test/widgets/screens/add_product_wizard_chrome_test.dart`: title style + right alignment; subtitle under title and follows the step; no `BackButton`, ✕ on the left; ✕ on a dirty later step confirms then exits; brand dropdown text style; step-4 label style and one line; grid columns at 390 dp (2) and 1024 dp (4) on steps 3 and 4.
- [ ] `app/test/grid_layout_test.dart`: `wizardAllergenGridColumns` cases.
- [ ] `app/test/add_product_test.dart`: back-arrow tests become system-back (step back, #328) and ✕ (exit, AC#3, #483) tests.
- [ ] Run them — the new ones fail.

### Task 2 — Implement (as in Architecture). Re-run Task 1 tests — green.

### Task 3 — Goldens
- [ ] `env -C <repo>/app flutter test --tags golden` lists only `add_product` and `dialog_wizard_exit` failures.
- [ ] `dialogs_golden_test.dart`: open D-1 by tapping `Icons.close` instead of `BackButton`.
- [ ] `env -C <repo>/app flutter test --update-goldens test/goldens/add_product_golden_test.dart test/goldens/dialogs_golden_test.dart`; drop the `// divergence: #473` comments; full `--tags golden` run green.

### Task 4 — Verify
- [ ] `flutter pub get`; `flutter analyze lib test` (0 issues); `flutter test --exclude-tags golden` (all green).

### Task 5 — Docs (A6)
- [ ] `index.md`: add-product steps 1-4 rows and the step-4 submit-states row only — mark divergence #473 resolved. `docs/testing/goldens.md`: drop #473 from the font-artefact note.

### Task 6 — Drift check (A7), commit + PR (A8), close-out (A9)
- [ ] `git -C <repo> fetch origin`; `git -C <repo> log origin/master..HEAD --oneline`.
- [ ] Push `agent/issue-473-wizard-chrome`, PR with `Closes #473`, summary, golden list, results. Comment on #473; remove `agent-in-progress`.
