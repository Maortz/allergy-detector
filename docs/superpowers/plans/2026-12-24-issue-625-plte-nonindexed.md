# Issue #625: drop any PLTE in a greyscale or truecolour PNG

**Goal:** the report-image stripper (`app/lib/services/report_image_bytes.dart`, from #582 / PR #606) stops refusing greyscale, grey+alpha, RGB and RGBA PNGs (colour types 0, 4, 2, 6) whose `PLTE` is malformed, repeated or after `IDAT`. It drops that `PLTE` and never copies its bytes. It still refuses a malformed `PLTE` in an indexed image (colour type 3).

**Branch:** `agent/issue-625-plte-nonindexed` (worktree `<repo>/.claude/worktrees/issue-625`).

**Scope:** one service file and its unit test. No UI, schema or golden changes, and no screen rows in `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` change (A6 is not applicable).

## Design

In `_stripPng`, `case 'PLTE'`:

1. A bad CRC is still refused for every colour type. A `PLTE` is a critical chunk, and only a good CRC shows that it is the chunk the file says it is.
2. If the colour type is not 3: `break`. Nothing is written to the output. The chunk still goes into `seen` (as libpng sets `PNG_HAVE_PLTE` before it checks the length), so the colour-space chunks after it (`gAMA`, `cHRM`, `sRGB`, `iCCP`, `sBIT`) stay dropped. A `PLTE` after `IDAT` still ends the `IDAT` run, so a later `IDAT` is refused, as before.
3. Colour type 3: the checks stay as they were (duplicate, after `IDAT`, empty, length not a multiple of 3, over 256 entries are refused), and the palette is cut to 2^bit depth entries.

A well-formed `PLTE` in an RGB or RGBA image (a suggested palette) is now dropped too. The engine does not draw with it, and the acceptance criteria want no `PLTE` in the output of the duplicate case.

## Tasks

### Task 1: tests (`app/test/unit/services/report_image_bytes_test.dart`)

- New group `any PLTE in a greyscale or truecolour image is dropped`, with real zlib 2x1 PNGs for colour types 0, 2, 4 and 6. It has these cases: a well-formed `PLTE`, one after `IDAT`, a length that is not a multiple of 3, a second `PLTE`, an empty `PLTE`, more than 256 entries, and all of these combined. Each test checks four things: the output equals the PNG without the `PLTE`, it holds no `PLTE` and no GPS text, the engine draws the same RGBA pixels before and after, and a second strip gives the same bytes.
- Exception: the engine (Flutter 3.47) refuses an RGB or RGBA input with an empty `PLTE`. For those cases the test only checks that the output draws.
- Critical-chunk refusals: the case `a PLTE in a greyscale image that is not a multiple of 3` is removed. `a PLTE after IDAT` now uses an indexed image. A new case refuses `a bad PLTE CRC in an RGB image`.
- Rendering-chunk cases: the expected output keeps the `PLTE` only for colour type 3. A new case, `gAMA after PLTE in an RGB image`, checks that the gAMA is still dropped.

### Task 2: implementation (`app/lib/services/report_image_bytes.dart`)

Make the change from the Design section, and update the PNG paragraph of the `stripReportImageMetadata` doc comment.

### Task 3: verify (one command at a time, from `<repo>/.claude/worktrees/issue-625/app`)

- `flutter pub get`
- `flutter test test/unit/services/report_image_bytes_test.dart`
- `flutter analyze lib test` (0 issues)
- `flutter test --exclude-tags golden` (all green)

### Task 4: drift check, commit, PR, issue comment

- `git fetch origin`, then `git log origin/master..HEAD --oneline`: only this branch's commits.
- Commit, push the branch, and open a PR against master with `Closes #625`.
- Comment on #625 with the PR link, then remove the `agent-in-progress` label.

## Risks

- No open PR changes `report_image_bytes.dart` or its test, so no conflict is expected.
- The issue's table lists empty `PLTE` cases in RGB and RGBA images that the engine drew. On Flutter 3.47 the engine refuses those inputs. The stripper drops the `PLTE` anyway, so the upload is a valid PNG that the engine draws.
