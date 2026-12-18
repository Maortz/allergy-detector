# Issue #501: Web Share Fallback Never Throws Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tapping share on Product Details always ends in a visible outcome: the OS share sheet, the toast `הקישור הועתק ללוח`, or an error toast when the clipboard write fails too. It never throws an uncaught exception (#501, DET-01 web).

**Architecture:** Move the share-then-clipboard decision out of `_ProductDetailsScreenState` into a small pure-Dart helper, `shareWithClipboardFallback`, in `app/lib/utils/share_with_clipboard_fallback.dart`. It tries native share once and the clipboard at most once, and returns a `ShareOutcome` enum. The share and copy functions can be injected, so unit tests need no platform channels. The screen maps the outcome to a toast with `AppToast`. The bug was that the clipboard `PlatformException` was raised inside the `try` that guards the share call, so its `on PlatformException` handler ran the fallback a second time and that second throw escaped. Keeping the clipboard attempt outside the share `try`, inside its own `try`, removes that path.

**Tech Stack:** Flutter / Dart, `share_plus` 12.0.2 (`SharePlus.instance.share`, `ShareParams`, `ShareResult`, `ShareResultStatus`), `flutter/services.dart` `Clipboard`, `flutter_test` mock method-call handlers, `integration_test` (edited only, not run).

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/product-details-safe.md` §4 "Share button" and §5 "Share tapped". Also issue #391 (clipboard fallback plus toast `הקישור הועתק ללוח`) and issue #501.

## Global Constraints

- Every path and command below uses `<repo>` for the repository root. Flutter is `$HOME/development/flutter/bin/flutter`, run from `<repo>/app` via `env -C <repo>/app ...`.
- Run ONE shell command per tool call. No `&&`, `;` or pipes.
- The app is RTL-only. Do not add LTR test variants.
- Success copy (unchanged, #391): `הקישור הועתק ללוח` via `AppToast.success`.
- Failure copy: `שגיאה לא צפויה. נסה שוב.` via `AppToast.error`. No spec (product-details-safe §5, `_dialogs.md`, glossary, #391) defines share or clipboard failure copy. This string is the app's existing generic unexpected-error message (`app/lib/screens/search_screen.dart:263`, `_friendlyErrorMessage` fallback). It is reused, not invented. Say so in the PR body.
- Only `PlatformException` is treated as "unavailable" or "failed". Any other exception from share keeps propagating, as before (a genuine bug must not be masked by a toast).
- Use theme tokens only (`AppToast` already does). No hard-coded colours or sizes.
- Do NOT run `scripts/e2e/run.sh`, `just e2e*` or `flutter drive`: they wipe or need the shared local Supabase stack. DET-01 (web) is un-skipped but not run locally.
- Never merge, approve, force-push or push to `master`. Never write a bare `@name` in GitHub text.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Conflict hygiene with open PRs:
  - #540 edits `product_details.dart` lines ~188-213, `product_details_screen_test.dart` (new group near line 67), `suite_b_test.dart` lines ~294/357 and `e2e-suites.md` rows ~192/194.
  - #535 edits `suite_b_test.dart` line ~470 and `e2e-suites.md` row ~199.
  - This plan touches only the `product_details.dart` import lines 1-4 and lines 652-686, `suite_b_test.dart` lines 562-581 and `e2e-suites.md` row 203. New widget tests go in a NEW file, not in `product_details_screen_test.dart`.

## Review Focus

1. **Clipboard denied after share is unavailable (the #501 browser).** Expect exactly one clipboard attempt and the error toast. Pinned in Task 1 (`unavailable + copy_fail`) and Task 2 (widget, `copy_fail`).
2. **The share channel itself throws `PlatformException` and the clipboard also fails.** Same expectation: one attempt, error toast, no throw. Pinned in Task 1 and Task 2.
3. **The user dismisses the native sheet (`ShareResultStatus.dismissed`).** Expect no clipboard write and no toast, because dismissing is not "unavailable". Pinned in Task 1.
4. **A non-platform error from share (a programming bug).** It must still propagate and must not be turned into a toast. Pinned in Task 1 (`StateError` rethrown, copy never called).
5. **The screen is popped while share or copy is in flight.** Expect no toast on a dead context. Guarded by the existing `context.mounted` check, which Task 2 keeps after the single `await`. This is a code-review item: a widget test cannot reliably pop mid-channel-call.

---

### Task 0: Commit the plan

**Files:**
- Create: `<repo>/docs/superpowers/plans/2026-12-18-issue-501-web-share-fallback.md` (this file, already written)

- [ ] **Step 1: Confirm the branch**

Run: `git -C <repo> branch --show-current`
Expected: `agent/issue-501-web-share-fallback`

- [ ] **Step 2: Stage the plan**

Run: `git -C <repo> add docs/superpowers/plans/2026-12-18-issue-501-web-share-fallback.md`

- [ ] **Step 3: Commit**

Run: `git -C <repo> commit -m "docs(plan): issue #501 web share fallback" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 1: `shareWithClipboardFallback` helper

