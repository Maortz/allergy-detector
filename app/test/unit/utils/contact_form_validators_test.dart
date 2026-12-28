import 'package:app/utils/contact_form_validators.dart';
import 'package:flutter_test/flutter_test.dart';

/// `contact-us.md` §5.3 inline validation copy (issue #510).
void main() {
  group('ContactFormValidators copy (§5.3)', () {
    test('constants are the spec strings', () {
      expect(ContactFormValidators.subjectRequired, 'נא לבחור נושא');
      expect(ContactFormValidators.messageRequired, 'נא לכתוב הודעה');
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

    test('rejects a message of only spaces and newlines (#707)', () {
      expect(ContactFormValidators.message('  \n '), 'נא לכתוב הודעה');
    });

    test('accepts a non-empty message', () {
      expect(ContactFormValidators.message('שלום, יש לי שאלה'), isNull);
    });
  });
}
