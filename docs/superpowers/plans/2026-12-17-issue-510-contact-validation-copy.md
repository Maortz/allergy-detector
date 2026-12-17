# Contact form §5.3 validation copy (issue #510) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the contact form's empty-form inline errors use the `contact-us.md` §5.3 copy, and un-skip E2E case CNT-02 (copy).

**Architecture:** The four validator closures move out of `ContactScreen` into a small pure class `ContactFormValidators` (`app/lib/utils/contact_form_validators.dart`, the same "kept out of widgets for testability" pattern as `app/lib/utils/validators.dart`). It holds the §5.3 strings as constants. The screen passes the static methods as `validator:` tear-offs. Validation *behaviour* does not change: only the copy does, plus the e-mail field now shows the one §5.3 string for both an empty and a malformed address.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`, golden harness (`app/test/goldens/support/`), `integration_test` (analyze only).

**Spec:** `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/contact-us.md` §5.3. Issue: https://github.com/Maortz/allergy-detector/issues/510

**Branch:** `agent/issue-510-contact-validation-copy` is **already created** from up-to-date `master`, and this plan is its first commit. Execution starts at Task 1. Do not create another branch.

## Global Constraints

- Copy (verbatim from §5.3, exact characters, ASCII `"` in `דוא"ל`):
  - name: `נא למלא שם מלא`
  - e-mail: `נא להזין כתובת דוא"ל תקינה`
  - subject: `נא לבחור נושא`
  - message: `נא לכתוב הודעה`
- §5.3: "If a required field is empty **or** email is malformed" → the e-mail field shows the same string for both cases. The old empty-email string `נא להזין דוא"ל` must disappear from `lib/`.
- Hebrew/RTL-only app. Never add LTR test variants.
- No hard-coded colours/sizes added (this change adds none).
- Shell rule: ONE command per Bash call. No `&&`, `;`, `|`. Use `git -C <repo>` and `env -C <repo>/app ...` instead of `cd`.
- Flutter binary: `$HOME/development/flutter/bin/flutter` (must report 3.47.7). Every `flutter` command runs with `env -C <repo>/app`.
- Do NOT run `scripts/e2e/run.sh`, `just e2e-*`, or `supabase db reset` (a shared local stack may be running). Integration suites get `flutter analyze integration_test` only; the PR says they were not run locally.
- Never write a bare `@name` in GitHub text. Never merge, approve, force-push or push to `master`. Leave the untracked `.claude/jobs/` alone (never `git add -A` / `git add .`).
- Write `<repo>` for the repo root in every file you commit. No absolute local paths in committed files.

## Review Focus

1. **Empty e-mail.** It must show exactly one error, the §5.3 string, not the old `נא להזין דוא"ל`. Pinned by `email returns the §5.3 copy for null and empty` (Task 1) and by the empty-form widget test (Task 2).
2. **Whitespace-only e-mail (`'   '`).** It must still be rejected with the §5.3 string. `Validators.isValidEmail` trims, so the result is the same as for an empty address. Pinned by `email rejects a whitespace-only address` (Task 1).
3. **Valid address with surrounding spaces (`' a@b.co '`).** It must still pass, as it does today (`_onSubmit` trims it before use). Pinned by `email accepts a valid address, also with surrounding spaces` (Task 1).
4. **No subject chosen.** `DropdownButtonFormField` passes `null`, so every validator must accept `String?` and return its error for `null`. Pinned by the `null` assertions in Task 1.
5. **Dark theme.** The longer copy must render without overflow in both themes. Pinned by regenerating `contact__validation_error__{light,dark}__phone.png` (Task 3). The golden harness fails on render overflow exceptions.

