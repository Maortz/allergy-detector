// E2E UX review report + baseline approval (#439).
//
// `report` writes `<run>/report.html`: one row per checkpoint screenshot with
// the Android and web frames, the screen's spec file and Stitch screen ID,
// and an advisory pixel diff against the approved baseline. `approve`
// promotes a run's checkpoint screenshots to that baseline (outside git).
//
// Usage (from the repo root): dart scripts/e2e-report.dart <report|approve> [options]
//
// `dart:` and relative imports only: scripts/e2e-report.dart imports this
// file and runs on the plain Dart VM without a package config. See
// docs/testing/e2e-screenshots.md.
import 'dart:io';

import 'e2e_report/report_html.dart';
import 'e2e_report/report_model.dart';
import 'e2e_report/run_layout.dart';

/// The spec tracker, relative to the repo root.
const String trackerIndexPath =
    'docs/superpowers/specs/2026-05-19-stitch-screens/index.md';

/// The CLI help text.
const String usage = '''
Usage: dart scripts/e2e-report.dart <report|approve> [options]

Commands:
  report    write <run>/report.html: one row per checkpoint with the Android
            and web screenshots, spec file + Stitch screen ID, and a pixel
            diff against the approved baseline (advisory)
  approve   merge a run's checkpoint screenshots into the approved baseline
            (checkpoints and platforms the run did not capture are kept)

Options:
  --run <dir>     run directory (default: the newest build/e2e/<ts>/ with
                  checkpoint screenshots)
  --with-stitch   report only: add a Stitch art column from the local art
                  cache (E2E_STITCH_ART_DIR)
  --replace       approve only: make the baseline exactly the run's
                  screenshots (drops everything the run did not capture)
  -h, --help      print this help

Environment:
  E2E_ARTIFACTS_ROOT  runs root (default: <repo>/build/e2e)
  E2E_BASELINE_DIR    approved baseline (default: \$HOME/.cache/allergy-detector/e2e-baseline)
  E2E_STITCH_ART_DIR  Stitch art cache (default: \$HOME/.cache/allergy-detector/stitch-art)

Exit codes: 0 ok, 1 no run / nothing to approve, 2 usage error.
Docs: docs/testing/e2e-screenshots.md
''';

/// The Stitch project whose screens the tracker references.
const String _stitchProject = '16588854804615693446';

/// Runs the CLI with [args]; returns the exit code.
int runE2eReport(
  List<String> args, {
  required Map<String, String> environment,
  required Directory repoRoot,
  required StringSink out,
  required StringSink err,
}) {
  int usageError(String message) {
    err
      ..writeln('e2e-report: $message')
      ..writeln()
      ..write(usage);
    return 2;
  }

  int failure(String message) {
    err.writeln('e2e-report: $message');
    return 1;
  }

  if (args.contains('-h') || args.contains('--help')) {
    out.write(usage);
    return 0;
  }
  if (args.isEmpty) return usageError('missing command');
  final command = args.first;
  if (command != 'report' && command != 'approve') {
    return usageError("unknown command '$command'");
  }

  String? runArg;
  var withStitch = false;
  var replace = false;
  for (var i = 1; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--run' && i + 1 < args.length) {
      runArg = args[++i];
    } else if (arg == '--with-stitch' && command == 'report') {
      withStitch = true;
    } else if (arg == '--replace' && command == 'approve') {
      replace = true;
    } else {
      return usageError("unknown option '$arg'");
    }
  }

  final home = environment['HOME'];
  final baselinePath =
      environment['E2E_BASELINE_DIR'] ??
      (home == null ? null : '$home/.cache/allergy-detector/e2e-baseline');
  if (baselinePath == null) {
    return usageError('set HOME or E2E_BASELINE_DIR');
  }
  String? artPath;
  if (withStitch) {
    artPath =
        environment['E2E_STITCH_ART_DIR'] ??
        (home == null ? null : '$home/.cache/allergy-detector/stitch-art');
    if (artPath == null) {
      return usageError('set HOME or E2E_STITCH_ART_DIR');
    }
  }

  final Directory run;
  if (runArg == null) {
    final root = Directory(
      environment['E2E_ARTIFACTS_ROOT'] ?? '${repoRoot.path}/build/e2e',
    );
    final latest = latestRun(root);
    if (latest == null) {
      return failure(
        'no E2E run with checkpoint screenshots under ${root.path}',
      );
    }
    run = latest;
  } else {
    run = Directory(runArg);
    if (!run.existsSync()) {
      return failure('run directory not found: $runArg');
    }
  }
  final baseline = Directory(baselinePath);

  if (command == 'approve') {
    try {
      final result = approveRun(run, baseline, replace: replace);
      out.writeln(
        replace
            ? 'e2e-report: approved ${baseName(run)}: replaced the baseline '
                  '(${result.approved} screenshots) in ${baseline.path}'
            : 'e2e-report: approved ${baseName(run)}: merged '
                  '${result.approved} screenshots into the baseline '
                  '(${result.total} in total) in ${baseline.path}',
      );
      return 0;
    } on StateError catch (e) {
      return failure(e.message);
    }
  }

  final artDir = artPath == null ? null : Directory(artPath);
  final model = buildReport(
    ReportOptions(
      run: run,
      baseline: baseline,
      trackerIndex: File('${repoRoot.path}/$trackerIndexPath'),
      stitchArtDir: artDir,
    ),
  );
  final report = File('${run.path}/report.html')
    ..writeAsStringSync(renderReportHtml(model));
  if (artDir != null) {
    final missingFile = File('${run.path}/stitch-missing.txt');
    if (model.missingStitchIds.isEmpty) {
      if (missingFile.existsSync()) missingFile.deleteSync();
    } else {
      missingFile.writeAsStringSync(
        _stitchMissingText(artDir.path, model.missingStitchIds),
      );
      err.writeln(
        'e2e-report: no local Stitch art for '
        '${model.missingStitchIds.length} screen(s); see ${missingFile.path}',
      );
    }
  }
  out
    ..writeln(
      'e2e-report: ${model.rows.length} checkpoints: '
      '${model.count(ShotStatus.changed)} changed, '
      '${model.count(ShotStatus.added)} new, '
      '${model.count(ShotStatus.removed)} removed, '
      '${model.count(ShotStatus.unchanged)} unchanged',
    )
    ..writeln('E2E report: ${report.path}');
  return 0;
}

String _stitchMissingText(String dir, List<String> ids) {
  final text = StringBuffer()
    ..writeln('# Stitch art missing from $dir. Fetch each screen with the')
    ..writeln(
      '# Stitch MCP (project $_stitchProject), then re-run the report:',
    )
    ..writeln(
      '#   get_screen projects/$_stitchProject/screens/<id> '
      '-> screenshot.name',
    )
    ..writeln(
      '#   download_file <screenshot.name> -> save the image as $dir/<id>.png',
    );
  for (final id in ids) {
    text.writeln(id);
  }
  return text.toString();
}

void main(List<String> args) {
  exitCode = runE2eReport(
    args,
    environment: Platform.environment,
    repoRoot: Directory.current,
    out: stdout,
    err: stderr,
  );
}
