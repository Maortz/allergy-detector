# Issue #738: ensureSession renews an expired saved session before treating it as signed in — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

> **Pipeline execution agent:** `<repo>` stands for the repository root (your checkout). Substitute your real path when you run a command, but never write it into anything committed or published (code, docs, commit messages, PR body, issue comments). Run ONE shell command per tool call: no `&&`, `;` or `|` chaining. Flutter/Dart commands run as `env -C <repo>/app flutter ...` (never `cd app`). The branch `agent/issue-738-renew-expired-session` already exists and holds this plan as its first commit (A3 done); execution starts at Task 1. Commit footer for every commit: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

**Goal:** A photo report (and every other privileged write) sent while the saved sign-in is expired succeeds on the first try: `AuthService.ensureSession()` renews an expired session first, and when the server refuses the renewal it signs in the shared new guest instead of returning the dead session.

**Architecture:** One change in `AuthService.ensureSession()` (`app/lib/services/auth_service.dart`). A live session still returns at once; no session still joins/starts the shared anonymous sign-in (#702). New: an expired session (`Session.isExpired`, gotrue's 30 s margin included) is renewed through `GoTrueClient.getSession()` (gotrue's own de-duplicated refresh, the same call `SupabaseClient` makes before every Storage/PostgREST request), bounded by `signInTimeout`. If the renewal fails and gotrue has removed the session (the server refused it: `refresh_token_not_found` and every other non-retryable answer), fall back to the shared anonymous sign-in. If gotrue kept the session (a retryable/network failure), rethrow: the write fails and the account is kept, exactly as before.

**Tech Stack:** Flutter / Dart, `flutter_test`, `supabase_flutter` (locked: gotrue 2.27.3, supabase 2.16.5), `http` fakes.

**Spec:** GitHub issue #738 (body: "Suggested fix"); background in `docs/superpowers/plans/2026-12-27-issue-710-photo-report-refused-sign-in.md` ("Facts the tests rely on").

## Acceptance criteria (from #738) and where each is met

| Criterion | Covered by |
| --- | --- |
| `ensureSession` refreshes an expired current session first | Task 1, test "renews it and keeps the same user, without a new guest" |
| When the server refuses the renewal, it falls back to the shared anonymous sign-in | Task 1, tests "a renewal the server refuses ..." and "concurrent calls share ..." |
| The first photo report succeeds; the third #710 test expects success on the first try | Task 2 |

## Product-behaviour decision (no new decision needed)

A **registered** (email) account whose renewal the server refuses ends up as a new guest. This is not new: gotrue already removes a refused session (`signedOut` event), and on master the very next `ensureSession()` call (the next write's pre-flight) signs in a guest; `AuthService.signOut()` and `deleteAccount()` do the same on purpose. This change only removes the one failed write in between. A renewal that fails on the network keeps the session (account kept, write fails, as today). Both are pinned by tests in Task 1.

## Global Constraints

- One shell command per tool call; never chain with `&&`. Flutter commands: `env -C <repo>/app flutter ...`.
- `flutter analyze lib test` must report 0 issues; `flutter test` must be all green (CI runs `--exclude-tags golden`).
- No new dependencies. No UI, copy, theme or golden changes (service fix only; Hebrew RTL UI untouched).
- `ensureSession()` keeps its signature `Future<User> ensureSession()` and stays non-`async` on the live/no-session paths (callers rely on the shared sign-in being started synchronously, see `auth_service_bootstrap_test.dart`).
- In `auth_service.dart` edit only the class doc line about idempotence (around line 73) and the `ensureSession` doc + body (lines 212-241) plus new private helpers directly after it. Do not touch lines 79-90 (open PR #736 inserts `tryLive()` right after the constructor).
- Write `<repo>` for the repository root in everything committed or published; never an absolute local path.

## Facts the code relies on (checked in the pub cache, gotrue 2.27.3)

- `GoTrueClient.getSession()` returns `null` with no session, the session as-is when not expired, else refreshes through `_callRefreshToken` (de-duplicated per refresh token, so concurrent callers and `SupabaseClient`'s own pre-request `getSession()` share one `/auth/v1/token` request). On `AuthException` it returns the current session if it is still inside its real validity window, otherwise rethrows.
- On a non-retryable refresh error (any 4xx such as `refresh_token_not_found`), gotrue removes the session (`currentSession == null`) and emits `signedOut` before rethrowing. On `AuthRetryableFetchException` (network error or 5xx) it keeps the session and adds the error to `onAuthStateChange`; it first retries with real-time backoff (200, 400, 800, 1600, 3200 ms) while under 10 s, so a network-down refresh takes about 6 s of real time to fail.
- `getSession()` ignores `autoRefreshToken`; only `recoverSession` drops an expired session locally when it is `false`.
- Session expiry comes from the access token JWT `exp` (payload decoded, signature unchecked). Tests whose access token is not a JWT (`auth_service_email_code_test.dart`) have `expiresAt == null`, so `isExpired` is false and they are unaffected.

## Review Focus

1. **Two writes at once with an expired, refused session** (e.g. a photo report and a review approval): must make one `/token` request and one new guest, not two guests. Pinned by Task 1 "concurrent calls share the refused renewal and the one new guest".
2. **Offline with an expired registered session:** must not replace the account with a guest; the write fails and the next one retries. Pinned by Task 1 "a renewal that fails on the network keeps the saved session and signs in no guest".
3. **A renewal that never answers:** the write's pre-flight must still give up after `signInTimeout` (#702 contract) and not create a guest. Pinned by Task 1 testWidgets "a renewal that never answers fails the caller after signInTimeout".
4. **A registered account whose renewal is refused:** ends up a guest on the first call (same end state as master's next call). Pinned by Task 1 "a registered account whose renewal is refused becomes a guest, as the next write did before".
5. **The photo never lands in the deleted guest's folder** and only one sign-up happens. Pinned by Task 2.

## File structure

| File | Change | Responsibility |
| --- | --- | --- |
| `app/lib/services/auth_service.dart` | Modify | `ensureSession` renews an expired session, falls back to the shared guest sign-in when the server refused it |
| `app/test/helpers/session_json.dart` | Create | `sessionJson(...)`: a gotrue session JSON with an unsigned JWT expiring at a chosen offset (shared by both test files) |
| `app/test/unit/services/auth_service_expired_session_test.dart` | Create | `AuthService.ensureSession` against a simulated `/token` endpoint |
| `app/test/unit/services/feedback_service_image_test.dart` | Modify | Use `sessionJson`; third #710 test expects success on the first try |

Open PRs checked on 2026-12-28 (#743, #742, #741, #740, #739, #737, #736, #735, #689, #396): only **#736** (`agent/issue-673-admin-flag-refresh`) touches `auth_service.dart`, adding `static AuthService? tryLive()` after the constructor (old lines 79-81). This plan's hunks are at old line 73 and 212-241, so no textual conflict is expected; if the branch conflicts after #736 merges, keep both sides. No other open PR touches the files above. No shared hotspot (`app/test/a11y/*`, `index.md`, `DD-<n>`, goldens) is changed.

---

### Task 1: `ensureSession` renews an expired session

**Files:**
- Create: `app/test/helpers/session_json.dart`
- Create: `app/test/unit/services/auth_service_expired_session_test.dart`
- Modify: `app/lib/services/auth_service.dart:73-74` (class doc), `:212-241` (`ensureSession` doc + body, new private helpers after it)

**Interfaces:**
- Consumes: `anonymousSignUpPath`, `anonymousSignUpResponse(http.BaseRequest)` from `app/test/helpers/anonymous_signup_response.dart` (answers guest `anon-user-1`); `AuthService.signInTimeout`.
- Produces: `String sessionJson({required String userId, required Duration expiresIn, bool anonymous = true, String? email, String refreshToken = 'saved-refresh'})` in `app/test/helpers/session_json.dart`, used by Task 2.

- [ ] **Step 1: Create the helper `app/test/helpers/session_json.dart`**

Move the body of `_savedGuestSessionJson()` from `feedback_service_image_test.dart` (lines 187-221) here, parameterised:

```dart
/// A gotrue session JSON for [userId] whose unsigned access token expires
/// [expiresIn] from now (negative: already expired). gotrue only decodes the
/// JWT payload, so the signature is a placeholder. Used as a saved session
/// (`setInitialSession`) and as a `/auth/v1/token` answer (#710, #738).
String sessionJson({
  required String userId,
  required Duration expiresIn,
  bool anonymous = true,
  String? email,
  String refreshToken = 'saved-refresh',
})
```

JWT payload: `sub: userId`, `role: 'authenticated'`, `is_anonymous: anonymous`, `exp` = now + `expiresIn` in seconds (plus `email` when non-null). Session map: `access_token`, `token_type: 'bearer'`, `expires_in: 3600`, `refresh_token: refreshToken`, `user` with `id`, `aud: 'authenticated'`, `role: 'authenticated'`, empty `app_metadata` / `user_metadata`, `created_at: '2026-12-24T00:00:00Z'`, `is_anonymous: anonymous`, and `'email': ?email`. Imports: `dart:convert` only.

- [ ] **Step 2: Write the failing tests `app/test/unit/services/auth_service_expired_session_test.dart`**

```dart
// Issue #738: ensureSession renews an expired saved session first, and signs
// in the shared new guest when the server refuses the renewal.
import 'dart:async';
import 'dart:convert';

import 'package:app/services/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/anonymous_signup_response.dart';
import '../../helpers/session_json.dart';

const _savedUserId = 'saved-user';

/// How the simulated server answers the token renewal.
enum _Renewal { renews, refuses, offline, hangs }

/// Answers `/auth/v1/token` per [renewal] and the anonymous sign-up with the
/// `anon-user-1` guest; counts both. Everything else is 404.
class _RenewalServer extends http.BaseClient {
  _RenewalServer(this.renewal, {this.email});

  final _Renewal renewal;

  /// The saved account's email; null for a guest.
  final String? email;

  int renewals = 0;
  int signUps = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final path = request.url.path;
    if (path == '/auth/v1/token') {
      renewals++;
      switch (renewal) {
        case _Renewal.renews:
          return _json(
            request,
            200,
            sessionJson(
              userId: _savedUserId,
              expiresIn: const Duration(hours: 1),
              anonymous: email == null,
              email: email,
              refreshToken: 'renewed-refresh',
            ),
          );
        case _Renewal.refuses:
          return _json(
            request,
            400,
            '{"code":"refresh_token_not_found",'
            '"message":"Invalid Refresh Token: Refresh Token Not Found"}',
          );
        case _Renewal.offline:
          throw http.ClientException('offline', request.url);
        case _Renewal.hangs:
          return Completer<http.StreamedResponse>().future;
      }
    }
    if (request.method == 'POST' && path == anonymousSignUpPath) {
      signUps++;
      return anonymousSignUpResponse(request);
    }
    return _json(request, 404, '{"msg":"not stubbed"}');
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

/// A client whose saved session for [_savedUserId] expired an hour ago, as
/// `supabase_flutter` restores it at start-up. [dispose] is false under
/// testWidgets' fake clock, where the dispose never finishes.
Future<SupabaseClient> _clientWithExpiredSession(
  _RenewalServer server, {
  bool dispose = true,
}) async {
  final client = SupabaseClient(
    'http://localhost',
    'anon-key',
    httpClient: server,
    authOptions: const AuthClientOptions(
      autoRefreshToken: false,
      authFlowType: AuthFlowType.implicit,
    ),
  );
  if (dispose) addTearDown(client.dispose);
  await client.auth.setInitialSession(
    sessionJson(
      userId: _savedUserId,
      expiresIn: const Duration(hours: -1),
      anonymous: server.email == null,
      email: server.email,
    ),
  );
  expect(client.auth.currentSession!.isExpired, isTrue);
  return client;
}

void main() {
  group('AuthService.ensureSession with an expired saved session (#738)', () {
    test('renews it and keeps the same user, without a new guest', () async {
      final server = _RenewalServer(_Renewal.renews);
      final client = await _clientWithExpiredSession(server);

      final user = await AuthService(client).ensureSession();

      expect(user.id, _savedUserId);
      expect(server.renewals, 1);
      expect(server.signUps, 0);
      expect(client.auth.currentSession!.isExpired, isFalse);
    });

    test('a renewal the server refuses signs in one new guest on the first '
        'call', () async {
      final server = _RenewalServer(_Renewal.refuses);
      final client = await _clientWithExpiredSession(server);

      final user = await AuthService(client).ensureSession();

      expect(user.id, 'anon-user-1');
      expect(server.renewals, 1);
      expect(server.signUps, 1);
      expect(client.auth.currentUser?.id, 'anon-user-1');
    });

    test('concurrent calls share the refused renewal and the one new guest',
        () async {
      final server = _RenewalServer(_Renewal.refuses);
      final client = await _clientWithExpiredSession(server);

      final users = await Future.wait([
        AuthService(client).ensureSession(),
        AuthService(client).ensureSession(),
      ]);

      expect(users.map((u) => u.id), everyElement('anon-user-1'));
      expect(server.renewals, 1);
      expect(server.signUps, 1);
    });

    test('a registered account whose renewal is refused becomes a guest, as '
        'the next write did before', () async {
      final server = _RenewalServer(_Renewal.refuses, email: 'dana@example.com');
      final client = await _clientWithExpiredSession(server);
      expect(AuthService(client).isRegistered, isTrue);

      final user = await AuthService(client).ensureSession();

      expect(user.id, 'anon-user-1');
      expect(user.isAnonymous, isTrue);
      expect(AuthService(client).isRegistered, isFalse);
    });

    test('a renewal that fails on the network keeps the saved session and '
        'signs in no guest', () async {
      final server = _RenewalServer(_Renewal.offline, email: 'dana@example.com');
      final client = await _clientWithExpiredSession(server);
      // gotrue reports a retryable refresh failure on this stream.
      final events = client.auth.onAuthStateChange.listen(
        (_) {},
        onError: (Object _) {},
      );
      addTearDown(events.cancel);

      // gotrue retries the refresh with real-time backoff for about 6 s.
      await expectLater(
        AuthService(client).ensureSession(),
        throwsA(isA<AuthRetryableFetchException>()),
      );

      expect(server.signUps, 0);
      expect(client.auth.currentUser?.id, _savedUserId);
      expect(AuthService(client).isRegistered, isTrue);
    }, timeout: const Timeout(Duration(seconds: 30)));

    testWidgets('a renewal that never answers fails the caller after '
        'signInTimeout', (tester) async {
      final server = _RenewalServer(_Renewal.hangs);
      final client = await _clientWithExpiredSession(server, dispose: false);
      Object? error;
      AuthService(client).ensureSession().then<void>(
        (_) {},
        onError: (Object e) {
          error = e;
        },
      );
      await tester.pump();
      expect(server.renewals, 1);

      await tester.pump(AuthService.signInTimeout - const Duration(seconds: 1));
      expect(error, isNull);
      await tester.pump(const Duration(seconds: 2));
      expect(error, isA<TimeoutException>());
      expect(server.signUps, 0);
      expect(client.auth.currentUser?.id, _savedUserId);
    });
  });
}
```

If the network test still reports an unhandled error from the auth stream, that is the retryable error gotrue adds to `onAuthStateChange`: keep the `listen(..., onError:)` subscription above; do not weaken the assertions.

- [ ] **Step 3: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/services/auth_service_expired_session_test.dart`
Expected: FAIL. Master returns the expired session's user at once (`renewals` is 0, the user is `saved-user`, nothing throws, no `TimeoutException`).

- [ ] **Step 4: Implement the renewal in `app/lib/services/auth_service.dart`**

Replace the body of `ensureSession()` (lines 234-241) and add two private helpers directly after it (before `_startSharedSignIn`):

```dart
  Future<User> ensureSession() {
    final existing = _auth.currentSession;
    if (existing == null) return _joinSharedSignIn();
    if (!existing.isExpired) return Future.value(existing.user);
    return _renewOrSignIn();
  }

  /// Joins the shared anonymous sign-in on this auth client, or starts it,
  /// and waits for it at most [signInTimeout] (#702).
  Future<User> _joinSharedSignIn() {
    final auth = _auth;
    final signIn = _signInsInFlight[auth] ?? _startSharedSignIn(auth);
    return signIn.timeout(signInTimeout);
  }

  /// Renews the expired saved session (#738) through gotrue's shared refresh,
  /// waiting at most [signInTimeout]. When the server refuses the renewal
  /// gotrue drops the session, and this signs in the shared new guest, which
  /// the next write did before #738 anyway. A failure that keeps the session
  /// (offline, server error) is rethrown: the write fails and the account is
  /// kept for the next try.
  Future<User> _renewOrSignIn() async {
    try {
      final session = await _auth.getSession().timeout(signInTimeout);
      if (session != null) return session.user;
    } on AuthException {
      if (_auth.currentSession != null) rethrow;
    }
    return _joinSharedSignIn();
  }
```

Update the `ensureSession` dartdoc (lines 212-233): first line stays; replace the second paragraph with: a live session restored from local storage resolves to its user with no request; an **expired** one is renewed first, and when the server refuses the renewal (`refresh_token_not_found`, e.g. a guest deleted by the daily clean-up, #710) a new guest is signed in, so the first write after start-up does not fail (#738); a renewal that fails without dropping the session (offline) throws. Keep the existing paragraphs about the thrown contract and the shared sign-in.

Update the class doc at line 73 from `[ensureSession] is idempotent (a no-op when a session exists)` to `[ensureSession] is idempotent (a no-op when a live session exists; an expired one is renewed first, #738)`, re-wrapping only lines 73-74.

- [ ] **Step 5: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/auth_service_expired_session_test.dart`
Expected: PASS (6 tests; the network test takes about 6 s).

Run: `env -C <repo>/app flutter test test/unit/services/auth_service_bootstrap_test.dart`
Expected: PASS (the #702 shared sign-in is unchanged).

Run: `env -C <repo>/app flutter test test/unit/services/auth_service_email_code_test.dart`
Expected: PASS.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/services/auth_service.dart app/test/helpers/session_json.dart app/test/unit/services/auth_service_expired_session_test.dart
```

```bash
git -C <repo> commit -m "fix(auth): renew an expired saved session before a write (#738)" -m "ensureSession returned an expired session as signed in, so a write sent while the server was refusing the renewal failed once. It now renews it first and signs in the shared new guest when the server refuses." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: The first photo report after a refused renewal succeeds

**Files:**
- Modify: `app/test/unit/services/feedback_service_image_test.dart` (imports; delete `_savedGuestSessionJson` at lines 187-221 and its callers at lines 235 and 243; third #710 test at lines 509-533)

**Interfaces:**
- Consumes: `sessionJson(...)` from Task 1 (`app/test/helpers/session_json.dart`); the fixed `ensureSession` from Task 1.
- Produces: nothing.

- [ ] **Step 1: Switch the saved session to the shared helper**

Add `import '../../helpers/session_json.dart';` next to the other helper imports. Replace `_savedGuestSessionJson()` with a top-level getter that keeps the old values:

```dart
/// The saved sign-in of [_deletedGuestId], with an access token that expired
/// an hour ago.
String get _savedGuestSession => sessionJson(
      userId: _deletedGuestId,
      expiresIn: const Duration(hours: -1),
      refreshToken: 'deleted-guest-refresh',
    );
```

and use `_savedGuestSession` in `_clientWithSavedSession` (`setInitialSession`) and `_refuseRenewal` (`recoverSession`).

- [ ] **Step 2: Rewrite the third #710 test to expect success on the first try**

Replace the test `'a photo report sent while the refused renewal is on its way never uploads into the deleted guest folder, and the next try succeeds'` with:

```dart
    test('a photo report sent while the refused renewal is on its way signs '
        'in one new guest and is sent on the first try (#738)', () async {
      final server = _RefusingServer();
      final client = await _clientWithSavedSession(server);

      await FeedbackService(client).submitFeedback(
        productId: 'p1',
        type: 'image_mismatch',
        message: '',
        image: _image(),
      );

      expect(
        server.requests.where((r) => r.url.path == '/auth/v1/token'),
        hasLength(1),
      );
      expect(server.signUps, 1);
      expect(server.uploads.single.url.path, matches(imagePath));
      expect(server.uploads.single.url.path, isNot(contains(_deletedGuestId)));
      expect(server.insertBodies.single['image_path'], startsWith('anon-user-1/'));
      expect(client.auth.currentUser?.id, 'anon-user-1');
    });
```

The other two #710 tests stay as they are (they refuse the renewal before sending, so `currentSession` is already null).

- [ ] **Step 3: Run the file to verify it passes**

Run: `env -C <repo>/app flutter test test/unit/services/feedback_service_image_test.dart`
Expected: PASS (all tests, including both #582 and #710 groups). On master this new third test fails with `AuthException`; it passes only with Task 1.

- [ ] **Step 4: Commit**

```bash
git -C <repo> add app/test/unit/services/feedback_service_image_test.dart
```

```bash
git -C <repo> commit -m "test(report): the first photo report after a refused renewal is sent (#738)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Verify, docs check, drift check, PR, release the claim

- [ ] **Step 1: Install dependencies**

Run: `env -C <repo>/app flutter pub get`
Expected: exits 0, no changes to `pubspec.lock`.

- [ ] **Step 2: Analyze**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!` (0 issues). Fix any lint (e.g. line length, `const`) in the files of this plan only.

- [ ] **Step 3: Full test suite**

Run: `env -C <repo>/app flutter test --exclude-tags golden`
Expected: all tests passed. Then run `env -C <repo>/app flutter test` once; goldens only pass on Linux with Flutter 3.47.7 (see `docs/testing/goldens.md`), and this plan changes no UI, so a golden failure here that also fails on master is not caused by this change (note it in the PR body).

- [ ] **Step 4: A6 — spec index**

No screen changes: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not** edited (Code / V-Spec / V-Art columns unaffected; the Report Issue row describes UI and storage, not session renewal). Do not touch it.

- [ ] **Step 5: Path check**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs app/test app/lib`
Expected: no output.

- [ ] **Step 6: A7 — drift check**

Run: `git -C <repo> fetch origin`
Then run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: exactly three commits, all this branch's (the plan commit, Task 1, Task 2). If any other commit appears, stop and report `STOPPED foreign commits on branch` without pushing.

- [ ] **Step 7: A8 — push and open the PR**

Run: `git -C <repo> push -u origin agent/issue-738-renew-expired-session`

Then create the PR (fill in the real analyze/test lines from Steps 2-3):

```bash
gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-738-renew-expired-session --title "fix(auth): renew an expired saved session before a write (#738)" --body "Closes #738

## Change
- \`AuthService.ensureSession()\` no longer treats an expired saved session as signed in. It renews it first through gotrue's shared refresh (bounded by \`signInTimeout\`). When the server refuses the renewal (gotrue drops the session, e.g. \`refresh_token_not_found\` for a guest deleted by the daily clean-up, #710), it signs in the shared new guest, so the first photo report succeeds. A renewal that fails without dropping the session (offline, server error) is rethrown, so the account is kept.
- A registered account whose renewal is refused ends up a guest, the same end state master reached on the next write (gotrue already signs it out); only the one failed write is gone.
- Tests: new \`auth_service_expired_session_test.dart\` (renewed, refused, concurrent, registered refused, offline, never answers); shared \`test/helpers/session_json.dart\`; the third #710 test in \`feedback_service_image_test.dart\` now expects success on the first try.
- No UI change; spec index untouched.

## Verification
- \`flutter analyze lib test\`: <result>
- \`flutter test --exclude-tags golden\`: <result>
- \`flutter test\`: <result>
- Build: no platform or UI code changed; CI builds Android, iOS and web.

🤖 Generated with [Claude Code](https://claude.com/claude-code)"
```

Replace each `<result>` with the actual output summary before running the command (for example `No issues found!`, `All tests passed!`); never leave the placeholder.

- [ ] **Step 8: A9 — link the PR on the issue and release the claim**

Run: `gh issue comment 738 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: ensureSession renews an expired saved session first and signs in the shared new guest when the server refuses the renewal; the first photo report now succeeds."` (use the real PR URL printed in Step 7).

Run: `gh issue edit 738 --repo Maortz/allergy-detector --remove-label agent-in-progress`
Expected: label removed.

## Staff-level standards checklist

- Business logic stays in `AuthService` (no widget changes); `FeedbackService`, `ProductService`, `ProductPhotoService` and `CommunityReviewController` get the fix through their existing `ensureSession()` pre-flight.
- Idiomatic Dart: early returns, `rethrow`, no `!` on nullable results, doc comments on every new member, `const` where the analyzer asks.
- No resources to dispose in `lib/`; tests cancel the auth-stream subscription and dispose clients (except under the fake clock, as in `auth_service_bootstrap_test.dart`).
- No theme tokens or Hebrew copy are touched; RTL-first UI is unchanged.

## Plan commit

This plan is committed on the branch by the planner as the branch's first commit (`docs(plan): implementation plan for renewing an expired saved session (#738)`); the execution agent does not re-commit it.