---

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `app/lib/utils/contact_form_validators.dart` | Create | §5.3 copy constants + the four field validators (pure Dart) |
| `app/test/unit/utils/contact_form_validators_test.dart` | Create | Unit tests for the above |
| `app/lib/screens/contact_screen.dart` | Modify (validators at ~135-140, ~166-174, ~215-220, ~246-251; import at line 6) | Use the tear-offs; drop the now-unused `validators.dart` import |
| `app/test/widgets/screens/contact_screen_test.dart` | Modify (test at lines 52-64) | Empty-form test asserts all four §5.3 strings |
| `app/test/goldens/contact_golden_test.dart` | Modify (line 33) | Finder uses the new name error |
| `app/test/goldens/images/contact__validation_error__light__phone.png`, `..._dark__phone.png` | Regenerate | New copy in the baseline |
| `app/integration_test/suite_d_test.dart` | Modify (lines 544-546) | Un-skip CNT-02 (copy) |
| `docs/testing/e2e-suite-d.md` | Modify (line 56) | CNT-02 (copy) status `run` |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Modify (row 17, line 41, V-Spec cell) | Record the §5.3 copy alignment |

`app/integration_test/support/pages/contact_page.dart` already holds the spec strings in `ContactPage.specErrors`. **Do not change it.** The E2E page object deliberately asserts spec literals, not app constants.

**Conflict risk (shared hotspots, checked 2026-12-17):**
- Open PR #535 (issue #495) edits `app/integration_test/suite_d_test.dart` at about lines 226-234 and 333-340 (HIS-01 (status), FDB) and `docs/testing/e2e-suite-d.md` at lines 45 and 68. It also edits `docs/testing/e2e-suites.md`, which this plan does not touch. Our hunks are lines 544-546 and line 56, so they are separate hunks and the conflict risk is low. Whichever PR merges second may need a trivial rebase.
- Open PR #534 (issue #469) edits `index.md` rows 1-2 (about lines 25-26). We edit row 17 (line 41), a separate hunk, so the risk is low. PR #534 does not touch the contact goldens.
- PR #396 touches no file in this plan.

---

### Task 1: `ContactFormValidators` with the §5.3 copy

**Files:**
- Create: `app/lib/utils/contact_form_validators.dart`
- Test: `app/test/unit/utils/contact_form_validators_test.dart`

**Interfaces:**
- Consumes: `Validators.isValidEmail(String value) -> bool` from `app/lib/utils/validators.dart` (it trims internally).
- Produces (used by Task 2):
  - `class ContactFormValidators` (private ctor `ContactFormValidators._()`)
  - `static const String nameRequired`, `emailInvalid`, `subjectRequired`, `messageRequired`
  - `static String? name(String? value)`, `static String? email(String? value)`, `static String? subject(String? value)`, `static String? message(String? value)`. Each has the `FormFieldValidator<String>` shape.

- [ ] **Step 1: Write the failing test** at `<repo>/app/test/unit/utils/contact_form_validators_test.dart`

