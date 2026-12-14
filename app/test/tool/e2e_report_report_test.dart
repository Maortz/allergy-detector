import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/e2e_checkpoints.dart';
import '../../tool/e2e_report/png.dart';
import '../../tool/e2e_report/report_html.dart';
import '../../tool/e2e_report/report_model.dart';
import '../../tool/e2e_report/run_layout.dart';
import '../../tool/e2e_report/tracker_index.dart';
import 'e2e_report_support.dart';

const _poc = 'POC-01-onboarding';
const _white = [255, 255, 255, 255];

void main() {
  late Directory run;
  late Directory baseline;
  late File index;

  setUp(() {
    final repo = tempDir();
    index = writeTracker(repo);
    run = Directory('${tempDir().path}/20261211T110000Z');
    baseline = Directory('${tempDir().path}/baseline');
  });

  ReportModel build({double maxChangedRatio = 0.001, Directory? art}) => buildReport(ReportOptions(
        run: run, baseline: baseline, trackerIndex: index, stitchArtDir: art, maxChangedRatio: maxChangedRatio));

  void approveBaseline(Map<String, List<int>> webAndAndroid) {
    final old = Directory('${tempDir().path}/20261211T100000Z');
    webAndAndroid.forEach((id, bytes) {
      writeShot(old, 'android', id, bytes);
      writeShot(old, 'web', id, bytes);
    });
    approveRun(old, baseline);
  }

  group('buildReport', () {
    test('no baseline: every shot is new', () {
      writeShot(run, 'android', _poc, solidPng(10, 10, _white));
      writeShot(run, 'web', _poc, solidPng(10, 10, _white));
      final m = build();
      expect(m.baselineRunName, isNull);
      expect(m.rows.single.status, ShotStatus.added);
      expect(m.rows.single.shots.values.map((s) => s.note), everyElement('no approved baseline yet'));
    });
    test('identical to the baseline: unchanged, ratio 0, no diff image', () {
      approveBaseline({_poc: solidPng(10, 10, _white)});
      writeShot(run, 'android', _poc, solidPng(10, 10, _white));
      writeShot(run, 'web', _poc, solidPng(10, 10, _white));
      final m = build();
      expect(m.baselineRunName, '20261211T100000Z');
      final shot = m.rows.single.shots['web']!;
      expect(shot.status, ShotStatus.unchanged);
      expect(shot.changedRatio, 0);
      expect(shot.diffPng, isNull);
    });
    test('changes above the threshold: changed, ratio, diff PNG with the red pixel', () {
      approveBaseline({_poc: solidPng(10, 10, _white)});
      writeShot(run, 'android', _poc, solidPng(10, 10, _white));
      writeShot(run, 'web', _poc, solidPng(10, 10, _white, redPixels: [0]));
      final web = build().rows.single.shots['web']!;
      expect(web.status, ShotStatus.changed);
      expect(web.changedRatio, 0.01);
      expect(decodePng(web.diffPng!).pixels.sublist(0, 4), [255, 0, 0, 255]);
    });
    test('changes at or below the threshold stay unchanged', () {
      approveBaseline({_poc: solidPng(10, 10, _white)});
      writeShot(run, 'web', _poc, solidPng(10, 10, _white, redPixels: [0]));
      expect(build(maxChangedRatio: 0.05).rows.single.shots['web']!.status, ShotStatus.unchanged);
    });
    test('size change: changed with a size note', () {
      approveBaseline({_poc: solidPng(10, 10, _white)});
      writeShot(run, 'web', _poc, solidPng(12, 10, _white));
      final web = build().rows.single.shots['web']!;
      expect(web.status, ShotStatus.changed);
      expect(web.note, 'size changed: 10×10 → 12×10');
    });
    test('undecodable PNG is changed with a cannot-diff note', () {
      approveBaseline({_poc: [1, 2, 3]});
      writeShot(run, 'web', _poc, [1, 2, 3]);
      final web = build().rows.single.shots['web']!;
      expect(web.status, ShotStatus.changed);
      expect(web.note, startsWith('cannot diff: '));
    });
    test('only in the baseline: removed', () {
      approveBaseline({_poc: solidPng(2, 2, _white)});
      Directory(run.path).createSync(recursive: true);
      final row = build().rows.single;
      expect(row.status, ShotStatus.removed);
      expect(row.shots['web']!.current, isNull);
    });
    test('platforms are diffed only against their own baseline', () {
      final old = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(old, 'android', _poc, solidPng(20, 40, _white));
      writeShot(old, 'web', _poc, solidPng(10, 20, _white));
      approveRun(old, baseline);
      writeShot(run, 'android', _poc, solidPng(20, 40, _white));
      writeShot(run, 'web', _poc, solidPng(10, 20, _white));
      expect(build().rows.single.status, ShotStatus.unchanged);
    });
    test('row status is the most severe platform status', () {
      approveBaseline({_poc: solidPng(10, 10, _white)});
      writeShot(run, 'android', _poc, solidPng(10, 10, _white));
      writeShot(run, 'web', _poc, solidPng(10, 10, _white, redPixels: [0, 1]));
      expect(build().rows.single.status, ShotStatus.changed);
    });
    test('rows sort changed, new, removed, unchanged, then by id', () {
      approveBaseline({'B-01-same': solidPng(2, 2, _white), 'C-01-gone': solidPng(2, 2, _white), 'D-01-diff': solidPng(2, 2, _white)});
      writeShot(run, 'web', 'B-01-same', solidPng(2, 2, _white));
      writeShot(run, 'android', 'B-01-same', solidPng(2, 2, _white));
      writeShot(run, 'web', 'A-01-new', solidPng(2, 2, _white));
      writeShot(run, 'web', 'D-01-diff', solidPng(2, 2, _white, redPixels: [0]));
      writeShot(run, 'android', 'D-01-diff', solidPng(2, 2, _white));
      expect(build().rows.map((r) => r.id), ['D-01-diff', 'A-01-new', 'C-01-gone', 'B-01-same']);
    });
    test('registered checkpoint: manifest entry, tracker row, spec file URI', () {
      writeShot(run, 'web', _poc, solidPng(2, 2, _white));
      final row = build().rows.single;
      expect(identical(row.checkpoint, E2eCheckpoints.pocOnboarding), isTrue);
      expect(row.tracker!.screenId, onboardingScreenId);
      expect(row.specUri, startsWith('file:///'));
      expect(row.specUri, endsWith('/onboarding-allergen-selection.md'));
    });
    test('unregistered id: no checkpoint, tracker or spec', () {
      writeShot(run, 'web', 'XYZ-01-unknown', solidPng(2, 2, _white));
      final row = build().rows.single;
      expect(row.checkpoint, isNull);
      expect(row.tracker, isNull);
      expect(row.specUri, isNull);
    });
    test('Stitch art: found by screen ID, else listed as missing', () {
      writeShot(run, 'web', _poc, solidPng(2, 2, _white));
      final art = tempDir();
      expect(build(art: art).missingStitchIds, [onboardingScreenId]);
      File('${art.path}/$onboardingScreenId.jpg').writeAsBytesSync([9, 9]);
      final m = build(art: art);
      expect(m.withStitch, isTrue);
      expect(m.missingStitchIds, isEmpty);
      expect(m.rows.single.stitchArt, [9, 9]);
      expect(m.rows.single.stitchArtMime, 'image/jpeg');
    });
    test('without an art dir there is no Stitch column data', () {
      writeShot(run, 'web', _poc, solidPng(2, 2, _white));
      final m = build();
      expect(m.withStitch, isFalse);
      expect(m.rows.single.stitchArt, isNull);
    });
  });

  group('renderReportHtml', () {
    final png = Uint8List.fromList(solidPng(2, 2, _white));
    const tracker = TrackerScreen(slug: 'onboarding-allergen-selection', screenId: onboardingScreenId);
    ReportModel model({bool withStitch = false, String? baselineRun = '20261211T100000Z'}) => ReportModel(
          runName: '20261211T110000Z',
          baselineRunName: baselineRun,
          withStitch: withStitch,
          missingStitchIds: withStitch ? const ['abc'] : const [],
          rows: [
            ReportRow(
              id: _poc,
              checkpoint: E2eCheckpoints.pocOnboarding,
              tracker: tracker,
              specUri: 'file:///x/onboarding-allergen-selection.md',
              shots: {
                'web': PlatformShot(status: ShotStatus.changed, current: png, baseline: png, diffPng: png, changedRatio: 0.01),
              },
            ),
            ReportRow(
              id: 'XYZ-01-same',
              checkpoint: const E2eCheckpoint(id: 'XYZ-01-same', screen: 's', description: 'a <b> & c'),
              shots: {
                'android': PlatformShot(status: ShotStatus.unchanged, current: png, baseline: png, changedRatio: 0),
                'web': PlatformShot(status: ShotStatus.unchanged, current: png, baseline: png, changedRatio: 0),
              },
            ),
            ReportRow(id: 'ZZZ-01-orphan', shots: {'web': PlatformShot(status: ShotStatus.added, current: png, note: 'no approved baseline yet')}),
          ],
        );

    test('is one self-contained document', () {
      final html = renderReportHtml(model());
      expect(html, startsWith('<!DOCTYPE html>'));
      expect(html, contains('<meta charset="utf-8">'));
      expect(html, isNot(contains('<script')));
      expect(html, isNot(contains('<link')));
      expect(RegExp(r'''(src|href)="https?:''').hasMatch(html), isFalse);
      for (final m in RegExp(r'src="([^"]+)"').allMatches(html)) {
        expect(m.group(1), startsWith('data:image/'));
      }
    });
    test('summary counts and baseline', () {
      final html = renderReportHtml(model());
      expect(html, contains('<code>20261211T100000Z</code>'));
      expect(html, contains('3 checkpoints: 1 changed, 1 new, 0 removed, 1 unchanged.'));
      expect(renderReportHtml(model(baselineRun: null)), contains('none approved yet'));
    });
    test('points the reviewer at the checklist', () {
      final html = renderReportHtml(model());
      expect(html, contains('docs/testing/ux-review-checklist.md'));
      expect(html, contains('Advisory only (goldens are the gate)'));
    });
    test('changed rows are open, unchanged rows collapsed', () {
      final html = renderReportHtml(model());
      expect(html, contains('<details class="row changed" id="POC-01-onboarding" open>'));
      expect(html, contains('<details class="row new" id="ZZZ-01-orphan" open>'));
      expect(html, contains('<details class="row unchanged" id="XYZ-01-same">'));
    });
    test('spec link and Stitch screen ID', () {
      final html = renderReportHtml(model());
      expect(html, contains('<a href="file:///x/onboarding-allergen-selection.md">onboarding-allergen-selection.md</a>'));
      expect(html, contains('Stitch screen <code>$onboardingScreenId</code>'));
    });
    test('unregistered and missing platforms are labelled', () {
      final html = renderReportHtml(model());
      expect(html, contains('not in E2eCheckpoints'));
      expect(html, contains('not captured'));
      expect(html, contains('no approved baseline yet'));
    });
    test('changed shots show baseline + diff + ratio; unchanged shots only this run', () {
      final html = renderReportHtml(model());
      expect('figcaption>baseline<'.allMatches(html), hasLength(1));
      expect(html, contains('diff (red = changed)'));
      expect(html, contains('1.00% of pixels changed'));
    });
    test('escapes text', () {
      expect(renderReportHtml(model()), contains('a &lt;b&gt; &amp; c'));
    });
    test('Stitch column only with --with-stitch', () {
      expect(renderReportHtml(model()), isNot(contains('<h3>Stitch art</h3>')));
      final html = renderReportHtml(model(withStitch: true));
      expect(html, contains('<h3>Stitch art</h3>'));
      expect(html, contains('no local art'));
      expect(html, contains('No local Stitch art for: <code>abc</code>'));
    });
    test('an empty run says so', () {
      final html = renderReportHtml(const ReportModel(runName: 'r', rows: [], withStitch: false));
      expect(html, contains('No checkpoint screenshots in this run.'));
    });
  });
}