**Files:**
- Create: `<repo>/app/lib/utils/share_with_clipboard_fallback.dart`
- Test: `<repo>/app/test/unit/utils/share_with_clipboard_fallback_test.dart` (new directory `test/unit/utils/`)

**Interfaces:**
- Produces:
  ```dart
  enum ShareOutcome { sharedNatively, copiedToClipboard, failed }
  typedef ShareFn = Future<ShareResult> Function(ShareParams params);
  typedef CopyFn = Future<void> Function(ClipboardData data);
  Future<ShareOutcome> shareWithClipboardFallback(
    String text, {
    ShareFn? share, // default: SharePlus.instance.share
    CopyFn? copy,   // default: Clipboard.setData
  });
  ```

- [ ] **Step 1: Write the failing test**

```dart
// Unit tests for the share → clipboard fallback (#501, #391).
import 'package:app/utils/share_with_clipboard_fallback.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

const _text = 'בדקתי את פסטו בולו באפליקציית Allergy Detector';

ShareFn _returns(ShareResultStatus status) =>
    (_) async => ShareResult('raw', status);

ShareFn _throws(Object error) => (_) async => throw error;

PlatformException _copyFail() => PlatformException(
      code: 'copy_fail',
      message: 'Clipboard.setData failed.',
    );

void main() {
  late List<ClipboardData> copies;
  late bool copyFails;

  setUp(() {
    copies = [];
    copyFails = false;
  });

  Future<void> copy(ClipboardData data) async {
    copies.add(data);
    if (copyFails) throw _copyFail();
  }

  group('shareWithClipboardFallback (#501)', () {
    test('native share success: sharedNatively, clipboard untouched',
        () async {
      final outcome = await shareWithClipboardFallback(_text,
          share: _returns(ShareResultStatus.success), copy: copy);
      expect(outcome, ShareOutcome.sharedNatively);
      expect(copies, isEmpty);
    });

    test('sheet dismissed: sharedNatively, clipboard untouched', () async {
      final outcome = await shareWithClipboardFallback(_text,
          share: _returns(ShareResultStatus.dismissed), copy: copy);
      expect(outcome, ShareOutcome.sharedNatively);
      expect(copies, isEmpty);
    });

    test('unavailable: copies the text once, copiedToClipboard', () async {
      final outcome = await shareWithClipboardFallback(_text,
          share: _returns(ShareResultStatus.unavailable), copy: copy);
      expect(outcome, ShareOutcome.copiedToClipboard);
      expect(copies.single.text, _text);
    });

    test('unavailable + copy_fail: failed after exactly one copy attempt',
        () async {
      copyFails = true;
      final outcome = await shareWithClipboardFallback(_text,
          share: _returns(ShareResultStatus.unavailable), copy: copy);
      expect(outcome, ShareOutcome.failed);
      expect(copies, hasLength(1));
    });

    test('share PlatformException: falls back to the clipboard', () async {
      final outcome = await shareWithClipboardFallback(_text,
          share: _throws(PlatformException(code: 'share_fail')), copy: copy);
      expect(outcome, ShareOutcome.copiedToClipboard);
      expect(copies.single.text, _text);
    });

    test('share PlatformException + copy_fail: failed, one copy attempt',
        () async {
      copyFails = true;
      final outcome = await shareWithClipboardFallback(_text,
          share: _throws(PlatformException(code: 'share_fail')), copy: copy);
      expect(outcome, ShareOutcome.failed);
      expect(copies, hasLength(1));
    });

    test('a non-platform share error propagates and never copies', () async {
      await expectLater(
        shareWithClipboardFallback(_text,
            share: _throws(StateError('bug')), copy: copy),
        throwsStateError,
      );
      expect(copies, isEmpty);
    });
  });
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/utils/share_with_clipboard_fallback_test.dart`
Expected: FAIL. The compile error says `share_with_clipboard_fallback.dart` does not exist (or `shareWithClipboardFallback` is undefined).