```dart
import 'package:app/utils/contact_form_validators.dart';
import 'package:flutter_test/flutter_test.dart';

/// `contact-us.md` §5.3 inline validation copy (issue #510).
void main() {
  group('ContactFormValidators copy (§5.3)', () {
    test('constants are the spec strings', () {
      expect(ContactFormValidators.nameRequired, 'נא למלא שם מלא');
      expect(ContactFormValidators.emailInvalid, 'נא להזין כתובת דוא"ל תקינה');
      expect(ContactFormValidators.subjectRequired, 'נא לבחור נושא');
      expect(ContactFormValidators.messageRequired, 'נא לכתוב הודעה');
    });
  });

  group('ContactFormValidators.name', () {
    test('returns the §5.3 copy for null and empty', () {
      expect(ContactFormValidators.name(null), 'נא למלא שם מלא');
      expect(ContactFormValidators.name(''), 'נא למלא שם מלא');
    });

    test('accepts a non-empty name', () {
      expect(ContactFormValidators.name('ישראל ישראלי'), isNull);
    });
  });

  group('ContactFormValidators.email', () {
    test('returns the §5.3 copy for null and empty', () {
      expect(ContactFormValidators.email(null), 'נא להזין כתובת דוא"ל תקינה');
      expect(ContactFormValidators.email(''), 'נא להזין כתובת דוא"ל תקינה');
    });

    test('rejects a whitespace-only address', () {
      expect(ContactFormValidators.email('   '), 'נא להזין כתובת דוא"ל תקינה');
    });

    test('rejects a malformed address with the same copy', () {
      expect(ContactFormValidators.email('foo@'), 'נא להזין כתובת דוא"ל תקינה');
    });

    test('accepts a valid address, also with surrounding spaces', () {
      expect(ContactFormValidators.email('israel@example.com'), isNull);
      expect(ContactFormValidators.email(' israel@example.com '), isNull);
    });
  });

  group('ContactFormValidators.subject', () {
    test('returns the §5.3 copy when nothing is chosen', () {
      expect(ContactFormValidators.subject(null), 'נא לבחור נושא');
      expect(ContactFormValidators.subject(''), 'נא לבחור נושא');
    });

    test('accepts a chosen subject', () {
      expect(ContactFormValidators.subject('תמיכה טכנית'), isNull);
    });
  });

  group('ContactFormValidators.message', () {
    test('returns the §5.3 copy for null and empty', () {
      expect(ContactFormValidators.message(null), 'נא לכתוב הודעה');
      expect(ContactFormValidators.message(''), 'נא לכתוב הודעה');
    });

    test('accepts a non-empty message', () {
      expect(ContactFormValidators.message('שלום, יש לי שאלה'), isNull);
    });
  });
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/utils/contact_form_validators_test.dart`
Expected: FAIL to compile. The error says `contact_form_validators.dart` / `ContactFormValidators` is not found.

- [ ] **Step 3: Implement `ContactFormValidators` in `<repo>/app/lib/utils/contact_form_validators.dart`**

Add a doc comment: "Inline validation for the contact form (`contact-us.md` §5.3), kept out of `ContactScreen` for testability." Use a private constructor `ContactFormValidators._();`. The constants must be exactly:

```dart
  static const String nameRequired = 'נא למלא שם מלא';
  static const String emailInvalid = 'נא להזין כתובת דוא"ל תקינה';
  static const String subjectRequired = 'נא לבחור נושא';
  static const String messageRequired = 'נא לכתוב הודעה';
```

Rules. These keep today's behaviour; only the strings change.
- `name`, `subject`, `message`: return the constant when `value == null || value.isEmpty`, else `null`. Do **not** add trimming: whitespace-only acceptance is existing behaviour and out of scope.
- `email`: return `emailInvalid` when `value == null || !Validators.isValidEmail(value)`, else `null`. One string covers empty and malformed (§5.3). Import `'validators.dart'`.

- [ ] **Step 4: Run the test to verify it passes**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/utils/contact_form_validators_test.dart`
Expected: `All tests passed!` (11 tests).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/utils/contact_form_validators.dart app/test/unit/utils/contact_form_validators_test.dart
```
```bash
git -C <repo> commit -m "feat(contact): ContactFormValidators with contact-us §5.3 copy (#510)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 2: `ContactScreen` uses the §5.3 validators

**Files:**
- Modify: `app/lib/screens/contact_screen.dart` (line 6 import; validator closures at ~135-140, ~166-174, ~215-220, ~246-251)
- Test: `app/test/widgets/screens/contact_screen_test.dart` (lines 52-64)

**Interfaces:**
- Consumes: `ContactFormValidators.name/email/subject/message` and the four constants (Task 1).
- Produces: nothing new for later tasks. The screen now renders the §5.3 strings, which Task 3's golden and Task 4's E2E case rely on.

- [ ] **Step 1: Update the failing widget test**

In `<repo>/app/test/widgets/screens/contact_screen_test.dart`, replace the body of `testWidgets('shows validation errors and stays on the form when empty', ...)` (lines 52-64) with the version below. Rename the test so it names the spec section. Keep the spec strings as literals, not the app constants, so a constant typo cannot pass silently.

```dart
    testWidgets(
        'shows the contact-us.md §5.3 errors and stays on the form when empty',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      await tester.ensureVisible(find.text('שלח הודעה'));
      await tester.tap(find.text('שלח הודעה'));
      await tester.pump();

      expect(find.text('נא למלא שם מלא'), findsOneWidget);
      // §5.3: an empty address gets the same copy as a malformed one.
      expect(find.text('נא להזין כתובת דוא"ל תקינה'), findsOneWidget);
      expect(find.text('נא לבחור נושא'), findsOneWidget);
      expect(find.text('נא לכתוב הודעה'), findsOneWidget);
      // The pre-#510 copy is gone.
      expect(find.text('נא להזין שם'), findsNothing);
      expect(find.text('נא להזין דוא"ל'), findsNothing);
      expect(find.text('נא להזין הודעה'), findsNothing);
      // Did NOT transition to the success view.
      expect(find.text('ההודעה נשלחה בהצלחה!'), findsNothing);
      expect(find.byType(TextFormField), findsNWidgets(3));
    });
