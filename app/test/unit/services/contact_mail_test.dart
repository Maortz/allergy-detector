import 'dart:io';

import 'package:app/services/contact_mail.dart';
import 'package:app/utils/validators.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_url_launcher.dart';

void main() {
  group('kContactEmail', () {
    test('is a valid address (placeholder until #634)', () {
      expect(Validators.isValidEmail(kContactEmail), isTrue);
    });
  });

  group('buildContactMailUri', () {
    test('without subject or body is a bare mailto: link', () {
      expect(buildContactMailUri().toString(), 'mailto:$kContactEmail');
      expect(buildContactMailUri(subject: '', body: '').toString(),
          'mailto:$kContactEmail');
    });

    test('round-trips Hebrew, newlines and query delimiters', () {
      const subject = 'דיווח על טעות במוצר';
      const body = 'חסר חלב & "גלוטן"\nשורה 2 + 3=5?';
      final uri = buildContactMailUri(subject: subject, body: body);
      expect(uri.scheme, 'mailto');
      expect(uri.path, kContactEmail);
      expect(uri.queryParameters, {'subject': subject, 'body': body});
    });

    test('encodes spaces as %20, never +', () {
      final uri = buildContactMailUri(subject: 'תמיכה טכנית', body: 'a b');
      expect(uri.query, contains('%20'));
      expect(uri.query, isNot(contains('+')));
    });
  });

  group('openContactMail', () {
    final uri = Uri(scheme: 'mailto', path: kContactEmail);

    test('opens directly, never asking canLaunch first', () async {
      final fake = installFakeUrlLauncher();
      expect(await openContactMail(uri), isTrue);
      expect(fake.launched, ['mailto:$kContactEmail']);
      expect(fake.canLaunchCalls, 0);
    });

    for (final outcome in [
      FakeLaunchOutcome.refuses,
      FakeLaunchOutcome.throws,
      FakeLaunchOutcome.missingPlugin,
    ]) {
      test('returns false when the platform ${outcome.name}', () async {
        installFakeUrlLauncher(outcome);
        expect(await openContactMail(uri), isFalse);
      });
    }
  });

  test('no app code asks whether a link can be opened (#707)', () {
    final hits = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            f.readAsStringSync().contains('canLaunch'))
          f.path,
    ];
    expect(hits, isEmpty,
        reason: 'canLaunchUrl needs a <queries> entry on Android 11+');
  });
}