- [ ] **Step 3: Implement the helper in `app/lib/utils/share_with_clipboard_fallback.dart`**

Imports: `package:flutter/foundation.dart` (`kDebugMode`, `debugPrint`), `package:flutter/services.dart`, `package:share_plus/share_plus.dart`. Give the enum, the typedefs and the function the doc comments shown below (each `ShareOutcome` value gets a one-line `///`). The control flow is the fix itself, so it is fixed here:

```dart
/// Shares [text] through the OS share sheet. When native sharing is
/// unavailable (web without the Web Share API, the test harness) it copies
/// [text] to the clipboard instead, at most once (#391). A clipboard
/// `PlatformException` (e.g. `copy_fail` in a browser that denies the write)
/// yields [ShareOutcome.failed] instead of throwing (#501). Errors that are not
/// `PlatformException`s propagate: they are bugs, not unavailability.
Future<ShareOutcome> shareWithClipboardFallback(
  String text, {
  ShareFn? share,
  CopyFn? copy,
}) async {
  final doShare = share ?? SharePlus.instance.share;
  final doCopy = copy ?? Clipboard.setData;
  try {
    final result = await doShare(ShareParams(text: text));
    if (result.status != ShareResultStatus.unavailable) {
      return ShareOutcome.sharedNatively;
    }
  } on PlatformException catch (e) {
    if (kDebugMode) {
      debugPrint('Native share failed, falling back to clipboard: $e');
    }
  }
  try {
    await doCopy(ClipboardData(text: text));
    return ShareOutcome.copiedToClipboard;
  } on PlatformException catch (e) {
    if (kDebugMode) debugPrint('Clipboard fallback failed: $e');
    return ShareOutcome.failed;
  }
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/utils/share_with_clipboard_fallback_test.dart`
Expected: `All tests passed!` (7 tests)

- [ ] **Step 5: Stage**

Run: `git -C <repo> add app/lib/utils/share_with_clipboard_fallback.dart app/test/unit/utils/share_with_clipboard_fallback_test.dart`

- [ ] **Step 6: Commit**

Run: `git -C <repo> commit -m "fix(share): single clipboard fallback that reports failure (#501)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: Product Details uses the helper and shows an outcome toast

**Files:**
- Modify: `<repo>/app/lib/screens/product_details.dart`:
  - lines 1-4: drop the imports that become unused
  - lines 652-686: rewrite `_shareProduct` and delete `_fallbackToClipboard`
- Test (new file, to stay clear of #540's group in `product_details_screen_test.dart`): `<repo>/app/test/widgets/screens/product_details_share_fallback_test.dart`

**Interfaces:**
- Consumes: `shareWithClipboardFallback(String text)` and `ShareOutcome` from Task 1. Call it with no `share` or `copy` argument so the real channels run, which the widget test mocks.
- Produces: nothing new for later tasks. The two toast strings are the contract Task 3 mirrors: `הקישור הועתק ללוח` and `שגיאה לא צפויה. נסה שוב.`

- [ ] **Step 1: Write the failing widget test**

```dart
// Product Details share → clipboard fallback outcomes (#501, #391).
import 'package:app/screens/product_details.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_fixtures.dart';

const _shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
const _unavailable = 'dev.fluttercommunity.plus/share/unavailable';
const _copiedToast = 'הקישור הועתק ללוח';
const _failedToast = 'שגיאה לא צפויה. נסה שוב.';