```

The other tests in the file (`requires a subject…` asserting `נא לבחור נושא`, and `shows format error for invalid email…` asserting `נא להזין כתובת דוא"ל תקינה`) stay unchanged. They must still pass. Do NOT use `pumpAndSettle` in new code.

- [ ] **Step 2: Run the test to verify it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/contact_screen_test.dart`
Expected: FAIL in `shows the contact-us.md §5.3 errors…` with `Found 0 widgets with text "נא למלא שם מלא"`. All other tests pass.

- [ ] **Step 3: Wire the validators into `<repo>/app/lib/screens/contact_screen.dart`**

- Replace the import `import '../utils/validators.dart';` (line 6) with `import '../utils/contact_form_validators.dart';`. `Validators` is no longer used in this file, and keeping the old import would fail analyze with `unused_import`.
- Replace each inline `validator: (value) { ... },` closure with a tear-off:
  - name `TextFormField`: `validator: ContactFormValidators.name,`
  - e-mail `TextFormField`: `validator: ContactFormValidators.email,`
  - subject `DropdownButtonFormField<String>`: `validator: ContactFormValidators.subject,`
  - message `TextFormField`: `validator: ContactFormValidators.message,`
- Change nothing else: no layout, no `_onSubmit` change.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/contact_screen_test.dart`
Expected: `All tests passed!`

Run: `git -C <repo> grep -n -e "נא להזין שם'" -e "נא להזין דוא\"ל'" -e "נא להזין הודעה'" -- app/lib app/test/widgets`
Expected: only the three `findsNothing` lines in `contact_screen_test.dart`. Nothing in `app/lib`.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/screens/contact_screen.dart app/test/widgets/screens/contact_screen_test.dart
```
```bash
git -C <repo> commit -m "fix(contact): inline validation copy matches contact-us §5.3 (#510)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Regenerate the contact `validation_error` goldens

**Files:**
- Modify: `app/test/goldens/contact_golden_test.dart:33`
- Regenerate: `app/test/goldens/images/contact__validation_error__light__phone.png`, `app/test/goldens/images/contact__validation_error__dark__phone.png`

**Interfaces:**
- Consumes: the new name copy `נא למלא שם מלא` rendered by Task 2.
- Produces: updated baselines. The other six contact PNGs (`form` ×4, `success` ×2) must NOT change.

- [ ] **Step 1: Confirm the toolchain**

Run: `$HOME/development/flutter/bin/flutter --version`
Expected: `Flutter 3.47.7`. Goldens may only be regenerated on Linux with 3.47.7 (`<repo>/docs/testing/goldens.md`). If the version differs, STOP and report `FAILED wrong Flutter version for goldens`.

- [ ] **Step 2: Update the finder**

In `<repo>/app/test/goldens/contact_golden_test.dart` line 33, change `find.text('נא להזין שם')` to `find.text('נא למלא שם מלא')`. Nothing else changes in this file.

