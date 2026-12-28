import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'account_auth.dart';

/// Thrown by [AuthService.ensureSession] when anonymous sign-in completes
/// without an error but yields no user (e.g. anonymous sign-ins are disabled
/// server-side, so the provider returns an empty `AuthResponse` instead of
/// throwing). Collapses the old ambiguous "returns null OR throws" contract
/// into a single failure path so callers only handle the thrown case.
class AuthSessionException implements Exception {
  const AuthSessionException(this.message);

  final String message;

  @override
  String toString() => 'AuthSessionException: $message';
}

/// Coarse auth state the app reasons about (issue #174). [authenticated] is a
/// registered account (email-code sign-in, #647); [anonymous] is a guest on
/// the anonymous session every install starts with.
///
/// Callers that only care about "logged in vs not" should treat [anonymous]
/// the same as [authenticated]; both carry a live session.
///
/// [signedOut] is also the transient pre-bootstrap state before
/// [AuthService.ensureSession] has run.
enum AuthSessionState { authenticated, anonymous, signedOut }

/// Backend foundation for Supabase auth (issue #79) — session + RLS, plus the
/// email-code upgrade of step 3 below (#647, [AccountAuth]).
///
/// The MVP keeps working without a logged-in user by bootstrapping an anonymous
/// Supabase session on startup ([ensureSession]). That gives every install a
/// stable `auth.uid()` so the RLS-protected `profiles` / `favorites` / `reviews`
/// tables (see `supabase/schema.sql`) are writable without forcing a login.
///
/// ## Migration path from the SharedPreferences-only profile
/// Today the user profile (selected allergens, display name, filter level,
/// onboarding flag) lives only in SharedPreferences (`AppShell`). This service
/// is the seam to move it server-side incrementally, with **no breaking step**:
///   1. (this issue) Stand up the session + `profiles` table + RLS. The local
///      profile remains the source of truth; nothing reads from `profiles` yet.
///   2. (follow-up) On first run with a session, upsert the local profile into
///      `profiles` keyed on [currentUserId], then read-through on later runs —
///      SharedPreferences becomes an offline cache.
///   3. (#647, [requestCode] / [verifyCode]) Email-code upgrade. Because
///      Supabase upgrades an anonymous user **in place** (same
///      `auth.users.id`), every row written while anonymous survives the
///      upgrade with no data migration.
/// `is_admin` also moves here (server-trusted), replacing the client-mutable
/// SharedPreferences flag flagged in `models/user_profile.dart`.
///
/// ## Pre-flight before a privileged write (issue #175)
/// Startup calls [bootstrapSession] without awaiting it (#702), so the first
/// screen is drawn before the session exists and, if the network is down or
/// hangs, the app keeps running with no session. Any
/// **privileged write** (a mutation against an RLS table scoped by
/// `auth.uid()` — community review approve/reject today; favorites/profile
/// sync later) MUST therefore re-attempt the bootstrap *at the point of need*
/// by awaiting [ensureSession] immediately before issuing the write:
///
/// ```dart
/// Future<void> doPrivilegedThing() async {
///   await _authService.ensureSession(); // no-op if live; retries if not
///   await _client.from('rls_table').update(...);
/// }
/// ```
///
/// [ensureSession] is idempotent (a no-op when a live session exists; an
/// expired one is renewed first, #738) and clears its shared in-flight sign-in
/// on failure, so this pre-flight naturally recovers
/// from a failed startup bootstrap. If it still cannot establish a session it
/// throws — let that propagate so the write is aborted and the caller can keep
/// the item for retry rather than silently writing without a session.
/// `CommunityReviewController.approve` / `.reject` are the first consumers.
class AuthService implements AccountAuth {
  AuthService(this._client);

  /// The live account on `Supabase.instance.client`, or null when Supabase is
  /// not initialised (widget tests). `Supabase.instance` asserts in that case
  /// (debug/test builds), so the access is guarded. The single default for
  /// `AppShell` and `MainContainer` (#673).
  static AuthService? tryLive() {
    try {
      return AuthService(Supabase.instance.client);
    } catch (_) {
      return null;
    }
  }

  final SupabaseClient _client;

