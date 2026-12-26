import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_keys.dart';
import '../core/app_services_scope.dart';
import '../services/account_auth.dart';
import '../services/sign_in_controller.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../widgets/e2e_target.dart';

/// What the user is told for each [SignInFailure] (sign-in.md §5, #647).
String signInFailureMessage(SignInFailure failure) => switch (failure) {
  SignInFailure.invalidEmail => 'נא להזין כתובת מייל תקינה',
  SignInFailure.incompleteCode => 'נא להזין את 6 הספרות של הקוד',
  SignInFailure.wrongCode => 'הקוד שגוי. נא לבדוק ולנסות שוב',
  SignInFailure.expiredCode => 'תוקף הקוד פג. נא לבקש קוד חדש',
  SignInFailure.tooManyRequests => 'יותר מדי ניסיונות. נא לחכות מעט ולנסות שוב',
  SignInFailure.network => 'אין חיבור לאינטרנט. נא לבדוק את החיבור ולנסות שוב',
  SignInFailure.unknown => 'משהו השתבש. נא לנסות שוב',
};

/// The resend button's label for [secondsLeft] of the wait (0 = ready).
String resendLabel(int secondsLeft) {
  if (secondsLeft <= 0) return 'שליחת קוד חדש';
  if (secondsLeft == 1) return 'שליחת קוד חדש בעוד שנייה';
  return 'שליחת קוד חדש בעוד $secondsLeft שניות';
}

