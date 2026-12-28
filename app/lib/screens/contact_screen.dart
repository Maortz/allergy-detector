import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/contact_mail.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../utils/app_toast.dart';
import '../utils/contact_form_validators.dart';
import '../widgets/bottom_nav_bar.dart';

/// Subject options for the contact form's subject picker (spec §6.2).
/// Top-level so it can be shared with tests and a future `ContactService`.
const List<String> kContactSubjects = [
  'תמיכה טכנית',
  'דיווח על טעות במוצר',
  'הצעת שיתוף פעולה',
  'אחר',
];

/// The contact screen (`contact-us.md`). It opens the user's own mail app with
/// the support address, the chosen subject and the message filled in, and
/// never claims that a message was sent: the app has no server that receives
/// messages, so only the user can send it, from the mail app (#707).
class ContactScreen extends StatefulWidget {
  final ValueChanged<int>? onNavTap;

  const ContactScreen({
    super.key,
    this.onNavTap,
  });

  /// Submit button label (§4.4).
  static const String submitLabel = 'פתח באפליקציית הדוא"ל';

  /// Note above the submit button (§4.4).
  static const String mailNote =
      'ההודעה תיפתח באפליקציית הדוא"ל שלכם, ותישלח רק כשתלחצו שם על שליחה.';

  /// Points product mistakes to the product page's report button (§4.5).
  static const String productMistakeNote =
      'טעות בפרטי מוצר? דווחו עליה בדף המוצר, בכפתור "דווח על טעות". '
      'כך הדיווח נשמר אצלנו יחד עם פרטי המוצר.';

  /// Mail-unavailable card copy (§5.6).
  static const String mailUnavailableTitle = 'לא הצלחנו לפתוח אפליקציית דוא"ל';
  static const String mailUnavailableBody =
      'אפשר להעתיק את הכתובת ולשלוח לנו את ההודעה מכל תיבת דוא"ל. '
      'מה שכתבתם נשאר בטופס.';
  static const String copyAddressLabel = 'העתק כתובת';
  static const String addressCopied = 'הכתובת הועתקה';
  static const String copyFailed =
      'לא הצלחנו להעתיק. אפשר לסמן את הכתובת ולהעתיק אותה.';

  /// Key of the mail-unavailable card (§5.6).
  static const ValueKey<String> mailFallbackKey =
      ValueKey<String>('contact-mail-fallback');

  @override
  State<ContactScreen> createState() => _ContactScreenState();
}

class _ContactScreenState extends State<ContactScreen> {
  final _formKey = GlobalKey<FormState>();
  final _messageController = TextEditingController();
  String? _selectedSubject;

  /// True while the platform answers an open request; blocks a second launch.
  bool _opening = false;

  /// True after the last open request reported that nothing opened (§5.6).
  bool _mailUnavailable = false;

