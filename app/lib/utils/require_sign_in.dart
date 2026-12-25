import 'package:flutter/material.dart';

import '../screens/sign_in_screen.dart';
import '../services/account_auth.dart';

/// The reusable "sign in to continue" step (#647). Returns true when the user
/// ends registered; the caller then continues what it was doing.
///
/// A registered account continues at once; a guest sees [SignInScreen] (with
/// the optional [reason] above the form) and backing out returns false.
Future<bool> requireSignIn(
  BuildContext context, {
  required AccountAuth account,
  String? reason,
}) async {
  if (account.isRegistered) return true;
  await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: (_) => SignInScreen(account: account, reason: reason),
    ),
  );
  return account.isRegistered;
}
