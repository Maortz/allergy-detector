// The E2E UX review report's data (#439): one row per checkpoint, each
// platform's screenshot compared with that platform's approved baseline,
// plus the checkpoint's spec file and Stitch screen from the tracker.
//
// Only `dart:` and relative imports: the report CLI runs on the plain Dart VM.
import 'dart:io';
import 'dart:typed_data';

import '../../integration_test/support/e2e_checkpoints.dart';
import 'pixel_diff.dart';
import 'png.dart';
import 'run_layout.dart';
import 'tracker_index.dart';

/// How a screenshot compares with its baseline. Declaration order is the
/// report's sort order: most attention first.
enum ShotStatus { changed, added, removed, unchanged }

/// One platform's screenshot of one checkpoint.
final class PlatformShot {
  const PlatformShot({
    required this.status,
    this.current,
    this.baseline,
    this.diffPng,
    this.changedRatio,
    this.note,
  });

  final ShotStatus status;

  /// This run's PNG, or null when it was not captured.
  final Uint8List? current;

  /// The approved baseline PNG, or null when there is none.
  final Uint8List? baseline;

  /// Diff visualisation PNG, only for changed same-size screenshots.
  final Uint8List? diffPng;

  /// Share of changed pixels (0–1), when the two images were compared.
  final double? changedRatio;

  /// A short explanation for the reviewer.
  final String? note;
}

/// One checkpoint row of the report.
final class ReportRow {
  const ReportRow({
    required this.id,
    required this.shots,
    this.checkpoint,
    this.tracker,
    this.specUri,
    this.stitchArt,
    this.stitchArtMime,
  });

  /// The checkpoint id (the PNG file name).
  final String id;

  /// Platform → shot. A platform with neither a screenshot nor a baseline is
  /// absent.
  final Map<String, PlatformShot> shots;

  /// The manifest entry, or null for an unregistered id.
  final E2eCheckpoint? checkpoint;

  /// The tracker row of [checkpoint]'s screen, or null.
  final TrackerScreen? tracker;

  /// `file:` URI of the screen's spec file, or null when it does not exist.
  final String? specUri;

  /// The cached Stitch art (`--with-stitch`), or null.
  final Uint8List? stitchArt;

  /// MIME type of [stitchArt].
  final String? stitchArtMime;

  /// The most severe platform status.
  ShotStatus get status {
    var worst = ShotStatus.unchanged;
    for (final shot in shots.values) {
      if (shot.status.index < worst.index) worst = shot.status;
    }
    return worst;
  }
}

/// The whole report.
final class ReportModel {
  const ReportModel({
    required this.runName,
    required this.rows,
    required this.withStitch,
    this.baselineRunName,
    this.missingStitchIds = const [],
  });

  /// The run folder name, e.g. `20261211T110000Z`.
  final String runName;

  /// Rows sorted by status, then id.
  final List<ReportRow> rows;

  /// Whether the report has a Stitch art column.
  final bool withStitch;

  /// The approved baseline's run name, or null when none is approved.
  final String? baselineRunName;

  /// Stitch screen IDs without cached art (sorted, unique).
  final List<String> missingStitchIds;

  /// Rows whose status is [status].
  int count(ShotStatus status) =>
      rows.where((row) => row.status == status).length;
}

/// Inputs of [buildReport].
final class ReportOptions {
  const ReportOptions({
    required this.run,
    required this.baseline,
    required this.trackerIndex,
    this.stitchArtDir,
    this.channelTolerance = defaultChannelTolerance,
    this.maxChangedRatio = defaultMaxChangedRatio,
  });

  final Directory run;
  final Directory baseline;
  final File trackerIndex;

  /// Local Stitch art cache; null leaves out the Stitch column.
  final Directory? stitchArtDir;

  final int channelTolerance;
  final double maxChangedRatio;
}

/// Stitch art file extensions, in lookup order, with their MIME types.
const Map<String, String> _artMimeByExtension = {
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'webp': 'image/webp',
};