void main() {
  group('share fallback (#501)', () {
    late List<MethodCall> clipboardWrites;

    setUp(() {
      // The favorite toggle reads SharedPreferences on mount.
      SharedPreferences.setMockInitialValues({});
      clipboardWrites = [];
    });

    /// share_plus answers [reply], or throws when [reply] is an exception.
    void mockShare(WidgetTester tester, Object reply) {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_shareChannel, (call) async {
        if (reply is Exception) throw reply;
        return reply;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_shareChannel, null));
    }

    /// Records `Clipboard.setData`; throws `copy_fail` like headless Chrome.
    /// Other platform calls (e.g. the tap click sound) answer null.
    void mockClipboard(WidgetTester tester, {required bool fails}) {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboardWrites.add(call);
          if (fails) {
            throw PlatformException(
              code: 'copy_fail',
              message: 'Clipboard.setData failed.',
            );
          }
        }
        return null;
      });
      addTearDown(
          () => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    }

    Future<void> tapShare(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        home: ProductDetailsScreen(
          // No image URL: keeps the hero slot off the network.
          product: TestFixtures.createProduct(nameHe: 'פסטו בולו'),
          userProfile: TestFixtures.sampleProfile,
        ),
      ));
      await tester.ensureVisible(find.byIcon(Icons.share));
      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
    }

    testWidgets('unavailable share + clipboard ok shows the copied toast',
        (tester) async {
      mockShare(tester, _unavailable);
      mockClipboard(tester, fails: false);

      await tapShare(tester);

      expect(tester.takeException(), isNull);
      expect(clipboardWrites, hasLength(1));
      expect((clipboardWrites.single.arguments as Map)['text'],
          contains('פסטו בולו'));
      expect(find.text(_copiedToast), findsOneWidget);
      expect(find.text(_failedToast), findsNothing);
    });

    testWidgets(
        'unavailable share + clipboard copy_fail shows the error toast and '
        'throws nothing', (tester) async {
      mockShare(tester, _unavailable);
      mockClipboard(tester, fails: true);

      await tapShare(tester);

      expect(tester.takeException(), isNull);
      expect(clipboardWrites, hasLength(1),
          reason: 'one clipboard attempt, not a second fallback (#501)');
      expect(find.text(_failedToast), findsOneWidget);
      expect(find.text(_copiedToast), findsNothing);
    });

    testWidgets(
        'share PlatformException + clipboard copy_fail shows the error toast',
        (tester) async {
      mockShare(tester, PlatformException(code: 'share_fail'));
      mockClipboard(tester, fails: true);

      await tapShare(tester);

      expect(tester.takeException(), isNull);
      expect(clipboardWrites, hasLength(1));
      expect(find.text(_failedToast), findsOneWidget);
    });

    testWidgets('native share success shows no toast and skips the clipboard',
        (tester) async {
      mockShare(tester, 'com.example.target');
      mockClipboard(tester, fails: false);

      await tapShare(tester);

      expect(tester.takeException(), isNull);
      expect(clipboardWrites, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/product_details_share_fallback_test.dart`
Expected: FAIL. The two `copy_fail` tests should fail because `clipboardWrites` has length 2 and/or the uncaught `PlatformException(copy_fail, ...)` is reported. The success and copied tests may already pass.

- [ ] **Step 3: Rewrite the share code in `app/lib/screens/product_details.dart`**

  - Replace `_shareProduct` (lines 652-678) with `Future<void> _shareProduct(BuildContext context) async`. It should:
    1. `await shareWithClipboardFallback(_buildShareText())`.
    2. Then `if (!context.mounted) return;`.
    3. Then `switch` on the outcome:
       - `sharedNatively` → nothing
       - `copiedToClipboard` → `AppToast.success(context, 'הקישור הועתק ללוח')`
       - `failed` → `AppToast.error(context, 'שגיאה לא צפויה. נסה שוב.')`
  - Keep the doc comment's spec ref (`product-details-safe.md §4.4 / D7`). Add `#501` and a note that the failure string is the app's generic error copy (`search_screen.dart` `_friendlyErrorMessage`).
  - Delete `_fallbackToClipboard` (lines 680-686).
  - Add `import '../utils/share_with_clipboard_fallback.dart';` next to the existing `../utils/app_toast.dart` import.
  - Remove the now-unused imports `package:flutter/foundation.dart` (line 1), `package:flutter/services.dart` (line 3) and `package:share_plus/share_plus.dart` (line 4). Step 5's analyze run confirms none is still needed.
  - Do not touch lines 150-215 (#540's brand-row hunk).

- [ ] **Step 4: Run the widget test and the existing screen test**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/product_details_share_fallback_test.dart`
Expected: `All tests passed!` (4 tests)

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/product_details_screen_test.dart`
Expected: `All tests passed!`. This includes the existing "share opens the native share sheet with a product summary" test.

- [ ] **Step 5: Analyze**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test integration_test`
Expected: `No issues found!`

- [ ] **Step 6: Stage**

Run: `git -C <repo> add app/lib/screens/product_details.dart app/test/widgets/screens/product_details_share_fallback_test.dart`

- [ ] **Step 7: Commit**

Run: `git -C <repo> commit -m "fix(product-details): share shows a toast for every fallback outcome (#501)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Un-skip DET-01 (web) and update its docs row

**Files:**
- Modify: `<repo>/app/integration_test/support/pages/product_details_page.dart:40-41` (add a constant and a finder next to `copiedToast`)
- Modify: `<repo>/app/integration_test/suite_b_test.dart:562-581`
- Modify: `<repo>/docs/testing/e2e-suites.md:203`

**Interfaces:**
- Consumes: the two toast strings from Task 2.
- Produces, in `ProductDetailsPage`:
  - `static const shareFailedToast = 'שגיאה לא צפויה. נסה שוב.';`
  - `Finder get shareFallbackToast`: a `find.byWidgetPredicate` matching a `Text` whose `data` is `copiedToast` or `shareFailedToast`. Search the whole tree, not `screen` descendants, because the SnackBar lives in the `ScaffoldMessenger` above the screen.

- [ ] **Step 1: Add `shareFailedToast` and `shareFallbackToast` to `ProductDetailsPage`**

Doc comments:
- `shareFailedToast`: `/// The #501 toast when the clipboard fallback fails too (e.g. headless Chrome denies the write).`
- `shareFallbackToast`: `/// Either web share fallback toast: copied (#391) or clipboard failed (#501).`

- [ ] **Step 2: Un-skip DET-01 (web) in `suite_b_test.dart`**

Replace lines 562-581 with:

```dart
    // Web only (Android is DET-01 (Android)). Headless Chrome may deny the
    // clipboard write, so either fallback toast passes; #501 was no toast and
    // an uncaught PlatformException.
    testWidgets(
        'DET-01 (web) share without the Web Share API falls back to the '
        'clipboard and always shows a toast',
        skip: !kIsWeb, (tester) async {
      const p = E2eProducts.noAllergens;
      await E2eApp.launch(tester, persona: persona);
      final search = SearchPage(tester);
      final d = ProductDetailsPage(tester);

      await search.open();
      await search.search(p.nameHe);
      await search.openRow(p);
      await d.tapShare();
      // The clipboard itself is not read (headless Chrome permission prompt).
      await pumpUntilFound(tester, d.shareFallbackToast);
      expect(tester.takeException(), isNull);
      await takeShot(tester, SuiteBShots.det01Clipboard);
    });
```

`kIsWeb` is already imported (the DET-01 Android case uses it). Do not touch the SRC-12/SRC-13 (~294/357, #540) or SCN-01 (~470, #535) cases.

- [ ] **Step 3: Update the DET-01 (web) row (line 203) in `docs/testing/e2e-suites.md`**

New row:

```markdown
| DET-01 (web) | `peanutMilk` | Share falls back to the clipboard: toast `הקישור הועתק ללוח` (#391), or `שגיאה לא צפויה. נסה שוב.` when the browser denies the clipboard write (#501); no uncaught exception | run (web only) |
```

Leave rows 192/194 (#540) and 199 (#535) untouched.

- [ ] **Step 4: Analyze (the integration_test code is compiled only here)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test integration_test`
Expected: `No issues found!`

- [ ] **Step 5: Run the integration_test layout check (a VM test, no backend)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/e2e_fixtures/integration_test_layout_test.dart`
Expected: `All tests passed!`

- [ ] **Step 6: Stage**

Run: `git -C <repo> add app/integration_test/support/pages/product_details_page.dart app/integration_test/suite_b_test.dart docs/testing/e2e-suites.md`

- [ ] **Step 7: Commit**

Run: `git -C <repo> commit -m "test(e2e): un-skip DET-01 (web) now that the share fallback never throws (#501)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 4: Full verification

- [ ] **Step 1:** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`. Expected: `Got dependencies!` (no pubspec change).
- [ ] **Step 2:** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test integration_test`. Expected: `No issues found!`
- [ ] **Step 3:** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: `All tests passed!`. Record the passing count for the PR body.
- [ ] **Step 4:** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/goldens/product_details_golden_test.dart`. Expected: `All tests passed!`. The share icon is unchanged, so no golden should move. If one does:
  1. Confirm the host is Linux and `env -C <repo>/app $HOME/development/flutter/bin/flutter --version` reports 3.47.7.
  2. Regenerate only that file with `env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/product_details_golden_test.dart`.
  3. Commit the changed PNGs and name each one in the PR body. Expect a binary conflict with #540's six product_details PNGs: note it in the PR.
- [ ] **Step 5:** Run `env -C <repo>/app $HOME/development/flutter/bin/flutter test`. Expected: `All tests passed!`
- [ ] **Step 6 (A6):** Leave `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` unchanged. No screen row's status changes: rows 4, 5 and caution already record the #391 share and clipboard fallback.
- [ ] **Step 7:** Run `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`. Expected: no output.

---

### Task 5: Drift check, PR, hand-off (A7-A9)

- [ ] **Step 1:** Run `git -C <repo> fetch origin`.
- [ ] **Step 2:** Run `git -C <repo> log origin/master..HEAD --oneline`. Expected: only the four commits from Tasks 0-3 (plus a goldens commit if Task 4 Step 4 needed one). Any foreign commit → STOP. Release the claim (Step 7) and report `STOPPED foreign commits on branch`.
- [ ] **Step 3:** Run `git -C <repo> push -u origin agent/issue-501-web-share-fallback`.
- [ ] **Step 4:** Use the Write tool to write the PR body to `pr-501.md` in the session scratchpad (never in the repo):

```markdown
Closes #501

## What changed
- New `app/lib/utils/share_with_clipboard_fallback.dart`: `shareWithClipboardFallback` tries the OS share sheet, then the clipboard **at most once**, and returns `ShareOutcome.sharedNatively / copiedToClipboard / failed`. Before, a clipboard `PlatformException(copy_fail)` was caught by the share `try`, which ran the fallback again; that second throw escaped uncaught and the tap did nothing.
- `ProductDetailsScreen._shareProduct` maps the outcome to a toast: `הקישור הועתק ללוח` (#391, unchanged), or the error toast `שגיאה לא צפויה. נסה שוב.` when the clipboard is unavailable. No spec defines share-failure copy. This reuses the app's existing generic error string (`search_screen.dart` `_friendlyErrorMessage`) rather than inventing new copy; a dedicated string can follow if wanted.
- Non-`PlatformException` share errors still propagate (not masked by a toast).
- `DET-01 (web)` in `app/integration_test/suite_b_test.dart` is un-skipped (`skip: !kIsWeb`). It now accepts either fallback toast and asserts no exception. `docs/testing/e2e-suites.md` row updated.

## Tests
- Unit: `test/unit/utils/share_with_clipboard_fallback_test.dart` (7). Covers success, dismissed, unavailable, copy_fail (one attempt), share PlatformException, and a non-platform error propagating.
- Widget: `test/widgets/screens/product_details_share_fallback_test.dart` (4). The share_plus and clipboard channels are mocked. Covers: copied toast; copy_fail → error toast, no uncaught exception, one clipboard write; share PlatformException + copy_fail; native success → no toast.
- `flutter analyze lib test integration_test`: <result>
- `flutter test --exclude-tags golden`: <count> passed
- `flutter test test/goldens/product_details_golden_test.dart`: <result> (goldens unchanged)
- `flutter test`: <result>

## E2E
DET-01 (web) was un-skipped but **not run locally**: the E2E runner resets and wipes the shared local Supabase stack. It needs a run via the nightly or `run-e2e` workflow.

## Conflict notes
#540 and #535 also edit `suite_b_test.dart` / `e2e-suites.md` (and #540 edits `product_details.dart`). This PR's hunks are separate: imports + `_shareProduct`, DET-01 (web) case, and row 203.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Fill each `<result>`/`<count>` with the real output from Task 4 before creating the PR.

- [ ] **Step 5:** Run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-501-web-share-fallback --title "fix(product-details): web share fallback never throws (#501)" --body-file <scratchpad>/pr-501.md`. Expected: the PR URL.
- [ ] **Step 6:** Run `gh issue comment 501 --repo Maortz/allergy-detector --body "Fix in <PR URL>: single clipboard fallback with a success or error toast; DET-01 (web) un-skipped (not run locally, the E2E runner wipes the shared stack)."`
- [ ] **Step 7:** Run `gh issue edit 501 --repo Maortz/allergy-detector --remove-label agent-in-progress`.
- [ ] **Step 8:** Run `git -C <repo> checkout master`.
