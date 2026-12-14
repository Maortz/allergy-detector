# Dev workflow for allergy-detector: Flutter build/run against a local
# Supabase stack, on the Android emulator or a real device over adb.
#
# Requires `just` itself (apt: `sudo apt install just`), Docker (user in the
# `docker` group — see note at the bottom), the Supabase CLI, and the Android
# SDK platform-tools (adb) + an `flutter emulators` entry named "pixel".
#
# Run `just` or `just --list` to see all recipes.

app_dir := "app"
supabase_dir := "supabase"
api_port := "54321"
emulator_name := "pixel"

default:
    @just --list

# --- Flutter ---

# Install Flutter package dependencies.
pub-get:
    cd {{app_dir}} && flutter pub get

# Static analysis (type checking included).
analyze:
    cd {{app_dir}} && flutter analyze

# Full test suite.
test:
    cd {{app_dir}} && flutter test

# Full build verification: pub get + analyze + test + debug APK.
build: pub-get analyze test
    cd {{app_dir}} && flutter build apk --debug

# --- Android emulator / device ---

# Launch the "pixel" AVD if no emulator is already running, and wait for boot.
emulator-up:
    #!/usr/bin/env bash
    set -euo pipefail
    if adb devices | grep -q '^emulator-'; then
        echo "Emulator already running."
        exit 0
    fi
    flutter emulators --launch {{emulator_name}} &
    launch_pid=$!
    if ! wait "$launch_pid"; then
        echo "Failed to launch emulator '{{emulator_name}}' (check the AVD name with 'flutter emulators')." >&2
        exit 1
    fi
    echo "Waiting for emulator to boot..."
    if ! timeout 120 adb wait-for-device; then
        echo "Timed out waiting for the emulator device to appear." >&2
        exit 1
    fi
    # Bounded: a hung/offline AVD can show up in `adb devices` but never finish
    # booting, so give up after ~180s instead of looping forever.
    deadline=$((SECONDS + 180))
    until [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do
        if [ "$SECONDS" -ge "$deadline" ]; then
            echo "Timed out after 180s waiting for the emulator to finish booting (sys.boot_completed != 1)." >&2
            exit 1
        fi
        sleep 2
    done
    echo "Emulator booted."

# Makes http://127.0.0.1:<port> on the device reach the host's local Supabase.
# No device given: the first real (non-emulator) device, as run-device uses.
# Pass an emulator serial (e.g. emulator-5554) to use it on the emulator too;
# the local E2E flow does this (docs/testing/local-supabase-e2e.md).
# run-emulator doesn't need it: it uses 10.0.2.2 instead.
# port defaults to api_port; pass another one for an isolated stack.
# Re-run after every reconnect or emulator restart — adb reverse doesn't
# persist across them.
# Forward Supabase's API port to an adb device or emulator.
adb-reverse $device="" $port=api_port:
    #!/usr/bin/env bash
    set -euo pipefail
    # device/port arrive as env vars ($-params), never spliced into the script text.
    if ! [[ "$port" =~ ^[0-9]+$ ]]; then
        echo "adb-reverse: port must be a number, got '$port'" >&2
        exit 1
    fi
    target="$device"
    if [ -z "$target" ]; then
        target=$(just _target-device)
    fi
    adb -s "$target" reverse "tcp:$port" "tcp:$port"
    echo "Reversed tcp:$port on $target"

# --- shared helpers (not listed in `just --list`) ---

# First authorized, non-emulator adb device, or exit 1 with a message.
_target-device:
    #!/usr/bin/env bash
    set -euo pipefail
    target=$(adb devices | awk 'NR>1 && $2=="device" && $1 !~ /^emulator-/ {print $1; exit}')
    if [ -z "$target" ]; then
        echo "No real (non-emulator) adb device found." >&2
        exit 1
    fi
    echo "$target"

# Local Supabase anon key, or exit 1 with a message.
_anon-key:
    #!/usr/bin/env bash
    set -euo pipefail
    anon_key=$(cd {{supabase_dir}} && supabase status -o env 2>/dev/null | grep '^ANON_KEY=' | cut -d'"' -f2)
    if [ -z "$anon_key" ]; then
        echo "Could not extract ANON_KEY from 'supabase status -o env'" >&2
        exit 1
    fi
    echo "$anon_key"

# --- Supabase local stack ---

# Start local Supabase (Postgres, PostgREST, Studio, ...) via Docker.
supabase-up:
    cd {{supabase_dir}} && supabase start

# Stop local Supabase containers.
supabase-down:
    cd {{supabase_dir}} && supabase stop

# Show local Supabase status (URLs, keys).
supabase-status:
    cd {{supabase_dir}} && supabase status

# --- Run the app against local Supabase ---

# 10.0.2.2 is the AVD's alias for the host machine's loopback — the emulator
# can't reach the host via 127.0.0.1/localhost.
# Run on the emulator against local Supabase.
run-emulator: supabase-up emulator-up
    #!/usr/bin/env bash
    set -euo pipefail
    target=$(adb devices | awk '/^emulator-/{print $1; exit}')
    anon_key=$(just _anon-key)
    cd {{app_dir}}
    flutter run \
        --dart-define=SUPABASE_URL=http://10.0.2.2:{{api_port}} \
        --dart-define=SUPABASE_KEY="$anon_key" \
        -d "$target"

# Already-connected/authorized USB or wifi-adb device; sets up adb reverse
# automatically. Pass device= to target a specific one if more than one
# is connected.
# Run on a real device against local Supabase.
run-device $device="": supabase-up
    #!/usr/bin/env bash
    set -euo pipefail
    target="$device"
    if [ -z "$target" ]; then
        target=$(just _target-device)
    fi
    just adb-reverse "$target"
    anon_key=$(just _anon-key)
    cd {{app_dir}}
    flutter run \
        --dart-define=SUPABASE_URL=http://127.0.0.1:{{api_port}} \
        --dart-define=SUPABASE_KEY="$anon_key" \
        -d "$target"

# --- Local E2E backend (issue #427, docs/testing/local-supabase-e2e.md) ---

# Start + reset local Supabase, write app/e2e.env.json, check schema parity.
e2e-up:
    scripts/e2e/supabase-up.sh
    scripts/e2e/check-schema-parity.sh

# Fail if supabase/schema.sql declares an object the local DB lacks.
e2e-parity:
    scripts/e2e/check-schema-parity.sh

# Android: first `just adb-reverse <serial>` so the file's 127.0.0.1 URL works.
# Run the app against the local stack (after e2e-up).
e2e-run $device="chrome":
    cd {{app_dir}} && flutter run --dart-define-from-file=e2e.env.json -d "$device"

# Seed deterministic E2E fixtures into the local stack (after e2e-up).
e2e-seed:
    dart scripts/seed-e2e.dart

# Grant profiles.is_admin to an anonymous uid on the local stack.
e2e-admin $uid:
    dart scripts/seed-e2e.dart --make-admin "$uid"

# --- One-command E2E runner (issue #431, docs/testing/e2e-runner.md) ---
# Flags: --keep (leave Supabase + emulator running), --external-backend (use a
# stack already up + seeded: just e2e-up, just e2e-seed), then optional suites.
# In the docker/ dev container e2e-web uses the host's backend (#489);
# e2e-android / e2e refuse there (no emulator).

# Backend up + reset + seed, then run integration_test suites on headless Chrome.
[positional-arguments]
e2e-web *args:
    scripts/e2e/run.sh web "$@"

# Backend up + reset + seed, boot/reuse the pixel AVD, run integration_test suites.
[positional-arguments]
e2e-android *args:
    scripts/e2e/run.sh android "$@"

# e2e-web, then e2e-android (one backend reset).
[positional-arguments]
e2e *args:
    scripts/e2e/run.sh all "$@"

# Golden-image tests (flutter test --tags golden from app/), with artifacts.
goldens:
    scripts/e2e/run.sh goldens

# UX review report for the newest E2E run (build/e2e/<ts>/report.html).
# Flags: --run <dir>, --with-stitch. Docs: docs/testing/e2e-screenshots.md
[positional-arguments]
e2e-report *args:
    dart scripts/e2e-report.dart report "$@"

# Merge the newest E2E run's checkpoint screenshots into the approved baseline
# (--replace: make the baseline exactly that run).
[positional-arguments]
e2e-approve *args:
    dart scripts/e2e-report.dart approve "$@"

# --- Diagnostics ---

# Sanity-check the local dev environment.
doctor:
    #!/usr/bin/env bash
    set -euo pipefail
    echo "== docker =="
    if docker ps >/dev/null 2>&1; then
        echo "OK: docker reachable"
    else
        echo "FAIL: docker not reachable. If you were just added to the"
        echo "      'docker' group, note that an already-running tmux SERVER"
        echo "      keeps the old group list for every pane/window it spawns,"
        echo "      even brand-new ones — 'tmux kill-server' and start a new"
        echo "      tmux, or work outside tmux, then retry."
    fi
    echo "== flutter =="
    flutter --version | head -1
    echo "== supabase CLI =="
    supabase --version
    echo "== adb devices =="
    adb devices
    echo "== gh auth =="
    gh auth status 2>&1 | head -3
