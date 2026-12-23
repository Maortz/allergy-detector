# Issue #600: one max content width on wide (web) windows

**Goal:** stop every screen from stretching edge to edge on wide web windows,
with one shared cap applied once, leaving mobile widths untouched.

**Branch:** `agent/issue-600-web-max-content-width` (off `origin/master`).

## Decision

- Token: `AppBreakpoints.maxContentWidth = 840` (Material 3 "expanded"
  boundary). Keeps the 600 dp two-column Community layouts working and keeps
  cards, search bar and bottom nav at mobile proportions.
- Where: `MaterialApp.builder` in `app/lib/main.dart`, through a new
  `MaxContentWidth` widget (`app/lib/widgets/max_content_width.dart`). This
  sits around the root navigator, so every route, dialog, sheet and drawer is
  capped (the shell body alone would miss pushed screens).
- The widget's tree has the same shape at every width (no `if (wide)` branch),
  so a browser resize across 840 dp keeps the navigator state.
- The descendant `MediaQuery` reports the column width.
- Gutters: `colorScheme.surfaceContainer` (theme token, light and dark).
- Web-only (review round 1, following the issue text): `MyApp` installs
  `MaxContentWidth.appBuilderFor(isWeb: kIsWeb)`, so native wide windows
  (tablets, foldables, iPad) stay full width. The widget itself takes an
  `enabled` flag and `MyApp` takes `isWeb` (default `kIsWeb`), so both
  branches are testable in `flutter test`. Capping native tablets would be a
  separate decision.

## Tasks

1. Test first: `app/test/widgets/max_content_width_test.dart`.
   - `MyApp` at 1280, 1920, 2560 dp: root navigator is 840 dp wide, centred,
     full height; `MediaQuery.sizeOf` below it reports 840 dp.
   - `MyApp` at 412 dp and at exactly 840 dp: full window.
   - `MyApp(isWeb: false)` at 1280, 1920, 2560 dp: full window (not capped).
   - `MainContainer` behind `MaxContentWidth.appBuilderFor(isWeb: true)` at
     1280/1920/2560 dp
     and 1.3x/2.0x text: each of the four tabs is 840 dp wide, centred, and
     throws no overflow.
   - A pushed screen (Settings & Profile via the avatar) is 840 dp wide.
   - Resizing 412 -> 1920 dp keeps the pushed route.
   - Size the test view (`tester.view.physicalSize`, DPR 1), not only the
     render surface, so `MediaQuery` and constraints agree as in a browser.
   - Never `pumpAndSettle` (the Scan tab's laser repeats forever).
2. Add the token to `app/lib/theme/app_breakpoints.dart`.
3. Add `MaxContentWidth` + `MaxContentWidth.appBuilderFor({required isWeb})`.
4. Wire `builder: MaxContentWidth.appBuilderFor(isWeb: widget.isWeb)` into
   `MyApp`.
5. Record the rule as a `content-width` entry in
   `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md`.
   No per-screen `index.md` row changes (no screen's spec status moves).

## Verify (one command at a time, from `<repo>/app`)

- `flutter pub get`
- `flutter analyze --no-fatal-infos` (0 issues)
- `flutter test --exclude-tags golden` (all green)
- `flutter test --dart-define=E2E=true test/e2e_mode test/unit/e2e test/widgets/e2e_keys_test.dart test/widgets/screens/search_scan_screen_e2e_mode_test.dart`
- `flutter test --tags golden` (must pass untouched: all goldens are mobile width)
- `flutter build web --no-tree-shake-icons`

## Ship

- Drift check: `git -C <repo> fetch origin`, then
  `git -C <repo> log origin/master..HEAD --oneline` (only this branch's commits).
- Commit, push, `gh pr create --base master`; body starts `Closes #600`.
- Comment on #600 with the PR link; remove `agent-in-progress`.

## Risks

- No open PR touches these files (checked #604, #396).
- Web E2E runs at the browser's window size; on windows wider than 840 dp the
  app is now centred. Suites find widgets by key/text, and CMR-06's 1024 dp
  check still yields an 840 dp column (two columns). Not run here: the shared
  local Supabase stack must not be reset.
