# E2E screenshot checkpoints and UX review report (issue #439)

Part of epic #425. The E2E suites (`app/integration_test/`) save named screenshots ("checkpoints") on the Android emulator and on headless Chrome. After every run, a report puts each checkpoint's Android and web frames side by side, next to the screen's spec file and Stitch screen ID, and diffs them against an approved baseline.

This complements the golden tests ([goldens.md](goldens.md)): goldens render in the test harness with a fixed font setup, so they cannot see the real rendering engine, real fonts and DPI, Android system insets or browser layout. The checkpoint report can. It is **advisory, never a gate**: goldens stay the gate.

## Taking a checkpoint

1. Register the checkpoint in `app/integration_test/support/e2e_checkpoints.dart`, next to its suite's group:
   - `id`: `<CASE-ID>-<step>`, the suite case ID (for example `ONB-01`) plus a lowercase kebab step name. It is also the PNG file name, so ids are unique across all suites; never reuse one.
   - `screen`: the screen's slug from the spec tracker's §1/§2 tables ([`index.md`](../superpowers/specs/2026-05-19-stitch-screens/index.md)).
   - `description`: one line of English, shown in the report.
   - Add the constant to `E2eCheckpoints.all`.
2. Take it in the suite:

   ```dart
   import 'support/checkpoint.dart';
   import 'support/e2e_checkpoints.dart';

   // …once the screen is in the state to capture:
   await checkpoint(tester, E2eCheckpoints.pocOnboarding);
   ```

   `app/integration_test/e2e_poc_test.dart` is the live example. The suite issues #432–#435 add their own constants (for example an `ONB-01-grid`).

Rules:

- Pump the screen to the state you want first. Never `pumpAndSettle` on SearchScanScreen (its scan laser animates forever): pump in bounded steps.
- On Android, the helper converts the Flutter surface to an image once per test before the first screenshot.
- An unregistered checkpoint, or one already taken in the same suite, throws a `StateError`.
- The manifest lives under `integration_test/`, not `test_fixtures/`: the web build of `flutter drive` roots its file system at `integration_test/`, so a suite cannot import anything outside that folder on Chrome (`Error when reading 'org-dartlang-app:///…': File not found`).

`app/test/e2e_fixtures/e2e_checkpoints_test.dart` pins the manifest: the id pattern, unique ids, and that every `screen` is a tracker slug with a spec file and a Stitch screen ID.

## Where screenshots land

`scripts/e2e/run.sh` sets `E2E_SCREENSHOT_DIR`, so every suite of a platform writes to:

```
build/e2e/<UTC yyyymmddThhmmssZ>/<platform>/screens/<checkpoint id>.png
```

Android screenshots are full device pixels (for example 1080×2400); web screenshots have the browser size `E2E_BROWSER_DIMENSION` (412×915 by default). Platforms are never diffed against each other, only each against its own baseline.

## The report

```bash
just e2e-report                                       # newest run
dart scripts/e2e-report.dart report [--run <dir>] [--with-stitch]
```

The runner runs it automatically after every `web`, `android` and `all` run (a failing report only prints a `WARNING`). It writes `build/e2e/<ts>/report.html`: one self-contained file (inline CSS, `data:` images, no scripts, no external URLs) that opens offline.

Each row is one checkpoint: Android | Web (| Stitch art), with the spec file link and the Stitch screen ID from the tracker. Rows are sorted by status:

| Status | Colour | Shown | Meaning |
|---|---|---|---|
| `changed` | red | open | differs from the baseline (pixels, size, or cannot be decoded) |
| `new` | blue | open | no approved baseline for this checkpoint yet |
| `removed` | amber | open | in the baseline, not captured in this run |
| `unchanged` | green | collapsed | within the tolerance |

Diff rules:

- A pixel changed when any channel (RGBA) differs by more than 16 (of 255).
- A checkpoint is `changed` when more than 0.1 % of its pixels changed, or its size differs.
- The diff image shows changed pixels in red on a faded copy of the current frame.
- A screenshot that is not a decodable 8-bit PNG is `changed` with a `cannot diff: …` note; the report is still written.