/// Email-code sign-in (#647, sign-in.md): an address, then the 6-digit code
/// sent to it. Pops `true` once the account is signed in; back cancels.
///
/// All flow logic lives in [SignInController]; this widget only renders it.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key, required this.account, this.reason});

  final AccountAuth account;

  /// Optional line shown above the form, e.g. why a contribution needs an account.
  final String? reason;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  late final SignInController _controller;
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();
  final FocusNode _codeFocus = FocusNode();
  SignInStep _shownStep = SignInStep.email;

  @override
  void initState() {
    super.initState();
    final clock = AppServicesScope.of(context).clock;
    _controller = SignInController(account: widget.account, now: clock.now)
      ..addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onControllerChanged)
      ..dispose();
    _emailController.dispose();
    _codeController.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    final step = _controller.step;
    if (step == _shownStep) return;
    _shownStep = step;
    if (step == SignInStep.code) {
      _codeController.clear();
      _codeFocus.requestFocus();
    }
  }

  void _sendCode() => _controller.submitEmail(_emailController.text);

  Future<void> _verify() async {
    final signedIn = await _controller.submitCode(_codeController.text);
    if (signedIn && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surfaceContainerLow,
      appBar: AppBar(
        // Glossary detail bar, DD-15 right-aligned title (as contact_screen).
        title: Text(
          'התחברות',
          style: AppTypography.titleSm.copyWith(color: cs.onSurface),
        ),
        backgroundColor: cs.surfaceContainer,
        elevation: 0,
        centerTitle: false,
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ListenableBuilder(
                listenable: _controller,
                builder: (context, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.reason case final reason?) ...[
                      _ReasonBanner(text: reason),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    if (_controller.step == SignInStep.email)
                      ..._emailStep(context)
                    else
                      ..._codeStep(context),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String? get _errorText {
    final failure = _controller.failure;
    return failure == null ? null : signInFailureMessage(failure);
  }

  List<Widget> _emailStep(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return [
      Text(
        'כניסה עם קוד במייל',
        style: AppTypography.titleLg.copyWith(color: cs.onSurface),
      ),
      const SizedBox(height: AppSpacing.sm),
      Text(
        'נשלח אליך קוד בן 6 ספרות. אין צורך בסיסמה.',
        style: AppTypography.bodyMd.copyWith(color: cs.onSurfaceVariant),
      ),
      const SizedBox(height: AppSpacing.lg),
      _FieldLabel(text: 'כתובת מייל'),
      const SizedBox(height: AppSpacing.sm),
      E2ETarget(
        id: AppKeys.signInEmail,
        child: TextField(
          controller: _emailController,
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.left,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _sendCode(),
          style: AppTypography.bodyMd.copyWith(color: cs.onSurface),
          decoration: _inputDecoration(
            context,
            hint: 'name@example.com',
            prefixIcon: Icons.email_outlined,
            errorText: _errorText,
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.lg),
      E2ETarget(
        id: AppKeys.signInSendCode,
        child: _PrimaryButton(
          label: 'שליחת קוד',
          busy: _controller.busy,
          onPressed: _sendCode,
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      Text(
        'הפרופיל והאלרגנים שלך נשמרים במכשיר גם אחרי ההתחברות.',
        style: AppTypography.bodySm.copyWith(color: cs.onSurfaceVariant),
      ),
    ];
  }

  List<Widget> _codeStep(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final busy = _controller.busy;
    return [
      Text(
        'הזנת הקוד',
        style: AppTypography.titleLg.copyWith(color: cs.onSurface),
      ),
      const SizedBox(height: AppSpacing.sm),
      Text(
        'שלחנו קוד בן 6 ספרות אל',
        style: AppTypography.bodyMd.copyWith(color: cs.onSurfaceVariant),
      ),
      const SizedBox(height: AppSpacing.xs),
      Directionality(
        textDirection: TextDirection.ltr,
        child: Text(
          _controller.email ?? '',
          textAlign: TextAlign.right,
          style: AppTypography.bodyMdBold.copyWith(color: cs.onSurface),
        ),
      ),
      const SizedBox(height: AppSpacing.lg),
      _FieldLabel(text: 'קוד אימות'),
      const SizedBox(height: AppSpacing.sm),
      E2ETarget(
        id: AppKeys.signInCode,
        child: TextField(
          controller: _codeController,
          focusNode: _codeFocus,
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(6),
          ],
          autofillHints: const [AutofillHints.oneTimeCode],
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _verify(),
          style: AppTypography.titleLg.copyWith(
            color: cs.onSurface,
            letterSpacing: AppSpacing.sm,
          ),
          decoration: _inputDecoration(
            context,
            hint: '6 ספרות',
            prefixIcon: Icons.pin_outlined,
            errorText: _errorText,
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.lg),
      E2ETarget(
        id: AppKeys.signInVerify,
        child: _PrimaryButton(
          label: 'אימות והתחברות',
          busy: busy,
          onPressed: _verify,
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      E2ETarget(
        id: AppKeys.signInResend,
        child: TextButton(
          onPressed: _controller.canResend ? _controller.resend : null,
          style: _textButtonStyle,
          child: Text(resendLabel(_controller.resendSecondsLeft)),
        ),
      ),
      TextButton(
        onPressed: busy ? null : _controller.changeEmail,
        style: _textButtonStyle,
        child: const Text('שינוי כתובת המייל'),
      ),
    ];
  }

  static final ButtonStyle _textButtonStyle = TextButton.styleFrom(
    minimumSize: const Size.fromHeight(48),
    textStyle: AppTypography.labelBold,
  );

  InputDecoration _inputDecoration(
    BuildContext context, {
    required String hint,
    required IconData prefixIcon,
    String? errorText,
  }) {
    final cs = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(12);
    return InputDecoration(
      hintText: hint,
      // letterSpacing 0: the code field's wide digit spacing must not leak
      // into its hint and error lines.
      hintStyle: AppTypography.bodyMd.copyWith(
        color: cs.onSurfaceVariant,
        letterSpacing: 0,
      ),
      errorText: errorText,
      errorStyle: AppTypography.bodySm.copyWith(
        color: cs.error,
        letterSpacing: 0,
      ),
      errorMaxLines: 3,
      filled: true,
      fillColor: cs.surfaceContainer,
      prefixIcon: Padding(
        padding: const EdgeInsetsDirectional.only(start: AppSpacing.sm),
        child: Icon(prefixIcon, color: cs.onSurfaceVariant, size: 20),
      ),
      prefixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: cs.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: cs.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: cs.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: cs.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: cs.error, width: 2),
      ),
      contentPadding: const EdgeInsets.all(AppSpacing.md),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppTypography.labelBold.copyWith(
        color: Theme.of(context).colorScheme.onSurface,
      ),
    );
  }
}

/// Full-width primary action; shows a spinner and ignores taps while [busy].
class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: cs.primary,
        foregroundColor: cs.onPrimary,
        // Only disabled while busy: keep the primary fill so the spinner shows.
        disabledBackgroundColor: cs.primary,
        disabledForegroundColor: cs.onPrimary,
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: busy
          ? SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: cs.onPrimary,
              ),
            )
          : Text(
              label,
              style: AppTypography.labelBold.copyWith(color: cs.onPrimary),
            ),
    );
  }
}

/// Why sign-in is needed, above the form (e.g. from `requireSignIn`).
class _ReasonBanner extends StatelessWidget {
  const _ReasonBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: cs.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // onPrimaryContainer, not primary: this theme's primaryContainer is
          // a saturated blue, so a primary icon would barely show on it.
          Icon(Icons.info_outline, color: cs.onPrimaryContainer, size: 20),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: AppTypography.bodyMd.copyWith(
                color: cs.onPrimaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