- [ ] **Step 3: Run the contact goldens to verify the expected diff**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/contact_golden_test.dart`
Expected: FAIL in exactly the two `validation_error` cases (light/phone, dark/phone). All `form` and `success` cases pass. Any other failure means an unexplained diff: STOP and investigate per `docs/testing/goldens.md`. Never update to make it go away. Open `<repo>/app/test/goldens/failures/*validation_error*_testImage.png` with the Read tool. It must show the four new error strings under their fields, with no overflow stripes and the text not clipped.

- [ ] **Step 4: Regenerate the baselines**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden --update-goldens test/goldens/contact_golden_test.dart`
Expected: `All tests passed!`

- [ ] **Step 5: Remove the git-ignored failure images**

Run: `rm -r <repo>/app/test/goldens/failures`
Expected: no output. If the directory does not exist, that is fine.

- [ ] **Step 6: Verify only the intended PNGs changed, then re-run**

Run: `git -C <repo> status --short`
Expected: exactly `M app/test/goldens/contact_golden_test.dart`, `M app/test/goldens/images/contact__validation_error__dark__phone.png`, `M app/test/goldens/images/contact__validation_error__light__phone.png`, plus `?? .claude/jobs/`.

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/contact_golden_test.dart`
Expected: `All tests passed!`

- [ ] **Step 7: Commit**

```bash
git -C <repo> add app/test/goldens/contact_golden_test.dart app/test/goldens/images/contact__validation_error__dark__phone.png app/test/goldens/images/contact__validation_error__light__phone.png
```
```bash
git -C <repo> commit -m "test(goldens): contact validation_error baselines with §5.3 copy (#510)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Un-skip CNT-02 (copy) and update the docs

**Files:**
- Modify: `app/integration_test/suite_d_test.dart:544-546`
- Modify: `docs/testing/e2e-suite-d.md:56`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md:41` (row 17, V-Spec cell)

**Interfaces:**
- Consumes: `ContactPage.specErrors` (unchanged, already the §5.3 strings) and the screen copy from Task 2.
- Produces: none.

- [ ] **Step 1: Un-skip the case**

In `<repo>/app/integration_test/suite_d_test.dart`, replace

```dart
    // Skipped: spec divergence, see #510.
    _case('CNT-02 (copy) inline errors use the contact-us.md §5.3 copy',
        skip: true, (tester) async {
```

with

```dart
    _case('CNT-02 (copy) inline errors use the contact-us.md §5.3 copy',
        (tester) async {
```

The case body (lines 547-555) is unchanged. Do not touch the HIS-01 / FDB lines that PR #535 edits.

- [ ] **Step 2: Analyze the integration suites (they are not run locally)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze integration_test`
Expected: `No issues found!`

- [ ] **Step 3: Update the suite D case table**

In `<repo>/docs/testing/e2e-suite-d.md` line 56, change
`| CNT-02 (copy) | \`peanutMilk\` | Inline errors use the §5.3 copy | skipped → #510 |`
to
`| CNT-02 (copy) | \`peanutMilk\` | Inline errors use the §5.3 copy | run |`.
Do not touch lines 45 or 68 (PR #535).

- [ ] **Step 4: Record the alignment in the tracker**

In `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/index.md`, row 17 (`contact-us`), V-Spec cell, replace the unique text
`CC1–CC7 all resolved — #17, #84, #90, #91, #218; V-Art ✓ 2026-06-15 independently confirmed)`
with
`CC1–CC7 all resolved — #17, #84, #90, #91, #218; V-Art ✓ 2026-06-15 independently confirmed; 2026-12-17 #510: §5.3 inline validation copy aligned — נא למלא שם מלא / נא להזין כתובת דוא"ל תקינה (empty or malformed) / נא לבחור נושא / נא לכתוב הודעה, E2E CNT-02 (copy) un-skipped)`.
The Code (✓), V-Spec (✓) and V-Art (⚠) marks stay the same. The V-Art ⚠ is about the social row and the DD-8 artifact, not this copy. Do not edit any other row.

- [ ] **Step 5: Path hygiene check**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/integration_test/suite_d_test.dart docs/testing/e2e-suite-d.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
```
```bash
git -C <repo> commit -m "test(e2e): un-skip CNT-02 (copy) now that contact copy matches §5.3 (#510)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 5: Full verification

Run each command separately and confirm its output before running the next.

- [ ] **Step 1:** `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`. Expected: `Got dependencies!` (or `Resolving dependencies...` with no error).
- [ ] **Step 2:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`. Expected: `No issues found!` (0 issues).
- [ ] **Step 3:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze integration_test`. Expected: `No issues found!`
- [ ] **Step 4:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: `All tests passed!`. Record the pass count for the PR body.
- [ ] **Step 5:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/contact_golden_test.dart`. Expected: `All tests passed!`
- [ ] **Step 6:** `git -C <repo> status --short`. Expected: only `?? .claude/jobs/`.

If any step fails, fix it within this issue's scope using superpowers:systematic-debugging, then commit the fix with the same footer and re-run from Step 2.

---

### A6: Tracker

Done in Task 4 Step 4 (row 17 only). No other `index.md` change is warranted.

### A7: Drift check

- [ ] `git -C <repo> fetch origin`
- [ ] `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's commits (the plan commit plus Tasks 1-4, and any Task 5 fix). Each subject must mention `#510` or be the plan commit. If any foreign commit appears, do not push. Run `gh issue comment 510 --repo Maortz/allergy-detector --body "<what was found>"`, then `gh issue edit 510 --repo Maortz/allergy-detector --remove-label agent-in-progress`, and report `STOPPED foreign commits on branch`.

### A8: Push and PR

- [ ] `git -C <repo> push -u origin agent/issue-510-contact-validation-copy`
- [ ] Write the PR body to a scratch file (outside the repo), then run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-510-contact-validation-copy --title "fix(contact): inline validation copy matches contact-us §5.3 (#510)" --body-file <scratch>/pr-510.md`. The body:

```markdown
Closes #510

## Changes
- New `ContactFormValidators` (`app/lib/utils/contact_form_validators.dart`) holds the `contact-us.md` §5.3 inline copy and the four field validators. `ContactScreen` uses them as tear-offs. Validation behaviour is unchanged; only the copy changes:
  - name: `נא להזין שם` → `נא למלא שם מלא`
  - e-mail (empty): `נא להזין דוא"ל` → `נא להזין כתובת דוא"ל תקינה` (§5.3 uses one string for empty and malformed)
  - message: `נא להזין הודעה` → `נא לכתוב הודעה`
  - subject: `נא לבחור נושא` (unchanged)
- Unit tests for the validators; the empty-form widget test asserts all four §5.3 strings.
- Goldens: `contact__validation_error__light__phone.png` and `contact__validation_error__dark__phone.png` regenerated (Linux, Flutter 3.47.7). Only these two baselines changed. Before/after: GitHub's rich image diff for both PNGs in this PR's Files changed tab.
- E2E Suite D: CNT-02 (copy) un-skipped; `docs/testing/e2e-suite-d.md` row set to `run`.
- Tracker `index.md` row 17 (contact-us) V-Spec note updated.

## Verification
- `flutter analyze lib test`: No issues found
- `flutter analyze integration_test`: No issues found
- `flutter test --exclude-tags golden`: all <N> passed
- `flutter test --tags golden test/goldens/contact_golden_test.dart`: all passed
- Integration suites (incl. CNT-02 (copy)) were **not run locally** (shared local Supabase stack). Analyze only.

## Conflict note
Open PR #535 also edits `suite_d_test.dart` and `e2e-suite-d.md` (different lines). PR #534 edits other `index.md` rows. Expect a trivial rebase at most.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Replace `<N>` with the count from Task 5 Step 4. Check that the body contains no bare `@` handle.

### A9: Hand back

- [ ] `gh issue comment 510 --repo Maortz/allergy-detector --body "Fix in <PR URL>: contact form inline errors now use the contact-us.md §5.3 copy; CNT-02 (copy) un-skipped."`
- [ ] `gh issue edit 510 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] `git -C <repo> checkout master`