The thresholds live in `app/tool/e2e_report/pixel_diff.dart`. Review the report with the [UX review checklist](ux-review-checklist.md).

## Approving a baseline

```bash
just e2e-approve                                      # newest run
dart scripts/e2e-report.dart approve [--run <dir>] [--replace]
```

`approve` promotes the newest run with checkpoint screenshots (goldens-only runs are skipped) to the approved baseline.

**Decision: `approve` merges the run into the baseline. It does not replace it.** Each screenshot in the run adds or overwrites that platform's checkpoint. Every other baseline screenshot is kept. So approving a single-platform run (`scripts/e2e/run.sh web` or `android`) or a partial suite run never drops the other platform or the other suites. Without the merge, the next report would show all of those checkpoints as `new` and lose the regression signal. A report of a single-platform run still lists the other platform's baseline frames as `removed` (not captured in this run). That is expected and does not change the baseline.

Pass `--replace` to make the baseline exactly the run's screenshots. Use it after a checkpoint is renamed or retired, ideally on an `all` run, because a merge never deletes a baseline frame.

**Decision: the baseline lives outside git**, in `$HOME/.cache/allergy-detector/e2e-baseline/` (override with `E2E_BASELINE_DIR`). Layout: `<platform>/screens/<id>.png` plus `baseline.json`:

- `run` and `approvedAt`: the most recent approval (the report header shows this run);
- `screenshots`: the total in the baseline;
- `platforms`: per platform, the `run` that last updated it, its `approvedAt` and its `screenshots` count. A platform the approved run did not capture keeps its earlier entry.

Why not git or Git LFS:

- Device screenshots are machine-specific: the emulator image, GPU path and Chrome version all change pixels.
- They change with every intentional UI change, and they are advisory only.
- LFS is not set up in this repo and would add binary churn to every UI PR.
- Goldens are already the committed, reproducible baseline.

Consequence: each machine approves its own baseline.

Safety: `approve` builds the new baseline (the kept screenshots plus the run's) in a sibling `<baseline>.staging` folder first and swaps it in at the end. It refuses to replace a non-empty folder that has no `baseline.json`, so a mistyped `E2E_BASELINE_DIR` never deletes anything.

## Stitch art column (`--with-stitch`)

Off by default. Stitch `download_url`s require credentials, so the CLI cannot download the art itself. Instead it reads a local art cache, `E2E_STITCH_ART_DIR` (default `$HOME/.cache/allergy-detector/stitch-art/`), for `<screen id>.png|jpg|jpeg|webp`, and writes `<run>/stitch-missing.txt` listing the screen IDs it did not find.

To fill the cache, a Claude session with the Stitch MCP runs, for each missing ID:

1. `get_screen` with `name: projects/16588854804615693446/screens/<id>`;
2. `download_file` with the returned `screenshot.name`;
3. saves the base64 `image` bytes as `<cache>/<id>.png`.

Then re-run the report. Remember that per-screen Stitch art carries stale shared chrome (DD-4, DD-8): judge chrome with the checklist, never against the art.

## Environment variables

| Variable | Default | Meaning |
|---|---|---|
| `E2E_ARTIFACTS_ROOT` | `<repo>/build/e2e` | Runs root (the newest run is the default `--run`) |
| `E2E_BASELINE_DIR` | `$HOME/.cache/allergy-detector/e2e-baseline` | Approved baseline |
| `E2E_STITCH_ART_DIR` | `$HOME/.cache/allergy-detector/stitch-art` | Stitch art cache for `--with-stitch` |

## Code and tests

- `app/tool/e2e_report.dart` (CLI) and `app/tool/e2e_report/` (tracker parser, PNG codec, pixel diff, run layout, report model and HTML). They use only `dart:` and relative imports, so the thin wrapper `scripts/e2e-report.dart` runs on the plain Dart VM from the repo root.
- Tests: `app/test/tool/e2e_report_*_test.dart`, `app/test/e2e_fixtures/e2e_checkpoints_test.dart` and `app/test/e2e_fixtures/checkpoint_helper_test.dart`. The runner hook is covered by `app/test/tool/e2e_runner_script_test.dart`.
- All of them run in plain `flutter test`, and so in CI's blocking Test step.
