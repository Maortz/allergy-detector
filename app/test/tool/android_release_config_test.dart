// Guards the Android release-build configuration (issue #635). R8 stalled for
// 25 minutes on CI with a 1g Gradle heap until the job timed out, so the heap
// has a 3g floor. Release builds must reach Supabase over HTTPS only, so the
// main manifest declares INTERNET itself (not through a plugin merging it in)
// and never allows cleartext traffic (that is the debug-only config, #427).
// Paths are relative to app/, where `flutter test` runs.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

int heapMiB(String jvmArgs) {
  final m = RegExp(r'-Xmx(\d+)([gGmM])').firstMatch(jvmArgs)!;
  final n = int.parse(m.group(1)!);
  return m.group(2)!.toLowerCase() == 'g' ? n * 1024 : n;
}

String property(String file, String key) => File(file)
    .readAsLinesSync()
    .firstWhere((l) => l.startsWith('$key='))
    .substring(key.length + 1);

void main() {
  test('the Gradle daemon heap is at least 3g (R8 stalled at 1g on CI, #635)', () {
    expect(heapMiB(property('android/gradle.properties', 'org.gradle.jvmargs')),
        greaterThanOrEqualTo(3 * 1024));
  });

  test('the Kotlin daemon has its own 1g heap instead of inheriting Gradle\'s', () {
    expect(property('android/gradle.properties', 'kotlin.daemon.jvmargs'), '-Xmx1g');
  });

  test('the main manifest declares INTERNET (not only through a dependency)', () {
    expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
        contains('<uses-permission android:name="android.permission.INTERNET" />'));
  });

  test('the main manifest never allows cleartext (debug-only config, #427)', () {
    final m = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(m, isNot(contains('usesCleartextTraffic')));
    expect(m, isNot(contains('networkSecurityConfig')));
  });
}
