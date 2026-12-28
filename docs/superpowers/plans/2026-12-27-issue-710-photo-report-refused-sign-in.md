# Issue #710: a photo report after the server refused the saved sign-in — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Prove with tests that a report with a photo is sent after the server refused the saved guest sign-in (`refresh_token_not_found`), that a failed attempt keeps the form's text and photo, and that the next try succeeds without a restart.

**Architecture:** The code fix already landed on master with PR #715 (#702): `FeedbackService._uploadImage` now awaits `_ensureSession()` (default `AuthService(client).ensureSession()`) before it reads the user id. The maintainer's comment on #710 says: check the acceptance criteria, and what is probably still missing is the test with a saved sign-in that the server refuses. This plan adds those tests (service level, with a real `SupabaseClient` and a simulated server, and widget level for the form) plus one doc-comment line. No behaviour change in `lib/`.

**Tech Stack:** Flutter / Dart, `flutter_test`, `supabase_flutter` 2.18.3 (gotrue 2.27.3, supabase 2.16.5), `http` fakes, `image_picker_platform_interface`.

**Spec:** GitHub issue #710 (acceptance criteria below) and its comment; `docs/superpowers/specs/2026-05-19-stitch-screens/report-issue.md` §5.5 (error toast, the form stays open).

Branch `agent/issue-710-photo-report-refused-sign-in` already exists (A3 done). Execution starts at Task 1.

## Acceptance criteria (from #710) and where each is met

| Criterion | Status on master | Covered by |
| --- | --- | --- |
| A report with a photo first makes sure there is a sign-in (`ensureSession()`) | Done by #715 (`feedback_service.dart`, `_uploadImage` awaits `_ensureSession()`) | Task 1 tests 1 and 3 (real `AuthService`, no injected `ensureSession`) |
| When that fails too, the form keeps the text and the photo, and the next try can succeed without a restart | Form: `_FeedbackScreenState._submit` never clears `_messageController` / `_selectedImage` on error. Service: `AuthService` clears the shared sign-in when it fails, so the next call retries | Task 1 test 2 (service), Task 2 (form) |
| A test covers a saved sign-in that the server refuses, followed by a report with a photo | Missing | Task 1 tests 1 to 3 |

## Global Constraints

