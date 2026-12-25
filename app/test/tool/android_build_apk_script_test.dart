// Tests for scripts/ci/android-build-apk.sh (issue #635), the build step of
// .github/workflows/android-build.yml. They run the REAL script with a stub
// `flutter` first on PATH that records its arguments and fakes the APK, so no
// build ever runs. The script validates its env (BUILD_ID, BUILD_TYPE,
// SUPABASE_URL, SUPABASE_KEY) before calling flutter: a release must have an
// https backend, and a secret or service-role key is refused without being
// printed.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final String scriptPath = File('../scripts/ci/android-build-apk.sh').absolute.path;
const String publishable = 'sb_publishable_TESTONLY';
const String url = 'https://example-ref.supabase.co';

String jwt(Map<String, Object?> payload) {
  String seg(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${seg({'alg': 'HS256', 'typ': 'JWT'})}.${seg(payload)}.sig';
}

/// A JWT whose payload segment is [payloadJson] verbatim (to test spacing).
String rawJwt(String payloadJson) {
  String seg(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');
  return '${seg('{"alg":"HS256","typ":"JWT"}')}.${seg(payloadJson)}.sig';
}

void main() {
  late Directory tmp;

  String appDir() => '${tmp.path}/app';
  String stubs() => '${tmp.path}/stubs';

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('android_build_apk_test');
    Directory(appDir()).createSync(recursive: true);
    Directory(stubs()).createSync(recursive: true);
    final flutter = File('${stubs()}/flutter');
    flutter.writeAsStringSync(r'''#!/bin/bash
printf '%s\n' "$@" > "$STUB_STATE/flutter.args"
[ "${STUB_FLUTTER_EXIT:-0}" = 0 ] || exit "$STUB_FLUTTER_EXIT"
mkdir -p build/app/outputs/flutter-apk
printf 'apk' > "build/app/outputs/flutter-apk/app-${3#--}.apk"
''');
    Process.runSync('chmod', ['+x', flutter.path]);
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  Future<ProcessResult> run(Map<String, String> env) => Process.run(
        '/bin/bash',
        [scriptPath],
        workingDirectory: appDir(),
        includeParentEnvironment: false,
        environment: {'PATH': '${stubs()}:/usr/bin:/bin', 'STUB_STATE': tmp.path, ...env},
      );

  List<String>? flutterArgs() {
    final f = File('${tmp.path}/flutter.args');
    return f.existsSync() ? f.readAsLinesSync() : null;
  }

  bool dist(String id) => File('${appDir()}/build/dist/$id.apk').existsSync();

  test('is executable (the workflow runs it directly)', () {
    expect(Process.runSync('test', ['-x', scriptPath]).exitCode, 0);
  });

  test('exits 2 when BUILD_ID is unset, before calling flutter', () async {
    final r = await run({'BUILD_TYPE': 'debug'});
    expect(r.exitCode, 2);
    expect(r.stderr, contains('BUILD_ID is not set'));
    expect(flutterArgs(), isNull);
  });

  test('rejects a BUILD_ID that is not a plain file name', () async {
    for (final id in ['../x', 'a b', 'a/b']) {
      final r = await run({'BUILD_ID': id, 'BUILD_TYPE': 'debug'});
      expect(r.exitCode, 2, reason: id);
      expect(r.stderr, contains('may only contain'), reason: id);
      expect(flutterArgs(), isNull, reason: id);
    }
  });

  test('rejects any BUILD_TYPE other than debug or release', () async {
    for (final type in ['Release', 'profile', '']) {
      final r = await run({'BUILD_ID': 'b1', 'BUILD_TYPE': type});
      expect(r.exitCode, 2, reason: type);
      expect(r.stderr, contains('must be debug or release'), reason: type);
      expect(flutterArgs(), isNull, reason: type);
    }
  });

  test('debug without a backend builds a plain debug APK', () async {
    final r = await run({'BUILD_ID': 'b1', 'BUILD_TYPE': 'debug'});
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(flutterArgs(), ['build', 'apk', '--debug']);
    expect(dist('b1'), isTrue);
    expect(r.stdout, contains('APK: build/dist/b1.apk'));
  });

  test('refuses only one of SUPABASE_URL / SUPABASE_KEY', () async {
    for (final env in [
      {'SUPABASE_URL': url},
      {'SUPABASE_KEY': publishable},
    ]) {
      final r = await run({'BUILD_ID': 'b1', 'BUILD_TYPE': 'debug', ...env});
      expect(r.exitCode, 2, reason: '$env');
      expect(r.stderr, contains('set both SUPABASE_URL and SUPABASE_KEY, or neither'), reason: '$env');
      expect(flutterArgs(), isNull, reason: '$env');
    }
  });

  test('a release without a backend fails fast and names the inputs', () async {
    final r = await run({'BUILD_ID': 'r1', 'BUILD_TYPE': 'release'});
    expect(r.exitCode, 2);
    expect(r.stderr, contains('supabase_url/supabase_key'));
    expect(r.stderr, contains('repository variables'));
    expect(flutterArgs(), isNull);
  });

  test('a release refuses a cleartext URL', () async {
    final r = await run({
      'BUILD_ID': 'r1',
      'BUILD_TYPE': 'release',
      'SUPABASE_URL': 'http://127.0.0.1:54321',
      'SUPABASE_KEY': publishable,
    });
    expect(r.exitCode, 2);
    expect(r.stderr, contains('https://'));
    expect(flutterArgs(), isNull);
  });

  test('refuses an sb_secret_ key without printing it', () async {
    for (final type in ['debug', 'release']) {
      final r = await run({
        'BUILD_ID': 'b1',
        'BUILD_TYPE': type,
        'SUPABASE_URL': url,
        'SUPABASE_KEY': 'sb_secret_DONOTLEAK',
      });
      expect(r.exitCode, 2, reason: type);
      expect(r.stderr, contains('publishable (anon) key'), reason: type);
      expect('${r.stdout}${r.stderr}', isNot(contains('DONOTLEAK')), reason: type);
      expect(flutterArgs(), isNull, reason: type);
    }
  });

  test('refuses a legacy service_role JWT', () async {
    for (final key in [
      jwt({'role': 'service_role', 'iss': 'supabase'}),
      rawJwt('{"role" : "service_role"}'),
    ]) {
      final r = await run({
        'BUILD_ID': 'r1',
        'BUILD_TYPE': 'release',
        'SUPABASE_URL': url,
        'SUPABASE_KEY': key,
      });
      expect(r.exitCode, 2, reason: key);
      expect(r.stderr, contains('publishable (anon) key'), reason: key);
      expect('${r.stdout}${r.stderr}', isNot(contains(key)), reason: key);
      expect(flutterArgs(), isNull, reason: key);
    }
  });

  test('a release with an https URL and a publishable key passes both dart-defines', () async {
    final r = await run({
      'BUILD_ID': 'r1',
      'BUILD_TYPE': 'release',
      'SUPABASE_URL': url,
      'SUPABASE_KEY': publishable,
    });
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(flutterArgs(), [
      'build',
      'apk',
      '--release',
      '--dart-define=SUPABASE_URL=$url',
      '--dart-define=SUPABASE_KEY=$publishable',
    ]);
    expect(dist('r1'), isTrue);
    expect(r.stdout, isNot(contains('TESTONLY')));
  });

  test('accepts a legacy anon JWT', () async {
    final r = await run({
      'BUILD_ID': 'r1',
      'BUILD_TYPE': 'release',
      'SUPABASE_URL': url,
      'SUPABASE_KEY': jwt({'role': 'anon'}),
    });
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(dist('r1'), isTrue);
  });

  test('a flutter failure fails the script and writes no APK', () async {
    final r = await run({
      'BUILD_ID': 'r1',
      'BUILD_TYPE': 'release',
      'SUPABASE_URL': url,
      'SUPABASE_KEY': publishable,
      'STUB_FLUTTER_EXIT': '1',
    });
    expect(r.exitCode, isNot(0));
    expect(dist('r1'), isFalse);
  });
}
