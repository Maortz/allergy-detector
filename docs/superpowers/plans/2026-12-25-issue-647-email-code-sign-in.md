# Issue #647: email-code sign-in that keeps the anonymous user's data — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> **Pipeline execution agent:** execute inline, task by task, in order. The branch `agent/issue-647-email-code-sign-in` already exists (A3 done); start at Task 1. `<repo>` stands for the repository root (your checkout): substitute it when you run a command, never write an absolute local path into anything committed or published. One shell command per tool call (no `&&` chaining). This plan file is committed together with Task 1.

**Goal:** A guest signs in with only an email address and a 6-digit code; a new address upgrades the anonymous Supabase user in place (same id), an address that already has an account signs in to that account, and the local allergen profile is kept in both cases and on sign-out.

**Architecture:** All auth logic lives in services: an `AccountAuth` interface (`services/account_auth.dart`) implemented by the existing `AuthService`, and a `SignInController` (`ChangeNotifier`) that owns the two-step flow, error mapping and the clock-driven resend countdown. `SignInScreen` only renders the controller. `requireSignIn()` is the reusable "sign in to continue" step. Settings gets an account card and its logout signs a registered account out to a fresh guest session; `MainContainer` resolves the default `AuthService` and routes every logout entry point through one `performLogout()`.

**Tech Stack:** Flutter 3.47.7 / Dart 3.11, `supabase_flutter` 2.18.3 (gotrue 2.27.3), `http` (test stubs), Supabase CLI 2.121 local stack with its mail catcher (Mailpit; Inbucket API as fallback), bash + curl + jq for the stack check.

**Spec:** issue #647 (acceptance criteria), `docs/superpowers/specs/2026-12-24-community-verification-design.md` D1 and D10, `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md` (§4.4, §5.6, §6.4), `_dialogs.md` D-2. Task 10 writes the new screen spec `sign-in.md` (there is no Stitch design).

## Global Constraints

