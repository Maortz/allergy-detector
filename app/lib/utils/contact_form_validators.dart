/// Inline validation for the contact form (`contact-us.md` §5.3), kept out of
/// `ContactScreen` for testability.
class ContactFormValidators {
  ContactFormValidators._();

  static const String subjectRequired = 'נא לבחור נושא';
  static const String messageRequired = 'נא לכתוב הודעה';

  /// A subject must be chosen from the dropdown.
  static String? subject(String? value) =>
      (value == null || value.isEmpty) ? subjectRequired : null;

  /// Message body is required; only spaces and newlines do not count (#707).
  static String? message(String? value) =>
      (value == null || value.trim().isEmpty) ? messageRequired : null;
}
