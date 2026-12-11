// Renders the E2E UX review report (#439) as one self-contained HTML file:
// inline CSS, `data:` images, no scripts and no external URLs, so it opens
// offline. Changed / new / removed checkpoints are expanded; unchanged ones
// are collapsed.
//
// Only `dart:` and relative imports: the report CLI runs on the plain Dart VM.
import 'dart:convert';
import 'dart:typed_data';

import 'report_model.dart';
import 'run_layout.dart';

/// Escapes text and attribute values; keeps `/` readable (paths, URIs).
const HtmlEscape _escape = HtmlEscape(
  HtmlEscapeMode(
    name: 'report',
    escapeLtGt: true,
    escapeQuot: true,
    escapeApos: true,
  ),
);

const Map<String, String> _platformLabels = {'android': 'Android', 'web': 'Web'};

const Map<ShotStatus, String> _statusLabels = {
  ShotStatus.changed: 'changed',
  ShotStatus.added: 'new',
  ShotStatus.removed: 'removed',
  ShotStatus.unchanged: 'unchanged',
};

const String _css = '''
body{font-family:system-ui,sans-serif;margin:24px;color:#1f2937;background:#f9fafb}
h1{margin:0 0 8px}
code{background:#eef2f7;padding:1px 4px;border-radius:4px}
.note{color:#4b5563}
.missing{color:#6b7280;font-style:italic}
.row{background:#fff;border:1px solid #e5e7eb;border-left:6px solid #9ca3af;border-radius:6px;margin:12px 0;padding:8px 12px}
.row.changed{border-left-color:#dc2626}
.row.new{border-left-color:#00478d}
.row.removed{border-left-color:#ca8a04}
.row.unchanged{border-left-color:#16a34a}
summary{cursor:pointer;font-weight:600}
.badge{display:inline-block;min-width:72px;margin-right:8px;text-transform:uppercase;font-size:12px}
.changed .badge{color:#dc2626}
.new .badge{color:#00478d}
.removed .badge{color:#ca8a04}
.unchanged .badge{color:#16a34a}
.meta{color:#374151;font-size:14px}
.cols{display:flex;flex-wrap:wrap;gap:16px}
.col{flex:1 1 260px;min-width:240px}
figure{display:inline-block;margin:0 8px 8px 0;vertical-align:top}
figcaption{font-size:12px;color:#4b5563}
img{max-width:240px;border:1px solid #d1d5db}
''';

/// The report for [model] as an HTML document.
String renderReportHtml(ReportModel model) {
  final out = StringBuffer()
    ..writeln('<!DOCTYPE html>')
    ..writeln('<html lang="en">')
    ..writeln('<head>')
    ..writeln('<meta charset="utf-8">')
    ..writeln('<title>E2E UX review: ${_escape.convert(model.runName)}</title>')
    ..writeln('<style>')
    ..write(_css)
    ..writeln('</style>')
    ..writeln('</head>')
    ..writeln('<body>')
    ..writeln('<h1>E2E UX review report</h1>');

  final baseline = model.baselineRunName;
  final baselineText = baseline == null
      ? 'baseline <em>none approved yet</em>'
      : 'baseline <code>${_escape.convert(baseline)}</code>';
  out.writeln(
    '<p>Run <code>${_escape.convert(model.runName)}</code> · $baselineText · '
    '${model.rows.length} checkpoints: '
    '${model.count(ShotStatus.changed)} changed, '
    '${model.count(ShotStatus.added)} new, '
    '${model.count(ShotStatus.removed)} removed, '
    '${model.count(ShotStatus.unchanged)} unchanged.</p>',
  );
  out.writeln(
    '<p class="note">Advisory only (goldens are the gate). Review each '
    'checkpoint with <code>docs/testing/ux-review-checklist.md</code>: judge '
    'shared chrome against the components glossary and the design decisions, '
    'never against one screen&#39;s Stitch art.</p>',
  );
  if (model.withStitch && model.missingStitchIds.isNotEmpty) {
    final ids = model.missingStitchIds
        .map((id) => '<code>${_escape.convert(id)}</code>')
        .join(', ');
    out.writeln(
      '<p class="note">No local Stitch art for: $ids '
      '(see stitch-missing.txt in the run folder).</p>',
    );
  }
  if (model.rows.isEmpty) {
    out.writeln('<p class="missing">No checkpoint screenshots in this run.</p>');
  }
  for (final row in model.rows) {
    _writeRow(out, row, model.withStitch);
  }
  out
    ..writeln('</body>')
    ..writeln('</html>');
  return out.toString();
}