  /// In-flight anonymous sign-in request per auth client, shared by every
  /// [AuthService] on that client. Screens build their own instances, so a
  /// write during the start-up sign-in must join it rather than create a
  /// second guest (#702). Holds the raw request, not a caller's timed-out
  /// wait: it is cleared only when the request itself settles (so a later
  /// call can retry after a failure) or after [signInAbandonAfter].
  static final Expando<Future<User>> _signInsInFlight =
      Expando<Future<User>>('anonymous sign-in in flight');

  /// How long one caller of [ensureSession] waits for the sign-in before it
  /// fails with a [TimeoutException] (#702), so a write's pre-flight never
  /// waits forever. The timeout ends only that caller's wait: the request
  /// stays shared, and the next caller joins it with a fresh wait instead of
  /// starting a second sign-up (two guests for one install). Matches the
  /// catalog's per-attempt timeout.
  static const Duration signInTimeout = Duration(seconds: 15);

  /// How long a sign-in request that has not answered stays shared (#702).
  /// After this the request is treated as dead (a connection that will never
  /// answer) and the next caller starts a fresh sign-up, so the app recovers
  /// once the network is back. `.timeout` cannot cancel the HTTP request: if
  /// an abandoned request still answers later, gotrue stores that session.
  static const Duration signInAbandonAfter = Duration(minutes: 2);

  GoTrueClient get _auth => _client.auth;

  /// The signed-in user, or null before [ensureSession] resolves / if auth is
  /// unavailable.
  User? get currentUser => _auth.currentUser;

  /// Stable id for the current session's user, used to scope user-owned rows.
  String? get currentUserId => _auth.currentUser?.id;

  /// True once a (anonymous or real) session exists.
  bool get isAuthenticated => _auth.currentSession != null;

  /// Broadcasts a coarse [AuthSessionState] on every auth change. Backed by the
  /// gotrue `BehaviorSubject`, so a new listener immediately gets the current
  /// state.
  Stream<AuthSessionState> get sessionState =>
      _auth.onAuthStateChange.map(authSessionStateFor);

  @override
  bool get isRegistered {
    final user = currentUser;
    return user != null && !user.isAnonymous;
  }

  @override
  String? get registeredEmail => isRegistered ? currentUser!.email : null;

  @override
  Stream<void> get accountChanges => _auth.onAuthStateChange.map((_) {});

  /// A new address upgrades the guest in place (an email change on the
  /// anonymous user, same id); an address that already has an account gets a
  /// sign-in code for that account, which never creates one.
  @override
  Future<CodeRequest> requestCode(String email) async {
    final user = await ensureSession();
    if (!user.isAnonymous) {
      throw const AuthSessionException('already registered');
    }
    try {
      await _auth.updateUser(UserAttributes(email: email));
      return CodeRequest(email: email, route: CodeRoute.upgradeGuest);
    } on AuthApiException catch (error) {
      if (error.code != ErrorCode.emailExists.code) rethrow;
    }
    await _auth.signInWithOtp(email: email, shouldCreateUser: false);
    return CodeRequest(email: email, route: CodeRoute.existingAccount);
  }

  @override
  Future<void> resendCode(CodeRequest request) async {
    switch (request.route) {
      case CodeRoute.upgradeGuest:
        await _auth.updateUser(UserAttributes(email: request.email));
      case CodeRoute.existingAccount:
        await _auth.signInWithOtp(
          email: request.email,
          shouldCreateUser: false,
        );
    }
  }

  @override
  Future<void> verifyCode(CodeRequest request, String code) async {
    final response = await _auth.verifyOTP(
      email: request.email,
      token: code,
      type: request.route == CodeRoute.upgradeGuest
          ? OtpType.emailChange
          : OtpType.email,
    );
    final user = response.session?.user;
    if (user == null || user.isAnonymous) {
      throw const AuthSessionException(
        'verification returned no registered session',
      );
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } on AuthException {
      // The local session is already gone; server revocation is best effort.
    }
    try {
      await ensureSession();
    } catch (_) {
      // A later privileged write retries the bootstrap (#175).
    }
  }

