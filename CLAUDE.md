# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

All Flutter commands run from the `app/` directory. The primary dev host is Ubuntu (bash).

```bash
cd app
flutter pub get          # install dependencies
flutter analyze          # lint (Dart analyzer covers type checking too)
flutter test             # run all tests
flutter test test/allergen_card_test.dart  # run single test file
flutter test --tags golden                    # golden-image tests only (Linux + Flutter 3.47.7)
flutter test --update-goldens test/goldens/   # regenerate goldens (see docs/testing/goldens.md)
flutter run -d chrome    # web
flutter run -d android   # Android
```

Pass Supabase credentials via `--dart-define` (they are read with `String.fromEnvironment`):
```bash
flutter run --dart-define=SUPABASE_URL=<url> --dart-define=SUPABASE_KEY=<anon_key> -d chrome
```

Database: apply `supabase/schema.sql` then `supabase/seed.sql` in the Supabase SQL Editor, or run `supabase start` locally via the Supabase CLI from the `supabase/` directory.

A `Justfile` at the repo root wraps the commands above (`just pub-get`/`analyze`/`test`/`build`) plus helpers for running against a local Supabase stack on the Android emulator or a real device over adb (`just run-emulator`, `just run-device`) — see `just --list`.

Local E2E backend (issue #427): `just e2e-up` starts and resets the local Supabase stack, writes the git-ignored `app/e2e.env.json` (use it with `flutter run --dart-define-from-file=e2e.env.json`), and runs the schema parity check. `db reset` wipes the stack's data, so point `SUPABASE_WORKDIR` at a scratch copy when a shared stack is running. See `docs/testing/local-supabase-e2e.md` for emulator `adb reverse`, ports and teardown.

One-command E2E runner (issue #431): `scripts/e2e/run.sh <web|android|all|goldens> [--keep] [suite ...]`, or `just e2e-web` / `just e2e-android` / `just e2e` / `just goldens`. Run it from the **repo root**, not `app/` (it `cd`s into `app/` itself for `flutter drive` / `flutter test`). It brings up, resets and seeds the local stack (a shared stack's data is wiped, so use `SUPABASE_WORKDIR` for a scratch copy), runs the `integration_test` suites with `--dart-define-from-file` + `E2E=true`, writes artifacts to the git-ignored `build/e2e/<timestamp>/<platform>/`, and stops only what it started (`--keep` leaves Supabase and the emulator up). Inside the `docker/` container, `web` runs against the host's already-seeded backend (`--external-backend`, see the Docker section, #489), `android`/`all` fail fast (no emulator), and `goldens` works. See `docs/testing/e2e-runner.md`.

## Docker (dangerous mode)

All commands run from `docker/`. The container is the intended environment for Claude running with `--dangerously-skip-permissions`.

**Setup (once):**
```bash
cd docker
cp .env.example .env     # then fill in GH_TOKEN at minimum
docker compose build
```

Refresh `GH_TOKEN` from your host `gh` login:
```bash
printf "GH_TOKEN=%s" "$(gh auth token)" > docker/.env
```

**Run Claude in dangerous mode:**
```bash
docker compose run --rm claude claude --dangerously-skip-permissions
```
First run triggers browser OAuth unless `ANTHROPIC_API_KEY` is set. Login persists in the `claude-config` volume.

**Just get a shell:**
```bash
docker compose run --rm claude
```

**Persistent daemon (with optional autonomous pipeline cron):**
```bash
docker compose up -d              # no cron
ENABLE_CRON=1 docker compose up -d      # with cron
```

**Pipeline control (from `docker/`):**
```bash
make pipeline-pause    # touch /tmp/cron-paused
make pipeline-resume   # rm /tmp/cron-paused
make pipeline-status   # PAUSED or RUNNING
make pipeline-log      # tail /tmp/agent-pipeline.log
```

The pipeline auto-merges at most one `agent/` PR per cycle after it has stayed READY for a 60-minute quiet window (see `.claude/skills/merge-verdict/SKILL.md`, Phase D). `touch /tmp/automerge-off` stops merging only; the pause file stops everything.

The implementer picks CI work first (maintainer, 2026-12-22), as three tiers above all other issues (`.claude/skills/claim-issue/SKILL.md`, C2): (1) automation that files failed E2E tests (`[ci]` title + `nightly-e2e-failure` label), (2) failing E2E tests (`[e2e]` title + `nightly-e2e-failure` label), (3) other CI bug fixes (`[ci]` title without that label); lowest number first within a tier. Then come issues labelled `release:blocker` (maintainer, 2026-12-25), then everything else. An `[e2e]` title without the `nightly-e2e-failure` label is not a CI tier. Master CI is judged per job: it is red only when a job concluded `failure` (a run whose only non-success jobs are `cancelled` or `timed_out` is a runner flake, reported to the maintainer, never filed). The pipeline files one `[ci] master CI red: <job>` issue per failing job, deduplicated by a `<!-- master-ci-red:<run id>:<marker name> -->` marker (job name with newlines and `--` replaced by `_`) that counts only as the first line of an issue body (if every recent run is a flake, master is unknown: nothing filed, stage 1 not forced, one report to the maintainer), and forces stage 1 only when a claimable CI issue exists (`.claude/skills/agent-pipeline/SKILL.md`, "CI first"). Agent-filed CI, E2E and infra failures are `agent-ready` unless they need a product, security or schema decision.

**Remote SSH access:** container exposes port 2222. Set `SSH_PUBKEY` in `.env` — entrypoint seeds it into `~/.ssh/authorized_keys`. Connect with: `ssh -p 2222 dev@localhost`.

**Web E2E inside the container (two steps, #489):** the container has no Docker socket, so the Supabase backend runs on the host.
1. On the host, from the repo root: `just e2e-up`, then `just e2e-seed`. This writes the bind-mounted `app/e2e.env.json`.
2. In the container: `just e2e-web` (or `scripts/e2e/run.sh web`). It skips backend up/reset/seed, forwards `127.0.0.1:54321` to the host's stack (`host.docker.internal`, via `socat`), and fails with a clear message when the host stack is not up. `e2e-android` / `e2e` still refuse with "emulator not available in container".

This needs an image rebuilt after #489 (`docker compose build`) and a recreated container (`docker compose up -d --force-recreate`) for `extra_hosts`. On the host, `scripts/e2e/run.sh web --external-backend` runs the same way against an already-seeded stack. Details: `docs/testing/e2e-runner.md`.

**Key facts:**
- Repo bind-mounted at `/workspace` — edits visible on host immediately.
- Runs as non-root `dev` (UID 1001) — required for `--dangerously-skip-permissions`.
- `pub-cache` / `gradle-cache` volumes survive rebuilds.
- No Android emulator; the image builds APKs, runs tests/analyze/goldens, and runs web E2E against the host's backend (above).
- `ALLERGY_DEV_CONTAINER=1` (set in `docker-compose.yml`) marks the container; the E2E runner runs `web` there against the host's backend and refuses `android`/`all` (no emulator).
- Web dev server inside container: `flutter run -d web-server --web-port 8080 --web-hostname 0.0.0.0` (add `ports: ["8080:8080"]` to compose service to reach from host).
- Entrypoint deep-merges `claude-settings.seed.json` into `~/.claude/settings.json` on each start (seed wins for keys it defines).

## Architecture

The app is a **Hebrew/RTL-first Flutter app** (Android, iOS, Web) backed by Supabase. Every install starts with an anonymous Supabase session, and a guest can sign in with a 6-digit email code that upgrades the same user in place (`AuthService` implements `AccountAuth`; `SignInScreen`, `requireSignIn`; spec `sign-in.md`, #647). Allergen profiles stay local in SharedPreferences either way.

**Startup flow** (`main.dart → AppShell`):
1. Supabase is initialized from `--dart-define` env vars.
2. `AppShell` loads `UserProfile` from SharedPreferences and fetches the allergen catalog from Supabase.
3. If `has_completed_onboarding` is false → shows `OnboardingScreen`; otherwise → shows `MainContainer`.
4. Profile updates bubble up via `ValueChanged<UserProfile>` callbacks from any screen back to `AppShell`, which persists them to SharedPreferences.

**Navigation** (`MainContainer`): `IndexedStack` with a `NavigationBar` — four tabs: Home, Search/Scan, Community, Settings. The FAB on Home navigates to Search/Scan.

**Search/Scan flow**:
- `SearchScanScreen` hosts a search input and barcode scanner (via `ScannerService` wrapping `mobile_scanner`, platform-aware/web-safe).
- Typing opens `ActiveSearchScreen` as an overlay.
- `ProductService.searchProducts()` queries Supabase `products` joined with `brands`, then does a second query on `product_allergens` for the returned product IDs.
- Results are cached in `SearchCache` (30-min TTL, SharedPreferences-backed).

**Allergen status computation** (`ProductCard.status`):
- Compares `product.containsAllergens` / `product.mayContainAllergens` against `userProfile.selectedAllergenIds`.
- Any `contains` match → **Avoid** (red); any `may_contain` match → **Caution** (orange); otherwise → **Safe** (green).

**State management**: hybrid — `StatefulWidget` for UI state, SharedPreferences for persistence, `ValueChanged` callbacks to propagate profile changes up to `AppShell`. No Provider/Bloc usage for the main profile flow (Provider is a listed dep but not the primary pattern).

**Services** (`app/lib/services/`) receive a `SupabaseClient` in their constructor — they are not singletons and are instantiated inline in screens.

## Stitch MCP

The Stitch MCP server is connected and provides UI design tools. The active project is **"Duplicate of SafeScan Allergy Guard"** (project ID `16588854804615693446`). The design system is **"Clinical Clarity RTL"** — Medical Blue primary (`#00478D`), Public Sans headings, Inter body, 4px spacing grid, RTL-first.

Key tools:
- `mcp__stitch__list_screens` — list all screens in a project
- `mcp__stitch__get_screen` — fetch a screen's design (use for reference before implementing UI)
- `mcp__stitch__generate_screen_from_text` — generate a new screen from a text prompt
- `mcp__stitch__edit_screens` — edit existing screens with a text prompt

Always pass `projectId: "16588854804615693446"` unless working in the older duplicate (`7851463773306565726`).

## Key conventions

- All UI text is hard-coded Hebrew. RTL is enforced via `Directionality(textDirection: TextDirection.rtl)` wrapping the app and key sub-trees.
- Use `AppColors`, `AppTypography`, and `AppSpacing` from `app/lib/theme/` — no hardcoded colors or font sizes.
- Windows platform support was intentionally removed; the `app/windows/` scaffold was deleted in `3798f01`. The app targets Android/iOS/web only.
- Tests use `mockito` — run `dart run build_runner build` if mocks need regenerating after model changes.
- Admin/data tools live in `scripts/` (Dart CLI): `admin-sync.dart`, `import-openfoodfacts.dart` and `seed-e2e.dart` (deterministic local E2E fixtures; see `scripts/README.md`).

## Operational notes (learned the hard way)

- **Never `pumpAndSettle` in `search_scan_screen_test.dart`.** `SearchScanScreen` creates `_laserController = AnimationController(...)..repeat(reverse: true)` in `initState` (`app/lib/screens/search_scan_screen.dart`). `pumpAndSettle` waits for all animations to finish and will time out. Section headers render on the first frame, so `await tester.pumpWidget(...)` alone is sufficient — every passing test in that file follows this pattern.
- **`flutter`/`dart`/`gradlew` run from `app/`, not the repo root.** When a tool call's working directory is already `app/`, prefixing `cd app` makes it fail with `app/app does not exist`. Check CWD first, or use absolute paths. Database/schema work runs from `supabase/`; admin scripts run from `scripts/`.
- **Golden tests (`app/test/goldens/`, tag `golden`) have their own `flutter_test_config.dart` and must go through `pumpGolden`** — it installs `E2EAppServices` (frozen Scan laser, fixed clock), which is the only reason `pumpAndSettle` is safe there. Regenerate baselines only on Linux with Flutter 3.47.7; CI's blocking Test step runs `--exclude-tags golden`. Full procedure: `docs/testing/goldens.md`.