/// Builds the report for [options].
ReportModel buildReport(ReportOptions options) {
  final runScreens = collectScreens(options.run);
  final baseScreens = collectScreens(options.baseline);
  final tracker = options.trackerIndex.existsSync()
      ? parseTrackerIndex(options.trackerIndex.readAsStringSync())
      : const <String, TrackerScreen>{};
  final specDir = options.trackerIndex.parent;
  final ids = {...runScreens.keys, ...baseScreens.keys};
  final missing = <String>{};
  final rows = <ReportRow>[];
  for (final id in ids) {
    final shots = <String, PlatformShot>{};
    for (final platform in e2ePlatforms) {
      final current = runScreens[id]?[platform];
      final base = baseScreens[id]?[platform];
      if (current == null && base == null) continue;
      shots[platform] = _compare(
        current?.readAsBytesSync(),
        base?.readAsBytesSync(),
        options,
      );
    }
    final checkpoint = E2eCheckpoints.byId(id);
    final screen = checkpoint == null ? null : tracker[checkpoint.screen];
    String? specUri;
    if (screen != null) {
      final spec = File('${specDir.path}/${screen.specFileName}');
      if (spec.existsSync()) specUri = spec.absolute.uri.toString();
    }
    Uint8List? art;
    String? artMime;
    final artDir = options.stitchArtDir;
    final screenId = screen?.screenId;
    if (artDir != null && screenId != null) {
      for (final entry in _artMimeByExtension.entries) {
        final file = File('${artDir.path}/$screenId.${entry.key}');
        if (file.existsSync()) {
          art = file.readAsBytesSync();
          artMime = entry.value;
          break;
        }
      }
      if (art == null) missing.add(screenId);
    }
    rows.add(
      ReportRow(
        id: id,
        shots: shots,
        checkpoint: checkpoint,
        tracker: screen,
        specUri: specUri,
        stitchArt: art,
        stitchArtMime: artMime,
      ),
    );
  }
  rows.sort((a, b) {
    final byStatus = a.status.index.compareTo(b.status.index);
    return byStatus != 0 ? byStatus : a.id.compareTo(b.id);
  });
  return ReportModel(
    runName: baseName(options.run),
    rows: rows,
    withStitch: options.stitchArtDir != null,
    baselineRunName: approvedRunName(options.baseline),
    missingStitchIds: missing.toList()..sort(),
  );
}

PlatformShot _compare(
  Uint8List? current,
  Uint8List? baseline,
  ReportOptions options,
) {
  if (baseline == null) {
    return PlatformShot(
      status: ShotStatus.added,
      current: current,
      note: 'no approved baseline yet',
    );
  }
  if (current == null) {
    return PlatformShot(
      status: ShotStatus.removed,
      baseline: baseline,
      note: 'in the baseline, not captured in this run',
    );
  }
  final RgbaImage baseImage;
  final RgbaImage currentImage;
  try {
    baseImage = decodePng(baseline);
    currentImage = decodePng(current);
  } on FormatException catch (e) {
    return PlatformShot(
      status: ShotStatus.changed,
      current: current,
      baseline: baseline,
      note: 'cannot diff: ${e.message}',
    );
  }
  final diff = diffImages(
    baseImage,
    currentImage,
    channelTolerance: options.channelTolerance,
  );
  if (diff.sizeChanged) {
    return PlatformShot(
      status: ShotStatus.changed,
      current: current,
      baseline: baseline,
      note:
          'size changed: ${baseImage.width}×${baseImage.height} → '
          '${currentImage.width}×${currentImage.height}',
    );
  }
  if (diff.exceeds(options.maxChangedRatio)) {
    return PlatformShot(
      status: ShotStatus.changed,
      current: current,
      baseline: baseline,
      diffPng: encodePng(diff.image!),
      changedRatio: diff.changedRatio,
    );
  }
  return PlatformShot(
    status: ShotStatus.unchanged,
    current: current,
    baseline: baseline,
    changedRatio: diff.changedRatio,
  );
}