void _writeRow(StringBuffer out, ReportRow row, bool withStitch) {
  final status = row.status;
  final label = _statusLabels[status]!;
  final open = status == ShotStatus.unchanged ? '' : ' open';
  final id = _escape.convert(row.id);
  final description = row.checkpoint == null
      ? ''
      : ' · ${_escape.convert(row.checkpoint!.description)}';
  out
    ..writeln('<details class="row $label" id="$id"$open>')
    ..writeln(
      '<summary><span class="badge">$label</span><code>$id</code>'
      '$description</summary>',
    )
    ..writeln('<p class="meta">${_meta(row)}</p>')
    ..writeln('<div class="cols">');
  for (final platform in e2ePlatforms) {
    out
      ..writeln('<div class="col">')
      ..writeln('<h3>${_platformLabels[platform]}</h3>');
    final shot = row.shots[platform];
    if (shot == null) {
      out.writeln('<p class="missing">not captured</p>');
    } else {
      _writeShot(out, shot);
    }
    out.writeln('</div>');
  }
  if (withStitch) {
    out
      ..writeln('<div class="col">')
      ..writeln('<h3>Stitch art</h3>');
    final art = row.stitchArt;
    if (art == null) {
      out.writeln('<p class="missing">no local art</p>');
    } else {
      out.writeln(
        '<img alt="Stitch art" '
        'src="${_dataUri(row.stitchArtMime ?? 'image/png', art)}">',
      );
    }
    out.writeln('</div>');
  }
  out
    ..writeln('</div>')
    ..writeln('</details>');
}

String _meta(ReportRow row) {
  final checkpoint = row.checkpoint;
  if (checkpoint == null) {
    return 'not in E2eCheckpoints (integration_test/support/e2e_checkpoints.dart)';
  }
  final slug = _escape.convert(checkpoint.screen);
  final specUri = row.specUri;
  final spec = specUri == null
      ? 'no spec file'
      : 'Spec <a href="${_escape.convert(specUri)}">$slug.md</a>';
  final screenId = row.tracker?.screenId;
  final stitch = screenId == null
      ? 'no Stitch screen ID in the tracker'
      : 'Stitch screen <code>${_escape.convert(screenId)}</code>';
  return 'Screen <code>$slug</code> · $spec · $stitch';
}

void _writeShot(StringBuffer out, PlatformShot shot) {
  final current = shot.current;
  if (current != null) _writeFigure(out, 'this run', current);
  final baseline = shot.baseline;
  if (baseline != null && shot.status != ShotStatus.unchanged) {
    _writeFigure(out, 'baseline', baseline);
  }
  final diff = shot.diffPng;
  if (diff != null) _writeFigure(out, 'diff (red = changed)', diff);
  final ratio = shot.changedRatio;
  if (ratio != null) {
    out.writeln(
      '<p class="meta">${(ratio * 100).toStringAsFixed(2)}% of pixels '
      'changed</p>',
    );
  }
  final note = shot.note;
  if (note != null) {
    out.writeln('<p class="note">${_escape.convert(note)}</p>');
  }
}

void _writeFigure(StringBuffer out, String caption, Uint8List png) {
  out.writeln(
    '<figure><img alt="${_escape.convert(caption)}" '
    'src="${_dataUri('image/png', png)}">'
    '<figcaption>${_escape.convert(caption)}</figcaption></figure>',
  );
}

String _dataUri(String mime, Uint8List bytes) =>
    'data:$mime;base64,${base64Encode(bytes)}';
