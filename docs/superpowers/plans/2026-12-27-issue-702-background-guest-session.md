# Issue #702: The app opens at once; the guest session comes in the background — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Execute inline, task by task, in this session; do NOT spawn sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking. Run every shell command as its own tool call (never `&&`/`;` chaining). `<repo>` is the repository root: substitute your checkout path when running a command, but keep writing `<repo>` in anything you commit or publish. The branch `agent/issue-702-background-guest-session` already exists and is checked out (A3 done); start at Task 1.

**Goal:** `main()` no longer awaits the anonymous sign-in before `runApp`: the first screen is drawn at once, the guest session is created in the background exactly once (also when a screen asks for it at the same time), and every write that needs it still waits for it.

**Architecture:** Three small changes. (1) `AuthService` shares its in-flight anonymous sign-in across every `AuthService` built on the same auth client (today the memo is per instance, and screens build their own instances, so a write during the start-up sign-in would create a second guest), and gains `bootstrapSession()`, a never-throwing fire-and-forget wrapper. (2) `main.dart` gets a top-level `startApp(client, {run})` that starts `bootstrapSession()` unawaited and calls `run(const MyApp())` at once; `main()` calls it after `Supabase.initialize`. (3) `FeedbackService` awaits the session before an image upload (the one write that reads the user id without a #175 pre-flight; until now it relied on `main()` having waited). `AppShell` is not touched (PR #695 rewrites it).

**Tech Stack:** Flutter/Dart, `supabase_flutter` 2.18 (gotrue), `http` (fake clients in tests), `flutter_test`.

**Spec:** GitHub issue #702 (acceptance criteria below). Related: #175 (pre-flight before a privileged write, documented on `AuthService`), #79 (anonymous session), #692 / PR #695 (open the shell without waiting for the catalog; NOT merged, this plan works on master only).

Issue #702 acceptance criteria (verbatim):
- No network request is awaited before `runApp`
- A returning user without a session gets into the app at once, with the saved allergens (with #692)
- The first start shows the spinner, and then the existing error screen with "נסה שוב" when the server does not answer
- The guest session is still created at startup, once, also when a screen asks for it at the same time. A write that needs it still waits for it (#175)
- When the session arrives after the first screen, everything that needs it works without a restart
- A test covers a sign-in request that never answers

Out of scope: refreshing the admin flag when the account changes (#673); the catalog wait inside `AppShell` (#692 / PR #695).

How master meets each criterion after this plan:
- AC1: `startApp` calls `run` synchronously; `Supabase.initialize` only restores a saved session from the device (`SupabaseAuth.initialize` → `setInitialSession`, no request). Task 2.
- AC2: the auth wait is gone (Task 2). The remaining wait, the catalog fetch inside `AppShell`, is #692 (see Risks).
- AC3: `AppShell` is now reached at once and shows its spinner; `AllergenService.fetchAllergens` gives up after 3 attempts of 15 s (≈ 46 s), which shows the existing error screen with "נסה שוב" for a user who has not finished onboarding. Unchanged code, pinned by a new test in Task 2.
- AC4: one shared in-flight sign-in per auth client (Task 1); `ProductService.addProduct` and `CommunityReviewController` already await `ensureSession` (#175); `FeedbackService` image uploads now do too (Task 3).
- AC5: every consumer reads `client.auth.currentUser` at call time (`ProfileService`, `MyReviewsService`, `FeedbackService`, `AuthService`), and Settings' account card listens to `AccountAuth.accountChanges` (gotrue `onAuthStateChange`). Pinned by Task 1 and Task 2 tests ("a session that arrives later is seen by a new AuthService", "the image report waits and uploads to the new guest's folder").
- AC6: Task 2 "opens the app at once when the sign-in never answers".

## Global Constraints

- No network request is awaited between `WidgetsFlutterBinding.ensureInitialized()` and `runApp` other than `Supabase.initialize` (local-storage only).
- `AuthService.bootstrapSession()` never throws and never rejects; a failure is only logged with `debugPrint` (same message style as today: `'Anonymous session bootstrap failed; continuing no-auth: $e\n$st'`).
- `AuthService.ensureSession()` keeps its contract: resolves to the existing user with no request when a session exists; otherwise one sign-in shared by every caller on that auth client until it settles; the memo is cleared when it settles so a later call retries after a failure.
- The shared memo is keyed on the `GoTrueClient` (`_client.auth`), held in a `static final Expando<Future<User>>`, so tests with their own `SupabaseClient` never share state.
- Do not edit `AppShell`, `_AppShellState`, `MainContainer`, `ProductService` or `CommunityReviewController` (open PRs #695, #711, #697, #694, #696 edit them).
- In `main.dart`, the only import change is adding exactly `import 'dart:async';` followed by one blank line as the first line of the file (PR #695 adds the identical line, so the two merge cleanly).
- Business logic stays out of widgets; idiomatic Dart, `const` where possible; no UI change, so no theme tokens, Hebrew copy or goldens are touched.
- Commit footer: `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`.

## Review Focus

1. **The sign-in request never answers:** the app must still open, and a write started meanwhile must keep waiting (not fail, not send a second sign-up). Pinned by Task 2 "opens the app at once when the sign-in never answers" and Task 1 "a second AuthService joins the sign-in in flight".
2. **A screen asks for the session while the start-up sign-in is in flight:** exactly one `POST /auth/v1/signup`, both callers get the same user. Pinned by Task 2 "a write during the start-up sign-in shares it".
3. **The start-up sign-in fails (500 / offline):** no uncaught async error, the app stays open, and the next `ensureSession` retries with a new request. Pinned by Task 1 "bootstrapSession swallows a failure and a later ensureSession retries".
4. **A start with a saved session:** no sign-up request at all. Pinned by Task 2 "a start with a session sends no sign-up".
5. **An image report sent before the guest session exists:** waits for the session and uploads to the new guest's folder instead of failing with "No signed-in user". Pinned by Task 3 "an image report sent during the guest sign-in waits for it".

## Risks

- **PR #695 (#692) also edits `app/lib/main.dart`.** It adds `import 'dart:async';` at the top (identical to this plan's addition, clean merge) and rewrites `AppShell` / `_AppShellState` (lines 116+); this plan edits only `main()` (lines 24-44) and adds `startApp` directly below it, before `class MyApp`. Expect no textual conflict; if one appears in the import block or around `main()`, keep both sides (this PR's `main()`/`startApp`, #695's `AppShell`). No other open PR touches `main.dart`, `auth_service.dart` or `feedback_service.dart` (checked #712, #711, #697, #696, #695, #694, #691, #689, #396).
- **AC2 is only partly met on master.** A returning user without a session no longer waits for the sign-in, but `AppShell` still awaits `AllergenService.fetchAllergens` (up to ≈ 46 s on a hanging connection) before the first real screen; PR #695 removes that wait. Note this in the PR body; do not try to fix it here.
- **Admin flag.** On master `AppShell` reads `profiles.is_admin` once, after the catalog. A brand-new guest is never an admin, so reading it before the guest session exists (returns `false` with no user) changes nothing. A restored session is in place before `runApp`, so admins are unaffected. Refreshing it on account change is #673.
- **Fake clock over a real `SupabaseClient` (Task 2, AC3 test).** The PostgREST request goes through the injected never-answering `http.Client`; the `.timeout` and retry delays are timers in the `testWidgets` fake-async zone, so `tester.pump(duration)` drives them. Build the client inside the test body. If the test still cannot complete for a framework reason (not a product bug), replace only that test with a `fetchWithRetry` test whose query is `() => Completer<List<Object?>>().future.timeout(AllergenService.perAttemptTimeout)` and say so in the PR body.
- **`FeedbackService` constructor gains a parameter.** `RecordingFeedbackService` (`app/test/helpers/recording_feedback_service.dart`) calls `super(_FakeSupabaseClient())`; the new default closure is lazy, so it is never invoked there.

## File Structure

- Modify `app/lib/services/auth_service.dart` — shared in-flight sign-in per auth client; new `bootstrapSession()`; doc updates.
- Create `app/test/helpers/held_sign_up_client.dart` — fake `http.Client` that holds or fails the anonymous sign-up, plus a `SupabaseClient` factory for it.
- Create `app/test/unit/services/auth_service_bootstrap_test.dart` — Task 1 tests.
- Modify `app/lib/main.dart` — `main()` calls new top-level `startApp`.
- Create `app/test/unit/start_app_test.dart` — Task 2 tests.
- Modify `app/test/unit/services/allergen_service_test.dart` — one AC3 test.
- Modify `app/lib/services/feedback_service.dart` — session pre-flight before an image upload.
- Modify `app/test/unit/services/feedback_service_image_test.dart` — inject a no-op pre-flight in `_serviceWith`; one new test.

---

### Task 1: One shared guest sign-in per auth client, and a background bootstrap

**Files:**
- Create: `app/test/helpers/held_sign_up_client.dart`
- Create: `app/test/unit/services/auth_service_bootstrap_test.dart`
- Modify: `app/lib/services/auth_service.dart:80-84` (memo field), `:179-203` (`ensureSession`), add `bootstrapSession()` after `ensureSession`

**Interfaces:**
- Produces (test helper, `app/test/helpers/held_sign_up_client.dart`):
  - `class HeldSignUpClient extends http.BaseClient` with `HeldSignUpClient({Future<http.StreamedResponse> Function(http.BaseRequest request)? other})`, `int signUps`, `int failNextSignUps`, `bool get hasHeldSignUp`, `void release()`.
  - `SupabaseClient heldSignUpSupabase(HeldSignUpClient httpClient)` — registers `addTearDown(client.dispose)`.
- Produces (production): `Future<void> AuthService.bootstrapSession()`; `AuthService.ensureSession()` unchanged signature (`Future<User>`), now shared across instances.

- [ ] **Step 1: Write the test helper**

```dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'anonymous_signup_response.dart';

/// Holds gotrue's anonymous sign-up until [release], or answers it 500
/// while [failNextSignUps] > 0 (#702). Every other request goes to [other]
/// (default 404).
class HeldSignUpClient extends http.BaseClient {
  HeldSignUpClient({this.other});

  final Future<http.StreamedResponse> Function(http.BaseRequest request)? other;

  /// Sign-up requests received so far.
  int signUps = 0;

  /// The next this-many sign-ups are answered HTTP 500.
  int failNextSignUps = 0;

  final List<(http.BaseRequest, Completer<http.StreamedResponse>)> _held = [];

  bool get hasHeldSignUp => _held.isNotEmpty;

  /// Answers every held sign-up with the `anon-user-1` session.
  void release() {
    for (final (request, answer) in _held) {
      answer.complete(anonymousSignUpResponse(request));
    }
    _held.clear();
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (request.method == 'POST' && request.url.path == anonymousSignUpPath) {
      signUps++;
      if (failNextSignUps > 0) {
        failNextSignUps--;
        return Future.value(http.StreamedResponse(
          Stream.value(utf8.encode('{"msg":"down"}')),
          500,
          request: request,
          headers: const {'content-type': 'application/json'},
        ));
      }
      final answer = Completer<http.StreamedResponse>();
      _held.add((request, answer));
      return answer.future;
    }
    final fallback = other;
    if (fallback != null) return fallback(request);
    return Future.value(http.StreamedResponse(
      Stream.value(utf8.encode('{"msg":"not stubbed"}')),
      404,
      request: request,
      headers: const {'content-type': 'application/json'},
    ));
  }
}

/// A [SupabaseClient] on [httpClient], disposed at tear-down.
SupabaseClient heldSignUpSupabase(HeldSignUpClient httpClient) {
  final client = SupabaseClient(
    'http://localhost',
    'anon-key',
    httpClient: httpClient,
    authOptions: const AuthClientOptions(
      autoRefreshToken: false,
      authFlowType: AuthFlowType.implicit,
    ),
  );
  addTearDown(client.dispose);
  return client;
}
```

- [ ] **Step 2: Write the failing tests** in `app/test/unit/services/auth_service_bootstrap_test.dart`, group `'AuthService guest sign-in (#702)'`:

```dart
test('a second AuthService joins the sign-in in flight', () async {
  final stub = HeldSignUpClient();
  final client = heldSignUpSupabase(stub);

  final first = AuthService(client).ensureSession();
  await pumpEventQueue();
  final second = AuthService(client).ensureSession();
  await pumpEventQueue();

  expect(stub.signUps, 1);
  stub.release();
  expect((await first).id, 'anon-user-1');
  expect((await second).id, 'anon-user-1');
  expect(stub.signUps, 1);
});

test('a session that arrives later is seen by a new AuthService', () async {
  final stub = HeldSignUpClient();
  final client = heldSignUpSupabase(stub);
  final pending = AuthService(client).ensureSession();
  await pumpEventQueue();
  stub.release();
  await pending;

  final later = AuthService(client);
  expect(later.isAuthenticated, isTrue);
  expect(later.currentUserId, 'anon-user-1');
  expect((await later.ensureSession()).id, 'anon-user-1');
  expect(stub.signUps, 1);
});

test('bootstrapSession swallows a failure and a later ensureSession retries',
    () async {
  final stub = HeldSignUpClient()..failNextSignUps = 1;
  final client = heldSignUpSupabase(stub);

  await expectLater(AuthService(client).bootstrapSession(), completes);
  expect(AuthService(client).isAuthenticated, isFalse);

  final retry = AuthService(client).ensureSession();
  await pumpEventQueue();
  expect(stub.signUps, 2);
  stub.release();
  expect((await retry).id, 'anon-user-1');
});

test('clients do not share a sign-in', () async {
  final httpA = HeldSignUpClient();
  final httpB = HeldSignUpClient();
  unawaited(AuthService(heldSignUpSupabase(httpA)).ensureSession());
  unawaited(AuthService(heldSignUpSupabase(httpB)).ensureSession());
  await pumpEventQueue();
  expect(httpA.signUps, 1);
  expect(httpB.signUps, 1);
});
```

Imports: `dart:async`, `package:app/services/auth_service.dart`, `package:flutter_test/flutter_test.dart`, `../../helpers/held_sign_up_client.dart`.

- [ ] **Step 3: Run the tests to see them fail**

Run: `env -C <repo>/app flutter test test/unit/services/auth_service_bootstrap_test.dart`
Expected: compile error "The method 'bootstrapSession' isn't defined for the type 'AuthService'".

- [ ] **Step 4: Implement in `app/lib/services/auth_service.dart`**

  - Replace the instance field `Future<User>? _ensureSessionInFlight;` with `static final Expando<Future<User>> _signInsInFlight = Expando<Future<User>>('anonymous sign-in in flight');` and rewrite its doc comment: in-flight anonymous sign-in per auth client, shared by every `AuthService` on that client (screens build their own instances, so a write during the start-up sign-in must join it rather than create a second guest, #702); cleared when it settles so a later call retries.
  - `ensureSession()`: same early return for an existing session; otherwise `final auth = _auth; return _signInsInFlight[auth] ??= _signInAnonymously().whenComplete(() => _signInsInFlight[auth] = null);`. Update its doc: "Concurrent calls share one sign-in per auth client, across `AuthService` instances (#702)".
  - Add `Future<void> bootstrapSession() async` right after `ensureSession`: `try { await ensureSession(); } catch (e, st) { debugPrint('Anonymous session bootstrap failed; continuing no-auth: $e\n$st'); }`. Doc: started by `startApp` without awaiting so the first screen never waits for the network (#702); never throws; a failure leaves the app in the no-auth path and the next privileged write's pre-flight retries (#175).
  - Add `import 'package:flutter/foundation.dart' show debugPrint;`.
  - In the class doc's "Pre-flight before a privileged write (issue #175)" section, change "Startup calls [ensureSession] but must not block the UI on it, so if the network is down at launch the app keeps running with no session." to "Startup calls [bootstrapSession] without awaiting it (#702), so the first screen is drawn before the session exists and, if the network is down or hangs, the app keeps running with no session."

- [ ] **Step 5: Run the tests to see them pass**

Run: `env -C <repo>/app flutter test test/unit/services/auth_service_bootstrap_test.dart`
Expected: All tests passed.

Run: `env -C <repo>/app flutter test test/unit/services/auth_service_email_code_test.dart`
Expected: All tests passed (unchanged behaviour per instance).

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/services/auth_service.dart app/test/helpers/held_sign_up_client.dart app/test/unit/services/auth_service_bootstrap_test.dart
```
```bash
git -C <repo> commit -m "fix(start): one shared guest sign-in per client, started in the background (#702)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: `main()` draws the first screen at once

**Files:**
- Modify: `app/lib/main.dart:1` (import), `:24-44` (`main()`), add `startApp` between `main()` and `class MyApp`
- Create: `app/test/unit/start_app_test.dart`
- Modify: `app/test/unit/services/allergen_service_test.dart` (one test appended inside the existing `fetchWithRetry` group's file `main()`, in a new group)

**Interfaces:**
- Consumes: `AuthService.bootstrapSession()` (Task 1); `HeldSignUpClient`, `heldSignUpSupabase` (Task 1 helper).
- Produces: `void startApp(SupabaseClient client, {void Function(Widget app) run = runApp})` in `app/lib/main.dart`.

- [ ] **Step 1: Write the failing tests** in `app/test/unit/start_app_test.dart`, group `'startApp (#702)'`. Imports: `package:app/main.dart`, `package:app/services/auth_service.dart`, `package:flutter/widgets.dart`, `package:flutter_test/flutter_test.dart`, `../helpers/held_sign_up_client.dart`.

```dart
test('opens the app at once when the sign-in never answers', () async {
  final stub = HeldSignUpClient();
  final client = heldSignUpSupabase(stub);
  Widget? started;

  startApp(client, run: (app) => started = app);

  expect(started, isA<MyApp>()); // before any await
  await pumpEventQueue();
  expect(stub.signUps, 1);
  expect(stub.hasHeldSignUp, isTrue);

  // A write's pre-flight keeps waiting for the same sign-in.
  var writeReady = false;
  AuthService(client).ensureSession().then((_) => writeReady = true);
  await pumpEventQueue();
  expect(writeReady, isFalse);
  expect(stub.signUps, 1);
});

test('a write during the start-up sign-in shares it', () async {
  final stub = HeldSignUpClient();
  final client = heldSignUpSupabase(stub);
  startApp(client, run: (_) {});
  await pumpEventQueue();

  final write = AuthService(client).ensureSession();
  await pumpEventQueue();
  stub.release();

  expect((await write).id, 'anon-user-1');
  expect(client.auth.currentUser?.id, 'anon-user-1');
  expect(stub.signUps, 1);
});

test('a failed start-up sign-in still opens the app', () async {
  final stub = HeldSignUpClient()..failNextSignUps = 1;
  final client = heldSignUpSupabase(stub);
  Widget? started;

  startApp(client, run: (app) => started = app);
  await pumpEventQueue();

  expect(started, isA<MyApp>());
  expect(stub.signUps, 1);
  expect(client.auth.currentSession, isNull);
});

test('a start with a session sends no sign-up', () async {
  final stub = HeldSignUpClient();
  final client = heldSignUpSupabase(stub);
  final first = AuthService(client).ensureSession();
  await pumpEventQueue();
  stub.release();
  await first;

  startApp(client, run: (_) {});
  await pumpEventQueue();

  expect(stub.signUps, 1);
});
```

- [ ] **Step 2: Write the AC3 test** in `app/test/unit/services/allergen_service_test.dart`, new group `'AllergenService.fetchAllergens against a server that never answers (#702)'`. Use `testWidgets` for its fake clock (`fake_async` is not a direct dependency of the app and `pubspec.yaml` is not to be touched). Add the imports the file lacks: `dart:async`, `package:http/http.dart' as http`, `package:supabase_flutter/supabase_flutter.dart`.

```dart
testWidgets('gives up with AllergenLoadException, so the first start leaves '
    'the spinner for the "נסה שוב" error screen', (tester) async {
  final client = SupabaseClient(
    'http://localhost',
    'anon-key',
    httpClient: _NeverAnswers(),
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  Object? error;
  AllergenService(client).fetchAllergens().then(
        (_) {},
        onError: (Object e) => error = e,
      );

  await tester.pump(const Duration(seconds: 45));
  expect(error, isNull); // 3 × 15 s + 0.4 s + 0.8 s back-off not yet over
  await tester.pump(const Duration(seconds: 2));
  expect(error, isA<AllergenLoadException>());
  expect('$error', contains('TimeoutException'));
});
```

with a file-private `class _NeverAnswers extends http.BaseClient { @override Future<http.StreamedResponse> send(http.BaseRequest request) => Completer<http.StreamedResponse>().future; }`. If `http` already names something in that file, use another prefix. See Risks for the fallback if the fake clock cannot drive the client.

- [ ] **Step 3: Run the tests to see them fail**

Run: `env -C <repo>/app flutter test test/unit/start_app_test.dart`
Expected: compile error "Method not found: 'startApp'".

Run: `env -C <repo>/app flutter test test/unit/services/allergen_service_test.dart`
Expected: PASS (this test pins existing behaviour; if it fails, the failure is a test-harness problem, see Risks).

- [ ] **Step 4: Implement in `app/lib/main.dart`**

  - Insert `import 'dart:async';` plus one blank line as the first lines of the file.
  - `main()` keeps `WidgetsFlutterBinding.ensureInitialized()`, `AppFonts.configure()`, the two `String.fromEnvironment` reads and `await Supabase.initialize(...)`; replace the comment + `try/await ensureSession/catch` block and the `runApp(const MyApp());` line with one call: `startApp(Supabase.instance.client);`.
  - Add, directly after `main()`:

```dart
/// Draws the first screen at once and creates the guest session in the
/// background (#702).
///
/// The anonymous session (issue #79) gives every install a stable
/// `auth.uid()` for the RLS-protected user tables, but no screen may wait for
/// it: on a connection that hangs, the request would never answer. Screens
/// read the session when they need it, and every write that needs one awaits
/// [AuthService.ensureSession] first (#175), joining this sign-in while it is
/// in flight. [run] is [runApp]; tests pass their own.
void startApp(SupabaseClient client, {void Function(Widget app) run = runApp}) {
  unawaited(AuthService(client).bootstrapSession());
  run(const MyApp());
}
```

- [ ] **Step 5: Run the tests to see them pass**

Run: `env -C <repo>/app flutter test test/unit/start_app_test.dart`
Expected: All tests passed.

Run: `env -C <repo>/app flutter test test/unit/services/allergen_service_test.dart`
Expected: All tests passed.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/main.dart app/test/unit/start_app_test.dart app/test/unit/services/allergen_service_test.dart
```
```bash
git -C <repo> commit -m "fix(start): draw the first screen before the guest sign-in answers (#702)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 3: An image report waits for the guest session

**Files:**
- Modify: `app/lib/services/feedback_service.dart:13-18` (constructor/fields), `:59-81` (`_uploadImage`), class/method docs
- Modify: `app/test/unit/services/feedback_service_image_test.dart:45-57` (`_serviceWith`), plus one new test

**Interfaces:**
- Consumes: `AuthService.ensureSession()` (Task 1, shared sign-in); `HeldSignUpClient({other})`, `heldSignUpSupabase` (Task 1 helper).
- Produces: `FeedbackService(SupabaseClient client, {String? Function()? currentUserId, Future<void> Function()? ensureSession})`.

- [ ] **Step 1: Update the test helper and write the failing test** in `app/test/unit/services/feedback_service_image_test.dart`:
  - `_serviceWith(...)` passes `ensureSession: () async {}` to `FeedbackService` (these tests inject the user id and send no auth request).
  - New test inside the existing group (imports `package:app/services/auth_service.dart` and `../../helpers/held_sign_up_client.dart`):

```dart
test('an image report sent during the guest sign-in waits for it and '
    'uploads to the new guest folder (#702)', () async {
  final recording = _RecordingHttpClient();
  final stub = HeldSignUpClient(other: recording.send);
  final client = heldSignUpSupabase(stub);
  unawaited(AuthService(client).bootstrapSession()); // the start-up sign-in

  final submit = FeedbackService(client).submitFeedback(
    productId: 'p1',
    type: 'image_mismatch',
    message: '',
    image: _image(),
  );
  await pumpEventQueue();
  expect(recording.requests, isEmpty);
  expect(stub.signUps, 1);

  stub.release();
  await submit;

  expect(stub.signUps, 1);
  final upload = recording.requests.first;
  expect(
    upload.url.path,
    matches(RegExp(r'^/storage/v1/object/report-images/anon-user-1/\d+\.jpeg$')),
  );
});
```

(add `import 'dart:async';` for `unawaited`).

- [ ] **Step 2: Run the test to see it fail**

Run: `env -C <repo>/app flutter test test/unit/services/feedback_service_image_test.dart`
Expected: compile error "No named parameter with the name 'ensureSession'".

- [ ] **Step 3: Implement in `app/lib/services/feedback_service.dart`**
  - New field `final Future<void> Function() _ensureSession;` with doc: makes sure a session exists before an upload that needs the user id (#175); the guest session may still be on its way at start-up (#702). Defaults to `AuthService.ensureSession` on the client; tests inject one.
  - Constructor: `FeedbackService(this._client, {String? Function()? currentUserId, Future<void> Function()? ensureSession})`, initializer adds `_ensureSession = ensureSession ?? (() => AuthService(_client).ensureSession())` (lazy: never runs unless an image is uploaded). Import `auth_service.dart`.
  - `_uploadImage`: order becomes read bytes → sniff (throw `UnsupportedReportImageException` as today, still before any request) → `await _ensureSession();` → read `_currentUserId()` and throw the existing `StateError` when null → strip → upload. Move the user-id read below the sniff accordingly.
  - `submitFeedback` doc: add "With an [image], first waits for the session (#702) and fails like any Supabase error if none can be created."

- [ ] **Step 4: Run the tests to see them pass**

Run: `env -C <repo>/app flutter test test/unit/services/feedback_service_image_test.dart`
Expected: All tests passed (the existing "without a signed-in user ... before any request" and the unsupported-format tests still send no request).

Run: `env -C <repo>/app flutter test test/unit/services/feedback_service_test.dart`
Expected: All tests passed.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/feedback_service.dart app/test/unit/services/feedback_service_image_test.dart
```
```bash
git -C <repo> commit -m "fix(report): an image report waits for the guest session (#702)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 4: Full verification

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get` — Expected: "Got dependencies!" (or no changes).
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] **Step 3:** Run: `env -C <repo>/app flutter test` — Expected: all tests pass. If only `golden`-tagged tests fail and the local Flutter is not 3.47.7 on Linux, confirm with `env -C <repo>/app flutter test --exclude-tags golden` (CI's blocking step) and note it in the PR; this change alters no golden, so regenerate none.
- [ ] **Step 4:** Run: `env -C <repo>/app flutter build web` — Expected: `✓ Built build/web`. Record the result for the PR body.
- [ ] **Step 5:** Run: `git -C <repo> grep -n -e "ensureSession()" -- app/lib/main.dart` — Expected: no output (`main()` no longer awaits the sign-in).

### Task 5: Spec index (A6) and path check

- [ ] **Step 1:** No screen's layout, copy or art changes (start-up order and a service pre-flight only), so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is left unchanged. Say so in the PR body.
- [ ] **Step 2:** Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` — Expected: no output.

### Task 6: Drift check (A7)

- [ ] **Step 1:** Run: `git -C <repo> fetch origin`
- [ ] **Step 2:** Run: `git -C <repo> log origin/master..HEAD --oneline` — Expected: only the plan commit and the three commits of Tasks 1-3. Any other commit → stop and return `STOPPED foreign commits on branch`.

### Task 7: Push and PR (A8)

- [ ] **Step 1:** Run: `git -C <repo> push -u origin agent/issue-702-background-guest-session`
- [ ] **Step 2:** Write the body below to a scratch file, then run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-702-background-guest-session --title "fix(start): the app opens before the guest sign-in answers (#702)" --body-file <scratch>/pr-702.md`

```markdown
Closes #702

## Change
- `main()` no longer awaits the anonymous sign-in: new `startApp` starts `AuthService.bootstrapSession()` without awaiting it and calls `runApp` at once. `Supabase.initialize` only restores a saved session from the device, so no network request is awaited before `runApp`.
- `AuthService.ensureSession` shares one in-flight sign-in per auth client across every `AuthService` instance (screens build their own), so a write during the start-up sign-in joins it instead of creating a second guest. `bootstrapSession()` never throws; a failure leaves the app in the no-auth path and the next write's pre-flight retries (#175).
- `FeedbackService` waits for the session before uploading a report image (the one write that read the user id without a #175 pre-flight).
- First start: `AppShell` now appears at once with its spinner; a catalog that never answers ends after 3 × 15 s in the existing error screen with "נסה שוב" (pinned by a test, code unchanged).

Not in this PR: a returning user without a session still waits for the allergen catalog inside `AppShell`; that wait is removed by #692 / PR #695. Admin-flag refresh on account change is #673. No screen changes, so `index.md` and goldens are unchanged.

Note: PR #695 also edits `app/lib/main.dart` (the same `import 'dart:async';` line, and `AppShell`); this PR changes only `main()` and adds `startApp`.

## Verification
- `flutter analyze lib test`: <result>
- `flutter test`: <result>
- `flutter build web`: <result>
- Goldens: none changed.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Replace each `<result>` with the actual outcome from Task 4.

### Task 8: Hand back (A9)

- [ ] **Step 1:** Run: `gh issue comment 702 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: the app draws its first screen at once and creates the guest session in the background, once per client (writes join it). The remaining catalog wait for a returning user is #692 / PR #695."`
- [ ] **Step 2:** Run: `gh issue edit 702 --repo Maortz/allergy-detector --remove-label agent-in-progress`
