import 'dart:io';

import 'package:app/services/sign_in_controller.dart';
import 'package:flutter_test/flutter_test.dart';

/// The lines after the line `[name]` up to the next line starting with `[`.
String _section(String toml, String name) {
  final lines = toml.split('\n');
  final start = lines.indexOf('[$name]');
  if (start < 0) return '';
  final body = <String>[];
  for (final line in lines.skip(start + 1)) {
    if (line.startsWith('[')) break;
    body.add(line);
  }
  return body.join('\n');
}

/// Email-code sign-in settings the app relies on (#647). The hosted project
/// must mirror them (see the PR / sign-in.md §7).
void main() {
  final toml = File('../supabase/config.toml').readAsStringSync();

  test('confirmations are on, so an email change needs the code (#647)', () {
    expect(
      _section(toml, 'auth.email'),
      matches(RegExp(r'^enable_confirmations = true$', multiLine: true)),
    );
  });

  test('codes have 6 digits', () {
    expect(
      _section(toml, 'auth.email'),
      matches(RegExp(r'^otp_length = 6$', multiLine: true)),
    );
  });

  test('code lifetime matches the app', () {
    expect(
      _section(toml, 'auth.email'),
      matches(RegExp(r'^otp_expiry = 3600$', multiLine: true)),
    );
    expect(SignInController.defaultCodeLifetime, const Duration(seconds: 3600));
  });

  test('anonymous sign-ins stay on', () {
    expect(
      _section(toml, 'auth'),
      matches(RegExp(r'^enable_anonymous_sign_ins = true$', multiLine: true)),
    );
  });

  for (final name in ['magic_link', 'email_change']) {
    test('$name template sends only the code, in Hebrew RTL', () {
      final path = RegExp(
        r'^content_path = "\./(supabase/templates/[a-z_]+\.html)"$',
        multiLine: true,
      ).firstMatch(_section(toml, 'auth.email.template.$name'))!.group(1)!;
      final html = File('../$path').readAsStringSync();
      expect(html, contains('{{ .Token }}'));
      expect(html, isNot(contains('ConfirmationURL')));
      expect(html, contains('dir="rtl"'));
    });
  }
}