- One shell command per tool call; never chain with `&&`. Flutter commands run in `<repo>/app` (use `env -C <repo>/app ...`).
- `flutter analyze lib test` must report 0 issues; `flutter test` must be all green (CI runs `--exclude-tags golden`).
- No new dependencies: `http`, `image_picker_platform_interface`, `supabase_flutter` are already in `app/pubspec.yaml`.
- Hebrew UI strings are copied exactly from `app/lib/screens/feedback_screen.dart`: `'שלח דיווח לבדיקה'`, `'צלם תמונה של תווית המוצר'`, `'גלריה'`, `'שגיאה בשליחת המשוב. נסה שנית.'`.
- RTL only; no LTR test variants.
- Do not touch `app/lib/services/auth_service.dart` (open PR #728 edits it).
- Write `<repo>` for the repository root in everything committed or published; never an absolute local path.

## Facts the tests rely on (checked in the pub cache)

- `supabase_flutter` start-up: `SupabaseAuth.initialize` calls `auth.setInitialSession(saved)` (the expired session becomes `currentSession`, no network), then `Supabase.initialize` starts `auth.recoverSession(saved)` without awaiting it. For an expired session with `autoRefreshToken: true` that POSTs `/auth/v1/token?grant_type=refresh_token`. With `autoRefreshToken: false` gotrue signs out locally and never asks the server, so the tests MUST use `autoRefreshToken: true`.
- A 400 answer with header `x-supabase-api-version: 2024-01-01` and body `{"code":"refresh_token_not_found","message":"Invalid Refresh Token: Refresh Token Not Found"}` becomes `AuthApiException(code: 'refresh_token_not_found')`. It is not retryable, so gotrue removes the session (`currentSession == null`, `signedOut` event) and rethrows.
- Session expiry comes from the access token's JWT `exp` (gotrue only decodes the payload, the signature is not checked), so an unsigned JWT with `exp` one hour in the past is an expired saved session.
- Every Storage/PostgREST request goes through `AuthHttpClient`, which calls `auth.getSession()`; for an expired session that joins the same refresh, and a refused refresh makes the request throw before it is sent.
- `AuthService._signInsInFlight` is an `Expando` keyed by the auth client, so a fresh `SupabaseClient` per test needs no reset.
- An HTTP 500 sign-up answer is `AuthRetryableFetchException` (an `AuthException`); `signInAnonymously` does not retry it, and `AuthService` unshares the failed sign-in so the next `ensureSession()` starts a new one (same mechanism as `auth_service_bootstrap_test.dart`, "bootstrapSession swallows a failure and a later ensureSession retries").

## Review Focus

1. **Photo report while the refused renewal is still on its way** (the saved, expired session is still `currentSession`): `ensureSession()` returns the deleted guest without a request, the upload's token refresh is refused and that attempt fails. The person expects the next try to work and the photo never to land in the deleted guest's folder. Pinned by Task 1 test 3, which accepts either outcome for the first try and requires the second to upload into `anon-user-1/`.
2. **The new guest sign-in fails too (server down, 500):** no upload and no row may be sent, and the next try must sign in again and succeed. Pinned by Task 1 test 2.
3. **Repeated photo reports after recovery** must reuse the new guest, not create one guest per report. Pinned by Task 1 test 1 (`signUps == 1` after two photo reports).
4. **The form after a failed send** must still show the typed text and the picked photo, and the retry must send exactly those. Pinned by Task 2.
5. **A report without a photo** in the same state is still sent with no sign-in (the issue's control row). Pinned by Task 1 test 1.

## File structure

| File | Change | Responsibility |
| --- | --- | --- |
| `app/test/unit/services/feedback_service_image_test.dart` | Modify | New group: a simulated server that refuses the saved sign-in, and three tests through the real `FeedbackService` + `AuthService` |
| `app/test/feedback_test.dart` | Modify | One widget test: a failed send keeps text and photo; the retry sends both |
| `app/lib/services/feedback_service.dart` | Modify (doc comment only) | Name #710 next to `_ensureSession` so the reason for the pre-flight is recorded |

Open PRs checked for these files on 2026-12-27 (#733, #731, #728, #727, #726, #719, #689, #396): none touches them. No shared hotspot file (`ux_guidelines_test.dart`, `ux_known_issues.dart`, `index.md`, goldens, `DD-<n>`) is changed by this plan.

---

### Task 1: Service tests for a saved sign-in the server refuses

**Files:**
- Modify: `app/test/unit/services/feedback_service_image_test.dart` (helpers after `_contains`, around line 114; new group at the end of `main()`, after the `group('FeedbackService report image (#582)', ...)` closes at line 302)
- Modify: `app/lib/services/feedback_service.dart:18-21` (doc comment only)

**Interfaces:**
- Consumes: `anonymousSignUpPath` and `anonymousSignUpResponse(http.BaseRequest)` from `app/test/helpers/anonymous_signup_response.dart` (answers the `anon-user-1` guest session); the file's existing `_image()` helper (a JPEG `XFile`).
- Produces: nothing used by Task 2.

- [ ] **Step 1: Add the import**

Add to the imports of `feedback_service_image_test.dart` (keep the relative helper imports together):

```dart
import '../../helpers/anonymous_signup_response.dart';
```

- [ ] **Step 2: Add the simulated server and the saved-session helpers**

Add after `_contains` (before `void main()`):

```dart
/// The guest whose account the daily clean-up deleted (#710).
const _deletedGuestId = 'deleted-guest';

/// A simulated Supabase server for a guest whose account was deleted: it
/// refuses every token renewal with `refresh_token_not_found`, answers the
/// anonymous sign-up with the `anon-user-1` guest (or HTTP 500 while
/// [failNextSignUps] > 0), Storage uploads with 200 and PostgREST inserts
/// with 201. Records every request in order, and each insert's JSON body.
class _RefusingServer extends http.BaseClient {
  final List<http.BaseRequest> requests = [];
  final List<Map<String, dynamic>> insertBodies = [];
  int signUps = 0;
  int failNextSignUps = 0;

  List<http.BaseRequest> get uploads => [
        for (final r in requests)
          if (r.url.path.startsWith('/storage/v1/')) r,
      ];

  List<http.BaseRequest> get inserts => [
        for (final r in requests)
          if (r.url.path.startsWith('/rest/v1/')) r,
      ];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    final body = await request.finalize().toBytes();
    final path = request.url.path;
    if (path.startsWith('/rest/v1/')) {
      insertBodies.add(jsonDecode(utf8.decode(body)) as Map<String, dynamic>);
    }
    if (path == '/auth/v1/token') {
      return _json(request, 400,
          '{"code":"refresh_token_not_found",'
          '"message":"Invalid Refresh Token: Refresh Token Not Found"}');
    }
    if (request.method == 'POST' && path == anonymousSignUpPath) {
      signUps++;
      if (failNextSignUps > 0) {
        failNextSignUps--;
        return _json(request, 500, '{"msg":"down"}');
      }
      return anonymousSignUpResponse(request);
    }
    if (path.startsWith('/storage/v1/')) {
      return _json(request, 200, '{"Key":"$path","Id":"obj-1"}');
    }
    return _json(request, 201, '');
  }

  http.StreamedResponse _json(
    http.BaseRequest request,
    int status,
    String body,
  ) =>
      http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        status,
        request: request,
        headers: const {
          'content-type': 'application/json',
          'x-supabase-api-version': '2024-01-01',
        },
      );
}
```

Two helpers below it, with these exact signatures:

- `String _savedGuestSessionJson()` — `jsonEncode` of a session map for `_deletedGuestId` whose `access_token` is an unsigned JWT built like `anonymousSignUpResponse` builds its token (`b64` header `{'alg':'HS256','typ':'JWT'}`, payload `{'sub': _deletedGuestId, 'role': 'authenticated', 'is_anonymous': true, 'exp': <now minus 1 hour, in seconds>}`, then `'signature'`), plus `'token_type': 'bearer'`, `'expires_in': 3600`, `'refresh_token': 'deleted-guest-refresh'`, and a `'user'` map with the same keys as in `anonymousSignUpResponse` (`id: _deletedGuestId`, `is_anonymous: true`).
- `Future<SupabaseClient> _clientWithSavedSession(_RefusingServer server)` — builds `SupabaseClient('http://localhost', 'anon-key', httpClient: server, authOptions: const AuthClientOptions(autoRefreshToken: true))` with a comment that `true` is required so the expired session is renewed at the server instead of dropped locally, registers `addTearDown(client.dispose)`, awaits `client.auth.setInitialSession(_savedGuestSessionJson())` (what `supabase_flutter` does with the saved sign-in), asserts `client.auth.currentUser?.id == _deletedGuestId`, and returns the client.

And one helper that finishes the start-up renewal:

```dart
/// The start-up renewal of the saved sign-in, which the server refuses.
Future<void> _refuseRenewal(SupabaseClient client) async {
  await expectLater(
    client.auth.recoverSession(_savedGuestSessionJson()),
    throwsA(isA<AuthApiException>()
        .having((e) => e.code, 'code', 'refresh_token_not_found')),
  );
  expect(client.auth.currentSession, isNull);
}
```

- [ ] **Step 3: Write the three tests**

New group at the end of `main()`:

```dart
group('FeedbackService report image after the server refused the saved '
    'sign-in (#710)', () {
  final imagePath =
      RegExp(r'^/storage/v1/object/report-images/anon-user-1/\d+\.jpeg$');

  test('a report without a photo is sent; reports with a photo sign in one '
      'new guest and upload into its folder', () async {
    final server = _RefusingServer();
    final client = await _clientWithSavedSession(server);
    await _refuseRenewal(client);
    final service = FeedbackService(client);

    await service.submitFeedback(productId: 'p1', type: 'other', message: 'x');
    expect(server.signUps, 0);
    expect(server.inserts, hasLength(1));

    for (var i = 0; i < 2; i++) {
      await service.submitFeedback(
        productId: 'p1',
        type: 'image_mismatch',
        message: '',
        image: _image(),
      );
    }

    expect(server.signUps, 1);
    expect(server.uploads, hasLength(2));
    for (final upload in server.uploads) {
      expect(upload.url.path, matches(imagePath));
    }
    expect(server.insertBodies, hasLength(3));
    expect(server.insertBodies.first, isNot(contains('image_path')));
    for (final row in server.insertBodies.skip(1)) {
      expect(row['image_path'], startsWith('anon-user-1/'));
    }
  });

  test('when the new guest sign-in fails too, nothing is sent and the next '
      'try succeeds without a restart', () async {
    final server = _RefusingServer()..failNextSignUps = 1;
    final client = await _clientWithSavedSession(server);
    await _refuseRenewal(client);
    final service = FeedbackService(client);
    Future<void> send() => service.submitFeedback(
          productId: 'p1',
          type: 'image_mismatch',
          message: 'חסר אלרגן',
          image: _image(),
        );

    await expectLater(send(), throwsA(isA<AuthException>()));
    expect(server.uploads, isEmpty);
    expect(server.inserts, isEmpty);

    await send();

    expect(server.signUps, 2);
    expect(server.uploads.single.url.path, matches(imagePath));
    expect(server.inserts, hasLength(1));
  });

  test('a photo report sent while the refused renewal is on its way never '
      'uploads into the deleted guest folder, and the next try succeeds',
      () async {
    final server = _RefusingServer();
    final client = await _clientWithSavedSession(server);
    final service = FeedbackService(client);
    Future<void> send() => service.submitFeedback(
          productId: 'p1',
          type: 'image_mismatch',
          message: '',
          image: _image(),
        );

    try {
      await send();
    } on Exception {
      // The refused renewal may fail this first try; the form shows its
      // error toast and keeps the report (Task 2 of the #710 plan).
    }
    await send();

    expect(server.uploads, isNotEmpty);
    for (final upload in server.uploads) {
      expect(upload.url.path, matches(imagePath));
      expect(upload.url.path, isNot(contains(_deletedGuestId)));
    }
    expect(client.auth.currentUser?.id, 'anon-user-1');
  });
});
```

Notes for the executor:
- PostgREST inserts in these tests always carry a JSON object body, so `insertBodies` can decode every `/rest/v1/` body.
- Test 3 deliberately does not call `_refuseRenewal`: the expired saved session is still `currentSession`, as in the real app before the unawaited `recoverSession` answers.
- `dart format` the file after editing.

- [ ] **Step 4: Run the new group; it must pass (the fix landed with #715)**

Run: `env -C <repo>/app flutter test test/unit/services/feedback_service_image_test.dart`
Expected: `All tests passed!` (existing 11 tests plus the 3 new ones).

If a new test fails, debug the fake server first (request paths: `/auth/v1/token`, `/auth/v1/signup`, `/storage/v1/object/report-images/...`, `/rest/v1/feedback_reports`), not `lib/`. Use superpowers:systematic-debugging. A failure that shows a real gap in `lib/` (for example test 3 uploading into `deleted-guest/`) is a finding: stop, comment on #710 with the output, release the claim and return `STOPPED`.

- [ ] **Step 5: Prove the tests catch the bug**

Temporarily delete the line `await _ensureSession();` in `FeedbackService._uploadImage` (`app/lib/services/feedback_service.dart:80`).

Run: `env -C <repo>/app flutter test test/unit/services/feedback_service_image_test.dart`
Expected: FAIL — the three #710 tests fail with `Bad state: No signed-in user to own the report image upload` (tests 1 and 2; in test 3 the second try fails the same way). The #702 test ("waits for it and uploads to the new guest folder") also fails.

Restore the line exactly (`git -C <repo> diff app/lib/services/feedback_service.dart` must show no change before Step 6).

- [ ] **Step 6: Record #710 in the doc comment**

In `app/lib/services/feedback_service.dart`, replace the doc comment of `_ensureSession` (lines 18-20) with:

```dart
  /// Makes sure a session exists before an upload that needs the user id
  /// (#175); the guest session may still be on its way at start-up (#702),
  /// or gone because the server refused the saved sign-in (#710).
  /// Defaults to [AuthService.ensureSession] on the client; tests inject one.
```

- [ ] **Step 7: Run the file again**

Run: `env -C <repo>/app flutter test test/unit/services/feedback_service_image_test.dart`
Expected: `All tests passed!`

- [ ] **Step 8: Commit**

```bash
git -C <repo> add app/test/unit/services/feedback_service_image_test.dart app/lib/services/feedback_service.dart
```
```bash
git -C <repo> commit -m "test(report): a photo report after the server refused the saved sign-in (#710)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: The form keeps the text and the photo after a failed send

**Files:**
- Modify: `app/test/feedback_test.dart` (imports; a private fake picker above `void main()`; one test in the `// ── Error path` section, after the "an unsupported image format shows its own error" test, before `// ── Dark mode (#290)`)

**Interfaces:**
- Consumes: `FeedbackScreen` (`onSubmit: Future<void> Function(String type, String message, XFile? image)`), `ImagePickerPlatform.instance`.
- Produces: nothing.

- [ ] **Step 1: Add imports and the fake picker**

Imports to add:

```dart
import 'dart:typed_data';

import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
```

(`XFile` and `ImageSource` come from `image_picker_platform_interface`; do not also import `package:image_picker/image_picker.dart`, it re-exports the same names.)

Above `void main()`:

```dart
/// Answers every pick with an empty `label.jpg`.
class _FakeImagePicker extends ImagePickerPlatform {
  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async =>
      XFile.fromData(Uint8List(0), name: 'label.jpg', path: 'label.jpg');
}
```

- [ ] **Step 2: Write the test**

```dart
testWidgets(
    'after a failed send the form keeps the text and the photo, and the '
    'next try sends both (#710)', (tester) async {
  final previousPicker = ImagePickerPlatform.instance;
  ImagePickerPlatform.instance = _FakeImagePicker();
  addTearDown(() => ImagePickerPlatform.instance = previousPicker);

  const details = 'האלרגן חסר ברשימה';
  final sent = <(String, XFile?)>[];
  await tester.pumpWidget(_wrap(FeedbackScreen(
    productId: 'p1',
    productName: 'חטיף',
    productBarcode: null,
    productImageUrl: null,
    onSubmit: (type, message, image) async {
      sent.add((message, image));
      if (sent.length == 1) throw Exception('no sign-in');
    },
  )));

  await tester.enterText(find.byType(TextField), details);
  await tester.ensureVisible(find.text('צלם תמונה של תווית המוצר'));
  await tester.tap(find.text('צלם תמונה של תווית המוצר'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500)); // sheet opens
  await tester.tap(find.text('גלריה'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500)); // sheet closes
  expect(find.byIcon(Icons.close), findsOneWidget); // thumbnail shown

  await tester.ensureVisible(find.text('שלח דיווח לבדיקה'));
  await tester.tap(find.text('שלח דיווח לבדיקה'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));

  expect(find.text('שגיאה בשליחת המשוב. נסה שנית.'), findsOneWidget);
  expect(find.text(details), findsOneWidget);
  expect(find.byIcon(Icons.close), findsOneWidget);
  expect(find.text('צלם תמונה של תווית המוצר'), findsNothing);

  // The floating toast may cover the button: remove it before the retry.
  tester
      .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
      .removeCurrentSnackBar();
  await tester.pump();
  await tester.ensureVisible(find.text('שלח דיווח לבדיקה'));
  await tester.tap(find.text('שלח דיווח לבדיקה'));
  await tester.pump();

  expect(sent, hasLength(2));
  expect(sent[1].$1, details);
  expect(sent[1].$2, isNotNull);
  expect(sent[1].$2!.name, 'label.jpg');
  expect(identical(sent[1].$2, sent[0].$2), isTrue);
});
```

Do not use `pumpAndSettle`: the submit button's `CircularProgressIndicator` spins while a send is in flight.

- [ ] **Step 3: Run it**

Run: `env -C <repo>/app flutter test test/feedback_test.dart`
Expected: `All tests passed!`

If `find.text('גלריה')` is not found, the sheet needs more frames: add one more `await tester.pump(const Duration(milliseconds: 500));` after opening it. If the thumbnail's `Image.file` reports an error, the `errorBuilder` in `_ThumbnailZone` handles it; `tester.takeException()` must stay null, so do not swallow exceptions.

- [ ] **Step 4: Prove the test catches a form that drops the report**

Temporarily add `_messageController.clear();` and `_selectedImage = null;` (inside a `setState`) at the start of the generic `catch (e, st)` block in `_FeedbackScreenState._submit` (`app/lib/screens/feedback_screen.dart:130`).

Run: `env -C <repo>/app flutter test test/feedback_test.dart`
Expected: FAIL in the new test (`find.text(details)` finds nothing).

Revert the change; `git -C <repo> diff app/lib/screens/feedback_screen.dart` must print nothing.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/test/feedback_test.dart
```
```bash
git -C <repo> commit -m "test(report): a failed send keeps the text and the photo for the retry (#710)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 3: Verify, docs, drift check, PR, issue

- [ ] **Step 1: Dependencies**

Run: `env -C <repo>/app flutter pub get`
Expected: `Got dependencies!` (no changes to `pubspec.lock`).

- [ ] **Step 2: Analyze**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 3: Full test suite**

Run: `env -C <repo>/app flutter test --exclude-tags golden`
Expected: `All tests passed!` Record the passed count for the PR body.

Then run: `env -C <repo>/app flutter test`
Expected: all green on Linux with Flutter 3.47.7. Golden images are not changed by this plan; if a golden fails here on a different host, record that in the PR body instead of regenerating.

- [ ] **Step 4: A6 — spec index**

No screen's UI, copy or layout changes (tests plus one doc comment), so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is not edited. State this in the PR body.

- [ ] **Step 5: Path check**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 6: A7 — drift check**

Run: `git -C <repo> fetch origin`
Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: only this branch's commits (the plan commit and the Task 1 and Task 2 commits). Any foreign commit: comment on #710, release the claim (Step 9), return `STOPPED foreign commits on branch`.

If `origin/master` moved, it is fine to stay on the old base; do not rebase or force-push.

- [ ] **Step 7: A8 — push**

Run: `git -C <repo> push -u origin agent/issue-710-photo-report-refused-sign-in`

- [ ] **Step 8: A8 — open the PR**

Write the body to a file in the scratchpad (not in the repo), then:

Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-710-photo-report-refused-sign-in --title "test(report): a photo report after the server refused the saved sign-in (#710)" --body-file <scratchpad>/pr-710.md`

Body content:

```markdown
Closes #710

## Summary
The fix itself landed with #715 (#702): `FeedbackService._uploadImage` awaits `ensureSession()` before it reads the user id. As asked in the comment on #710, this PR checks the acceptance criteria and adds the missing tests:

- `feedback_service_image_test.dart`: a real Supabase client and a simulated server that refuses the saved guest sign-in with `refresh_token_not_found` (the deleted-guest case):
  - a report without a photo is sent with no sign-in; two reports with a photo sign in one new guest and upload into its folder;
  - when the new guest sign-in fails too, nothing is uploaded or inserted, and the next try succeeds without a restart;
  - a photo report sent while the refused renewal is still on its way never uploads into the deleted guest's folder, and the next try succeeds.
- `feedback_test.dart`: after a failed send the form keeps the text and the photo, and the retry sends both.
- `feedback_service.dart`: doc comment only (#710 next to the session pre-flight).

Both new test files were checked against the bug: removing `await _ensureSession();` makes the service tests fail with "No signed-in user to own the report image upload"; clearing the form on error makes the widget test fail.

Not changed: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (no screen changes), goldens.

Observation, not fixed here: `AuthService.ensureSession()` treats an expired saved session as signed in, so a photo report sent during the start-up renewal can fail once before the next try works (covered by the third test).

## Verification
- `flutter analyze lib test`: <result>
- `flutter test --exclude-tags golden`: <N> passed
- `flutter test`: <result>

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Fill the three `<result>` / `<N>` values from Steps 2 and 3 before creating the PR.

- [ ] **Step 9: A9 — comment on the issue and release the claim**

Run: `gh issue comment 710 --repo Maortz/allergy-detector --body "Opened <PR url>. The fix landed with #715; this PR adds the tests for a saved sign-in the server refuses, followed by a report with a photo, and for the form keeping text and photo after a failed send. _Generated by [Claude Code](https://claude.com/claude-code)_"`

Run: `gh issue edit 710 --repo Maortz/allergy-detector --remove-label agent-in-progress`

Return `PR_OPENED <url>`.

## Risks

- **No `lib/` behaviour change.** If a reviewer expects one, the answer is #715 plus the third test's observation. Hardening `ensureSession()` for an expired session touches every caller and `auth_service.dart`, which open PR #728 also edits; leave it for a separate issue.
- **Open PR #728** changes `app/lib/services/auth_service.dart` (account deletion). The new tests run the real `AuthService.ensureSession()`; if #728 merges first and changes it, rerun Task 1's tests after any rebase the review-response agent does.
- **gotrue upgrades:** the tests depend on gotrue reading the error `code` when `x-supabase-api-version: 2024-01-01` is present and on `recoverSession` refreshing only with `autoRefreshToken: true` (gotrue 2.27.3). A `pubspec.lock` bump that changes this would show up as a failure in `_refuseRenewal`.
- **Auto-refresh ticker:** `autoRefreshToken: true` starts gotrue's periodic ticker; `addTearDown(client.dispose)` stops it. These are plain `test()`s, not `testWidgets`, so a pending timer cannot fail them.