- Sign-in is by a code sent to an email address; no password, no Google/Apple sign-in (D10). Out of scope: hosted email service (#658), account deletion (#654), requiring sign-in for contributions (#653).
- New address → `auth.updateUser(UserAttributes(email:))` on the anonymous session, verified with `OtpType.emailChange` (same user id). Address that already has an account (`AuthApiException.code == ErrorCode.emailExists.code`) → `signInWithOtp(email:, shouldCreateUser: false)`, verified with `OtpType.email`.
- The account is registered only after the correct code: `[auth.email] enable_confirmations = true` in `supabase/config.toml` (with `false`, GoTrue applies an email change immediately; Task 9 proves it).
- Code: exactly 6 digits (`otp_length = 6`); lifetime 1 hour (`otp_expiry = 3600`, `SignInController.defaultCodeLifetime`); resend wait 60 s (`SignInController.defaultResendWait`, the hosted default minimum interval).
- GoTrue answers both a wrong and an expired code with `403 otp_expired`; the client says "expired" only when at least `codeLifetime` passed since the code was sent, otherwise "wrong".
- Never log, print or toast the OTP; never log the email address (no `debugPrint` of auth errors in the new code).
- Business logic stays out of widgets; `const` constructors; dispose every `TextEditingController`, `FocusNode`, `StreamSubscription`, `Timer` and the controller.
- Theme tokens only: `AppColors`/`context.colors`, `colorScheme`, `AppTypography`, `AppSpacing`. RTL-first; the email and code fields are `TextDirection.ltr` inside the RTL screen. RTL-only tests, never LTR variants.
- No release-mode builds. No change to the hosted Supabase project; hosted settings go into the PR body. DB/auth checks only on a scratch stack (Task 9), never reset/stop a shared stack, never run the E2E runner locally (use the `run-e2e` PR label).
- No new design decision (`DD-`) number. New `AppKeys` block goes between "Drawers" and "Onboarding", never at file end.
- Commit footer: `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`.

**Hebrew copy (single source; tests and spec use exactly these strings):**

| Key | Text |
|---|---|
| Sign-in app-bar title | `התחברות` |
| Email step heading / body | `כניסה עם קוד במייל` / `נשלח אליך קוד בן 6 ספרות. אין צורך בסיסמה.` |
| Email label / hint | `כתובת מייל` / `name@example.com` |
| Send button | `שליחת קוד` |
| Profile note (email step) | `הפרופיל והאלרגנים שלך נשמרים במכשיר גם אחרי ההתחברות.` |
| Code step heading / body | `הזנת הקוד` / `שלחנו קוד בן 6 ספרות אל` (the address on its own LTR line below) |
| Code label / hint | `קוד אימות` / `6 ספרות` |
| Verify button | `אימות והתחברות` |
| Resend (ready / waiting n>1 / waiting 1) | `שליחת קוד חדש` / `שליחת קוד חדש בעוד $n שניות` / `שליחת קוד חדש בעוד שנייה` |
| Change address | `שינוי כתובת המייל` |
| invalidEmail | `נא להזין כתובת מייל תקינה` |
| incompleteCode | `נא להזין את 6 הספרות של הקוד` |
| wrongCode | `הקוד שגוי. נא לבדוק ולנסות שוב` |
| expiredCode | `תוקף הקוד פג. נא לבקש קוד חדש` |
| tooManyRequests | `יותר מדי ניסיונות. נא לחכות מעט ולנסות שוב` |
| network | `אין חיבור לאינטרנט. נא לבדוק את החיבור ולנסות שוב` |
| unknown | `משהו השתבש. נא לנסות שוב` |
| Settings account card title | `חשבון` |
| Guest subtitle / button | `גולשים כאורח. התחברות עם קוד במייל שומרת את התרומות שלך בכל מכשיר.` / `התחברות` |
| Signed-in subtitle | `החשבון מחובר לכתובת` (the address below, LTR) |
| Toast after sign-in / after sign-out | `התחברת בהצלחה` / `התנתקת מהחשבון. הפרופיל נשמר במכשיר.` |
| Email subjects (magic_link / email_change) | `קוד הכניסה שלך` / `קוד האימות שלך` |

## Review Focus

1. **Double tap on "שליחת קוד" / "אימות והתחברות"** while a request is in flight → only one request is sent. Pinned in Task 3 (`a second submit while busy is ignored`).
2. **Leaving the screen (back) while a request is in flight** → no `notifyListeners` after dispose, no exception. Pinned in Task 3 (`completing a request after dispose does not throw`).
3. **Address typed with spaces or capitals** (`' Dana@Example.com '`) → requested as `dana@example.com`, so the same person always hits the same account. Pinned in Task 3.
4. **Code pasted with spaces** (`'123 456'`) → accepted as `123456`. Pinned in Task 3 (controller) and Task 4 (field formatter).
5. **Signing out offline** (server logout and the new anonymous sign-in both fail) → the device is a guest, the local profile is kept, nothing throws. Pinned in Task 2 (`signOut offline still leaves a guest`).

## Risks: shared files and open PRs (checked 2026-12-25)

- `app/lib/screens/main_container.dart`: #669 edits `_navigateToAddProduct` (~line 446) and the `SearchScanScreen` args; #622 adds a field/param after `onThemeModeChanged` and fields before `initState`. This plan adds its field after `onProfileUpdated`, its param after `required this.onProfileUpdated,`, `_account` right after the `_reviewController` field, and edits the three logout handlers (~438–492). Expect small textual conflicts with #622 near the state fields; resolve by keeping both sides.
- `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: the Settings row (line 39) is adjacent to #670's edit of row 16 (line 40) → likely conflict; keep both edits.
- `docs/testing/goldens.md`: #668 changes the inventory counts (202→206, 205→210). If it merges first, add this PR's +14 to its numbers.
- `app/lib/core/app_keys.dart`: #669 (Scan block) and #668 (Product details comment) — no overlap with the new block between Drawers and Onboarding.
- `app/test/helpers/`: #622 adds `anonymous_signup_response.dart`; this plan does not depend on it (its stub is private to the test file).
- No open PR touches `settings_screen.dart`, the Settings goldens, `ux_guidelines_test.dart`, `supabase/config.toml`, `settings-profile.md` or the CLAUDE.md Architecture section (#396 edits only the Docker block).

## File Structure

| File | Responsibility |
|---|---|
| Create `app/lib/services/account_auth.dart` | `AccountAuth` contract, `CodeRoute`, `CodeRequest`, `SignInFailure`, `classifySignInError()`, `LogoutOutcome`, `performLogout()` |
| Modify `app/lib/services/auth_service.dart` | `AuthService implements AccountAuth` (request / resend / verify / sign out) |
| Create `app/lib/services/sign_in_controller.dart` | Two-step flow state, error mapping, clock-driven resend countdown |
| Create `app/lib/screens/sign_in_screen.dart` | UI of the flow; `signInFailureMessage()` copy map |
| Create `app/lib/utils/require_sign_in.dart` | Reusable "sign in to continue" step |
| Modify `app/lib/core/app_keys.dart` | Sign-in / account E2E ids |
| Modify `app/lib/screens/settings_screen.dart` | Account card, logout via `performLogout` |
| Modify `app/lib/screens/main_container.dart` | Resolve the default account, pass it to Settings, shared logout |
| Create `app/test/helpers/fake_account_auth.dart` | In-memory `AccountAuth` for widget / golden / UX tests |
| Modify `supabase/config.toml`; create `supabase/templates/{magic_link,email_change}.html` | Confirmations on, Hebrew code-only templates |
| Create `scripts/auth/check-email-otp.sh` | Local-stack proof against the mail catcher |
| Create `docs/superpowers/specs/2026-05-19-stitch-screens/sign-in.md` | Screen spec |
| Modify `settings-profile.md`, `index.md`, `CLAUDE.md`, `docs/testing/goldens.md`, `docs/testing/local-supabase-e2e.md` | Docs |

---

### Task 1: `AccountAuth` contract, error classification, shared logout, test fake

**Files:**
- Create: `app/lib/services/account_auth.dart`
- Create: `app/test/helpers/fake_account_auth.dart`
- Test: `app/test/unit/services/account_auth_test.dart`
- Also commit: `docs/superpowers/plans/2026-12-25-issue-647-email-code-sign-in.md`

**Interfaces:**
- Produces (in `account_auth.dart`, importing `package:flutter/foundation.dart` and `package:supabase_flutter/supabase_flutter.dart`):
  - `enum CodeRoute { upgradeGuest, existingAccount }`
  - `@immutable class CodeRequest { const CodeRequest({required String email, required CodeRoute route}); final String email; final CodeRoute route; }` with `==`/`hashCode` on both fields.
  - `enum SignInFailure { invalidEmail, incompleteCode, wrongCode, expiredCode, tooManyRequests, network, unknown }`
  - `abstract interface class AccountAuth { bool get isRegistered; String? get registeredEmail; Stream<void> get accountChanges; Future<CodeRequest> requestCode(String email); Future<void> resendCode(CodeRequest request); Future<void> verifyCode(CodeRequest request, String code); Future<void> signOut(); }` — doc comments: `isRegistered` = a non-anonymous session; `registeredEmail` null for a guest; `accountChanges` emits on every auth change; `verifyCode` throws on a wrong/expired code; `signOut` always ends as a guest (best effort) and never touches the local profile.
  - `SignInFailure classifySignInError(Object error)`
  - `enum LogoutOutcome { signedOut, profileCleared }`
  - `Future<LogoutOutcome> performLogout({required AccountAuth? account, required VoidCallback clearLocalProfile})` — registered account → `await account.signOut()`, `signedOut`; otherwise (null or guest) → `clearLocalProfile()`, `profileCleared` (settings-profile §5.6 guest behaviour unchanged).
- Produces (test helper `FakeAccountAuth`, exact code below).

- [ ] **Step 1: Write the test helper** `app/test/helpers/fake_account_auth.dart`

```dart
import 'dart:async';

import 'package:app/services/account_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// In-memory [AccountAuth] (#647). Every future completes in the same
/// microtask unless [requestGate] is set, so widget and golden tests settle.
class FakeAccountAuth implements AccountAuth {
  FakeAccountAuth({String? registeredEmail}) : _email = registeredEmail;

  String? _email;
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// Route [requestCode] answers with.
  CodeRoute route = CodeRoute.upgradeGuest;

  /// The only code [verifyCode] accepts.
  String acceptedCode = '123456';

  Object? requestError;
  Object? resendError;
  Object? verifyError;

  /// When set, [requestCode] waits for it before answering.
  Completer<void>? requestGate;

  final List<String> requestedEmails = <String>[];
  final List<String> verifiedCodes = <String>[];
  int resendCalls = 0;
  int signOutCalls = 0;

  @override
  bool get isRegistered => _email != null;

  @override
  String? get registeredEmail => _email;

  @override
  Stream<void> get accountChanges => _changes.stream;

  @override
  Future<CodeRequest> requestCode(String email) async {
    requestedEmails.add(email);
    final gate = requestGate;
    if (gate != null) await gate.future;
    final error = requestError;
    if (error != null) throw error;
    return CodeRequest(email: email, route: route);
  }

  @override
  Future<void> resendCode(CodeRequest request) async {
    resendCalls++;
    final error = resendError;
    if (error != null) throw error;
  }

  @override
  Future<void> verifyCode(CodeRequest request, String code) async {
    verifiedCodes.add(code);
    final error = verifyError;
    if (error != null) throw error;
    if (code != acceptedCode) {
      throw const AuthApiException(
        'Token has expired or is invalid',
        statusCode: '403',
        code: 'otp_expired',
      );
    }
    signInAs(request.email);
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    _email = null;
    _changes.add(null);
  }

  /// Makes the account registered as [email] and notifies listeners.
  void signInAs(String email) {
    _email = email;
    _changes.add(null);
  }
}
```

- [ ] **Step 2: Write the failing test** `app/test/unit/services/account_auth_test.dart`

Groups and assertions (use `AuthApiException(msg, statusCode:, code:)` / `AuthRetryableFetchException(message:, statusCode:)` from `supabase_flutter`):

```dart
group('classifySignInError (#647)', () {
  test('a fetch that never reached the server is network', () =>
      expect(classifySignInError(AuthRetryableFetchException(message: 'x')), SignInFailure.network));
  test('a 5xx retryable fetch is unknown', () =>
      expect(classifySignInError(AuthRetryableFetchException(message: 'x', statusCode: '503')), SignInFailure.unknown));
  test('a timeout is network', () =>
      expect(classifySignInError(TimeoutException('t')), SignInFailure.network));
  test('HTTP 429 is tooManyRequests', () =>
      expect(classifySignInError(const AuthApiException('m', statusCode: '429')), SignInFailure.tooManyRequests));
  test('rate-limit codes are tooManyRequests', () {
    for (final code in ['over_email_send_rate_limit', 'over_request_rate_limit']) {
      expect(classifySignInError(AuthApiException('m', statusCode: '400', code: code)), SignInFailure.tooManyRequests);
    }
  });
  test('otp_expired is wrongCode (the controller decides "expired")', () =>
      expect(classifySignInError(const AuthApiException('m', statusCode: '403', code: 'otp_expired')), SignInFailure.wrongCode));
  test('invalid address codes are invalidEmail', () {
    for (final code in ['email_address_invalid', 'validation_failed']) {
      expect(classifySignInError(AuthApiException('m', statusCode: '400', code: code)), SignInFailure.invalidEmail);
    }
  });
  test('anything else is unknown', () =>
      expect(classifySignInError(StateError('x')), SignInFailure.unknown));
});

group('performLogout (#647, settings-profile §5.6)', () {
  test('no account clears the local profile', () async {
    var cleared = 0;
    expect(await performLogout(account: null, clearLocalProfile: () => cleared++), LogoutOutcome.profileCleared);
    expect(cleared, 1);
  });
  test('a guest clears the local profile and is not signed out', () async {
    final account = FakeAccountAuth();
    var cleared = 0;
    expect(await performLogout(account: account, clearLocalProfile: () => cleared++), LogoutOutcome.profileCleared);
    expect(cleared, 1);
    expect(account.signOutCalls, 0);
  });
  test('a registered account signs out and keeps the local profile', () async {
    final account = FakeAccountAuth(registeredEmail: 'dana@example.com');
    var cleared = 0;
    expect(await performLogout(account: account, clearLocalProfile: () => cleared++), LogoutOutcome.signedOut);
    expect(cleared, 0);
    expect(account.signOutCalls, 1);
    expect(account.isRegistered, isFalse);
  });
});

test('CodeRequest compares by value', () {
  expect(const CodeRequest(email: 'a@b.co', route: CodeRoute.upgradeGuest),
      const CodeRequest(email: 'a@b.co', route: CodeRoute.upgradeGuest));
});
```

- [ ] **Step 2b: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/unit/services/account_auth_test.dart`
Expected: FAIL — `account_auth.dart` does not exist.

- [ ] **Step 3: Implement `app/lib/services/account_auth.dart`** with the Interfaces above. `classifySignInError` order: `AuthRetryableFetchException` (null/unparsable `statusCode` → network, else unknown); `TimeoutException` → network; `AuthException` with `statusCode == '429'` or code in `{ErrorCode.overEmailSendRateLimit.code, ErrorCode.overRequestRateLimit.code}` → tooManyRequests; code `ErrorCode.otpExpired.code` → wrongCode; code `'email_address_invalid'` or `ErrorCode.validationFailed.code` → invalidEmail; else unknown. No `dart:io` import (web build).

- [ ] **Step 4: Run the test to verify it passes**

Run: `env -C <repo>/app flutter test test/unit/services/account_auth_test.dart`
Expected: All tests passed.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/account_auth.dart app/test/helpers/fake_account_auth.dart app/test/unit/services/account_auth_test.dart docs/superpowers/plans/2026-12-25-issue-647-email-code-sign-in.md
git -C <repo> commit -m "feat(auth): AccountAuth contract, sign-in error mapping and shared logout (#647)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: `AuthService` implements `AccountAuth`

**Files:**
- Modify: `app/lib/services/auth_service.dart` (class declaration line 74 and new members after `sessionState`; update the class doc "no auth UI" sentence to say the email-code upgrade of step 3 now exists, #647)
- Test: `app/test/unit/services/auth_service_email_code_test.dart`

**Interfaces:**
- Consumes: Task 1 `AccountAuth`, `CodeRequest`, `CodeRoute`.
- Produces: `class AuthService implements AccountAuth` (constructor unchanged: `AuthService(SupabaseClient)`; existing subclasses in tests keep compiling). Members:
  - `bool get isRegistered` — `currentUser != null && !currentUser!.isAnonymous`.
  - `String? get registeredEmail` — `isRegistered ? currentUser!.email : null`.
  - `Stream<void> get accountChanges` — `_auth.onAuthStateChange.map((_) {})`.
  - `Future<CodeRequest> requestCode(String email)` — `final user = await ensureSession();` if `!user.isAnonymous` throw `const AuthSessionException('already registered')`; try `_auth.updateUser(UserAttributes(email: email))` → `upgradeGuest`; on `AuthApiException` whose `code == ErrorCode.emailExists.code` → `_auth.signInWithOtp(email: email, shouldCreateUser: false)` → `existingAccount`; any other error rethrows.
  - `Future<void> resendCode(CodeRequest request)` — `upgradeGuest` → `updateUser(UserAttributes(email:))` again; `existingAccount` → `signInWithOtp(email:, shouldCreateUser: false)` again.
  - `Future<void> verifyCode(CodeRequest request, String code)` — `_auth.verifyOTP(email: request.email, token: code, type: upgradeGuest ? OtpType.emailChange : OtpType.email)`; if `response.session?.user` is null or anonymous throw `const AuthSessionException('verification returned no registered session')`.
  - `Future<void> signOut()` — `try { await _auth.signOut(); } on AuthException { /* the local session is already gone; server revocation is best effort */ }` then `try { await ensureSession(); } catch (_) { /* a later privileged write retries (#175) */ }`.

- [ ] **Step 1: Write the failing test** `app/test/unit/services/auth_service_email_code_test.dart`

Stub HTTP client (test-private), routing by method + `request.url.path` suffix; every response has headers `content-type: application/json` and `x-supabase-api-version: 2024-01-01` (gotrue reads `code` only with that header):

```dart
Map<String, dynamic> _user(String id, {required bool anonymous, String? email, String? newEmail}) => {
  'id': id, 'aud': 'authenticated', 'created_at': '2026-01-01T00:00:00Z',
  'app_metadata': <String, dynamic>{}, 'user_metadata': <String, dynamic>{},
  'is_anonymous': anonymous, 'email': ?email, 'new_email': ?newEmail,
};
Map<String, dynamic> _session(Map<String, dynamic> user) => {
  'access_token': 'token-${user['id']}', 'token_type': 'bearer',
  'expires_in': 3600, 'refresh_token': 'refresh-${user['id']}', 'user': user,
};

class _GotrueStub extends http.BaseClient {
  int guests = 0;                       // POST /signup → guest-1, guest-2, …
  bool signupFails = false;             // → HTTP 500
  bool emailExists = false;             // PUT /user → 422 email_exists
  String? putUserErrorCode;             // PUT /user → 422 with this code
  bool logoutFails = false;             // POST /logout → HTTP 500
  bool networkDown = false;             // every call throws http.ClientException
  Map<String, dynamic> Function(Map<String, dynamic> body)? verify; // default: 403 otp_expired
  final List<({String method, String path, Map<String, dynamic> body})> calls = [];
  // send(): record, then answer:
  //  POST …/signup  → 200 _session(_user('guest-${++guests}', anonymous: true)) | 500 when signupFails
  //  PUT  …/user    → 422 {'code':'email_exists','msg':'…'} | 422 {'code': putUserErrorCode} | 200 _user('guest-$guests', anonymous: true, newEmail: body['email'])
  //  POST …/otp     → 200 {}
  //  POST …/verify  → verify == null ? 403 {'code':'otp_expired','msg':'Token has expired or is invalid'} : 200 verify(body)
  //  POST …/logout  → 204 '' | 500 when logoutFails
}

AuthService _service(_GotrueStub stub) {
  final client = SupabaseClient('http://localhost', 'anon-key', httpClient: stub,
      authOptions: const AuthClientOptions(autoRefreshToken: false, authFlowType: AuthFlowType.implicit));
  addTearDown(client.dispose);
  return AuthService(client);
}
```

Tests (group `AuthService email code (#647)`), each starting with `await service.ensureSession()` unless stated:

1. `requestCode upgrades the guest in place` — `final r = await service.requestCode('dana@example.com');` → `r == const CodeRequest(email: 'dana@example.com', route: CodeRoute.upgradeGuest)`; a `PUT …/user` call with `body['email'] == 'dana@example.com'`; no `…/otp` call; `service.isRegistered` false; `service.currentUserId == 'guest-1'`.
2. `requestCode signs in to an existing account on email_exists` — `stub.emailExists = true` → route `existingAccount`; the `POST …/otp` body has `email == 'dana@example.com'` and `create_user == false`.
3. `requestCode rethrows other API errors` — `stub.putUserErrorCode = 'email_address_invalid'` → `throwsA(isA<AuthApiException>().having((e) => e.code, 'code', 'email_address_invalid'))`; no `…/otp` call.
4. `requestCode starts a guest session first when there is none` — no `ensureSession` call before; `requestCode` → a `POST …/signup` precedes the `PUT …/user`.
5. `requestCode refuses an already registered account` — verify an upgrade first (see 6), then `requestCode('x@example.com')` → `throwsA(isA<AuthSessionException>())`.
6. `verifyCode on the upgrade route keeps the guest id` — `stub.verify = (b) => _session(_user('guest-1', anonymous: false, email: b['email']))`; after `verifyCode(r, '123456')`: the verify body has `type == 'email_change'`, `token == '123456'`, `email == 'dana@example.com'`; `isRegistered` true; `currentUserId == 'guest-1'`; `registeredEmail == 'dana@example.com'`.
7. `verifyCode on the existing-account route uses type email` — route `existingAccount`, `stub.verify` returns `member-1` → body `type == 'email'`; `currentUserId == 'member-1'`.
8. `a wrong code throws otp_expired and stays a guest` — default stub → `throwsA(isA<AuthApiException>().having((e) => e.code, 'code', 'otp_expired'))`; `isRegistered` false.
9. `verifyCode rejects a response without a registered session` — `stub.verify = (_) => {'user': _user('guest-1', anonymous: true)}` (no `access_token`) → `throwsA(isA<AuthSessionException>())`.
10. `resendCode repeats the request on the same route` — upgrade route: a second `PUT …/user` with the same email; existing route: a second `POST …/otp` with `create_user == false`.
11. `signOut leaves a fresh guest session` — after 6: `await service.signOut()` → a `POST …/logout` call, a second `POST …/signup`; `isRegistered` false; `currentUserId == 'guest-2'`.
12. `signOut offline still leaves a guest` — after 6: `stub.logoutFails = true; stub.signupFails = true;` → `await service.signOut()` completes; `isRegistered` false; `currentUser` null.
13. `accountChanges emits after verifyCode` — subscribe, verify as in 6, `await pumpEventQueue()` → at least one event.
14. `a network failure surfaces as network` — `stub.networkDown = true` before any call; `requestCode` throws an error `e` with `classifySignInError(e) == SignInFailure.network`.

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/unit/services/auth_service_email_code_test.dart`
Expected: FAIL — `requestCode` / `isRegistered` not defined on `AuthService`.

- [ ] **Step 3: Implement the members listed in Interfaces in `app/lib/services/auth_service.dart`.** Import `account_auth.dart`. No logging.

- [ ] **Step 4: Run the new test and the existing auth tests**

Run: `env -C <repo>/app flutter test test/unit/services/auth_service_email_code_test.dart`
Expected: All tests passed.
Run: `env -C <repo>/app flutter test test/unit/services/auth_service_test.dart`
Expected: All tests passed.
Run: `env -C <repo>/app flutter test test/unit/services/community_review_controller_test.dart`
Expected: All tests passed (its `_FakeAuthService extends AuthService` still compiles).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/auth_service.dart app/test/unit/services/auth_service_email_code_test.dart
git -C <repo> commit -m "feat(auth): email-code sign-in that upgrades the guest in place (#647)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 3: `SignInController`

**Files:**
- Create: `app/lib/services/sign_in_controller.dart`
- Test: `app/test/unit/services/sign_in_controller_test.dart`

**Interfaces:**
- Consumes: Task 1 `AccountAuth`, `CodeRequest`, `SignInFailure`, `classifySignInError`; `Validators.isValidEmail` (`app/lib/utils/validators.dart`).
- Produces:

```dart
enum SignInStep { email, code, done }

class SignInController extends ChangeNotifier {
  SignInController({
    required AccountAuth account,
    required DateTime Function() now,
    this.resendWait = defaultResendWait,
    this.codeLifetime = defaultCodeLifetime,
  });
  static const Duration defaultResendWait = Duration(seconds: 60);
  static const Duration defaultCodeLifetime = Duration(hours: 1); // = otp_expiry 3600
  final Duration resendWait;
  final Duration codeLifetime;
  SignInStep get step;          // starts at email
  bool get busy;
  SignInFailure? get failure;
  String? get email;            // normalised address of the current request
  int get resendSecondsLeft;    // 0 when no countdown
  bool get canResend;           // step == code && !busy && resendSecondsLeft == 0
  Future<void> submitEmail(String input);
  Future<bool> submitCode(String input);  // true once verified (step == done)
  Future<void> resend();
  void changeEmail();           // back to email step, clears failure, stops countdown
  @override void dispose();     // cancels the ticker; later completions never notify
}
```

Rules the tests pin: `submitEmail` normalises with `trim().toLowerCase()`, sets `invalidEmail` without calling the service when `!Validators.isValidEmail`; while `busy` every submit/resend is ignored. On a code sent (request or resend) it stores `sentAt = now()` and `resendAvailableAt = now() + resendWait`, and starts one `Timer.periodic(const Duration(seconds: 1))` that recomputes `resendSecondsLeft = max(0, ceil((resendAvailableAt - now()) / 1 s))`, calls `notifyListeners()` **only when that value changed**, and cancels itself at 0 (so a frozen clock in goldens/UX never schedules frames). `submitCode` strips all whitespace, requires `^\d{6}$` (else `incompleteCode`, no service call); a failure classified `wrongCode` becomes `expiredCode` when `now() - sentAt >= codeLifetime`. Every failure clears `busy` and keeps the step. Never call `notifyListeners` after `dispose`.

- [ ] **Step 1: Write the failing test** (use `testWidgets` so `tester.pump(Duration)` drives the timer; `ManualClock` from `package:app/e2e/manual_clock.dart`, start `DateTime.utc(2026, 1, 15, 9)`; `FakeAccountAuth` from Task 1; `addTearDown(controller.dispose)` in a `_controller()` helper)

Tests (group `SignInController (#647)`):
1. `an invalid address is refused locally` — `submitEmail('dana@')` → `failure == SignInFailure.invalidEmail`, `account.requestedEmails` empty, `step == SignInStep.email`.
2. `the address is trimmed and lower-cased, then the code step starts` — `submitEmail(' Dana@Example.com ')` → `requestedEmails == ['dana@example.com']`, `step == code`, `email == 'dana@example.com'`, `resendSecondsLeft == 60`, `canResend` false, `failure` null.
3. `a service error on send keeps the email step` — `account.requestError = const AuthApiException('m', statusCode: '429')` → `failure == tooManyRequests`, `step == email`, `busy` false.
4. `a second submit while busy is ignored` — `account.requestGate = Completer<void>()`; call `submitEmail('dana@example.com')` twice without awaiting; `requestedEmails.length == 1`; complete the gate, `await tester.pump()` → `step == code`.
5. `completing a request after dispose does not throw` — gate as in 4, start `submitEmail`, `controller.dispose()`, complete the gate, `await tester.pump()` → no exception (`tester.takeException()` is null). (Do not register this controller with `addTearDown`.)
6. `a short or non-numeric code is refused locally` — after reaching the code step: `submitCode('12345')` and `submitCode('12a456')` → `false`, `failure == incompleteCode`, `account.verifiedCodes` empty.
7. `a code pasted with spaces is accepted` — `submitCode('123 456')` → `true`, `account.verifiedCodes == ['123456']`, `step == done`.
8. `a wrong code within the lifetime is wrongCode` — `submitCode('654321')` → `false`, `failure == wrongCode`, `step == code`.
9. `the same error after the lifetime is expiredCode` — `clock.advance(const Duration(hours: 1))`, `submitCode('654321')` → `failure == expiredCode`.
10. `resend is locked for 60 seconds, then sends and restarts the wait` — `clock.advance(59 s); await tester.pump(1 s)` → `resendSecondsLeft == 1`, `canResend` false; `await resend()` → `resendCalls == 0`; `clock.advance(1 s); await tester.pump(1 s)` → `resendSecondsLeft == 0`, `canResend` true; `await resend()` → `resendCalls == 1`, `resendSecondsLeft == 60`.
11. `a failed resend shows the error and keeps the step` — `account.resendError = AuthRetryableFetchException(message: 'x')` after the wait → `failure == network`, `step == code`.
12. `a frozen clock never notifies` — reach the code step, attach a counting listener, `await tester.pump(const Duration(seconds: 5))` → count `0`.
13. `changeEmail goes back and clears the failure` — after 8: `changeEmail()` → `step == email`, `failure` null, `resendSecondsLeft == 0`.

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/unit/services/sign_in_controller_test.dart`
Expected: FAIL — `sign_in_controller.dart` does not exist.

- [ ] **Step 3: Implement `SignInController`** per Interfaces and rules.

- [ ] **Step 4: Run it to verify it passes**

Run: `env -C <repo>/app flutter test test/unit/services/sign_in_controller_test.dart`
Expected: All tests passed (no "Timer is still pending" failure).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/sign_in_controller.dart app/test/unit/services/sign_in_controller_test.dart
git -C <repo> commit -m "feat(auth): sign-in flow controller with resend countdown (#647)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 4: `SignInScreen`, `requireSignIn`, E2E ids

**Files:**
- Modify: `app/lib/core/app_keys.dart` — new block after the Drawers block (after line 20), before Onboarding
- Create: `app/lib/screens/sign_in_screen.dart`
- Create: `app/lib/utils/require_sign_in.dart`
- Test: `app/test/widgets/screens/sign_in_screen_test.dart`, `app/test/widgets/screens/require_sign_in_test.dart`

**Interfaces:**
- Consumes: Task 1 `AccountAuth`, `SignInFailure`; Task 3 `SignInController`, `SignInStep`; `AppServicesScope.of(context).clock` (safe in `initState`); `E2ETarget`.
- Produces:

```dart
// app_keys.dart
  // ── Account sign-in (#647) ─────────────────────────────────────────────────
  static const String settingsSignIn = 'settings.signIn';
  static const String signInEmail = 'signIn.email';
  static const String signInSendCode = 'signIn.sendCode';
  static const String signInCode = 'signIn.code';
  static const String signInVerify = 'signIn.verify';
  static const String signInResend = 'signIn.resend';

// sign_in_screen.dart
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.account, this.reason});
  final AccountAuth account;
  /// Optional line shown above the form, e.g. why a contribution needs an account.
  final String? reason;
}
String signInFailureMessage(SignInFailure failure); // the Global Constraints copy
String resendLabel(int secondsLeft);                 // 0 → 'שליחת קוד חדש', 1 → '… בעוד שנייה', n → '… בעוד $n שניות'

