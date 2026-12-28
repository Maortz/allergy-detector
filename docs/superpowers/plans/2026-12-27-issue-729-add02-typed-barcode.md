# ADD-02 types a valid product barcode (#729) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the nightly E2E case `ADD-02 step 1 blocks Continue until name and brand are valid; barcode takes digits only` (`app/integration_test/suite_c_test.dart`) green on web and Android again, and make the same drift fail on the host next time.

**Architecture:** Test-only fix. The app is correct; the E2E case types a stale input. The typed input moves into `SuiteCData` next to the barcode it must reduce to, a host-side manifest test pins "typed input minus non-digits == `add02Barcode`", and the case also asserts that step 1 shows no barcode error, so a future rule change fails with a clear message instead of a string diff.

**Tech Stack:** Flutter / Dart, `flutter_test`, `integration_test`, the Suite C harness (`app/integration_test/support/`), `scripts/e2e/run.sh`.

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` §7 item 11 ("Barcode validation — resolved (#679)") and `docs/testing/e2e-suite-c.md` (ADD-02 row).

## Root cause

- The field is `TextField(inputFormatters: [FilteringTextInputFormatter.digitsOnly])` (`app/lib/screens/add_product_screen.dart`), so it keeps only the digits of what is typed.
- ADD-02 types `'29a904b28-7c00002'`. Its digits are `2990428700002`, the old Suite C barcode.
- 29c8af2 (#679, PR #694) moved every E2E fixture barcode under the GS1 example prefix `9520428` (plan `docs/superpowers/plans/2026-12-25-issue-679-barcode-validation.md`, Task 7), so `SuiteCData.add02Barcode` became `'9520428700029'`. That commit did not touch `suite_c_test.dart`, and the typed literal kept the old digits. Hence `Expected: '9520428700029' Actual: '2990428700002'` at `suite_c_test.dart:178` on both platforms.
- Only changing the expectation would be wrong: `2990428700002` is an in-store code (13 digits starting with 2), so since #679 step 1 shows the in-store error once the field loses focus and keeps Continue disabled (spec §7 item 11). The case's last assertion, `expect(w.isEnabled(AppKeys.wizardContinue), isTrue)`, would then fail. The input must be a valid product barcode with non-digits mixed in.
- `git grep -n -e 2990428 -- app scripts docs/testing supabase` shows no other stale literal (the remaining hit, `app/test/unit/utils/gtin_test.dart`, is a deliberate invalid-check-digit case).

## Global Constraints

- RTL only, hard-coded Hebrew copy; no LTR variants in any test.
- No app code changes (`app/lib/` untouched). No golden changes. No schema or seed changes.
- Error copy comes from `BarcodeProblem.message` (`app/lib/utils/gtin.dart`), never re-typed Hebrew.
- One shell command per tool call; no `&&` chaining. `flutter`/`dart` run from `<repo>/app` (use `env -C <repo>/app ...`); `scripts/e2e/run.sh` runs from `<repo>`.
- Every path in committed or published text is written as `<repo>/...` or repo-relative; never an absolute local path.

## Review Focus

1. Someone changes a Suite C barcode again without the typed input: the host manifest test (Task 1) must fail on `flutter test`, not only at the nightly.
2. The typed input is digits only (no non-digit left to filter): the case would no longer test the formatter. Task 1 asserts the input contains a non-digit.
3. The typed input reduces to a valid code but an in-store or invalid one is shown anyway (a rule change in `Gtin`, e.g. open PR #731's 8-digit in-store codes): Task 2's `barcodeErrorShown` assertion names the cause directly.
4. Focus: the barcode error appears only after the barcode field loses focus. `enterName` focuses the name field (`tester.enterText` → `showKeyboard`), so the "no barcode error" assertion must come after `enterName`, never right after `enterBarcode`.
5. A duplicate-lookup redirect: `add02Barcode` sits under the Suite C prefix that `SuiteCDb.restore` deletes before every case, so the step-1 duplicate lookup finds nothing. The E2E run (Task 3) is what proves this; no host test can.

---

## File Structure

- Modify: `app/integration_test/support/suite_c/suite_c_data.dart` — add `SuiteCData.add02TypedBarcode` right after `add02Barcode` (owns all Suite C test data).
- Modify: `app/test/e2e_fixtures/suite_c_manifest_test.dart` — host test pinning the typed input to `add02Barcode`.
- Modify: `app/integration_test/support/pages/add_product_page.dart` — `barcodeErrorShown` getter (page object owns finders).
- Modify: `app/integration_test/suite_c_test.dart` — ADD-02 types `SuiteCData.add02TypedBarcode` and asserts no barcode error.
- No change: `scripts/seed-e2e.dart`, `app/lib/**`, `docs/testing/e2e-suite-c.md` (the ADD-02 row, "barcode takes digits only", stays true), goldens, a11y lists.

---

### Task 1: The ADD-02 typed input lives in SuiteCData, pinned to add02Barcode

**Files:**
- Modify: `app/integration_test/support/suite_c/suite_c_data.dart` (insert after line 14, `add02Barcode`)
- Test: `app/test/e2e_fixtures/suite_c_manifest_test.dart` (group `'Suite C data'`, new test right after the `'barcodes are 13 digits inside the reserved prefix, unique, and never a fixture'` test, which ends at line 56)

**Interfaces:**
- Produces: `SuiteCData.add02TypedBarcode` — `static const String`, value `'95a204b28-7c00029'` (digits: `9520428700029`).

- [ ] **Step 1: Write the failing test** in `suite_c_manifest_test.dart`, group `'Suite C data'`, after line 56:

```dart
    test('ADD-02 types add02Barcode with non-digits mixed in (#729)', () {
      const typed = SuiteCData.add02TypedBarcode;
      expect(RegExp(r'\D').hasMatch(typed), isTrue,
          reason: 'ADD-02 checks that the barcode field drops non-digits');
      expect(typed.replaceAll(RegExp(r'\D'), ''), SuiteCData.add02Barcode);
    });
```

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/e2e_fixtures/suite_c_manifest_test.dart`
Expected: FAIL to compile, `Member not found: 'add02TypedBarcode'`.

- [ ] **Step 3: Add the constant** in `suite_c_data.dart`, directly after `static const String add02Barcode = '9520428700029';`:

```dart
  /// What ADD-02 types into the step-1 barcode field: [add02Barcode] with
  /// letters and a dash mixed in. The field keeps digits only, so it must
  /// show exactly [add02Barcode]. The manifest test pins this, so changing
  /// [add02Barcode] without this fails on the host (#729).
  static const String add02TypedBarcode = '95a204b28-7c00029';
```

Do not add it to `barcodes` (it is not a stored barcode) and do not touch the lines from `add03Barcode` down (open PR #697 inserts `add06Barcode` after `myr01Barcode`).

- [ ] **Step 4: Run it to verify it passes**

Run: `env -C <repo>/app flutter test test/e2e_fixtures/suite_c_manifest_test.dart`
Expected: PASS (all tests in the file).

- [ ] **Step 5: Commit**

Run: `git -C <repo> add app/integration_test/support/suite_c/suite_c_data.dart app/test/e2e_fixtures/suite_c_manifest_test.dart`
Then: `git -C <repo> commit -m "test(e2e): pin the ADD-02 typed barcode to add02Barcode (#729)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: ADD-02 types the valid barcode and sees no barcode error

**Files:**
- Modify: `app/integration_test/support/pages/add_product_page.dart` (import block; new getter after `nameText`, line 99)
- Modify: `app/integration_test/suite_c_test.dart:177-179` (ADD-02 case)

**Interfaces:**
- Consumes: `SuiteCData.add02TypedBarcode` (Task 1); `BarcodeProblem` (`package:app/utils/gtin.dart`, enum with `values` and `String message`).
- Produces: `AddProductPage.barcodeErrorShown` — `bool get`, true when any `BarcodeProblem.values` message is on screen.

- [ ] **Step 1: Add the page-object getter.** In `add_product_page.dart` add `import 'package:app/utils/gtin.dart';` between `import 'package:app/services/duplicate_barcode_checker.dart';` and `import 'package:app/widgets/allergen_card.dart';`, then after `String get nameText => ...;`:

```dart
  /// Whether step 1 shows a barcode error (#679): the invalid or the
  /// in-store copy. It shows for typed input only once the field loses
  /// focus, so check it after focusing another field.
  bool get barcodeErrorShown => BarcodeProblem.values
      .any((p) => find.text(p.message).evaluate().isNotEmpty);
```

- [ ] **Step 2: Update the ADD-02 case.** In `suite_c_test.dart` replace

```dart
      await w.enterBarcode('29a904b28-7c00002');
      expect(w.barcodeText, SuiteCData.add02Barcode);
      await w.enterName(SuiteCData.productName('ADD-02'));
```

with

```dart
      await w.enterBarcode(SuiteCData.add02TypedBarcode);
      expect(w.barcodeText, SuiteCData.add02Barcode);
      await w.enterName(SuiteCData.productName('ADD-02'));
      expect(w.barcodeErrorShown, isFalse,
          reason: 'a valid product barcode never blocks step 1 (#679)');
```

Leave the rest of the case and the test name unchanged. Do not touch the import block or anything below ADD-05 (open PR #697 edits both).

- [ ] **Step 3: Analyze the E2E code**

Run: `env -C <repo>/app flutter analyze integration_test`
Expected: `No issues found!`

- [ ] **Step 4: Run the affected suite on web against a scratch stack** (never the shared stack on 54321). `<scratch>` is a fresh directory in the session scratchpad. One command per call, from `<repo>`:
  1. `mkdir -p <scratch>/e2e-stack`
  2. `cp -r <repo>/supabase <scratch>/e2e-stack/supabase`
  3. `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-scratch"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 55\2/' <scratch>/e2e-stack/supabase/config.toml`
  4. `env -C <repo> SUPABASE_WORKDIR=<scratch>/e2e-stack E2E_ENV_FILE=<scratch>/e2e-stack/e2e.env.json scripts/e2e/run.sh web integration_test/suite_c_test.dart` (timeout 600000 ms; run in background if it needs longer)

Expected: every Suite C test passes, including `ADD-02 step 1 blocks Continue until name and brand are valid; barcode takes digits only`. Record the pass line and the artifacts directory (`build/e2e/<timestamp>/web/`, repo-relative) for the PR. If an unrelated Suite C case fails, check whether it also fails on master before this branch (it then belongs to another nightly issue; name it in the PR body, do not fix it here).

- [ ] **Step 5: Android, only if an emulator or device is available.** Run `adb devices`. If it lists a device, run `env -C <repo> SUPABASE_WORKDIR=<scratch>/e2e-stack E2E_ENV_FILE=<scratch>/e2e-stack/e2e.env.json scripts/e2e/run.sh android integration_test/suite_c_test.dart` and expect the same. If none, skip and say "Android E2E not run: no emulator available" in the PR body.

- [ ] **Step 6: Stop only the scratch stack** (the runner stops what it started unless `--keep`; if `supabase status --workdir <scratch>/e2e-stack` still reports it running, run `supabase stop --workdir <scratch>/e2e-stack`). Never stop the stack on 54321.

- [ ] **Step 7: Commit**

Run: `git -C <repo> add app/integration_test/support/pages/add_product_page.dart app/integration_test/suite_c_test.dart`
Then: `git -C <repo> commit -m "test(e2e): ADD-02 types a valid product barcode after #679 (#729)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Full verification, tracker, drift check, PR, issue (A6–A9)

**Files:** none changed unless a check fails.

- [ ] **Step 1:** `env -C <repo>/app flutter pub get` → exit 0.
- [ ] **Step 2:** `env -C <repo>/app flutter analyze lib test integration_test` → `No issues found!`. Fix any finding in the files this plan touched, re-run, and commit the fix (`test(e2e): <what> (#729)` with the same Co-Authored-By footer).
- [ ] **Step 3:** `env -C <repo>/app flutter test` → all tests pass; record the count for the PR. Goldens must not change; if one fails, do not regenerate it (this plan touches no screen) — check whether it also fails on master.
- [ ] **Step 4 (A6):** Screen index `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: **no change** (no screen behaviour, spec or golden changes). State "Screen index: none" in the PR body.
- [ ] **Step 5:** `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` → prints nothing.
- [ ] **Step 6 (A7):** `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. The list must be exactly the plan commit plus Task 1 and Task 2 (and any Step 2 fix). A foreign commit → `gh issue edit 729 --repo Maortz/allergy-detector --remove-label agent-in-progress` and return `STOPPED foreign commits on branch`. If master moved, `git -C <repo> rebase origin/master`, resolve per Risks, re-run Steps 2–3.
- [ ] **Step 7 (A8):** `git -C <repo> push -u origin agent/issue-729-add02-typed-barcode`. Write `<scratch>/pr.md` holding: `Closes #729`; **Root cause** (the four bullets of this plan's Root cause section, short); **Change** (typed input moved to `SuiteCData.add02TypedBarcode = '95a204b28-7c00029'`, host manifest test pins its digits to `add02Barcode`, ADD-02 asserts no barcode error via `AddProductPage.barcodeErrorShown`; no app, schema, seed or golden change); **Results** (`flutter analyze lib test integration_test`, `flutter test` count, web Suite C E2E result, Android result or "not run: no emulator available"); "Screen index: none"; **Overlap** (PR #697 edits the same three Suite C files in other hunks; PR #731 may change `Gtin.isInStore`, which does not affect `9520428700029`). End the body with the line `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. No absolute local paths. Then `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-729-add02-typed-barcode --title "test(e2e): ADD-02 types a valid product barcode after #679 (#729)" --body-file <scratch>/pr.md`.
- [ ] **Step 8 (A9):** `gh issue comment 729 --repo Maortz/allergy-detector --body "PR opened: <PR url>. Root cause: #694 moved the Suite C barcodes to 9520428…, but ADD-02 still typed the old in-store digits (2990428700002)."`, then `gh issue edit 729 --repo Maortz/allergy-detector --remove-label agent-in-progress`, then `git -C <repo> checkout master`.

---

## Risks

- **Open PR #697 (product photos)** edits `suite_c_data.dart` (adds `add06Barcode` after `myr01Barcode` and to `barcodes`), `suite_c_manifest_test.dart` (shots group, `'every Suite C case has at least one shot'`), `suite_c_test.dart` (header comment, imports, `_peanut`/`_milk` area, new ADD-06 case after line 284) and `add_product_page.dart` (around line 162). This plan's hunks are elsewhere (after line 14; after line 56; lines 177–179; import between `services/` and `widgets/`, getter after line 99), so git merges them without conflict. If a rebase still conflicts in `suite_c_data.dart`, keep both: `add02TypedBarcode` after `add02Barcode`, `add06Barcode` after `myr01Barcode` and in `barcodes`.
- **Open PR #731** edits `app/lib/utils/gtin.dart` (`isInStore`, 8-digit RCN codes). Not touched here; `9520428700029` is 13 digits starting with 9, so it stays valid and not in-store under either rule.
- **Open PR #726** edits Suite B and search/barcode handling; no file overlap.
- PRs #728, #727, #722, #719 touch `index.md` or other files this plan does not change; no overlap.
