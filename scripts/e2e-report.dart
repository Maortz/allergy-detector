// E2E UX review report + baseline approval (#439).
//
// Usage: dart scripts/e2e-report.dart <report|approve> [--run <dir>] [--with-stitch]
//
// Run from the repo root. scripts/e2e/run.sh runs `report` after every web /
// android run. See docs/testing/e2e-screenshots.md. The logic lives in
// app/tool/e2e_report.dart; this wrapper only forwards to it.

import '../app/tool/e2e_report.dart' as report;

void main(List<String> args) => report.main(args);