  final GlobalKey _fallbackAnchor = GlobalKey();

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surfaceContainerLow,
      appBar: AppBar(
        // Glossary detail bar (#581): `titleSm` (the spec's `titleMedium`).
        title: Text(
          'צור קשר',
          style: AppTypography.titleSm.copyWith(color: cs.onSurface),
        ),
        backgroundColor: cs.surfaceContainer,
        elevation: 0,
        centerTitle: false, // DD-15 right-aligned title (#477)
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeroCard(context),
              const SizedBox(height: AppSpacing.md),
              const _ProductMistakeNote(),
              const SizedBox(height: AppSpacing.lg),
              _buildContactMethods(context),
              const SizedBox(height: AppSpacing.lg),
              _buildSubjectField(context),
              const SizedBox(height: AppSpacing.md),
              _buildMessageField(context),
              const SizedBox(height: AppSpacing.md),
              Text(
                ContactScreen.mailNote,
                style: AppTypography.bodySm.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _buildSubmitButton(context),
              if (_mailUnavailable) ...[
                const SizedBox(height: AppSpacing.md),
                KeyedSubtree(
                  key: _fallbackAnchor,
                  child: _MailFallbackCard(onCopy: _copyAddress),
                ),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: BottomNavBar(
        currentIndex: 0,
        onTap: widget.onNavTap ?? (_) {},
      ),
    );
  }

  Widget _buildSubjectField(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'נושא',
          style: AppTypography.labelBold.copyWith(color: cs.onSurface),
        ),
        const SizedBox(height: AppSpacing.sm),
        DropdownButtonFormField<String>(
          initialValue: _selectedSubject,
          isExpanded: true,
          style: AppTypography.bodyMd.copyWith(color: cs.onSurface),
          icon: Icon(Icons.arrow_drop_down, color: cs.onSurfaceVariant),
          decoration: _buildInputDecoration(
            context,
            prefixIcon: Icons.topic_outlined,
          ),
          hint: Text(
            'בחר נושא',
            style: AppTypography.bodyMd.copyWith(color: cs.onSurfaceVariant),
          ),
          items: [
            for (final subject in kContactSubjects)
              DropdownMenuItem<String>(
                value: subject,
                child: Text(
                  subject,
                  textAlign: TextAlign.start,
                  style: AppTypography.bodyMd.copyWith(color: cs.onSurface),
                ),
              ),
          ],
          onChanged: (value) => setState(() => _selectedSubject = value),
          validator: ContactFormValidators.subject,
        ),
      ],
    );
  }

  Widget _buildMessageField(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'הודעה',
          style: AppTypography.labelBold.copyWith(color: cs.onSurface),
        ),
        const SizedBox(height: AppSpacing.sm),
        TextFormField(
          controller: _messageController,
          style: AppTypography.bodyMd.copyWith(color: cs.onSurface),
          textAlign: TextAlign.right,
          maxLines: 5,
          decoration: _buildInputDecoration(
            context,
            hint: 'כתוב את ההודעה שלך...',
            prefixIcon: Icons.message_outlined,
          ),
          validator: ContactFormValidators.message,
        ),
      ],
    );
  }

  InputDecoration _buildInputDecoration(
    BuildContext context, {
    String? hint,
    required IconData prefixIcon,
  }) {
    final cs = Theme.of(context).colorScheme;
    return InputDecoration(
      hintText: hint,
      hintStyle: AppTypography.bodyMd.copyWith(color: cs.onSurfaceVariant),
      filled: true,
      fillColor: cs.surfaceContainer,
      prefixIcon: Padding(
        padding: const EdgeInsetsDirectional.only(start: AppSpacing.sm),
        child: Icon(prefixIcon, color: cs.onSurfaceVariant, size: 20),
      ),
      prefixIconConstraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: cs.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: cs.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: cs.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: cs.error),
      ),
      contentPadding: const EdgeInsets.all(AppSpacing.md),
    );
  }

  /// Validates, then opens the mail app with the subject and the trimmed
  /// message (§5.4). Nothing the user typed is logged.
  Future<void> _onSubmit() async {
    if (!_formKey.currentState!.validate()) return;
    await _openMail(buildContactMailUri(
      subject: _selectedSubject!,
      body: _messageController.text.trim(),
    ));
  }

  /// Asks the platform to open [uri]. On failure shows the §5.6 card and
  /// scrolls it into view; on success hides a stale card. The form and the
  /// typed text are never cleared, and nothing says the message was sent.
  /// Any error from the launcher counts as "nothing opened", so `_opening`
  /// is always reset and the user can retry.
  Future<void> _openMail(Uri uri) async {
    if (_opening) return;
    setState(() => _opening = true);
    bool opened;
    try {
      opened = await openContactMail(uri);
    } catch (_) {
      // openContactMail handles the platform's known failures; anything else
      // (e.g. an ArgumentError from a platform implementation) must not leave
      // the button disabled.
      opened = false;
    }
    if (!mounted) return;
    setState(() {
      _opening = false;
      _mailUnavailable = !opened;
    });
    if (!opened) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final anchor = _fallbackAnchor.currentContext;
        if (anchor != null) {
          Scrollable.ensureVisible(
            anchor,
            duration: const Duration(milliseconds: 250),
          );
        }
      });
    }
  }

  Future<void> _copyAddress() async {
    try {
      await Clipboard.setData(const ClipboardData(text: kContactEmail));
      if (mounted) AppToast.success(context, ContactScreen.addressCopied);
    } on PlatformException {
      if (mounted) AppToast.error(context, ContactScreen.copyFailed);
    }
  }

  Widget _buildHeroCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: context.colors.primaryTint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.primaryTintBorder),
      ),
      child: Column(
        children: [
          Icon(Icons.support_agent, size: 32, color: cs.primary),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'אנחנו כאן כדי לעזור לכם לשמור על ביטחון תזונתי. '
            'צרו איתנו קשר בכל שאלה או משוב.',
            textAlign: TextAlign.center,
            style: AppTypography.bodyMd.copyWith(color: cs.onSurface),
          ),
        ],
      ),
    );
  }

  Widget _buildContactMethods(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Section heading above the one contact row (contact-us.md §2.2/§4.2).
        // The phone and hours rows were placeholders and are gone (#707).
        Text(
          'פרטי יצירת קשר',
          style: AppTypography.labelBold
              .copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpacing.sm),
        _buildContactRow(
          context,
          icon: Icons.email_outlined,
          label: 'דואר אלקטרוני',
          value: kContactEmail,
          onTap: () => _openMail(buildContactMailUri()),
        ),
      ],
    );
  }

  Widget _buildContactRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
    VoidCallback? onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    // minHeight keeps every row (tappable or not) at the 48 dp tap target.
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            Icon(icon, size: 24, color: cs.primary),
            const SizedBox(width: AppSpacing.sm),
            // Label at the start, value at the end — as a Wrap so the value
            // drops under the label when both don't fit on one line at large
            // text scales instead of overflowing (#454). Same as the former
            // Row(Expanded(label), value) when they fit.
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                children: [
                  Text(
                    label,
                    style: AppTypography.labelBold
                        .copyWith(color: cs.onSurface),
                  ),
                  Text(
                    value,
                    style: AppTypography.bodyMd
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    // Outer DecoratedBox: white card (#FFFFFF) with border and the subtle
    // spec §2.2 shadow (rgba(0,0,0,0.08), blur 3, offset 0,1).
    // Inner Material+InkWell owns the antialiased corner clip so the ink
    // ripple never overflows the rounded corners on older renderers.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000), // rgba(0,0,0,0.08)
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: onTap == null
          ? content
          : Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: content,
              ),
            ),
    );
  }

  Widget _buildSubmitButton(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return FilledButton(
      onPressed: _opening ? null : _onSubmit,
      style: FilledButton.styleFrom(
        backgroundColor: cs.primary,
        foregroundColor: cs.onPrimary,
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      child: Text(
        ContactScreen.submitLabel,
        style: AppTypography.labelBold.copyWith(
          color: cs.onPrimary,
        ),
      ),
    );
  }
}

