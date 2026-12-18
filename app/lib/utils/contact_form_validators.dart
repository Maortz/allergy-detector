import 'validators.dart';

/// Inline validation for the contact form (`contact-us.md` §5.3), kept out of
/// `ContactScreen` for testability.
class ContactFormValidators {
  ContactFormValidators._();

  static const String nameRequired = 'נא למלא שם מלא';
  static const String emailInvalid = 'נא להזין כתובת דוא"ל תקינה';
  static const String subjectRequired = 'נא לבחור נושא';
  static const String messageRequired = 'נא לכתוב הודעה';

  /// Full name is required.
  static String? name(String? value) =>
      (value == null || value.isEmpty) ? nameRequired : null;

  /// §5.3 uses one string for both an empty and a malformed address.
  static String? email(String? value) =>
      (value == null || !Validators.isValidEmail(value)) ? emailInvalid : null;

  /// A subject must be chosen from the dropdown.
  static String? subject(String? value) =>
      (value == null || value.isEmpty) ? subjectRequired : null;

  /// Message body is required.
  static String? message(String? value) =>
      (value == null || value.isEmpty) ? messageRequired : null;
}
