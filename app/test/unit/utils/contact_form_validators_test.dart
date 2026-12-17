import 'package:app/utils/contact_form_validators.dart';
import 'package:flutter_test/flutter_test.dart';

/// `contact-us.md` §5.3 inline validation copy (issue #510).
void main() {
  group('ContactFormValidators copy (§5.3)', () {
    test('constants are the spec strings', () {
      expect(ContactFormValidators.nameRequired, 'נא למלא שם מלא');
      expect(ContactFormValidators.emailInvalid, 'נא להזין כתובת דוא"ל תקינה');
      expect(ContactFormValidators.subjectRequired, 'נא לבחור נושא');
      expect(ContactFormValidators.messageRequired, 'נא לכתוב הודעה');
    });
  });

  group('ContactFormValidators.name', () {
    test('returns the §5.3 copy for null and empty', () {
      expect(ContactFormValidators.name(null), 'נא למלא שם מלא');
      expect(ContactFormValidators.name(''), 'נא למלא שם מלא');
    });

    test('accepts a non-empty name', () {
      expect(ContactFormValidators.name('ישראל ישראלי'), isNull);
    });
  });

  group('ContactFormValidators.email', () {
    test('returns the §5.3 copy for null and empty', () {
      expect(ContactFormValidators.email(null), 'נא להזין כתובת דוא"ל תקינה');
      expect(ContactFormValidators.email(''), 'נא להזין כתובת דוא"ל תקינה');
    });

    test('rejects a whitespace-only address', () {
      expect(ContactFormValidators.email('   '), 'נא להזין כתובת דוא"ל תקינה');
    });

    test('rejects a malformed address with the same copy', () {
      expect(ContactFormValidators.email('foo@'), 'נא להזין כתובת דוא"ל תקינה');
    });

    test('accepts a valid address, also with surrounding spaces', () {
      expect(ContactFormValidators.email('israel@example.com'), isNull);
      expect(ContactFormValidators.email(' israel@example.com '), isNull);
    });
  });

  group('ContactFormValidators.subject', () {
    test('returns the §5.3 copy when nothing is chosen', () {
      expect(ContactFormValidators.subject(null), 'נא לבחור נושא');
      expect(ContactFormValidators.subject(''), 'נא לבחור נושא');
    });

    test('accepts a chosen subject', () {
      expect(ContactFormValidators.subject('תמיכה טכנית'), isNull);
    });
  });

  group('ContactFormValidators.message', () {
    test('returns the §5.3 copy for null and empty', () {
      expect(ContactFormValidators.message(null), 'נא לכתוב הודעה');
      expect(ContactFormValidators.message(''), 'נא לכתוב הודעה');
    });

    test('accepts a non-empty message', () {
      expect(ContactFormValidators.message('שלום, יש לי שאלה'), isNull);
    });
  });
}