  /// `delete_my_account` deletes the caller's account in one transaction
  /// (`supabase/migrations/20261227210000_add_account_deletion.sql`): if it
  /// throws, nothing was deleted and the session is kept. Afterwards the
  /// session belongs to a deleted user, so [signOut] drops it (the server
  /// answers 403/404, which gotrue ignores) and starts a new guest.
  @override
  Future<void> deleteAccount() async {
    await _client.rpc<void>('delete_my_account');
    await signOut();
  }

  /// Idempotently guarantees a session exists, signing in anonymously if not.
  ///
  /// Safe to call unconditionally on startup: a live session restored from
  /// local storage resolves to its user with no request. An **expired** one
  /// is renewed first, and when the server refuses the renewal
  /// (`refresh_token_not_found`, e.g. a guest deleted by the daily clean-up,
  /// #710) a new guest is signed in, so the first write after start-up does
  /// not fail (#738). A renewal that fails without dropping the session
  /// (offline) throws.
  ///
  /// On a fresh sign-in it resolves to the new (anonymous) user, or **throws**:
  /// a gotrue error when the provider/network fails, or [AuthSessionException]
  /// when sign-in completes but returns no user (e.g. anonymous sign-ins are
  /// disabled server-side). It resolves to a non-null [User] on success or
  /// throws — the return type is `Future<User>`, so callers handle exactly one
  /// failure path: the thrown case. Startup callers must keep working when it
  /// throws (the no-auth MVP path reads/writes only local storage) and never
  /// block the UI on it.
  ///
  /// Concurrent calls share one sign-in per auth client, across [AuthService]
  /// instances (#702): the first caller starts it, the rest await the same
  /// request, avoiding duplicate anonymous sign-ins. Each caller fails with a
  /// [TimeoutException] if the sign-in has not answered within
  /// [signInTimeout]; the request itself stays shared, so a caller after a
  /// timeout joins it rather than creating a second guest. The shared request
  /// is cleared once it settles (success or error), so a later call can retry
  /// after a failure, or after [signInAbandonAfter] if it never answers.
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

  /// Starts the anonymous sign-in on [auth] and shares it in
  /// [_signInsInFlight] until it settles or [signInAbandonAfter] passes.
  Future<User> _startSharedSignIn(GoTrueClient auth) {
    final signIn = _signInAnonymously();
    _signInsInFlight[auth] = signIn;
    void unshare() {
      if (identical(_signInsInFlight[auth], signIn)) {
        _signInsInFlight[auth] = null;
      }
    }

    final abandon = Timer(signInAbandonAfter, unshare);
    signIn.whenComplete(() {
      abandon.cancel();
      unshare();
    }).ignore();
    return signIn;
  }

  /// Creates the guest session in the background. Started by `startApp`
  /// without awaiting, so the first screen never waits for the network (#702).
  ///
  /// Never throws: a failure leaves the app in the no-auth path, and the next
  /// privileged write's pre-flight retries the sign-in (#175).
  Future<void> bootstrapSession() async {
    try {
      await ensureSession();
    } catch (e, st) {
      debugPrint('Anonymous session bootstrap failed; continuing no-auth: $e\n$st');
    }
  }

  Future<User> _signInAnonymously() async {
    final response = await _auth.signInAnonymously();
    return requireUser(response);
  }

  /// Pure extraction of the user from an anonymous-sign-in [response], throwing
  /// [AuthSessionException] when the provider returned no user. Static + pure so
  /// the null-user contract is unit-testable without a live Supabase client.
  static User requireUser(AuthResponse response) {
    final user = response.user;
    if (user == null) {
      throw const AuthSessionException(
        'anonymous sign-in returned no user (provider disabled?)',
      );
    }
    return user;
  }

  /// Pure mapping from a gotrue [AuthState] to the app's coarse state. Extracted
  /// so the session→UI-state logic is unit-testable without a live client.
  ///
  /// A session whose user is anonymous maps to [AuthSessionState.anonymous]; any
  /// other live session maps to [authenticated]; no session maps to [signedOut].
  static AuthSessionState authSessionStateFor(AuthState state) {
    final session = state.session;
    if (session == null) return AuthSessionState.signedOut;
    return session.user.isAnonymous
        ? AuthSessionState.anonymous
        : AuthSessionState.authenticated;
  }
}
