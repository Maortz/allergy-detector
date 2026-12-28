# Golden-image tests

## Purpose

Host-side visual regression tests for app screens (issue #436, epic #425).
They render real screens with `flutter test`, with no emulator and no backend,
and compare each one pixel-for-pixel against a committed PNG baseline. They
are **not** device screenshots; on-device screenshots and the UX review report are [e2e-screenshots.md](e2e-screenshots.md) (#439).

## Decisions

| Topic | Decision | Why |
|---|---|---|
| Tooling | Plain `matchesGoldenFile` (platform goldens, exact pixel match). No `alchemist`. | Baselines and comparisons both run on Linux x64 with the same pinned Flutter 3.47.7. The bundled fonts (#429) render real Hebrew/Latin glyphs, so platform goldens are reproducible. Alchemist "CI goldens" replace text with blocks, which is useless for UX review, and it would add a dependency. |
| Location | `app/test/goldens/*_golden_test.dart`; PNGs in `app/test/goldens/images/` | One folder. The nearest `flutter_test_config.dart` applies only to goldens. |
| Naming | `<screen>__<state>__<theme>__<size>.png`, e.g. `product_details__avoid__dark__wide.png` | Issue naming `<screen>__<variant>__<theme>__<size>`. |
| Tag | `golden`, declared in `app/dart_test.yaml`. Every golden file starts with `@Tags(<String>['golden'])` + `library;` | `flutter test --tags golden` runs only goldens. |
| Default `flutter test` | Locally, plain `flutter test` **includes** goldens. CI's blocking `Test` step runs `flutter test --exclude-tags golden`. #440 adds goldens to CI as a non-blocking job. | Epic #425: "CI: Local first. CI wiring is a separate, initially non-blocking follow-up". |
| Direction | RTL only. No LTR variants. | The app implements RTL only. `pumpGolden` uses the production Hebrew locale (`AppLocale`), which makes `MaterialApp` install an RTL `Directionality`. |
| Pixel ratio | `devicePixelRatio = 1.0`; phone 390×844, wide 1024×768 logical px | Small PNGs (about 1.2 MB for the 28 pilots, 7.1 MB for all 202 after #437). Wide crosses `AppBreakpoints.twoColumn` (600). |
| Shadows | Real shadows (`debugDisableShadows = false` inside the `goldenTest` wrapper, restored in `finally`) | The flutter_test default draws elevation as solid black outlines, which looks like a bug in review. Linux-only baselines keep real shadows deterministic. |
| Animations / clock | `E2EAppServices(clock: ManualClock(DateTime.utc(2026, 1, 15, 9)))` | Uses the #430 seams: frozen Scan-tab laser, no camera, and a deterministic greeting and relative times. |
| Data | `GoldenFixtures` (test-side) for the pilot goldens; new goldens may use the #428 manifest (`app/test_fixtures/e2e_fixtures.dart`, personas + products) | Pilot baselines keep `GoldenFixtures` so their PNGs do not churn; the manifest is the shared source for E2E data. |
| Failures | `app/test/goldens/failures/` (written by `LocalFileComparator`), git-ignored | Easy to find. The path is printed in the failure message. |
| Matrix rule (#437) | Each screen's **primary** state renders the full `GoldenVariant.matrix` (light/dark × phone/wide). Every **secondary** state (loading, empty, error, validation, admin/denied, sub-states) renders `GoldenVariant.phoneThemes` (light phone + dark phone). Dialogs and drawers count as their own screens, so their open state is primary. | About 174 new PNGs instead of about 350. Wide and dark layout regressions show up in the primary state; secondary states differ in content, not layout. |
| Tab-root hosts (#437) | Scan, Favorites, the Home states and both drawers use the real `MainContainer` via `support/golden_hosts.dart` (`goldenMainContainer`, `openMainTab`, `openMainDrawer`). Community Hub is pumped directly in a `Scaffold`. | The real shell catches app-bar, drawer and bottom-nav regressions. Community Hub's queue and stats need Supabase inside `MainContainer`, so it is injected directly. |
| Loading states (#437) | `GoldenCase(settle: false)` or an `arrange` that ends in `pumpGoldenFrame`: one `pump`, image precache, then `pump(goldenFrameStep)` (300 ms). Never `pumpAndSettle` on a shimmer (`SkeletonBox`) or an indeterminate spinner. | These animations never settle, so `pumpAndSettle` would time out. A fixed frame is deterministic (5-run check below). |
| Host-only limits (#437) | No camera: add-product step 1 and the Scan tab show the camera-unavailable placeholder. Not covered: the step-2 filled thumbnail (`Image.file` needs a real file) and the scan-history / favorites loading states (SharedPreferences resolves synchronously in tests). Text in Material-default styles (not `AppTypography`, e.g. some app-bar titles, form error text) falls back to the unbundled platform default family, so spaces render as wide gaps and some punctuation ("?", `"`) as boxes. | A real camera, real files and Roboto exist only on device. The font artefact marks text that does not use the `AppTypography` tokens; the affected screens have divergence issues (the shared confirmation dialogs were fixed in #482). |

## Layout and naming

```
app/
  dart_test.yaml                      # declares the `golden` tag
  test/goldens/
    flutter_test_config.dart          # bundled fonts (#429) + FontManifest fonts (MaterialIcons)
    support/golden_harness.dart       # GoldenTheme/GoldenSize/GoldenVariant, goldenTest, pumpGolden, expectGolden, GoldenCase/goldenCases
    support/golden_fixtures.dart      # GoldenFixtures: catalog, profiles, products, review queue, brands, reviews, contributions
    support/golden_fakes.dart         # offline ProductService/BrandService, failing photo upload, neverCompletes (loading)
    support/golden_hosts.dart         # real MainContainer host, tab/drawer openers, shared setUp (prefs + PackageInfo)
    *_golden_test.dart                # one file per screen
    images/<screen>__<state>__<theme>__<size>.png
    failures/                         # diff output, git-ignored
```

Inventory (222):

Pilots (#436, 28; #640 added 4):

- **Home dashboard** (`home_dashboard_golden_test.dart`, 4): `home__populated__{light,dark}__{phone,wide}`.
- **Product details** (`product_details_golden_test.dart`, 16): `product_details__{safe,caution,avoid,unchecked}__{light,dark}__{phone,wide}` (unchecked added by #640). The file also has 4 non-golden `fixture … resolves to …` checks, which make sure each fixture product really produces its verdict.
- **Onboarding** (`onboarding_golden_test.dart`, 8): `onboarding__{none_selected,two_selected}__{light,dark}__{phone,wide}`.
- **Community review** (`community_review_golden_test.dart`, 4): `community_review__queue__{light,dark}__{phone,wide}`.

Rollout (#437, 176). Primary states have 4 variants, secondary states 2 (matrix rule):

- **Search & scan** (`search_scan_golden_test.dart`, 8): `search_scan__{populated,recent_empty,camera_denied}`.
- **Active search** (`active_search_golden_test.dart`, 10): `active_search__{populated,loading,no_results,error}`.
- **Home states** (`home_states_golden_test.dart`, 4): `home__{empty_feed,loading}`.
- **Add product wizard** (`add_product_golden_test.dart`, 34): `add_product__{step1,step1_validation,step2,step2_upload_error,step3,step3_catalog_error,step4,summary,summary_empty,summary_submitting,summary_submit_error,summary_photo_error}` (#687: the submit states moved to the summary).
- **Add product success** (`add_product_success_golden_test.dart`, 4): `add_product_success__default`.
- **Community hub** (`community_hub_golden_test.dart`, 10): `community_hub__{populated,loading,error,queue_empty}`.
- **Community review empty** (`community_review_golden_test.dart`, +2): `community_review__empty`.
- **Review next** (`review_next_golden_test.dart`, 6): `review_next__{populated,loading}`.
- **Review all clear** (`review_all_clear_golden_test.dart`, 4): `review_all_clear__default`.
- **Settings** (`settings_golden_test.dart`, 10): `settings__{populated,admin,loading,signed_in}` (#647: account card, `signed_in` added).
- **Sign in** (`sign_in_golden_test.dart`, 12): `sign_in__{email,code,wrong_code,reason}` (#647, no Stitch art).
- **Contact** (`contact_golden_test.dart`, 8): `contact__{form,validation_error,mail_unavailable}`.
- **Report issue** (`report_issue_golden_test.dart`, 6): `report_issue__{default,submit_error}`.
- **Report success** (`report_success_golden_test.dart`, 4): `report_success__default`.
- **Onboarding step 2** (`onboarding_step2_golden_test.dart`, 4): `onboarding_step2__default`.
- **Allergen management** (`allergen_management_golden_test.dart`, 6): `allergen_management__{populated,catalog_error}`.
- **Navigation drawers** (`nav_drawers_golden_test.dart`, 8): `drawer_user__open`, `drawer_admin__open`.
- **Manage trusted brands** (`admin_brands_golden_test.dart`, 12): `admin_brands__{populated,empty,loading,load_error,denied}`.
- **Dialogs D-1..D-3** (`dialogs_golden_test.dart`, 12): `dialog_wizard_exit__open`, `dialog_logout__open`, `dialog_brand_delete__open`.
- **Favorites** (`favorites_golden_test.dart`, 6): `favorites__{list,empty}`.
- **Scan history** (`scan_history_golden_test.dart`, 6): `scan_history__{populated,empty}`.
- **My reviews** (`my_reviews_golden_test.dart`, 10): `my_reviews__{populated,loading,empty,error}`.
- **Contribution history** (`contribution_history_golden_test.dart`, 10): `contribution_history__{populated,loading,empty,error}`.

`flutter test --tags golden` therefore reports 232 tests (228 goldens + 4 fixture checks).

## Running

All commands run from `app/`:

```bash
flutter test --tags golden            # goldens only
flutter test                          # everything, goldens included
flutter test --exclude-tags golden    # what CI's blocking Test step runs
```

## Writing a new golden

- Prefer `goldenCases('<screen>', <GoldenCase>[...])` from `support/golden_harness.dart`: one `GoldenCase` per state, with `variants` following the matrix rule (primary = `GoldenVariant.matrix`, secondary = `GoldenVariant.phoneThemes`). `prepare` seeds data before pumping, `arrange` drives the UI after pumping, and `settle: false` renders loading states on a fixed frame. The lower-level `goldenTest` + `pumpGolden` + `expectGolden` still work.
- Start the file with `@Tags(<String>['golden'])` and `library;`, then a doc comment naming the spec file(s) and the Stitch Screen ID(s) the golden represents.
- Baselines capture **current** behaviour. Mark each visible spec divergence with `// divergence: #NNN <summary>` directly above the affected `GoldenCase`, and file it as a `bug` issue first (search for an existing open one).
- After `enterText`, call `FocusManager.instance.primaryFocus?.unfocus()` before settling, so no blinking cursor is captured.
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
via `--exclude-tags golden`. They run in the non-blocking `goldens` job of
`.github/workflows/e2e.yml` (#440): nightly, on demand, and on PRs with the
`run-e2e` label, on `ubuntu-latest` with the same pinned Flutter. Every run
uploads `build/e2e/`, including the diff images (`goldens/failures/`) of a
failing golden. See [e2e-ci.md](e2e-ci.md).

## Stability

Verified with 5 consecutive `flutter test --tags golden` runs plus one
shuffled-order run, all with zero diffs (PR for #436).

Verified for #437 with 5 consecutive runs (2026-12-11, Linux x64, Flutter
3.47.7). All 205 tests passed every time, with zero diffs and no
`failures/` output.

## Runtime

Measured with `/usr/bin/time -p flutter test --tags golden` on the dev box over
5 runs (#437):

| Run | Wall (s) | CPU user (s) |
|---|---|---|
| 1 | 23.1 | 107.6 |
| 2 | 23.6 | 107.9 |
| 3 | 40.8 | 108.1 |
| 4 | 23.5 | 108.0 |
| 5 | 23.5 | 107.3 |

The median wall time is **23.5 s**. Of that, about 8 s is test execution
(the reporter clock); the rest is compiling and starting the test isolates.
Run 3's wall time was host contention: its CPU time matches the other runs.
That is well under the 180 s budget, so no sharding is needed. If the suite
outgrows that budget, split it with `--total-shards N --shard-index i`.

## Troubleshooting

- **Boxes instead of glyphs or icons:** a font is not loaded. Check `test/goldens/flutter_test_config.dart`.
- **`pumpAndSettle timed out`:** a perpetual animation (e.g. a shimmer left running) that the E2E seams do not freeze. The failure is loud, never a hang.
- **Many tiny diffs everywhere:** wrong Flutter version or OS. Regenerate only on Linux with 3.47.7.
