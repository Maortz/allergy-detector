import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Which server flow a sign-in code belongs to (#647).
enum CodeRoute {
  /// A new address: the anonymous user is upgraded in place (same user id),
  /// verified as an email change.
  upgradeGuest,

  /// An address that already has an account: a sign-in code for that account,
  /// verified as an email OTP. Never creates an account.
  existingAccount,
}

/// A code that was sent to [email] on [route].
@immutable
class CodeRequest {
  const CodeRequest({required this.email, required this.route});

  final String email;
  final CodeRoute route;

  @override
  bool operator ==(Object other) =>
      other is CodeRequest && other.email == email && other.route == route;

  @override
  int get hashCode => Object.hash(email, route);
}

/// Why a sign-in step failed, as the user is told about it.
enum SignInFailure {
  invalidEmail,
  incompleteCode,
  wrongCode,
  expiredCode,
  tooManyRequests,
  network,
  unknown,
}

/// The account side of email-code sign-in (#647, D1/D10).
abstract interface class AccountAuth {
  /// True when the session belongs to a registered (non-anonymous) account.
  bool get isRegistered;

  /// The registered account's address; null for a guest.
  String? get registeredEmail;

  /// Emits on every auth change (sign-in, sign-out, token refresh, ...).
  Stream<void> get accountChanges;

  /// Sends a 6-digit code to [email] and says which route it belongs to.
  Future<CodeRequest> requestCode(String email);

  /// Sends a new code for [request] on the same route.
  Future<void> resendCode(CodeRequest request);

  /// Verifies [code] for [request]. Throws on a wrong or expired code.
  Future<void> verifyCode(CodeRequest request, String code);

  /// Signs a registered account out. Always ends as a guest (best effort) and
  /// never touches the local profile.
  Future<void> signOut();

  /// Deletes this account on the server (#654), then ends as a guest (best
  /// effort, like [signOut]). Throws when the server refused or could not be
  /// reached; the account is then intact. Never touches the local profile.
  Future<void> deleteAccount();
}

/// Maps an error thrown by [AccountAuth] to what the user is told.
///
/// GoTrue answers both a wrong and an expired code with `otp_expired`, so this
/// says [SignInFailure.wrongCode]; the caller decides "expired" from the time
/// the code was sent.
SignInFailure classifySignInError(Object error) {
  if (error is AuthRetryableFetchException) {
    final status = int.tryParse(error.statusCode ?? '');
    return status == null ? SignInFailure.network : SignInFailure.unknown;
  }
  if (error is TimeoutException) return SignInFailure.network;
  if (error is AuthException) {
    final code = error.code;
    if (error.statusCode == '429' ||
        code == ErrorCode.overEmailSendRateLimit.code ||
        code == ErrorCode.overRequestRateLimit.code) {
      return SignInFailure.tooManyRequests;
    }
    if (code == ErrorCode.otpExpired.code) return SignInFailure.wrongCode;
    if (code == 'email_address_invalid' ||
        code == ErrorCode.validationFailed.code) {
      return SignInFailure.invalidEmail;
    }
  }
  return SignInFailure.unknown;
}

/// What [performLogout] did.
enum LogoutOutcome {
  /// A registered account was signed out to a guest; the profile is kept.
  signedOut,

  /// A guest (or no account wiring): the local profile was cleared.
  profileCleared,
}

/// Whether [performLogout] keeps the local profile for [account]: only a
/// registered account does (#647). The D-2 dialog text follows it (#674).
bool logoutKeepsProfile(AccountAuth? account) =>
    account != null && account.isRegistered;

/// The one logout rule for every logout entry point (#647, settings-profile
/// §5.6): a registered account signs out and keeps the local profile; a guest
/// (or no [account]) clears the local profile as before.
Future<LogoutOutcome> performLogout({
  required AccountAuth? account,
  required VoidCallback clearLocalProfile,
}) async {
  if (logoutKeepsProfile(account)) {
    await account!.signOut();
    return LogoutOutcome.signedOut;
  }
  clearLocalProfile();
  return LogoutOutcome.profileCleared;
}

/// The one account-deletion rule (#654): the server deletes the account and
/// the app goes on as a guest. The allergen profile on the device stays
/// unless [clearLocalProfile] is true; then [onClearLocalProfile] clears it,
/// as a guest logout does. Returns false when the deletion failed: the
/// account and the local profile are then left as they were.
Future<bool> performAccountDeletion({
  required AccountAuth account,
  required bool clearLocalProfile,
  required VoidCallback onClearLocalProfile,
}) async {
  try {
    await account.deleteAccount();
  } on Exception catch (error, stackTrace) {
    debugPrint('Account deletion failed: $error\n$stackTrace');
    return false;
  }
  if (clearLocalProfile) onClearLocalProfile();
  return true;
}
