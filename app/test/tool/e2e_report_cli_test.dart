import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_report.dart';
import 'e2e_report_support.dart';

const _poc = 'POC-01-onboarding';
const _white = [255, 255, 255, 255];

class Cli {
  Cli() : root = tempDir() {
    repo = Directory('${root.path}/repo')..createSync();
    writeTracker(repo);
    home = '${root.path}/home';
  }

  final Directory root;
  late final Directory repo;
  late final String home;
  final out = StringBuffer();
  final err = StringBuffer();

  String get runs => '${repo.path}/build/e2e';

  Directory runDir(String ts) => Directory('$runs/$ts');

  int call(List<String> args, {Map<String, String>? env}) {
    out.clear();
    err.clear();
    return runE2eReport(args, environment: env ?? {'HOME': home}, repoRoot: repo, out: out, err: err);
  }
}

void main() {
  late Cli cli;
  setUp(() => cli = Cli());

  group('usage', () {
    test('--help prints usage and exits 0', () {
      expect(cli(['report', '--help']), 0);
      expect(cli.out.toString(), contains('Usage: dart scripts/e2e-report.dart <report|approve> [options]'));
    });
    test('usage errors exit 2', () {
      expect(cli([]), 2);
      expect(cli.err.toString(), contains('missing command'));
      expect(cli(['bogus']), 2);
      expect(cli.err.toString(), contains("unknown command 'bogus'"));
      expect(cli(['report', '--bogus']), 2);
      expect(cli.err.toString(), contains("unknown option '--bogus'"));
      expect(cli(['report', '--run']), 2);
      expect(cli(['approve', '--with-stitch']), 2);
    });
    test('no HOME and no E2E_BASELINE_DIR exits 2', () {
      expect(cli(['report'], env: {}), 2);
      expect(cli.err.toString(), contains('set HOME or E2E_BASELINE_DIR'));
    });
  });

  group('report', () {
    test('no run exits 1', () {
      expect(cli(['report']), 1);
      expect(cli.err.toString(), contains('no E2E run with checkpoint screenshots under ${cli.runs}'));
    });
    test('defaults to the newest run, writes report.html and prints its path', () {
      writeShot(cli.runDir('20261211T100000Z'), 'web', _poc, solidPng(4, 4, _white));
      writeShot(cli.runDir('20261211T110000Z'), 'web', _poc, solidPng(4, 4, _white));
      expect(cli(['report']), 0);
      final newest = '${cli.runs}/20261211T110000Z';
      expect(File('$newest/report.html').existsSync(), isTrue);
      expect(File('${cli.runs}/20261211T100000Z/report.html').existsSync(), isFalse);
      expect(cli.out.toString(), contains('1 checkpoints: 0 changed, 1 new, 0 removed, 0 unchanged'));
      expect(cli.out.toString(), contains('E2E report: $newest/report.html'));
    });
    test('--run uses that run, even one without screenshots', () {
      final empty = cli.runDir('20261211T120000Z')..createSync(recursive: true);
      expect(cli(['report', '--run', empty.path]), 0);
      expect(File('${empty.path}/report.html').readAsStringSync(), contains('No checkpoint screenshots in this run.'));
    });
    test('--run of a missing directory exits 1', () {
      expect(cli(['report', '--run', '${cli.root.path}/nope']), 1);
      expect(cli.err.toString(), contains('run directory not found'));
    });
    test('E2E_ARTIFACTS_ROOT overrides the runs root', () {
      final other = '${cli.root.path}/elsewhere';
      writeShot(Directory('$other/20261211T100000Z'), 'web', _poc, solidPng(4, 4, _white));
      expect(cli(['report'], env: {'HOME': cli.home, 'E2E_ARTIFACTS_ROOT': other}), 0);
      expect(File('$other/20261211T100000Z/report.html').existsSync(), isTrue);
    });
  });

  group('approve', () {
    test('nothing to approve exits 1', () {
      expect(cli(['approve']), 1);
    });
    test('approve then report: unchanged; default baseline under HOME', () {
      final run = cli.runDir('20261211T100000Z');
      writeShot(run, 'android', _poc, solidPng(4, 4, _white));
      writeShot(run, 'web', _poc, solidPng(4, 4, _white));
      expect(cli(['approve']), 0);
      expect(cli.out.toString(), contains('approved 20261211T100000Z: merged 2 screenshots into the baseline (2 in total)'));
      expect(File('${cli.home}/.cache/allergy-detector/e2e-baseline/baseline.json').existsSync(), isTrue);
      expect(cli(['report']), 0);
      expect(cli.out.toString(), contains('1 checkpoints: 0 changed, 0 new, 0 removed, 1 unchanged'));
    });
    test('E2E_BASELINE_DIR overrides the baseline; a changed pixel shows up', () {
      final env = {'HOME': cli.home, 'E2E_BASELINE_DIR': '${cli.root.path}/base'};
      writeShot(cli.runDir('20261211T100000Z'), 'web', _poc, solidPng(4, 4, _white));
      expect(cli(['approve'], env: env), 0);
      expect(File('${cli.root.path}/base/web/screens/$_poc.png').existsSync(), isTrue);
      writeShot(cli.runDir('20261211T110000Z'), 'web', _poc, solidPng(4, 4, _white, redPixels: [0]));
      expect(cli(['report'], env: env), 0);
      expect(cli.out.toString(), contains('1 checkpoints: 1 changed, 0 new, 0 removed, 0 unchanged'));
      expect(File('${cli.runs}/20261211T110000Z/report.html').readAsStringSync(), contains('<details class="row changed" id="$_poc" open>'));
    });
    test('a web-only approve keeps the android baseline; --replace drops it', () {
      final env = {'HOME': cli.home, 'E2E_BASELINE_DIR': '${cli.root.path}/base'};
      final all = cli.runDir('20261211T100000Z');
      writeShot(all, 'android', _poc, solidPng(4, 4, _white));
      writeShot(all, 'web', _poc, solidPng(4, 4, _white));
      expect(cli(['approve'], env: env), 0);
      writeShot(cli.runDir('20261211T110000Z'), 'web', _poc, solidPng(4, 4, _white));
      expect(cli(['approve'], env: env), 0);
      expect(cli.out.toString(), contains('approved 20261211T110000Z: merged 1 screenshots into the baseline (2 in total)'));
      expect(File('${cli.root.path}/base/android/screens/$_poc.png').existsSync(), isTrue);
      expect(cli(['approve', '--replace'], env: env), 0);
      expect(cli.out.toString(), contains('approved 20261211T110000Z: replaced the baseline (1 screenshots)'));
      expect(File('${cli.root.path}/base/android/screens/$_poc.png').existsSync(), isFalse);
    });
    test('--replace is an approve-only option', () {
      expect(cli(['report', '--replace']), 2);
      expect(cli.err.toString(), contains("unknown option '--replace'"));
    });
    test('refusing a non-baseline folder exits 1', () {
      writeShot(cli.runDir('20261211T100000Z'), 'web', _poc, solidPng(4, 4, _white));
      final precious = Directory('${cli.root.path}/precious')..createSync();
      File('${precious.path}/keep.txt').writeAsStringSync('x');
      expect(cli(['approve'], env: {'HOME': cli.home, 'E2E_BASELINE_DIR': precious.path}), 1);
      expect(cli.err.toString(), contains('not an E2E baseline'));
    });
  });

  group('--with-stitch', () {
    test('lists missing art with fetch instructions, then embeds it once cached', () {
      final env = {'HOME': cli.home, 'E2E_STITCH_ART_DIR': '${cli.root.path}/art'};
      final run = cli.runDir('20261211T100000Z');
      writeShot(run, 'web', _poc, solidPng(4, 4, _white));
      expect(cli(['report', '--with-stitch'], env: env), 0);
      final missing = File('${run.path}/stitch-missing.txt');
      expect(missing.readAsStringSync(), contains('get_screen projects/16588854804615693446/screens/<id>'));
      expect(missing.readAsStringSync(), contains('\n$onboardingScreenId\n'));
      expect(cli.err.toString(), contains('no local Stitch art for 1 screen(s)'));
      File('${cli.root.path}/art/$onboardingScreenId.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(solidPng(2, 2, _white));
      expect(cli(['report', '--with-stitch'], env: env), 0);
      expect(missing.existsSync(), isFalse);
      final html = File('${run.path}/report.html').readAsStringSync();
      expect(html, contains('<h3>Stitch art</h3>'));
      expect(html, contains('alt="Stitch art" src="data:image/png;base64,'));
    });
  });

  test('the report tool uses only dart: and relative imports (runs without a package config)', () {
    final files = [File('tool/e2e_report.dart'), ...Directory('tool/e2e_report').listSync().whereType<File>()];
    for (final f in files) {
      expect(RegExp(r'''^import\s+'package:''', multiLine: true).hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
    }
    expect(File('../scripts/e2e-report.dart').readAsStringSync(), contains("import '../app/tool/e2e_report.dart'"));
  });
}