// require_sign_in.dart
/// The reusable "sign in to continue" step (#647). Returns true when the user
/// ends registered; the caller then continues what it was doing.
Future<bool> requireSignIn(BuildContext context, {required AccountAuth account, String? reason});
```

UI (sign-in.md §2–§4, Task 10): `Scaffold` (`colorScheme.surfaceContainerLow`), detail `AppBar` like `contact_screen.dart` (title `AppTypography.titleSm` in `onSurface`, `backgroundColor: surfaceContainer`, `elevation: 0`, `centerTitle: false`). Body `SafeArea(top: false)` → `SingleChildScrollView(padding: EdgeInsets.all(AppSpacing.lg))` → `Align(topCenter)` → `ConstrainedBox(maxWidth: 480)` → `Column(crossAxisAlignment: stretch)`. Optional reason banner (radius 12, `primaryContainer`, `Icons.info_outline` in `primary`, text `bodyMd` `onPrimaryContainer`). Heading `AppTypography.titleLg`, body `bodyMd` `onSurfaceVariant`, field label `labelBold` above the field, input decoration as contact's `_buildInputDecoration` (filled `surfaceContainer`, radius 12, `outlineVariant` border, `primary` 2 pt focus, `error` border) with `errorText: failure == null ? null : signInFailureMessage(failure)` on the current step's field. Email field: `TextDirection.ltr`, `TextAlign.left`, `keyboardType: emailAddress`, `autofillHints: [AutofillHints.email]`, `autocorrect: false`, `enableSuggestions: false`, `textInputAction: done` (submits), prefix `Icons.email_outlined`. Code field: `TextDirection.ltr`, `TextAlign.center`, `keyboardType: number`, `inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)]`, `autofillHints: [AutofillHints.oneTimeCode]`, style `titleLg` with `letterSpacing: AppSpacing.sm`, prefix `Icons.pin_outlined`; requests focus when the step becomes `code`. Primary actions: full-width `FilledButton` (min height 48, radius 12) showing a 20 pt `CircularProgressIndicator(strokeWidth: 2, color: onPrimary)` while `busy`, `onPressed: null` while busy. Code step: the address on its own line (`bodyMdBold`, `Directionality(ltr)`), then field, verify button, and stacked (Column, no Row) `TextButton`s: resend (`resendLabel(controller.resendSecondsLeft)`, `onPressed: canResend ? resend : null`) and `שינוי כתובת המייל` (keeps the typed address in the email field). Email step ends with the profile note (`bodySm`, `onSurfaceVariant`). Ids via `E2ETarget`: email field, send button, code field, verify button, resend button. `ListenableBuilder` on the controller. On `submitCode` true → `Navigator.of(context).pop(true)`. The state disposes the controller, both `TextEditingController`s and the `FocusNode`.

`requireSignIn`: `if (account.isRegistered) return true;` else `await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => SignInScreen(account: account, reason: reason)))`, then `return account.isRegistered;`.

- [ ] **Step 1: Write the failing tests**

Shared helper in `sign_in_screen_test.dart`:

```dart
Future<ManualClock> _pump(WidgetTester tester, FakeAccountAuth account,
    {String? reason, ValueChanged<bool?>? onResult}) async {
  final clock = ManualClock(DateTime.utc(2026, 1, 15, 9));
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AppServicesScope(
    services: E2EAppServices(clock: clock),
    child: MaterialApp(
      locale: AppLocale.locale,
      supportedLocales: AppLocale.supportedLocales,
      localizationsDelegates: AppLocale.localizationsDelegates,
      home: Builder(builder: (context) => Scaffold(body: Center(child: TextButton(
        onPressed: () async => onResult?.call(await Navigator.of(context).push<bool>(
          MaterialPageRoute(builder: (_) => SignInScreen(account: account, reason: reason)))),
        child: const Text('open'))))),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return clock;
}
Finder _key(String id) => find.byKey(ValueKey<String>(id));
Future<void> _sendCode(WidgetTester t, [String email = 'dana@example.com']) async {
  await t.enterText(_key(AppKeys.signInEmail), email);
  await t.tap(_key(AppKeys.signInSendCode));
  await t.pumpAndSettle();
}
```

`sign_in_screen_test.dart` tests (group `SignInScreen (#647)`):
1. `email step: RTL screen, LTR email field, send button` — `find.text('התחברות')`, `find.text('כניסה עם קוד במייל')`; the `TextField` under `_key(AppKeys.signInEmail)` has `textDirection == TextDirection.ltr` and `keyboardType == TextInputType.emailAddress`; `Directionality.of(tester.element(find.text('כניסה עם קוד במייל'))) == TextDirection.rtl`; `find.text('הפרופיל והאלרגנים שלך נשמרים במכשיר גם אחרי ההתחברות.')`.
2. `an invalid address shows its message` — `_sendCode(t, 'dana@')` → `find.text('נא להזין כתובת מייל תקינה')`; `account.requestedEmails` empty.
3. `sending shows the code step with the address and a locked resend` — `_sendCode` → `find.text('הזנת הקוד')`, `find.text('dana@example.com')`, `find.text('שליחת קוד חדש בעוד 60 שניות')`; the `TextButton` under `_key(AppKeys.signInResend)` has `onPressed == null`.
4. `the code field keeps digits only, at most 6` — after `_sendCode`: `enterText(_key(AppKeys.signInCode), 'ab12 34567')` → the field's controller text is `'123456'`; field `textDirection == ltr`.
5. `a wrong code shows the wrong-code message` — enter `'654321'`, tap verify, `pumpAndSettle` → `find.text('הקוד שגוי. נא לבדוק ולנסות שוב')`; still `find.text('הזנת הקוד')`.
6. `an expired code shows the expired message` — `clock.advance(const Duration(hours: 1))`, enter `'654321'`, verify → `find.text('תוקף הקוד פג. נא לבקש קוד חדש')`.
7. `the right code pops with true` — `onResult: (r) => result = r`; enter `'123456'`, verify, `pumpAndSettle` → `result == true`; `find.byType(SignInScreen)` finds nothing.
8. `no network shows the network message` — `account.requestError = AuthRetryableFetchException(message: 'x')` → `find.text('אין חיבור לאינטרנט. נא לבדוק את החיבור ולנסות שוב')`.
9. `too many requests shows its message` — `account.requestError = const AuthApiException('m', statusCode: '429')` → `find.text('יותר מדי ניסיונות. נא לחכות מעט ולנסות שוב')`.
10. `resend unlocks after the wait` — `clock.advance(const Duration(seconds: 60)); await tester.pump(const Duration(seconds: 1));` → `find.text('שליחת קוד חדש')`; tap `_key(AppKeys.signInResend)`, `pumpAndSettle` → `account.resendCalls == 1`, `find.text('שליחת קוד חדש בעוד 60 שניות')`.
11. `changing the address returns to the email step with the address kept` — tap `שינוי כתובת המייל` → the email field text is `'dana@example.com'`.
12. `the reason is shown above the form` — `_pump(..., reason: 'כדי להוסיף מוצר יש להתחבר')` → `find.text('כדי להוסיף מוצר יש להתחבר')`.
13. `neither the code nor the address is printed` — replace `debugPrint` with a capturing function for the test (restore in `addTearDown`); run send + wrong code + right code; no captured line contains `'123456'`, `'654321'` or `'dana@example.com'`.
14. `resendLabel` (plain `test`) — `resendLabel(0) == 'שליחת קוד חדש'`, `resendLabel(1) == 'שליחת קוד חדש בעוד שנייה'`, `resendLabel(42) == 'שליחת קוד חדש בעוד 42 שניות'`.

`require_sign_in_test.dart` (host: a `MaterialApp` with an `ElevatedButton('continue')` whose handler does `if (await requireSignIn(context, account: account)) setState(() => continued = true)` and shows `Text(continued ? 'continued' : 'waiting')`):
1. `a registered account continues without the sign-in screen` — `FakeAccountAuth(registeredEmail: 'dana@example.com')` → tap → `find.byType(SignInScreen)` none, `find.text('continued')`.
2. `a guest signs in and the caller continues` — tap → `SignInScreen` shown; enter email, send, enter `'123456'`, verify, `pumpAndSettle` → `find.text('continued')`, `SignInScreen` gone. (Wrap in `AppServicesScope(E2EAppServices(...))` as above.)
3. `backing out returns false` — tap → `SignInScreen`; `await tester.pageBack(); await tester.pumpAndSettle();` → `find.text('waiting')`.

- [ ] **Step 2: Run them to verify they fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/sign_in_screen_test.dart`
Expected: FAIL — `sign_in_screen.dart` does not exist.

- [ ] **Step 3: Implement `app_keys.dart` block, `sign_in_screen.dart`, `require_sign_in.dart`** per Interfaces.

- [ ] **Step 4: Run them to verify they pass**

Run: `env -C <repo>/app flutter test test/widgets/screens/sign_in_screen_test.dart`
Expected: All tests passed.
Run: `env -C <repo>/app flutter test test/widgets/screens/require_sign_in_test.dart`
Expected: All tests passed.
Run: `env -C <repo>/app flutter test test/widgets/e2e_keys_test.dart`
Expected: All tests passed.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/core/app_keys.dart app/lib/screens/sign_in_screen.dart app/lib/utils/require_sign_in.dart app/test/widgets/screens/sign_in_screen_test.dart app/test/widgets/screens/require_sign_in_test.dart
git -C <repo> commit -m "feat(auth): sign-in screen and reusable sign-in-to-continue step (#647)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 5: Settings account card and logout

**Files:**
- Modify: `app/lib/screens/settings_screen.dart` (constructor/fields lines 18–53, state 59–106, body column 126–143, new `_buildAccountSection`)
- Test: `app/test/widgets/screens/settings_account_test.dart`

**Interfaces:**
- Consumes: Task 1 `AccountAuth`, `performLogout`, `LogoutOutcome`; Task 4 `requireSignIn`, `AppKeys.settingsSignIn`; `AppToast.success`.
- Produces: `SettingsScreen({..., this.account})` with `final AccountAuth? account;` (doc: null hides the account card and keeps the pre-#647 logout, as in widget tests without Supabase). State: `StreamSubscription<void>? _accountSubscription` listening to `account.accountChanges` → `setState` when mounted; re-subscribe in `didUpdateWidget` when `account` changes; cancel in `dispose`.

Behaviour: the account card sits between the profile block (or `_ProfileSkeleton`) and the filter section, styled like the filter section container (`surfaceContainerLowest`, radius 16, same shadow) with a 40 pt icon tile (`primaryContainer` / `Icons.account_circle` in `primary`), title `חשבון` (`labelBold`, `onSurface`). Guest: subtitle (guest text, `labelSm`, `onSurfaceVariant`) and a full-width `FilledButton.icon` (`Icons.login`, label `התחברות`, min height 48, radius 12) wrapped in `E2ETarget(id: AppKeys.settingsSignIn)`; tap → `requireSignIn(context, account: account)`; true and mounted → `AppToast.success(context, 'התחברת בהצלחה')`. Registered: subtitle `החשבון מחובר לכתובת` and the address (`bodyMdBold`, `onSurface`, `Directionality(ltr)`). The card never contains the text `התנתק מהחשבון` (the E2E logout finder relies on it being unique). The account address comes only from `account.registeredEmail`; the profile block's `UserProfile.email` (local, §4.1) is unrelated and stays as is. `_logout` becomes `Future<void>`: `final outcome = await performLogout(account: widget.account, clearLocalProfile: () { Navigator.of(context).popUntil((r) => r.isFirst); widget.onProfileUpdated(const UserProfile()); });` then, if `outcome == LogoutOutcome.signedOut` and mounted, `AppToast.success(context, 'התנתקת מהחשבון. הפרופיל נשמר במכשיר.')` (stays on Settings). Update the `_logout` doc comment accordingly.

- [ ] **Step 1: Write the failing test** `settings_account_test.dart` (host as in `settings_logout_navigation_test.dart`: a home route that pushes `SettingsScreen(userProfile: TestFixtures.sampleProfile, allergens: TestFixtures.sampleAllergens, onProfileUpdated: ..., currentNavIndex: 0, onNavIndexChanged: (_) {}, account: account)`, surface 440×950, wrapped in `AppServicesScope(E2EAppServices(...))` + `MaterialApp` with `AppLocale`)

Tests (group `Settings account (#647)`):
1. `no account: no account card` — `account: null` → `find.text('חשבון')` none, `_key(AppKeys.settingsSignIn)` none.
2. `guest: card with the sign-in button` — `FakeAccountAuth()` → guest subtitle text found; tap `_key(AppKeys.settingsSignIn)`, `pumpAndSettle` → `find.byType(SignInScreen)`.
3. `signing in returns to Settings with the address and a toast` — from 2: email, send, `'123456'`, verify, `pumpAndSettle` → `find.byType(SettingsScreen)`, `find.text('החשבון מחובר לכתובת')`, `find.text('dana@example.com')`, `find.text('התחברת בהצלחה')`.
4. `registered: the address is shown LTR` — `FakeAccountAuth(registeredEmail: 'dana@example.com')` → `Directionality.of(tester.element(find.text('dana@example.com'))) == TextDirection.ltr`; no sign-in button.
5. `the card follows account changes` — guest; `account.signInAs('dana@example.com'); await tester.pump();` → address shown.
6. `registered logout signs out and keeps the profile` — registered; tap `התנתק מהחשבון` (ensureVisible first), confirm `התנתק` → `account.signOutCalls == 1`; `onProfileUpdated` never called; `find.byType(SettingsScreen)` found; `find.text('התנתקת מהחשבון. הפרופיל נשמר במכשיר.')`; guest subtitle shown again.
7. `guest logout still clears the profile and pops to the root` — `FakeAccountAuth()`; confirm → `account.signOutCalls == 0`; emitted profile `hasCompletedOnboarding == false`; `find.byType(SettingsScreen)` none.

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/widgets/screens/settings_account_test.dart`
Expected: FAIL — no named parameter `account`.

- [ ] **Step 3: Implement the Settings changes** per Interfaces.

- [ ] **Step 4: Run the new and the existing Settings tests**

Run: `env -C <repo>/app flutter test test/widgets/screens/settings_account_test.dart`
Expected: All tests passed.
Run: `env -C <repo>/app flutter test test/widgets/screens/settings_screen_test.dart`
Expected: All tests passed.
Run: `env -C <repo>/app flutter test test/widgets/screens/settings_logout_navigation_test.dart`
Expected: All tests passed.
Run: `env -C <repo>/app flutter test test/widgets/screens/settings_brand_bar_test.dart`
Expected: All tests passed.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/screens/settings_screen.dart app/test/widgets/screens/settings_account_test.dart
git -C <repo> commit -m "feat(settings): account card, sign-out keeps the local profile (#647)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 6: `MainContainer` wiring and shared logout

**Files:**
- Modify: `app/lib/screens/main_container.dart` (field after line 35, ctor param after line 63, `_account` after the `_reviewController` field ~line 133, Settings args ~293–303, logout handlers ~435–492)
- Test: `app/test/widgets/screens/main_container_account_test.dart`

**Interfaces:**
- Consumes: Task 1 `AccountAuth`, `performLogout`, `LogoutOutcome`; Task 2 `AuthService`; Task 5 `SettingsScreen.account`.
- Produces: `MainContainer({..., required this.onProfileUpdated, this.account, ...})`, `final AccountAuth? account;` (doc: null → `AuthService(Supabase.instance.client)` when Supabase is initialised, else none). State: `late final AccountAuth? _account = widget.account ?? _defaultAccount();` and `static AccountAuth? _defaultAccount()` wrapping `AuthService(Supabase.instance.client)` in `try`/`catch (_) { return null; }` (same guard as `_reviewController`). `Future<void> _onLogoutConfirmed()` = `performLogout(account: _account, clearLocalProfile: () => widget.onProfileUpdated(const UserProfile()))`, then on `signedOut` and mounted `AppToast.success(context, 'התנתקת מהחשבון. הפרופיל נשמר במכשיר.')`. The three `onConfirmed: () => widget.onProfileUpdated(const UserProfile())` (in `_onAdminScreenLogout`, `_onAdminBrandsLogout`, `_handleLogout`) become `onConfirmed: _onLogoutConfirmed`. `_pushUserDestination` passes `account: _account` to `SettingsScreen`.

- [ ] **Step 1: Write the failing test** `main_container_account_test.dart` (setup as `main_container_drawer_routing_test.dart`: `SharedPreferences.setMockInitialValues({})`, surface 440×950, drawer opened via `ScaffoldState.openDrawer()` and 20× `pump(50 ms)`; never `pumpAndSettle` — the Scan laser repeats; `MainContainer(userProfile: const UserProfile(hasCompletedOnboarding: true), allergens: const [], onProfileUpdated: (p) => emitted.add(p), account: account)`)

1. `drawer logout of a registered account signs out and keeps the profile` — `FakeAccountAuth(registeredEmail: 'dana@example.com')`; tap `התנתקות`, pump frames, tap `התנתק`, pump frames → `account.signOutCalls == 1`, `emitted` empty.
2. `drawer logout of a guest still clears the profile` — `FakeAccountAuth()` → `signOutCalls == 0`, `emitted.single.hasCompletedOnboarding == false`.
3. `Settings from the drawer gets the account` — tap the profile row `find.byKey(ValueKey(AppKeys.userDrawerRow(DrawerDestination.profile.name)))`, pump frames → `find.text('חשבון')` found inside `SettingsScreen`.

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/widgets/screens/main_container_account_test.dart`
Expected: FAIL — no named parameter `account`.

- [ ] **Step 3: Implement** per Interfaces.

- [ ] **Step 4: Run it and the existing MainContainer tests**

Run: `env -C <repo>/app flutter test test/widgets/screens/main_container_account_test.dart`
Expected: All tests passed.
Run: `env -C <repo>/app flutter test test/widgets/screens/main_container_drawer_routing_test.dart`
Expected: All tests passed.
Run: `env -C <repo>/app flutter test test/widgets/screens/main_container_drawer_gating_test.dart`
Expected: All tests passed.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/screens/main_container.dart app/test/widgets/screens/main_container_account_test.dart
git -C <repo> commit -m "feat(shell): one logout path for guests and registered accounts (#647)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 7: Local auth config, Hebrew code-only templates, stack check script

**Files:**
- Modify: `supabase/config.toml` (`[auth.email]` lines 209–224; new template tables after the commented notification example, line 245, before `[auth.sms]`)
- Create: `supabase/templates/magic_link.html`, `supabase/templates/email_change.html`
- Create: `scripts/auth/check-email-otp.sh` (`chmod +x`)
- Test: `app/test/tool/auth_email_config_test.dart`

**Interfaces:**
- Consumes: `SignInController.defaultCodeLifetime` (Task 3).
- Produces: config values the hosted project must mirror (PR body, Task 12).

- [ ] **Step 1: Write the failing test** `app/test/tool/auth_email_config_test.dart` (reads `../supabase/config.toml`; `_section(toml, name)` returns the lines after the line `[name]` up to the next line starting with `[`)

```dart
test('confirmations are on, so an email change needs the code (#647)', () =>
    expect(_section(toml, 'auth.email'), matches(RegExp(r'^enable_confirmations = true$', multiLine: true))));
test('codes have 6 digits', () =>
    expect(_section(toml, 'auth.email'), matches(RegExp(r'^otp_length = 6$', multiLine: true))));
test('code lifetime matches the app', () {
  expect(_section(toml, 'auth.email'), matches(RegExp(r'^otp_expiry = 3600$', multiLine: true)));
  expect(SignInController.defaultCodeLifetime, const Duration(seconds: 3600));
});
test('anonymous sign-ins stay on', () =>
    expect(_section(toml, 'auth'), matches(RegExp(r'^enable_anonymous_sign_ins = true$', multiLine: true))));
for (final name in ['magic_link', 'email_change']) {
  test('$name template sends only the code, in Hebrew RTL', () {
    final path = RegExp(r'^content_path = "\./(supabase/templates/[a-z_]+\.html)"$', multiLine: true)
        .firstMatch(_section(toml, 'auth.email.template.$name'))!.group(1)!;
    final html = File('../$path').readAsStringSync();
    expect(html, contains('{{ .Token }}'));
    expect(html, isNot(contains('ConfirmationURL')));
    expect(html, contains('dir="rtl"'));
  });
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/tool/auth_email_config_test.dart`
Expected: FAIL — `enable_confirmations` is `false`, template sections missing.

- [ ] **Step 3: Change `supabase/config.toml`**
  - In `[auth.email]` replace the line `enable_confirmations = false` with `enable_confirmations = true`, and extend its comment line above with: `# #647: must stay true. With false, GoTrue applies a guest's email change at once, so anyone could claim any address without the code.`
  - After the commented notification-template example (line 245) and its blank line, before `[auth.sms]`, add (the `content_path` is relative to the workdir that contains `supabase/`, like the invite example):

```toml
# #647: email-code sign-in sends only the 6-digit code ({{ .Token }}), no link.
[auth.email.template.magic_link]
subject = "קוד הכניסה שלך"
content_path = "./supabase/templates/magic_link.html"

[auth.email.template.email_change]
subject = "קוד האימות שלך"
content_path = "./supabase/templates/email_change.html"
```

- [ ] **Step 4: Create the templates** (both: `<!DOCTYPE html>`, `<html lang="he" dir="rtl">`, a `<div dir="rtl" style="font-family: Arial, sans-serif;">`; the code alone in `<p dir="ltr" style="font-size: 28px; font-weight: bold; letter-spacing: 4px;">{{ .Token }}</p>`; no other 6-digit number anywhere, no link)
  - `magic_link.html`: heading `קוד הכניסה שלך`, line `הזינו את הקוד הזה באפליקציה כדי להתחבר:`, the code, line `הקוד תקף לשעה. אם לא ביקשתם להתחבר, אפשר להתעלם מההודעה.`
  - `email_change.html`: heading `קוד האימות שלך`, line `הזינו את הקוד הזה באפליקציה כדי לאמת את כתובת המייל:`, the code, line `הקוד תקף לשעה. אם לא ביקשתם לאמת את הכתובת, אפשר להתעלם מההודעה.`

- [ ] **Step 5: Run the config test**

Run: `env -C <repo>/app flutter test test/tool/auth_email_config_test.dart`
Expected: All tests passed.

- [ ] **Step 6: Write `scripts/auth/check-email-otp.sh`** — it sends the same requests as `AuthService` (anonymous `POST /signup`, `PUT /user` with a PKCE `code_challenge`, `POST /otp` with `create_user: false` and a `code_challenge`, `POST /verify` types `email_change` / `email`) and reads the codes from the mail catcher. It never prints a token or a code.

```bash
#!/usr/bin/env bash
# Proves email-code sign-in (#647) on a LOCAL Supabase stack, reading codes
# from its mail catcher (Mailpit; Inbucket API as fallback):
#   1 a guest's email change is not applied before the code
#     (fails when [auth.email] enable_confirmations = false)
#   2 a wrong code is refused
#   3 a resent code upgrades the same guest in place (same user id)
#   4 a second guest using that address signs in to the existing account
#   5 the sign-in route never creates an account
# It creates users: run it on a scratch stack, never on a shared one.
# Tokens and codes are never printed.
#
# Usage: supabase status -o env --workdir <dir> | scripts/auth/check-email-otp.sh
#        (MAIL_URL overrides the mail catcher URL)
set -euo pipefail

status_env="$(cat)"
env_value() {
  local line
  line="$(grep -m1 -E "^$1=" <<<"$status_env" || true)"
  line="${line#*=}"; line="${line#\"}"
  printf '%s' "${line%\"}"
}
api="$(env_value API_URL)"
key="$(env_value ANON_KEY)"; [ -n "$key" ] || key="$(env_value PUBLISHABLE_KEY)"
mail="${MAIL_URL:-$(env_value MAILPIT_URL)}"; [ -n "$mail" ] || mail="$(env_value INBUCKET_URL)"
if [ -z "$api" ] || [ -z "$key" ] || [ -z "$mail" ]; then
  echo "check-email-otp: API_URL, ANON_KEY or the mail catcher URL missing (is the stack running?)" >&2
  exit 2
fi
for url in "$api" "$mail"; do
  case "$url" in
    http://127.0.0.1:* | http://localhost:*) ;;
    *) echo "check-email-otp: refusing non-local URL '$url'" >&2; exit 2 ;;
  esac
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "OK $*"; }
challenge() { head -c 32 /dev/urandom | base64 | tr '+/' '-_' | tr -d '=\n'; }

# call METHOD PATH [TOKEN] [JSON] -> $status, body in $tmp/body
call() {
  local args=(-sS -o "$tmp/body" -w '%{http_code}' -X "$1" "$api/auth/v1$2"
    -H "apikey: $key" -H 'Content-Type: application/json'
    -H 'X-Supabase-Api-Version: 2024-01-01')
  if [ -n "${3:-}" ]; then args+=(-H "Authorization: Bearer $3"); fi
  if [ -n "${4:-}" ]; then args+=(--data "$4"); fi
  status="$(curl "${args[@]}")"
}
field() { jq -r "$1 // empty" "$tmp/body"; }

new_guest() {
  call POST /signup "" '{}'
  [ "$status" = 200 ] || fail "anonymous sign-in: HTTP $status"
  token="$(field .access_token)"; user_id="$(field .user.id)"
}

# fetch_latest EMAIL -> $msg_id and $tmp/html; non-zero when no message yet
fetch_latest() {
  local box="${1%@*}"
  if curl -sf -G "$mail/api/v1/search" --data-urlencode "query=to:$1" -o "$tmp/list"; then
    msg_id="$(jq -r '.messages[0].ID // empty' "$tmp/list")"
    [ -n "$msg_id" ] || return 1
    curl -sf "$mail/api/v1/message/$msg_id" | jq -r '.HTML' >"$tmp/html"
  else
    curl -sf "$mail/api/v1/mailbox/$box" -o "$tmp/list" || return 1
    msg_id="$(jq -r 'last.id // empty' "$tmp/list")"
    [ -n "$msg_id" ] || return 1
    curl -sf "$mail/api/v1/mailbox/$box/$msg_id" | jq -r '.body.html' >"$tmp/html"
  fi
}

# wait_code EMAIL PREVIOUS_MSG_ID -> $code, $msg_id (a message newer than PREVIOUS)
wait_code() {
  local i
  for i in $(seq 1 20); do
    if fetch_latest "$1" && [ "$msg_id" != "$2" ]; then
      code="$(grep -oE '>[[:space:]]*[0-9]{6}[[:space:]]*<' "$tmp/html" | head -n1 | tr -dc '0-9')"
      [ "${#code}" = 6 ] || fail "no 6-digit code in the email to $1 (template?)"
      if grep -q -e 'ConfirmationURL' -e 'verify?token' "$tmp/html"; then
        fail "the email still carries a link"
      fi
      return 0
    fi
    sleep 0.5
  done
  fail "no new email to $1 within 10 s"
}

email="otp-check-$(date +%s)-$RANDOM@example.com"
email_json="$(jq -nc --arg e "$email" --arg c "$(challenge)" '{email:$e,code_challenge:$c,code_challenge_method:"s256"}')"

new_guest; first_id="$user_id"; first_token="$token"
call PUT /user "$first_token" "$email_json"
[ "$status" = 200 ] || fail "email change request: HTTP $status"
call GET /user "$first_token"
if [ "$(field .is_anonymous)" != true ] || [ -n "$(field .email)" ]; then
  fail "the email change was applied without a code ([auth.email] enable_confirmations must be true)"
fi
ok "1 a guest stays a guest until the code is verified"

wait_code "$email" ""; first_msg="$msg_id"
sleep 2
call PUT /user "$first_token" "$email_json"
[ "$status" = 200 ] || fail "resend: HTTP $status"
wait_code "$email" "$first_msg"
wrong="$(printf '%06d' $(( (10#$code + 1) % 1000000 )))"
call POST /verify "" "$(jq -nc --arg e "$email" --arg t "$wrong" '{type:"email_change",email:$e,token:$t}')"
[ "$status" = 403 ] && [ "$(field .code)" = otp_expired ] || fail "a wrong code was not refused (HTTP $status)"
call GET /user "$first_token"
[ "$(field .is_anonymous)" = true ] || fail "a wrong code registered the account"
ok "2 a wrong code is refused"

call POST /verify "" "$(jq -nc --arg e "$email" --arg t "$code" '{type:"email_change",email:$e,token:$t}')"
[ "$status" = 200 ] || fail "the resent code was refused (HTTP $status)"
if [ "$(field .user.id)" != "$first_id" ] || [ "$(field .user.is_anonymous)" != false ] || [ "$(field .user.email)" != "$email" ]; then
  fail "verification did not upgrade the same user"
fi
ok "3 the resent code upgrades the guest in place (same user id)"

last_msg="$msg_id"
new_guest
call PUT /user "$token" "$email_json"
[ "$status" = 422 ] && [ "$(field .code)" = email_exists ] || fail "a taken address was not reported as email_exists (HTTP $status)"
call POST /otp "" "$(jq -nc --arg e "$email" --arg c "$(challenge)" '{email:$e,create_user:false,code_challenge:$c,code_challenge_method:"s256"}')"
[ "$status" = 200 ] || fail "sign-in code request: HTTP $status"
wait_code "$email" "$last_msg"
call POST /verify "" "$(jq -nc --arg e "$email" --arg t "$code" '{type:"email",email:$e,token:$t}')"
[ "$status" = 200 ] && [ "$(field .user.id)" = "$first_id" ] || fail "the second guest did not sign in to the existing account (HTTP $status)"
ok "4 a second guest with the same address signs in to the existing account"

call POST /otp "" "$(jq -nc --arg e "otp-unknown-$(date +%s)-$RANDOM@example.com" '{email:$e,create_user:false}')"
[ "$status" != 200 ] || fail "an unknown address got a sign-in code"
ok "5 the sign-in route never creates an account"
```

- [ ] **Step 7: Make it executable and lint it**

Run: `chmod +x <repo>/scripts/auth/check-email-otp.sh`
Run: `bash -n <repo>/scripts/auth/check-email-otp.sh`
Expected: no output. (If `shellcheck` is installed, `shellcheck <repo>/scripts/auth/check-email-otp.sh` must report nothing above "info".)

- [ ] **Step 8: Commit**

```bash
git -C <repo> add supabase/config.toml supabase/templates/magic_link.html supabase/templates/email_change.html scripts/auth/check-email-otp.sh app/test/tool/auth_email_config_test.dart
git -C <repo> commit -m "chore(supabase): email confirmations on, Hebrew code-only templates, local OTP check (#647)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 8: Goldens and UX/a11y checks

**Files:**
- Modify: `app/test/goldens/settings_golden_test.dart`
- Create: `app/test/goldens/sign_in_golden_test.dart`
- Modify: `app/test/a11y/ux_guidelines_test.dart` (new entries right after the `settings-profile` entry, line 239)
- Modify: `docs/testing/goldens.md` (lines 46, 66, 80)
- Images: `app/test/goldens/images/settings__*` (8 regenerated, 2 new), `app/test/goldens/images/sign_in__*` (12 new)

**Interfaces:**
- Consumes: Tasks 4–5 (`SignInScreen`, `SettingsScreen.account`, `AppKeys`), `FakeAccountAuth`.

- [ ] **Step 1: Settings goldens get the production account card.** In `settings_golden_test.dart`, give `settings()` an `AccountAuth? account` parameter (default `FakeAccountAuth()` created per build, i.e. a guest, as in production) and pass it on; add, after `admin`, `GoldenCase('signed_in', () => settings(GoldenFixtures.activeUser, account: FakeAccountAuth(registeredEmail: _signedInEmail)), variants: GoldenVariant.phoneThemes)` with `const _signedInEmail = 'dana@example.com';` at file top (comment: kept here so `golden_fixtures.dart`, edited by several open PRs, is untouched). Update the doc comment: the account card (settings-profile §4.5, #647).

- [ ] **Step 2: Write `sign_in_golden_test.dart`** (header per `docs/testing/goldens.md`: `@Tags(<String>['golden'])`, `library;`, doc naming `sign-in.md`, "no Stitch screen", host: direct; `setUp(goldenAppSetUp)`):

```dart
Future<void> toCodeStep(WidgetTester t) async {
  await t.enterText(find.byKey(const ValueKey<String>(AppKeys.signInEmail)), 'dana@example.com');
  FocusManager.instance.primaryFocus?.unfocus();
  await settleGolden(t);
  await t.tap(find.byKey(const ValueKey<String>(AppKeys.signInSendCode)));
  await settleGolden(t);
  FocusManager.instance.primaryFocus?.unfocus();
  await settleGolden(t);
}
goldenCases('sign_in', <GoldenCase>[
  GoldenCase('email', () => SignInScreen(account: FakeAccountAuth())),
  GoldenCase('code', () => SignInScreen(account: FakeAccountAuth()), arrange: toCodeStep),
  GoldenCase('wrong_code', () => SignInScreen(account: FakeAccountAuth()),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await toCodeStep(t);
        await t.enterText(find.byKey(const ValueKey<String>(AppKeys.signInCode)), '654321');
        FocusManager.instance.primaryFocus?.unfocus();
        await settleGolden(t);
        await t.tap(find.byKey(const ValueKey<String>(AppKeys.signInVerify)));
        await settleGolden(t);
        FocusManager.instance.primaryFocus?.unfocus();
        await settleGolden(t);
      }),
  GoldenCase('reason', () => SignInScreen(account: FakeAccountAuth(), reason: 'כדי להוסיף מוצר יש להתחבר'),
      variants: GoldenVariant.phoneThemes),
]);
```

The frozen golden clock keeps the code step at `שליחת קוד חדש בעוד 60 שניות` (Task 3 rule: no notify without a change).

- [ ] **Step 3: See exactly which existing goldens fail**

Run: `env -C <repo>/app flutter --version`
Expected: Flutter 3.47.7 (Linux). Otherwise STOP: goldens may only be regenerated there.
Run: `env -C <repo>/app flutter test --tags golden`
Expected: failures only in `settings__populated__*` (4), `settings__admin__*` (2), `settings__loading__*` (2), plus the new `settings__signed_in__*` and `sign_in__*` (no baseline). Any other failing golden means an unintended change: find the cause before going on. Keep `app/test/goldens/failures/` `settings__*_masterImage.png` / `_testImage.png` for the PR's before/after.

- [ ] **Step 4: Regenerate only these two files**

Run: `env -C <repo>/app flutter test --update-goldens test/goldens/settings_golden_test.dart`
Run: `env -C <repo>/app flutter test --update-goldens test/goldens/sign_in_golden_test.dart`
Then look at every new/changed PNG (Read tool): RTL layout, the account card between the profile and filter cards, LTR address/code, Hebrew text, no overflow stripes, the code step shows the 60-second label.
Run: `env -C <repo>/app flutter test --tags golden`
Expected: All tests passed (219 tests: 216 goldens + 3 fixture checks).

- [ ] **Step 5: UX/a11y entries** in `ux_guidelines_test.dart` after `settings-profile` (same `Scaffold(body: SettingsScreen(...))` arguments plus `account:`; `FakeAccountAuth` from `../helpers/fake_account_auth.dart`):
  - `UxScreen('settings-profile-guest-account', … account: FakeAccountAuth() …, setUp: UxFixtures.emptyPrefs)`
  - `UxScreen('settings-profile-signed-in', … account: FakeAccountAuth(registeredEmail: 'dana@example.com') …, setUp: UxFixtures.emptyPrefs)`
  - `UxScreen('sign-in-email', () => SignInScreen(account: FakeAccountAuth()))`
  - `UxScreen('sign-in-code', () => SignInScreen(account: FakeAccountAuth()), arrange: (tester) async { await tester.enterText(find.byKey(const ValueKey<String>(AppKeys.signInEmail)), 'dana@example.com'); await tester.tap(find.byKey(const ValueKey<String>(AppKeys.signInSendCode))); })`

Run: `env -C <repo>/app flutter test test/a11y/ux_guidelines_test.dart`
Expected: All tests passed. A failing check on a new entry is fixed in the UI (tap target ≥ 48, labels, contrast via theme roles, wrapping at 2.0× / 320 dp), never with a skip.

- [ ] **Step 6: `docs/testing/goldens.md`**
  - Line 66 → `- **Settings** (\`settings_golden_test.dart\`, 10): \`settings__{populated,admin,loading,signed_in}\` (#647: account card, \`signed_in\` added).`
  - New line right after it: `- **Sign in** (\`sign_in_golden_test.dart\`, 12): \`sign_in__{email,code,wrong_code,reason}\` (#647, no Stitch art).`
  - `Inventory (202):` → `Inventory (216):`; `reports 205 tests (202 goldens + 3 fixture checks)` → `reports 219 tests (216 goldens + 3 fixture checks)` (if #668 merged first, add 14 to its numbers instead).

- [ ] **Step 7: Commit** (stage the PNGs by path; never `failures/`)

```bash
git -C <repo> add app/test/goldens/settings_golden_test.dart app/test/goldens/sign_in_golden_test.dart app/test/goldens/images app/test/a11y/ux_guidelines_test.dart docs/testing/goldens.md
git -C <repo> status --short
git -C <repo> commit -m "test(goldens): sign-in screens and the Settings account card (#647)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```
(`status --short` must show only `settings__*` and `sign_in__*` PNGs under `images/`.)

---

### Task 9: Prove it on a scratch Supabase stack (mail catcher)

No repo change. Never touch the shared stack (`allergy-detector`, port 54321): no `db reset`, no `stop`. `<scratch>` below is the directory printed by `mktemp -d`.

- [ ] **Step 1:** `mktemp -d` → note the path as `<scratch>`.
- [ ] **Step 2:** `cp -r <repo>/supabase <scratch>/supabase`
- [ ] **Step 3:** give the copy its own id and ports, a high email limit, and confirmations **off** (phase 1):
  `sed -i -e 's/^project_id = "allergy-detector"$/project_id = "allergy-detector-647"/' -e 's/= 5432\([0-9]\)$/= 5642\1/' -e 's/^inspector_port = 8083$/inspector_port = 8093/' -e 's/^email_sent = 2$/email_sent = 100/' -e '/^\[auth\.email\]$/,/^\[/ s/^enable_confirmations = true$/enable_confirmations = false/' <scratch>/supabase/config.toml`
- [ ] **Step 4:** `grep -n -E "^(project_id|port|shadow_port|inspector_port|email_sent|enable_confirmations) =" <scratch>/supabase/config.toml` → project `allergy-detector-647`, ports 5642x, 8093, `email_sent = 100`, the `[auth.email]` confirmation `false` (and the `[auth.sms]` one `false`).
- [ ] **Step 5:** `ss -ltnH '( sport >= :56420 and sport <= :56429 )'` → no output (ports free).
- [ ] **Step 6:** `supabase start --workdir <scratch>` → started (it must not mention `allergy-detector` without `-647`).
- [ ] **Step 7 (expected failure, the proof):** `supabase status -o env --workdir <scratch> | <repo>/scripts/auth/check-email-otp.sh` → exit 1 with `FAIL: the email change was applied without a code ([auth.email] enable_confirmations must be true)`. Record the line for the PR.
- [ ] **Step 8:** `supabase stop --workdir <scratch> --no-backup`
- [ ] **Step 9:** confirmations back on (phase 2): `sed -i '/^\[auth\.email\]$/,/^\[/ s/^enable_confirmations = false$/enable_confirmations = true/' <scratch>/supabase/config.toml`, then re-run Step 4 (the `[auth.email]` value is `true`, the `[auth.sms]` one still `false`).
- [ ] **Step 10:** `supabase start --workdir <scratch>`
- [ ] **Step 11:** `supabase status -o env --workdir <scratch> | <repo>/scripts/auth/check-email-otp.sh` → `OK 1` … `OK 5`, exit 0. Record the output for the PR. If a step fails, do not work around it in the app: a failure of 3 or 4 with the PKCE `code_challenge` means the app's requests would fail the same way → comment the output on #647, release the claim, return `STOPPED`.
- [ ] **Step 12:** `supabase stop --workdir <scratch> --no-backup`
- [ ] **Step 13:** `rm -rf <scratch>`
- [ ] **Step 14:** `docker ps --format '{{.Names}}'` → no name ends in `allergy-detector-647`; the shared stack's containers (if any were running before) are still there.

---

### Task 10: Specs and project docs

**Files:**
- Create: `docs/superpowers/specs/2026-05-19-stitch-screens/sign-in.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md`
- Modify: `CLAUDE.md` (Architecture, line "No authentication in MVP …")
- Modify: `docs/testing/local-supabase-e2e.md` (new section at the end)

- [ ] **Step 1: `sign-in.md`** — header `# התחברות / Sign in`, `Stitch screen: none (#647; built from existing components and tokens)`, `Maps to: app/lib/screens/sign_in_screen.dart`. Sections in the house format:
  1. *Purpose & context*: D1/D10; entry points (Settings account card §4.5 of settings-profile, `requireSignIn` for later callers such as #653); exits (back = cancel, success pops `true`).
  2. *Visual layout breakdown*: ASCII box of both steps (app bar, optional reason banner, heading, body, label + field, primary button, profile note / address line, resend + change-address text buttons), 480 dp max form width.
  3. *Component inventory*: detail app bar (glossary `#app-bar` detail variant, DD-15 title), text fields as `contact-us.md` §4, primary filled button, text buttons, info banner.
  4. *Element design*: the tokens listed in Task 4's UI paragraph; email and code fields LTR inside the RTL screen; code field digits only, 6 max, one-time-code autofill.
  5. *States & interactions*: email, sending (spinner, buttons disabled), code (resend countdown 60 s), verifying, every error with its copy (the Global Constraints table, copied verbatim), wrong vs expired rule (1 hour), success.
  6. *Data & controller contract*: `AccountAuth` / `AuthService` / `SignInController`; the two routes (upgrade in place with `email_change`, existing account with `email`, `shouldCreateUser: false`); a guest who signs in to an existing account leaves the guest's server rows (e.g. earlier `pending_reviews`) with the abandoned guest id — they are not merged; the local profile (SharedPreferences) is never touched by sign-in or sign-out; sign-out (all logout entry points) = `performLogout`.
  7. *Backend & hosted settings*: `enable_confirmations = true` and why (Task 9 proof), `otp_length = 6`, `otp_expiry = 3600`, templates `supabase/templates/*.html` with `{{ .Token }}`, minimum interval 60 s, built-in sender limit → #658; local proof `scripts/auth/check-email-otp.sh`.
  8. *Open questions*: copy is a draft for maintainer review; admin flag is read at startup only, so signing in to or out of an admin account shows the admin UI after a restart (server checks are unaffected, #504).

- [ ] **Step 2: `settings-profile.md`**
  - §1 exit paths: replace the bullet `"התנתק מהחשבון" logout button → clears local profile and navigates to onboarding or a signed-out state.` with `"התנתק מהחשבון" logout button → a signed-in account signs out to a guest session and keeps the local profile (#647); a guest's logout clears the local profile and returns to onboarding (§5.6).` and add a bullet `"התחברות" on the account card → the sign-in screen (sign-in.md).`
  - §2 layout: add an `Account card (≈ 120 pt)` block between the profile block and the product-filter section.
  - §3 table: add row `| 7 | Account card (guest: "התחברות"; signed in: the account's email) | — | Yes — §4.5 |`.
  - New `### 4.5 Account card (#647)` after §4.4: container, icon tile, title, both variants and copy, `AppKeys.settingsSignIn`, the card is hidden when no `AccountAuth` is wired (widget tests only).
  - §4.4 last bullet and §5.6 last bullet: append `For a signed-in account (#647) confirming signs out to a new guest session instead: the local profile is kept, Settings stays open and shows "התנתקת מהחשבון. הפרופיל נשמר במכשיר.". The drawer and admin logouts follow the same rule (performLogout).`
  - §6.4: retitle `### 6.4 Account (#647)` and replace its three bullets with: every install has an anonymous Supabase session; a guest may sign in with an email code (sign-in.md), which keeps the same user id for a new address; the profile stays in SharedPreferences in every case; logout per §5.6.

- [ ] **Step 3: `CLAUDE.md`** — replace `No authentication in MVP — allergen profiles are stored locally via SharedPreferences.` with `Every install starts with an anonymous Supabase session; a guest can sign in with a 6-digit code sent by email, which upgrades the same user in place (\`AuthService\` implements \`AccountAuth\`; \`SignInScreen\`, \`requireSignIn\`; spec \`sign-in.md\`, #647). Allergen profiles stay local in SharedPreferences either way.` Also in "Key conventions" nothing else changes.

- [ ] **Step 4: `docs/testing/local-supabase-e2e.md`** — append `## Email sign-in against the mail catcher (#647)`: what `scripts/auth/check-email-otp.sh` checks (OK 1–5), that it creates users so it runs on a scratch stack (`SUPABASE_WORKDIR` copy with its own `project_id` and ports, stop with `--no-backup`), the usage line, and that the mail catcher UI is at the stack's `[inbucket]` port (54324 by default) for manual tries with `flutter run --dart-define-from-file=e2e.env.json`.

- [ ] **Step 5: Path check**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs CLAUDE.md scripts supabase`
Expected: no output.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/sign-in.md docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md CLAUDE.md docs/testing/local-supabase-e2e.md
git -C <repo> commit -m "docs: sign-in screen spec, Settings account card, CLAUDE.md auth note (#647)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 11: Full verification

- [ ] `env -C <repo>/app flutter pub get` → resolves, no changes to `pubspec.lock` (no new dependency).
- [ ] `env -C <repo>/app flutter analyze lib test` → `No issues found!`
- [ ] `env -C <repo>/app flutter analyze` → `No issues found!` (covers `tool/`).
- [ ] `env -C <repo>/app flutter test` → `All tests passed!` (record the count). Do not add `pumpAndSettle` to `search_scan_screen_test.dart`.
- [ ] `env -C <repo>/app flutter test --tags golden` → `All tests passed!` (219).
- [ ] `env -C <repo>/app flutter build web --debug` → `✓ Built build/web`.
- [ ] `git -C <repo> status --short` → clean except `.claude/jobs/` (untracked, not ours) and no `app/test/goldens/failures/` staged. Delete `app/test/goldens/failures/` after copying the settings before/after images for the PR.

A failure here is fixed in the owning task's files and committed with `fix(...)`, then this task re-runs from the top.

---

### Task 12 (A6): Spec tracker `index.md`

**Files:** `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` — only the rows below.

- [ ] **Step 1: Row 15 (Settings & Profile, line 39).** Code stays ✓. Append to the end of the V-Spec cell (before its closing `)`): `; #647: §4.5 account card (guest: "התחברות" opens sign-in; signed in: the account's email, LTR) and §5.6 logout of a signed-in account signs out to a guest and keeps the profile`. Append to the end of the V-Art cell (before its closing `)`): `; #647 account card has no Stitch art (built from existing tokens, settings-profile §4.5); \`settings__*\` goldens regenerated, \`settings__signed_in\` added`.
- [ ] **Step 2: New row after row 23 (line 47):**
  `| 24 | התחברות (Sign in, #647) | \`sign-in\` | \`sign_in_screen.dart\` | ✗ | ✓ | ✓ | ✓ (#647: email step and code step built to sign-in.md §4–§5 from existing components and tokens; reached from the Settings account card and from \`requireSignIn\`) | — (no Stitch art; sign-in.md is the source) · golden: \`sign_in_golden_test.dart\` | — |`
- [ ] **Step 3: §4 row "settings — logged-out / no-profile" (line 111):** replace `Intentional architectural delta, no code change)` with `Intentional architectural delta, no code change; #647 added the guest account card with "התחברות" (settings-profile §4.5), the app's signed-out state, still not the art's create-profile card)`.
- [ ] **Step 4:** `git -C <repo> diff --stat -- docs/superpowers/specs/2026-05-19-stitch-screens/index.md` → only `index.md`, 3 lines changed + 1 added.
- [ ] **Step 5: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(specs): tracker rows for sign-in and the Settings account card (#647)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 13 (A7–A9): Drift check, PR, hand-back

- [ ] **A7 drift:** `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline` → only this branch's commits (plan + Tasks 1–8, 10, 12 and any `fix(...)`). A commit not made for #647 → comment on #647, release the claim (A9 command), return `STOPPED foreign commits on branch`.
- [ ] **A8 push:** `git -C <repo> push -u origin agent/issue-647-email-code-sign-in`
- [ ] **A8 PR:** `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-647-email-code-sign-in --title "feat(auth): email-code sign-in that keeps the guest's data (#647)" --body-file <file>` where `<file>` is written in the session scratchpad (not in the repo) with these sections:
  - `Closes #647`
  - **Summary**: the routes (upgrade in place / existing account), `SignInScreen`, `requireSignIn`, Settings account card, one logout rule (`performLogout`) for Settings, the user drawer and admin screens, config + templates, check script.
  - **Choices for review**: guest logout unchanged (clears the profile, §5.6) while a signed-in logout keeps it; wrong vs expired decided by the 1-hour lifetime because GoTrue returns `otp_expired` for both; a guest's earlier server rows stay with the abandoned guest id when signing in to an existing account (not merged); Hebrew copy is a draft (sign-in.md §5); no DD number added.
  - **Verification**: the Task 11 outputs (pub get, analyze 0 issues, test count, goldens 219 passed, web debug build) and the Task 9 outputs (phase 1 `FAIL: the email change was applied without a code …`, phase 2 `OK 1`–`OK 5`; scratch project `allergy-detector-647`, ports 5642x, stopped with `--no-backup`, deleted; shared stack untouched). E2E: not run locally; `run-e2e` label added.
  - **Goldens**: regenerated `settings__populated__{light,dark}__{phone,wide}`, `settings__admin__{light,dark}__phone`, `settings__loading__{light,dark}__phone` (account card added) with before/after images; new `settings__signed_in__{light,dark}__phone` and `sign_in__{email,code}__{light,dark}__{phone,wide}`, `sign_in__{wrong_code,reason}__{light,dark}__phone`.
  - **Maintainer steps on the hosted project (not done by this PR):** (1) Authentication → Providers → Email: "Confirm email" **on** (otherwise an email change applies without the code), email OTP length 6, OTP expiry 3600 s, anonymous sign-ins and new sign-ups stay on; (2) Email templates "Magic Link" and "Change Email Address": subjects `קוד הכניסה שלך` / `קוד האימות שלך`, bodies from `supabase/templates/magic_link.html` / `email_change.html` (must contain `{{ .Token }}`); (3) the built-in sender allows 2 emails per hour → custom SMTP (#658) before founders; keep the email minimum interval at 60 s (matches the app's resend wait); (4) do not `supabase config push` this local config (its `site_url` and limits are local values).
  - **Follow-ups**: the admin flag is read once at startup, so signing in to / out of an admin account shows the admin UI only after a restart (server checks unaffected, #504).
  - **Risks**: the conflicts listed in this plan's Risks section.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] `gh pr edit <number> --repo Maortz/allergy-detector --add-label run-e2e`
- [ ] **A9:** `gh issue comment 647 --repo Maortz/allergy-detector --body "Implemented in <PR URL>. Hosted settings the maintainer must apply are listed in the PR body."`
- [ ] **A9 release claim:** `gh issue edit 647 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] Return `PR_OPENED <PR URL>`.
