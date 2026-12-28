# Typed `UserProfile.copyWith(email:)` Implementation Plan (#725)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make `UserProfile.copyWith`'s `email` parameter a typed wrapper (`String? Function()?`) so a non-`String?` value is a compile error, while keeping the #705 "omitted keeps / cleared clears / value replaces" behaviour.

**Architecture:** Replace the `Object? email = _unset` sentinel and the `email as String?` cast with a nullable function parameter. `null` (omitted) keeps the current value; `() => null` clears; `() => 'x'` replaces. Every existing `copyWith(email: ...)` caller (two in `lib/`, two test files) moves to the wrapper form in the same commit, because the old call shapes either stop compiling or change meaning.

**Tech Stack:** Flutter / Dart, `flutter_test`.

**Spec:** GitHub issue #725 (`gh issue view 725 --repo Maortz/allergy-detector`). Blockers #723 and #716 are merged.

**Branch:** `agent/issue-725-typed-copywith-email` is already created from an up-to-date `master` and holds this plan's commit. Execution starts at Task 1.

## Global Constraints

- One shell command per Bash tool call: no `&&`, `;` or pipes. Use `git -C <repo>` for git; run `flutter` / `dart` from `<repo>/app`.
- `<repo>` is the repository root in every path and command below.
- No Flutter import in `app/lib/models/user_profile.dart`: use the plain type `String? Function()?` (the issue says `ValueGetter<String?>?` is the same type, but it would need `package:flutter/foundation.dart`).
- No `Object?` parameter and no `as String?` cast left in `UserProfile.copyWith`; the `_unset` constant is deleted.
- Behaviour is unchanged: the profile sheet still clears the email for an empty or blank field, and Settings still stores whatever email the sheet returned (including `null`).
- No UI or screen change; no new dependencies.
- Never merge, never force-push, never commit `.claude/jobs/`.
- Every commit message ends with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **`copyWith(email: null)` now keeps the email.** Under the old type it cleared; under the new one `null` means "not passed". It still compiles, so a forgotten caller changes behaviour silently. Every current `email: null` caller is in `test/unit/models/user_profile_test.dart` and moves to `() => null`; Task 1 adds the test `email: null keeps it (no wrapper means not passed)` to pin the new meaning.
2. **Blank email field in the profile sheet must still clear.** `_save` must keep the `trim().isEmpty ? null : trimmed` logic inside the wrapper. Covered by the existing `test/widgets/profile_edit_sheet_test.dart` group `saved email (#705)`, unchanged.
3. **Settings must store a cleared email from the sheet.** `settings_screen.dart` must pass `email: () => result.email`, not `email: result.email` (the latter no longer compiles, which is the point). Covered by `test/widgets/screens/settings_clear_email_test.dart`, unchanged.
4. **Other fields still treat `null` as keep.** Covered by the existing test `displayName and avatarData still treat null as keep`, unchanged.
5. **An open PR adding a `copyWith(email:` caller would break master after merge without a text conflict.** At plan time none of the 12 open PRs (#742, #741, #740, #739, #737, #736, #735, #734, #726, #719, #689, #396) adds an `email:` argument; #736 adds only `copyWith(isAdmin: ...)` calls and touches `settings_screen.dart` far from `_openProfileEdit`. A7 re-runs this check before the PR is opened.

---

## File Structure

| File | Change |
|---|---|
| `app/lib/models/user_profile.dart` | Delete `_unset` (lines 47-48); retype `email` in `copyWith`; update its doc comment. |
| `app/lib/widgets/profile_edit_sheet.dart` | `_save` (lines 76-82) passes the email as a wrapper. |
| `app/lib/screens/settings_screen.dart` | `_openProfileEdit` (line 162) passes `email: () => result.email`. |
| `app/test/unit/models/user_profile_test.dart` | Group `copyWith email (#705)` (lines 70-112) uses the wrapper; one new test for `email: null`. |
| `app/test/widgets/screens/settings_screen_test.dart` | Lines 112, 134, 145 use the wrapper. |

No other caller exists: `git grep -n "email:" -- app scripts` finds no other `UserProfile.copyWith(email:` call in `lib/`, `test/` (including `test/goldens/`), `integration_test/` or `scripts/`. `main.dart:233` and `profile_edit_sheet_test.dart:121` pass `email:` to the `UserProfile` **constructor**, which is unchanged. Because `integration_test/` has no caller, analyzing `lib test` is enough.

---

### Task 1: Typed `email` parameter and all its callers

**Files:**
- Modify: `app/lib/models/user_profile.dart:47-101`
- Modify: `app/lib/widgets/profile_edit_sheet.dart:76-82`
- Modify: `app/lib/screens/settings_screen.dart:160-164`
- Test: `app/test/unit/models/user_profile_test.dart:70-112`
- Test: `app/test/widgets/screens/settings_screen_test.dart:112,134,145`

**Interfaces:**
- Consumes: nothing from other tasks.
- Produces: `UserProfile copyWith({Set<String>? selectedAllergenIds, bool? hasCompletedOnboarding, String? displayName, String? Function()? email, String? avatarData, ProductFilterLevel? productFilterLevel, bool? isAdmin})`. Semantics for `email`: `null` / omitted keeps `this.email`; otherwise the result's `email` is `email()`.

- [ ] **Step 1: Rewrite the unit tests to the wrapper form (failing test)**

In `app/test/unit/models/user_profile_test.dart`, group `copyWith email (#705)`, keep the `withEmail` fixture and the tests `copyWith without email keeps it` and `displayName and avatarData still treat null as keep` as they are. Replace the other three tests and add one, so the group contains:

```dart
      test('copyWith(email: () => null) clears the email', () {
        expect(withEmail.copyWith(email: () => null).email, isNull);
      });

      // (existing 'copyWith without email keeps it' test stays here)

      test('email: null keeps it (no wrapper means not passed)', () {
        expect(withEmail.copyWith(email: null).email, 'dana@example.com');
      });

      test('copyWith(email: () => value) replaces it', () {
        expect(withEmail.copyWith(email: () => 'noa@example.com').email,
            'noa@example.com');
      });

      test('copyWith(email: () => null) keeps every other field', () {
        final cleared = withEmail.copyWith(email: () => null);
        expect(cleared.selectedAllergenIds, {'1'});
        expect(cleared.hasCompletedOnboarding, isTrue);
        expect(cleared.displayName, 'דנה');
        expect(cleared.avatarData, 'abc');
        expect(cleared.productFilterLevel, ProductFilterLevel.safeOnly);
        expect(cleared.isAdmin, isTrue);
      });
```

- [ ] **Step 2: Run the unit tests to verify they fail**

From `<repo>/app`: `flutter test test/unit/models/user_profile_test.dart`

Expected: FAIL. With the current `Object?` parameter the closures compile but the `as String?` cast throws, e.g. `type '() => Null' is not a subtype of type 'String?' in type cast`, in the three wrapper tests; and `email: null keeps it` fails with `Expected: 'dana@example.com' Actual: <null>`.

- [ ] **Step 3: Retype the parameter in `app/lib/models/user_profile.dart`**

- Delete the `_unset` constant and its doc comment (lines 47-48).
- In `copyWith`, change the parameter to `String? Function()? email,` (no default).
- In the body, `email: email == null ? this.email : email(),`.
- Replace the doc comment above `copyWith` with:

```dart
  /// Returns a copy with the given fields replaced. A parameter left out, or
  /// passed as `null`, keeps the current value. [email] is the one field that
  /// can be cleared, so it takes a function: `email: () => null` removes the
  /// address (the profile sheet does this for an empty field, #705) and
  /// `email: () => 'a@b.co'` replaces it.
```

- [ ] **Step 4: Run the unit tests to verify they pass**

From `<repo>/app`: `flutter test test/unit/models/user_profile_test.dart`

Expected: PASS (all tests in the file).

- [ ] **Step 5: Update the profile sheet's `_save` in `app/lib/widgets/profile_edit_sheet.dart`**

Read the trimmed text once into a local and pass a wrapper; the empty-clears behaviour stays:

```dart
    final email = _emailController.text.trim();
    final updated = widget.current.copyWith(
      displayName: _nameController.text.trim(),
      email: () => email.isEmpty ? null : email,
      avatarData: _avatarData,
    );
```

- [ ] **Step 6: Update Settings' `_openProfileEdit` in `app/lib/screens/settings_screen.dart`**

Line 162: `email: result.email,` becomes `email: () => result.email,`. Nothing else in the call changes.

- [ ] **Step 7: Update `app/test/widgets/screens/settings_screen_test.dart`**

- Line 112: `testProfile.copyWith(email: () => 'user@example.com')`
- Line 134: `testProfile.copyWith(email: () => '')`
- Line 145: `testProfile.copyWith(email: () => 'user@example.com')`

- [ ] **Step 8: Confirm the sentinel and cast are gone**

Run: `git -C <repo> grep -n -e "_unset" -e "as String?" -e "Object? email" -- app/lib/models/user_profile.dart`

Expected: no output (exit code 1).

- [ ] **Step 9: Analyze**

From `<repo>/app`: `flutter analyze lib test`

Expected: `No issues found!`

- [ ] **Step 10: Run the affected widget tests**

From `<repo>/app`, one command per call:
- `flutter test test/widgets/profile_edit_sheet_test.dart`
- `flutter test test/widgets/screens/settings_screen_test.dart`
- `flutter test test/widgets/screens/settings_clear_email_test.dart`

Expected: each PASS, with no test file edited other than those named in this task (`saved email (#705)` and `settings_clear_email_test.dart` pass unchanged).

- [ ] **Step 11: Commit**

```
git -C <repo> add app/lib/models/user_profile.dart app/lib/widgets/profile_edit_sheet.dart app/lib/screens/settings_screen.dart app/test/unit/models/user_profile_test.dart app/test/widgets/screens/settings_screen_test.dart
```

```
git -C <repo> commit -m "refactor(profile): type UserProfile.copyWith's email parameter (#725)" -m "copyWith(email:) now takes String? Function()? instead of Object? with a not-passed sentinel and an 'as String?' cast. Omitted (null) keeps the email, () => null clears it, () => value replaces it. A non-String? argument is now a compile error. The profile sheet, Settings and the tests use the wrapper form." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Prove the compile error and run the full suite

**Files:**
- Create then delete (never committed): `app/test/tmp_issue_725_compile_check.dart`

**Interfaces:**
- Consumes: the `copyWith` signature from Task 1.
- Produces: nothing committed.

- [ ] **Step 1: Write a throwaway file that passes a non-`String?` email**

`<repo>/app/test/tmp_issue_725_compile_check.dart`:

```dart
import 'package:app/models/user_profile.dart';

void main() {
  const UserProfile().copyWith(email: 5);
}
```

- [ ] **Step 2: Analyze it and see the error**

From `<repo>/app`: `flutter analyze test/tmp_issue_725_compile_check.dart`

Expected: exits non-zero with `error • The argument type 'int' can't be assigned to the parameter type 'String? Function()?'` (`argument_type_not_assignable`). Record this line for the PR body.

- [ ] **Step 3: Delete the throwaway file**

`rm <repo>/app/test/tmp_issue_725_compile_check.dart`

Then `git -C <repo> status --short` — expected: only `?? .claude/jobs/` (if present), nothing under `app/`.

- [ ] **Step 4: Full verification, one command per call, from `<repo>/app`**

- `flutter pub get` — expected: `Got dependencies!` (or `Resolving dependencies...` with no error).
- `flutter analyze lib test` — expected: `No issues found!`
- `flutter test --exclude-tags golden` — expected: `All tests passed!`

Record the analyze result and the test count line for the PR body. If a test fails, use superpowers:systematic-debugging; do not commit a fix that changes behaviour outside this plan.

---

## A6 — Screen index

No screen changes: this is a model-API refactor with identical UI behaviour. `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` needs no edit.

## A7 — Drift check and silent-break re-check

One command per call:

1. `git -C <repo> fetch origin`
2. `git -C <repo> log origin/master..HEAD --oneline` — expected: exactly two commits, the plan commit (`docs(plan): ... #725`) and Task 1's `refactor(profile): ...`. Any other commit is foreign: stop, switch to `master` clean, release the claim (`gh issue edit 725 --repo Maortz/allergy-detector --remove-label agent-in-progress`) and return `STOPPED foreign commits on branch`.
3. `gh pr list --repo Maortz/allergy-detector --state open --json number --jq '.[].number'`
4. For each PR number not in the list in Review Focus item 5 (one call each): `gh pr diff <n> --repo Maortz/allergy-detector` and look for an added line (`+`) with `email:` inside a `copyWith(` call on a `UserProfile`. If one exists, name it in the PR body under "Open PRs affected" (that PR needs `email: () => value` after this merges).

## A8 — Push and open the PR

1. `git -C <repo> push -u origin agent/issue-725-typed-copywith-email`
2. Write the PR body to a temporary file outside the repository (the session scratchpad), then:
   `gh pr create --base master --repo Maortz/allergy-detector --title "refactor(profile): type UserProfile.copyWith's email parameter (#725)" --body-file <that file>`

PR body (fill the bracketed results from Task 2 / A7 with the real output):

```markdown
Closes #725

## Change
- `UserProfile.copyWith(email:)` is now `String? Function()?` instead of `Object?` with a not-passed sentinel. Omitted (`null`) keeps the email, `() => null` clears it, `() => value` replaces it. The `_unset` sentinel and the `as String?` cast are gone.
- Callers moved to the wrapper: `ProfileEditSheet._save`, `SettingsScreen._openProfileEdit`, `user_profile_test.dart`, `settings_screen_test.dart`.
- New unit test pins that `copyWith(email: null)` now keeps the email.
- No behaviour or UI change; the #705 sheet and app-level tests pass unedited.

## Verification
- `copyWith(email: 5)` → `flutter analyze`: [the argument_type_not_assignable line from Task 2 Step 2] (throwaway file, not committed)
- `flutter analyze lib test`: [No issues found!]
- `flutter test --exclude-tags golden`: [count line]

## Open PRs affected
[None: no open PR adds a `UserProfile.copyWith(email: ...)` caller — or the list from A7 step 4, each needing `email: () => value`.]

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

## A9 — Link and release

1. `gh issue comment 725 --repo Maortz/allergy-detector --body "Implemented in #<PR number>: copyWith(email:) is now String? Function()?; analyze clean, tests green."`
2. `gh issue edit 725 --repo Maortz/allergy-detector --remove-label agent-in-progress`
