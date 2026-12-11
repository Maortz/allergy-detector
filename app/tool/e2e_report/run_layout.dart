// Run and baseline layout for the E2E UX review report (#439).
//
// A run (written by scripts/e2e/run.sh):
//   build/e2e/<UTC yyyymmddThhmmssZ>/<platform>/screens/<id>.png
// The approved baseline (outside git, see docs/testing/e2e-screenshots.md):
//   <baseline>/<platform>/screens/<id>.png
//   <baseline>/baseline.json   ({run, approvedAt, screenshots})
//
// `dart:` imports only: the report CLI runs on the plain Dart VM.
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

/// The platforms a run captures, in report column order.
const List<String> e2ePlatforms = ['android', 'web'];

/// A run folder name: the UTC start time, e.g. `20261211T100000Z`.
final RegExp runDirName = RegExp(r'^\d{8}T\d{6}Z$');

/// Marker file that identifies a folder as an approved E2E baseline.
const String baselineMetaFile = 'baseline.json';

/// The last non-empty path segment of [entity].
String baseName(FileSystemEntity entity) =>
    entity.path.split('/').lastWhere((s) => s.isNotEmpty);

/// Checkpoint id → platform → screenshot, from
/// `<root>/<platform>/screens/*.png`. Empty when [root] is missing.
SplayTreeMap<String, Map<String, File>> collectScreens(Directory root) {
  final screens = SplayTreeMap<String, Map<String, File>>();
  for (final platform in e2ePlatforms) {
    final dir = Directory('${root.path}/$platform/screens');
    if (!dir.existsSync()) continue;
    for (final entity in dir.listSync()) {
      if (entity is! File) continue;
      final name = baseName(entity);
      if (!name.endsWith('.png')) continue;
      final id = name.substring(0, name.length - '.png'.length);
      screens.putIfAbsent(id, () => <String, File>{})[platform] = entity;
    }
  }
  return screens;
}

/// The newest timestamped run under [artifactsRoot] that has checkpoint
/// screenshots, or null.
Directory? latestRun(Directory artifactsRoot) {
  if (!artifactsRoot.existsSync()) return null;
  Directory? latest;
  for (final entity in artifactsRoot.listSync()) {
    if (entity is! Directory) continue;
    final name = baseName(entity);
    if (!runDirName.hasMatch(name)) continue;
    if (collectScreens(entity).isEmpty) continue;
    if (latest == null || name.compareTo(baseName(latest)) > 0) {
      latest = entity;
    }
  }
  return latest;
}

/// The run name recorded in [baseline]'s `baseline.json`, or null when there
/// is no approved baseline.
String? approvedRunName(Directory baseline) {
  final meta = File('${baseline.path}/$baselineMetaFile');
  if (!meta.existsSync()) return null;
  final json = jsonDecode(meta.readAsStringSync()) as Map<String, Object?>;
  return json['run'] as String?;
}

/// Promotes [run]'s screenshots to the approved [baseline], replacing it.
///
/// Stages next to the baseline first, then swaps. Refuses (deleting nothing)
/// when [baseline] is a non-empty folder without `baseline.json`. Returns the
/// number of screenshots copied.
int approveRun(Directory run, Directory baseline, {DateTime? now}) {
  final screens = collectScreens(run);
  if (screens.isEmpty) {
    throw StateError('no checkpoint screenshots in ${run.path}');
  }
  if (baseline.existsSync() &&
      baseline.listSync().isNotEmpty &&
      !File('${baseline.path}/$baselineMetaFile').existsSync()) {
    throw StateError(
      'refusing to replace ${baseline.path}: not an E2E baseline '
      '(no $baselineMetaFile)',
    );
  }
  // Without a trailing slash, so staging is a sibling, never a child.
  final basePath = baseline.absolute.path.replaceFirst(RegExp(r'/+$'), '');
  final staging = Directory('$basePath.staging');
  if (staging.existsSync()) staging.deleteSync(recursive: true);
  var copied = 0;
  for (final entry in screens.entries) {
    for (final shot in entry.value.entries) {
      final target = File(
        '${staging.path}/${shot.key}/screens/${entry.key}.png',
      );
      target.parent.createSync(recursive: true);
      shot.value.copySync(target.path);
      copied++;
    }
  }
  File('${staging.path}/$baselineMetaFile').writeAsStringSync(
    const JsonEncoder.withIndent('  ').convert({
      'run': baseName(run),
      'approvedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'screenshots': copied,
    }),
  );
  if (baseline.existsSync()) baseline.deleteSync(recursive: true);
  staging.renameSync(basePath);
  return copied;
}
