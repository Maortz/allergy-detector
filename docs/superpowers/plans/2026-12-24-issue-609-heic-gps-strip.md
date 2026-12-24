# Issue #609: strip EXIF/GPS from HEIC/HEIF report images

**Goal:** `stripReportImageMetadata` stops returning HEIC/HEIF bytes unchanged. It overwrites the EXIF (GPS included) and XMP items of the `meta` box in place. No offset changes, no new dependency, and the image data and `irot`/`imir` stay byte-identical. A malformed container throws `UnsupportedReportImageException`.

**Branch:** `agent/issue-609-heic-gps-strip` (worktree `<repo>/.claude/worktrees/issue-609`).

**Files:**
- `app/lib/services/report_image_bytes.dart`: a new `_stripHeif`, and the doc comments.
- `app/lib/services/feedback_service.dart`: the doc comment only.
- `app/test/unit/services/report_image_bytes_test.dart`: a HEIF fixture builder, a new HEIF group, and a HEIF sample in the robustness group.
- `docs/admin/moderation-guide.md`: the "Report Images" limits bullet.

No UI, schema or golden changes, and no row of the stitch-screens `index.md` changes (A6 is not applicable).

## Design

Pure Dart ISO BMFF parsing. Only the bytes of the metadata items are written, so every `iloc` offset stays valid.

1. **Top-level boxes.** Parse every top-level box, with 32-bit, 64-bit (high half must be 0) and "to end" sizes and the `uuid` extended type. Any box that does not fit throws. The first box must be `ftyp`, and there must be exactly one `meta`.
2. **`meta`.** It is a full box. Its children must include exactly one `iinf`, exactly one `iloc`, and at most one `idat`.
3. **`iinf`.** The entry count must match its `infe` children. In `infe` versions 2 and 3 (item ID u16 or u32, protection index, item type), collect the `Exif` and `mime` (XMP) item IDs. Versions 0 and 1 have no item type. Versions above 3 throw.
4. **`iloc`.** Parse versions 0 to 2: field sizes 0, 4 or 8, construction method, data reference, base offset, and extents with optional index. Every extent must meet all of these:
   - its data is in this file (data reference 0);
   - its length is not 0;
   - it uses method 0 and lies inside a top-level `mdat` payload, or method 1 and lies inside the `idat` payload.

   Anything else throws. This keeps the writes away from every structural byte, which also makes the strip idempotent.
5. **Overlaps.** Metadata extents that overlap each other throw, because the result would otherwise depend on the order of the writes.
6. **XMP.** Each `mime` item's extents are zero-filled.
7. **EXIF.** Each `Exif` item's extents are gathered into one buffer and rewritten as follows, then scattered back:
   - the u32 TIFF-header offset is kept;
   - the prefix is kept if it is exactly `Exif\0\0`, and zeroed otherwise;
   - a minimal TIFF goes at the header: one with only the Orientation when it was 2 to 8, else an empty IFD0, falling back to the empty one when the minimal one does not fit;
   - everything else is zeroed;
   - if the offset points past the item, every byte after it is zeroed.

Orientation: HEIF decoders apply `irot`/`imir`, which are untouched. The EXIF Orientation is kept anyway, as the JPEG and WebP paths do.

## Tasks

1. **Tests (`report_image_bytes_test.dart`).**
   - Add the builders `_box`, `_fullBox`, `_HeifItem` and `_heif` (`ftyp`, then `meta` holding `hdlr`, `pitm`, `iinf` with v2 `infe`s, a v1 `iloc`, `iprp`/`ipco`/`irot`/`ipma` and an optional `idat`, then `mdat`), plus `_hevc`, `_heifExif` and `_xmpPacket`.
   - The HEIF group checks:
     - for `heic` and `heif`, the output equals the input with the EXIF cleaned and the XMP zeroed, keeps its size, holds no GPS, still contains the image data and `irot`, and is idempotent;
     - an EXIF item without an Orientation gets an empty TIFF;
     - an EXIF item in `idat`, and one split over two extents, are cleaned;
     - an EXIF item with a bad TIFF offset is zeroed after the offset;
     - a file without metadata items comes back byte-identical.
   - It also checks that each of these malformed containers throws:
     - only an `ftyp`, or no `ftyp` first;
     - an empty `meta`, or a second `meta`;
     - a box past the end of the file;
     - EXIF data outside `mdat`, running past it, or in `meta`;
     - EXIF data with an external data reference, built with method 2, or using method 1 without an `idat`;
     - XMP that overlaps the EXIF item.
   - Add a HEIC sample (EXIF in `mdat`, XMP in `idat`) to the robustness group, so it gets the "every truncation rejected" and "random corruption" tests.
   - Remove the old "HEIC/HEIF is returned unchanged" test.
2. **Implementation.** Write `_stripHeif` and its helpers in a new HEIC/HEIF section, dispatch to it from `stripReportImageMetadata`, and update the doc comments.
3. **Docs.** Update `docs/admin/moderation-guide.md` (it no longer says HEIC keeps its metadata) and the `feedback_service.dart` doc comment.
4. **Verify** (one command at a time, from `<repo>/.claude/worktrees/issue-609/app`):
   - `flutter pub get`
   - `flutter test test/unit/services/report_image_bytes_test.dart`
   - `flutter analyze lib test` (0 issues)
   - `flutter test --exclude-tags golden`
5. **Drift check, commit, PR, issue comment.**
   - Run `git fetch origin`, then `git log origin/master..HEAD --oneline`.
   - Push, and open a PR with `Closes #609`.
   - Comment on #609 with the PR link, then remove `agent-in-progress`.

## Risks

- **Overlap with PR #628 (#625).** It edits the PNG paragraph of the same doc comment and the PNG tests. This change touches the HEIC paragraph, the fail-closed paragraph, the fixture helpers, the robustness samples and the end of the test file. The hunks are separate, so no textual conflict is expected.
- **Strictness.** Every `iloc` entry is checked, not only the metadata items. A HEIF whose image data lives in another file or uses construction method 2 is refused. Phone cameras do not write those.
- **XMP stored elsewhere.** XMP stored outside a `mime` item (for example in a top-level `uuid` box) is not handled. HEIF writers use `mime` items.
