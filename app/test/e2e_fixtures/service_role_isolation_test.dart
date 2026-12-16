// The app must never get the service-role key (#434): only harness code
// under integration_test/ may read it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Iterable<File> _dart(String root) => Directory(root)
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'));

void main() {
  test('lib/ never references a service-role key', () {
    final pattern = RegExp(r'E2E_SERVICE_ROLE_KEY|SERVICE_ROLE|service_role');
    final offenders = [
      for (final f in _dart('lib'))
        if (pattern.hasMatch(f.readAsStringSync())) f.path,
    ];
    expect(offenders, isEmpty);
  });

  test('only support/harness/e2e_db.dart reads E2E_SERVICE_ROLE_KEY', () {
    final readers = [
      for (final f in _dart('integration_test'))
        if (f.readAsStringSync().contains('E2E_SERVICE_ROLE_KEY')) f.path.replaceAll(r'\', '/'),
    ];
    expect(readers, ['integration_test/support/harness/e2e_db.dart']);
  });

  test("the app's env file gets only SUPABASE_URL and SUPABASE_KEY", () async {
    final dir = Directory.systemTemp.createTempSync('app_env');
    addTearDown(() => dir.deleteSync(recursive: true));
    final out = '${dir.path}/e2e.env.json';
    final p = await Process.start('/bin/bash', ['../scripts/e2e/write-dart-defines.sh', out]);
    p.stdin.write('API_URL="http://127.0.0.1:54321"\nANON_KEY="anon"\nSERVICE_ROLE_KEY="svc"\n');
    await p.stdin.close();
    expect(await p.exitCode, 0);
    expect((jsonDecode(File(out).readAsStringSync()) as Map).keys.toSet(),
        {'SUPABASE_URL', 'SUPABASE_KEY'});
  });
}
