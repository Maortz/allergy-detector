import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../utils/validators.dart';
import 'account_auth.dart';

/// Where the email-code sign-in flow is (#647).
enum SignInStep { email, code, done }

/// Owns the two-step email-code sign-in flow (#647): address → code, error
/// mapping, and the clock-driven resend countdown. The screen only renders it.
///
/// The countdown ticks once a second but notifies only when the number of
/// seconds left changes, and stops at zero, so a frozen clock (goldens, UX
/// checks) never schedules frames.
class SignInController extends ChangeNotifier {
  SignInController({
    required AccountAuth account,
    required DateTime Function() now,
    this.resendWait = defaultResendWait,
    this.codeLifetime = defaultCodeLifetime,
  }) : _account = account,
       _now = now;

  /// Wait before a new code may be requested (the hosted default minimum
  /// interval between emails).
  static const Duration defaultResendWait = Duration(seconds: 60);

  /// How long a code is valid; matches `otp_expiry = 3600` in
  /// `supabase/config.toml`.
  static const Duration defaultCodeLifetime = Duration(hours: 1);

  final Duration resendWait;
  final Duration codeLifetime;

  final AccountAuth _account;
  final DateTime Function() _now;

  static final RegExp _whitespace = RegExp(r'\s');
  static final RegExp _sixDigits = RegExp(r'^\d{6}$');

  SignInStep _step = SignInStep.email;
  bool _busy = false;
  SignInFailure? _failure;
  CodeRequest? _request;
  DateTime? _sentAt;
  DateTime? _resendAvailableAt;
  int _resendSecondsLeft = 0;
  Timer? _ticker;
  bool _disposed = false;

  SignInStep get step => _step;
  bool get busy => _busy;
  SignInFailure? get failure => _failure;

  /// Normalised address of the current request.
  String? get email => _request?.email;

  /// Seconds until a new code may be requested; 0 when no countdown runs.
  int get resendSecondsLeft => _resendSecondsLeft;

  bool get canResend =>
      _step == SignInStep.code && !_busy && _resendSecondsLeft == 0;

  /// Requests a code for [input] (trimmed and lower-cased).
  Future<void> submitEmail(String input) async {
    if (_busy) return;
    final email = input.trim().toLowerCase();
    if (!Validators.isValidEmail(email)) {
      _failure = SignInFailure.invalidEmail;
      _notify();
      return;
    }
    _start();
    try {
      final request = await _account.requestCode(email);
      if (_disposed) return;
      _request = request;
      _step = SignInStep.code;
      _codeSent();
    } catch (error) {
      if (_disposed) return;
      _failure = classifySignInError(error);
    } finally {
      _finish();
    }
  }

  /// Verifies [input] (whitespace removed); true once the account is signed in.
  Future<bool> submitCode(String input) async {
    final request = _request;
    if (_busy || _step != SignInStep.code || request == null) return false;
    final code = input.replaceAll(_whitespace, '');
    if (!_sixDigits.hasMatch(code)) {
      _failure = SignInFailure.incompleteCode;
      _notify();
      return false;
    }
    _start();
    try {
      await _account.verifyCode(request, code);
      if (_disposed) return true;
      _step = SignInStep.done;
      _stopCountdown();
      return true;
    } catch (error) {
      if (_disposed) return false;
      var failure = classifySignInError(error);
      final sentAt = _sentAt;
      if (failure == SignInFailure.wrongCode &&
          sentAt != null &&
          _now().difference(sentAt) >= codeLifetime) {
        failure = SignInFailure.expiredCode;
      }
      _failure = failure;
      return false;
    } finally {
      _finish();
    }
  }

  /// Sends a new code on the same route once the wait is over.
  Future<void> resend() async {
    final request = _request;
    if (!canResend || request == null) return;
    _start();
    try {
      await _account.resendCode(request);
      if (_disposed) return;
      _codeSent();
    } catch (error) {
      if (_disposed) return;
      _failure = classifySignInError(error);
    } finally {
      _finish();
    }
  }

  /// Back to the email step; clears the failure and stops the countdown.
  void changeEmail() {
    if (_busy) return;
    _step = SignInStep.email;
    _failure = null;
    _stopCountdown();
    _notify();
  }

  void _start() {
    _busy = true;
    _failure = null;
    _notify();
  }

  void _finish() {
    if (_disposed) return;
    _busy = false;
    _notify();
  }

  void _codeSent() {
    final now = _now();
    _sentAt = now;
    _resendAvailableAt = now.add(resendWait);
    _resendSecondsLeft = _secondsLeft();
    _ticker?.cancel();
    _ticker = _resendSecondsLeft == 0
        ? null
        : Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    if (_disposed) return;
    final left = _secondsLeft();
    if (left == 0) {
      _ticker?.cancel();
      _ticker = null;
    }
    if (left != _resendSecondsLeft) {
      _resendSecondsLeft = left;
      _notify();
    }
  }

  int _secondsLeft() {
    final availableAt = _resendAvailableAt;
    if (availableAt == null) return 0;
    final left = availableAt.difference(_now());
    if (left <= Duration.zero) return 0;
    return math.max(
      0,
      (left.inMicroseconds / Duration.microsecondsPerSecond).ceil(),
    );
  }

  void _stopCountdown() {
    _ticker?.cancel();
    _ticker = null;
    _resendAvailableAt = null;
    _resendSecondsLeft = 0;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    _ticker = null;
    super.dispose();
  }
}
