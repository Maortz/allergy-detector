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

  /// Thrown by [deleteAccount] (#654); the account then stays registered.
  Object? deleteError;

  /// When set, [requestCode] waits for it before answering.
  Completer<void>? requestGate;

  /// When set, [deleteAccount] waits for it before answering (#654).
  Completer<void>? deleteGate;

  final List<String> requestedEmails = <String>[];
  final List<String> verifiedCodes = <String>[];
  int resendCalls = 0;
  int signOutCalls = 0;
  int deleteCalls = 0;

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

  @override
  Future<void> deleteAccount() async {
    deleteCalls++;
    final gate = deleteGate;
    if (gate != null) await gate.future;
    final error = deleteError;
    if (error != null) throw error;
    _email = null;
    _changes.add(null);
  }

  /// Makes the account registered as [email] and notifies listeners.
  void signInAs(String email) {
    _email = email;
    _changes.add(null);
  }

  /// Notifies listeners without changing the account, as a token refresh
  /// does (#673).
  void emitRefresh() => _changes.add(null);

  /// Puts [error] on [accountChanges], as a failed token refresh does (#673).
  void emitError(Object error) => _changes.addError(error);

  /// Whether anything still listens to [accountChanges] (#673).
  bool get hasListeners => _changes.hasListener;
}
