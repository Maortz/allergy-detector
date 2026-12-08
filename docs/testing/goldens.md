# Golden-image tests

## Purpose

Host-side visual regression tests for app screens (issue #436, epic #425).
They render real screens with `flutter test`, with no emulator and no backend,
and compare each one pixel-for-pixel against a committed PNG baseline. They
are **not** device screenshots; on-device screenshot capture is #439.

## Decisions

| Topic | Decision | Why |
|---|---|---|
| Tooling | Plain `matchesGoldenFile` (platform goldens, exact pixel match). No `alchemist`. | Baselines and comparisons both run on Linux x64 with the same pinned Flutter 3.47.7. The bundled fonts (#429) render real Hebrew/Latin glyphs, so platform goldens are reproducible. Alchemist "CI goldens" replace text with blocks, which is useless for UX review, and it would add a dependency. |
| Location | `app/test/goldens/*_golden_test.dart`; PNGs in `app/test/goldens/images/` | One folder. The nearest `flutter_test_config.dart` applies only to goldens. |
| Naming | `<screen>__<state>__<theme>__<size>[__ltr].png`, e.g. `product_details__avoid__dark__wide.png` | Issue naming `<screen>__<variant>__<theme>__<size>`. LTR is a suffix. |
| Tag | `golden`, declared in `app/dart_test.yaml`. Every golden file starts with `@Tags(<String>['golden'])` + `library;` | `flutter test --tags golden` runs only goldens. |
| Default `flutter test` | Locally, plain `flutter test` **includes** goldens. CI's blocking `Test` step runs `flutter test --exclude-tags golden`. #440 adds goldens to CI as a non-blocking job. | Epic #425: "CI: Local first. CI wiring is a separate, initially non-blocking follow-up". |
| Pixel ratio | `devicePixelRatio = 1.0`; phone 390×844, wide 1024×768 logical px | Small PNGs (about 1.2 MB for all 28). Wide crosses `AppBreakpoints.twoColumn` (600). |
| Shadows | Real shadows (`debugDisableShadows = false` inside the `goldenTest` wrapper, restored in `finally`) | The flutter_test default draws elevation as solid black outlines, which looks like a bug in review. Linux-only baselines keep real shadows deterministic. |
| Animations / clock | `E2EAppServices(clock: ManualClock(DateTime.utc(2026, 1, 15, 9)))` | Uses the #430 seams: frozen Scan-tab laser, no camera, and a deterministic greeting and relative times. |
| Data | `GoldenFixtures` (test-side), with no network images | The fixture manifest (#428) is not landed yet. `GoldenFixtures` is the host-side stand-in, with a long Hebrew name, bidi names and many allergens. |
| Failures | `app/test/goldens/failures/` (written by `LocalFileComparator`), git-ignored | Easy to find. The path is printed in the failure message. |

## Layout and naming

```
app/
  dart_test.yaml                      # declares the `golden` tag
  test/goldens/
    flutter_test_config.dart          # bundled fonts (#429) + FontManifest fonts (MaterialIcons)
    support/golden_harness.dart       # GoldenTheme/GoldenSize/GoldenVariant, goldenTest, pumpGolden, expectGolden
    support/golden_fixtures.dart      # GoldenFixtures: catalog, profiles, products, review queue
    *_golden_test.dart                # one file per screen
    images/<screen>__<state>__<theme>__<size>[__ltr].png
    failures/                         # diff output, git-ignored
```

Pilot goldens (28):

- **Home dashboard** (`home_dashboard_golden_test.dart`, 4): `home__populated__{light,dark}__{phone,wide}`. There is no LTR smoke variant yet. `MainContainer` and `HomeScreen` force RTL with their own `Directionality`, so an LTR render was byte-identical to the RTL one and tested nothing. #458 tracks the fix.
- **Product details** (`product_details_golden_test.dart`, 12): `product_details__{safe,caution,avoid}__{light,dark}__{phone,wide}`. The file also has 3 non-golden `fixture … resolves to …` checks, which make sure each fixture product really produces its verdict.
- **Onboarding** (`onboarding_golden_test.dart`, 8): `onboarding__{none_selected,two_selected}__{light,dark}__{phone,wide}`.
- **Community review** (`community_review_golden_test.dart`, 4): `community_review__queue__{light,dark}__{phone,wide}`.

`flutter test --tags golden` therefore reports 31 tests (28 goldens + 3 fixture checks).

## Running

All commands run from `app/`:

```bash
flutter test --tags golden            # goldens only
flutter test                          # everything, goldens included
flutter test --exclude-tags golden    # what CI's blocking Test step runs
```

## Writing a new golden

- Use `goldenTest` + `pumpGolden` + `expectGolden` from `support/golden_harness.dart`, and iterate over `GoldenVariant.matrix`.
- Start the file with `@Tags(<String>['golden'])` and `library;`.
- Take data from `GoldenFixtures` only. No `imageUrl` (network images render nondeterministically in tests) and no emoji (no emoji font is bundled).
- Never bypass `pumpGolden`. It installs `E2EAppServices`, which freezes the `SearchScanScreen` laser; that is the only reason `pumpAndSettle` cannot hang in goldens.

## Updating goldens

```bash
flutter test --update-goldens test/goldens/<file>_golden_test.dart
flutter test --tags golden --update-goldens        # all goldens
```

- **Who may update:** anyone (human or pipeline agent), only when the visual change is intended and in the PR's scope.
- Only on Linux (the dev box or the `docker/` container) with Flutter **3.47.7**. Check with `flutter --version` first.
- Never update goldens to make an unexplained diff go away. Find out why it changed.
- **PRs that update existing goldens must show before/after images in the PR description.** Use the `*_masterImage.png` (before) and `*_testImage.png` (after) from `failures/` produced by the failing run before updating, or link GitHub's image diff for each changed PNG.

## Failures

A failing golden writes diff images to `app/test/goldens/failures/`:
`<name>_masterImage.png` (baseline), `<name>_testImage.png` (current render),
`<name>_isolatedDiff.png` and `<name>_maskedDiff.png`. The directory is
git-ignored. Delete it after inspecting.

## CI

Goldens are excluded from the blocking `Test` step in `.github/workflows/ci.yml`
via `--exclude-tags golden`. #440 adds a non-blocking goldens job on
`ubuntu-latest` with the same pinned Flutter.

## Stability

Verified with 5 consecutive `flutter test --tags golden` runs plus one
shuffled-order run, all with zero diffs (PR for #436).

## Troubleshooting

- **Boxes instead of glyphs or icons:** a font is not loaded. Check `test/goldens/flutter_test_config.dart`.
- **`pumpAndSettle timed out`:** a perpetual animation (e.g. a shimmer left running) that the E2E seams do not freeze. The failure is loud, never a hang.
- **Many tiny diffs everywhere:** wrong Flutter version or OS. Regenerate only on Linux with 3.47.7.
- **An `__ltr` golden is identical to its RTL twin:** the screen forces RTL with its own `Directionality`, so the ambient LTR never reaches the layout. Every screen does this today, which is why no pilot golden uses LTR (#458).
