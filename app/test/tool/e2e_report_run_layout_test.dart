import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_report/run_layout.dart';
import 'e2e_report_support.dart';

void main() {
  group('collectScreens', () {
    test('maps id → platform → file, sorted, PNGs under <platform>/screens only', () {
      final run = tempDir();
      writeShot(run, 'web', 'ONB-02-b', [1]);
      writeShot(run, 'android', 'ONB-01-a', [1]);
      writeShot(run, 'web', 'ONB-01-a', [1]);
      File('${run.path}/web/screens/notes.txt').writeAsStringSync('x');
      File('${run.path}/web/e2e_poc_test/screenshots/old.png').createSync(recursive: true);
      File('${run.path}/goldens/failures/x.png').createSync(recursive: true);
      final screens = collectScreens(run);
      expect(screens.keys.toList(), ['ONB-01-a', 'ONB-02-b']);
      expect(screens['ONB-01-a']!.keys.toSet(), {'android', 'web'});
      expect(screens['ONB-02-b']!.keys.toList(), ['web']);
    });
    test('a missing root gives an empty map', () {
      expect(collectScreens(Directory('${tempDir().path}/nope')), isEmpty);
    });
  });

  group('latestRun', () {
    test('newest timestamped run with screenshots; skips goldens-only and other folders', () {
      final root = tempDir();
      writeShot(Directory('${root.path}/20261211T090000Z'), 'web', 'A-01-a', [1]);
      writeShot(Directory('${root.path}/20261211T100000Z'), 'android', 'A-01-a', [1]);
      Directory('${root.path}/20261211T110000Z/goldens').createSync(recursive: true);
      writeShot(Directory('${root.path}/scratch'), 'web', 'A-01-a', [1]);
      expect(baseName(latestRun(root)!), '20261211T100000Z');
    });
    test('null when the root is missing or has no run with screenshots', () {
      final root = tempDir();
      expect(latestRun(Directory('${root.path}/nope')), isNull);
      Directory('${root.path}/20261211T110000Z/goldens').createSync(recursive: true);
      expect(latestRun(root), isNull);
    });
  });

  group('approveRun', () {
    final now = DateTime.utc(2026, 12, 11, 12);

    final later = DateTime.utc(2026, 12, 11, 13);
    Map<String, Object?> meta(Directory baseline) =>
        jsonDecode(File('${baseline.path}/baseline.json').readAsStringSync()) as Map<String, Object?>;

    test('copies every screenshot and writes baseline.json', () {
      final run = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(run, 'android', 'A-01-a', [1, 2]);
      writeShot(run, 'web', 'A-01-a', [3]);
      final baseline = Directory('${tempDir().path}/baseline');
      final result = approveRun(run, baseline, now: now);
      expect((result.approved, result.total), (2, 2));
      expect(File('${baseline.path}/android/screens/A-01-a.png').readAsBytesSync(), [1, 2]);
      expect(File('${baseline.path}/web/screens/A-01-a.png').readAsBytesSync(), [3]);
      expect(meta(baseline), {
        'run': '20261211T100000Z',
        'approvedAt': '2026-12-11T12:00:00.000Z',
        'screenshots': 2,
        'platforms': {
          'android': {'run': '20261211T100000Z', 'approvedAt': '2026-12-11T12:00:00.000Z', 'screenshots': 1},
          'web': {'run': '20261211T100000Z', 'approvedAt': '2026-12-11T12:00:00.000Z', 'screenshots': 1},
        },
      });
      expect(approvedRunName(baseline), '20261211T100000Z');
    });
    test('a web-only approval keeps the android baseline', () {
      final baseline = Directory('${tempDir().path}/baseline');
      final all = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(all, 'android', 'A-01-a', [1]);
      writeShot(all, 'web', 'A-01-a', [2]);
      approveRun(all, baseline, now: now);
      final webOnly = Directory('${tempDir().path}/20261211T110000Z');
      writeShot(webOnly, 'web', 'A-01-a', [3]);
      final result = approveRun(webOnly, baseline, now: later);
      expect((result.approved, result.total), (1, 2));
      expect(File('${baseline.path}/android/screens/A-01-a.png').readAsBytesSync(), [1]);
      expect(File('${baseline.path}/web/screens/A-01-a.png').readAsBytesSync(), [3]);
      expect(approvedRunName(baseline), '20261211T110000Z');
      expect(meta(baseline)['screenshots'], 2);
      expect(meta(baseline)['platforms'], {
        'android': {'run': '20261211T100000Z', 'approvedAt': '2026-12-11T12:00:00.000Z', 'screenshots': 1},
        'web': {'run': '20261211T110000Z', 'approvedAt': '2026-12-11T13:00:00.000Z', 'screenshots': 1},
      });
    });
    test('a partial-suite approval keeps the other checkpoints', () {
      final baseline = Directory('${tempDir().path}/baseline');
      final first = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(first, 'web', 'ONB-01-a', [1]);
      writeShot(first, 'web', 'SRC-01-a', [2]);
      approveRun(first, baseline, now: now);
      final onboardingOnly = Directory('${tempDir().path}/20261211T110000Z');
      writeShot(onboardingOnly, 'web', 'ONB-01-a', [3]);
      approveRun(onboardingOnly, baseline, now: later);
      expect(collectScreens(baseline).keys.toList(), ['ONB-01-a', 'SRC-01-a']);
      expect(File('${baseline.path}/web/screens/ONB-01-a.png').readAsBytesSync(), [3]);
      expect(File('${baseline.path}/web/screens/SRC-01-a.png').readAsBytesSync(), [2]);
      expect((meta(baseline)['platforms'] as Map)['web'], {
        'run': '20261211T110000Z',
        'approvedAt': '2026-12-11T13:00:00.000Z',
        'screenshots': 2,
      });
    });
    test('re-approving a checkpoint overwrites it', () {
      final baseline = Directory('${tempDir().path}/baseline');
      final first = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(first, 'android', 'A-01-a', [1]);
      approveRun(first, baseline, now: now);
      final second = Directory('${tempDir().path}/20261211T110000Z');
      writeShot(second, 'android', 'A-01-a', [9, 9]);
      final result = approveRun(second, baseline, now: later);
      expect((result.approved, result.total), (1, 1));
      expect(File('${baseline.path}/android/screens/A-01-a.png').readAsBytesSync(), [9, 9]);
    });
    test('replace: true drops everything the run did not capture', () {
      final baseline = Directory('${tempDir().path}/baseline');
      final first = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(first, 'android', 'OLD-01-gone', [1]);
      writeShot(first, 'web', 'OLD-01-gone', [1]);
      approveRun(first, baseline, now: now);
      final second = Directory('${tempDir().path}/20261211T110000Z');
      writeShot(second, 'web', 'NEW-01-here', [2]);
      final result = approveRun(second, baseline, now: later, replace: true);
      expect((result.approved, result.total), (1, 1));
      expect(collectScreens(baseline).keys.toList(), ['NEW-01-here']);
      expect(Directory('${baseline.path}/android').existsSync(), isFalse);
      expect(meta(baseline)['platforms'], {
        'web': {'run': '20261211T110000Z', 'approvedAt': '2026-12-11T13:00:00.000Z', 'screenshots': 1},
      });
    });
    test('a baseline.json without platforms falls back to its run', () {
      final baseline = Directory('${tempDir().path}/baseline');
      writeShot(baseline, 'android', 'A-01-a', [1]);
      File('${baseline.path}/baseline.json').writeAsStringSync(
        '{"run": "20261210T100000Z", "approvedAt": "2026-12-10T12:00:00.000Z", "screenshots": 1}',
      );
      final webOnly = Directory('${tempDir().path}/20261211T110000Z');
      writeShot(webOnly, 'web', 'A-01-a', [2]);
      approveRun(webOnly, baseline, now: later);
      expect(File('${baseline.path}/android/screens/A-01-a.png').readAsBytesSync(), [1]);
      expect((meta(baseline)['platforms'] as Map)['android'], {
        'run': '20261210T100000Z',
        'approvedAt': '2026-12-10T12:00:00.000Z',
        'screenshots': 1,
      });
    });
    test('refuses to replace a non-empty folder that is not a baseline', () {
      final run = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(run, 'web', 'A-01-a', [1]);
      final precious = tempDir();
      final file = File('${precious.path}/keep.txt')..writeAsStringSync('mine');
      expect(() => approveRun(run, precious, now: now),
          throwsA(isA<StateError>().having((e) => e.message, 'message', contains('not an E2E baseline'))));
      expect(file.readAsStringSync(), 'mine');
    });
    test('a run without screenshots throws and leaves the baseline alone', () {
      final baseline = Directory('${tempDir().path}/baseline');
      final good = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(good, 'web', 'A-01-a', [1]);
      approveRun(good, baseline, now: now);
      expect(() => approveRun(tempDir(), baseline, now: now), throwsStateError);
      expect(approvedRunName(baseline), '20261211T100000Z');
    });
    test('stale staging from an interrupted approve is replaced', () {
      final parent = tempDir();
      File('${parent.path}/baseline.staging/web/screens/STALE-01-x.png').createSync(recursive: true);
      final run = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(run, 'web', 'A-01-a', [1]);
      final baseline = Directory('${parent.path}/baseline');
      approveRun(run, baseline, now: now);
      expect(File('${baseline.path}/web/screens/STALE-01-x.png').existsSync(), isFalse);
      expect(Directory('${parent.path}/baseline.staging').existsSync(), isFalse);
    });
    test('a trailing slash still stages as a sibling', () {
      final parent = tempDir();
      final run = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(run, 'web', 'A-01-a', [1]);
      approveRun(run, Directory('${parent.path}/baseline/'), now: now);
      expect(File('${parent.path}/baseline/web/screens/A-01-a.png').existsSync(), isTrue);
      expect(Directory('${parent.path}/baseline.staging').existsSync(), isFalse);
    });
    test('approvedRunName is null without a baseline', () {
      expect(approvedRunName(Directory('${tempDir().path}/none')), isNull);
    });
  });
}
