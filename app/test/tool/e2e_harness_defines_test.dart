// Tests for scripts/e2e/write-harness-defines.sh (#434): the harness-only
// dart-define file carries the service-role key for a local stack and nothing
// else.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final String writer = File('../scripts/e2e/write-harness-defines.sh').absolute.path;

const _local = 'API_URL="http://127.0.0.1:56321"\n'
    'ANON_KEY="anon-key"\n'
    'SERVICE_ROLE_KEY="eyJhbGciOi.service_key-1"\n';

Future<ProcessResult> runWriter(List<String> args, String stdin) async {
  final p = await Process.start('/bin/bash', [writer, ...args]);
  try {
    p.stdin.write(stdin);
    await p.stdin.close();
  } on SocketException {
    // The script may exit (usage error) before it reads stdin: broken pipe.
  }
  final out = await p.stdout.transform(utf8.decoder).join();
  final err = await p.stderr.transform(utf8.decoder).join();
  return ProcessResult(p.pid, await p.exitCode, out, err);
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('harness_defines'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('writes only E2E_SERVICE_ROLE_KEY', () async {
    final out = '${dir.path}/harness.env.json';
    final r = await runWriter([out], _local);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(jsonDecode(File(out).readAsStringSync()),
        {'E2E_SERVICE_ROLE_KEY': 'eyJhbGciOi.service_key-1'});
    expect(r.stdout, isNot(contains('service_key')));
  });

  test('the file is private (mode 600)', () async {
    final out = '${dir.path}/harness.env.json';
    await runWriter([out], _local);
    expect((Process.runSync('stat', ['-c', '%a', out]).stdout as String).trim(), '600');
  });

  test('refuses a non-local API_URL and writes nothing', () async {
    final out = '${dir.path}/harness.env.json';
    final r = await runWriter(
        [out], _local.replaceFirst('http://127.0.0.1:56321', 'https://x.supabase.co'));
    expect(r.exitCode, 1);
    expect(r.stderr, contains('refusing non-local API_URL'));
    expect(File(out).existsSync(), isFalse);
  });

  test('a missing SERVICE_ROLE_KEY exits 1', () async {
    final r = await runWriter(['${dir.path}/h.json'],
        'API_URL="http://127.0.0.1:56321"\nANON_KEY="a"\n');
    expect(r.exitCode, 1);
  });

  test('unexpected characters in the key exit 1', () async {
    final r = await runWriter(['${dir.path}/h.json'],
        _local.replaceFirst('service_key-1', 'bad"key'));
    expect(r.exitCode, 1);
  });

  test('wrong argument count exits 2', () async {
    expect((await runWriter([], _local)).exitCode, 2);
  });
}