/// Sends product mistakes to "דווח על טעות" on the product page, which stores
/// the report with the product (§4.5, #707).
class _ProductMistakeNote extends StatelessWidget {
  const _ProductMistakeNote();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 24, color: cs.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              ContactScreen.productMistakeNote,
              style: AppTypography.bodyMd.copyWith(color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown when the platform reports that no mail app opened (§5.6): says so
/// and offers the address to copy. The typed text stays in the form.
class _MailFallbackCard extends StatelessWidget {
  final VoidCallback onCopy;

  const _MailFallbackCard({required this.onCopy})
      : super(key: ContactScreen.mailFallbackKey);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: cs.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              ContactScreen.mailUnavailableTitle,
              style: AppTypography.labelBold
                  .copyWith(color: cs.onErrorContainer),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              ContactScreen.mailUnavailableBody,
              style: AppTypography.bodyMd.copyWith(color: cs.onErrorContainer),
            ),
            const SizedBox(height: AppSpacing.sm),
            Directionality(
              textDirection: TextDirection.ltr,
              child: SelectableText(
                kContactEmail,
                style: AppTypography.bodyMdBold
                    .copyWith(color: cs.onErrorContainer),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: onCopy,
                icon: const Icon(Icons.copy),
                label: const Text(ContactScreen.copyAddressLabel),
                style: TextButton.styleFrom(
                  foregroundColor: cs.onErrorContainer,
                  minimumSize: const Size(
                    kMinInteractiveDimension,
                    kMinInteractiveDimension,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
