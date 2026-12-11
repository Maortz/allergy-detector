# shellcheck shell=bash
# Helpers for scripts/e2e/run.sh (issue #431). Sourced, never executed.
# Every e2e_* failure goes through e2e_die (stderr "e2e: <message>", exit 3).

# Print "e2e: <message>" to stderr and exit 3 (environment / preflight /
# backend failure).
e2e_die() {
  echo "e2e: $*" >&2
  exit 3
}

# Succeeds iff we run inside the docker/ dev container: ALLERGY_DEV_CONTAINER=1
# (set by docker/docker-compose.yml) or Docker's marker file exists.
e2e_in_dev_container() {
  [ "${ALLERGY_DEV_CONTAINER:-}" = "1" ] || [ -e "${E2E_DOCKERENV:-/.dockerenv}" ]
}

# Reads <workdir>/supabase/config.toml: sets E2E_PROJECT_ID (project_id) and
# E2E_API_PORT (the first `port = N` of the [api] table).
e2e_read_stack_config() {
  local config="$1/supabase/config.toml"
  [ -f "$config" ] || e2e_die "$config not found"
  E2E_PROJECT_ID="$(sed -n -E 's/^project_id[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$config")"
  E2E_API_PORT="$(awk '/^\[api\]$/{f=1;next} /^\[/{f=0} f && /^port[[:space:]]*=/{gsub(/[^0-9]/,"");print;exit}' "$config")"
  if [ -z "$E2E_PROJECT_ID" ] || [ -z "$E2E_API_PORT" ]; then
    e2e_die "cannot read project_id / [api] port from $config"
  fi
}

# Succeeds iff something accepts TCP connections on 127.0.0.1:<port>.
e2e_port_open() {
  (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null
}

# Succeeds iff the Supabase Postgres container of E2E_PROJECT_ID is running.
e2e_stack_running() {
  [ "$(docker inspect -f '{{.State.Running}}' "supabase_db_$E2E_PROJECT_ID" 2>/dev/null)" = true ]
}

# Tools, Docker daemon and the stack's API port (needs e2e_read_stack_config).
e2e_preflight_backend() {
  command -v flutter >/dev/null 2>&1 || e2e_die "flutter not found on PATH"
  command -v dart >/dev/null 2>&1 || e2e_die "dart not found on PATH"
  command -v docker >/dev/null 2>&1 || e2e_die "Docker not found on PATH — install Docker"
  docker info >/dev/null 2>&1 ||
    e2e_die "Docker is not running (docker info failed) — start the daemon; if you were just added to the docker group, open a new login shell"
  command -v supabase >/dev/null 2>&1 || e2e_die "Supabase CLI not found on PATH"
  if ! e2e_stack_running && e2e_port_open "$E2E_API_PORT"; then
    e2e_die "port $E2E_API_PORT is busy but Supabase project '$E2E_PROJECT_ID' is not running — stop whatever holds it (another Supabase project? run 'supabase stop' in its directory) or use an isolated stack (SUPABASE_WORKDIR, see docs/testing/local-supabase-e2e.md)"
  fi
}

# --external-backend (#489): tools, the env file of a stack that is already up
# and seeded (it must point at a local stack), and, inside the docker/ dev
# container, socat and the backend host for the forward. Sets E2E_API_PORT
# from the env file's SUPABASE_URL.
e2e_preflight_external() {
  local env_file="$1" url
  command -v flutter >/dev/null 2>&1 || e2e_die "flutter not found on PATH"
  command -v curl >/dev/null 2>&1 || e2e_die "curl not found on PATH"
  [ -f "$env_file" ] ||
    e2e_die "$env_file not found — bring the backend up on the host first: just e2e-up, then just e2e-seed"
  url="$(sed -n -E 's/.*"SUPABASE_URL": "(http:\/\/(127\.0\.0\.1|localhost):[0-9]+)".*/\1/p' "$env_file" | head -n 1)"
  [ -n "$url" ] || e2e_die "$env_file does not point at a local stack"
  E2E_API_PORT="${url##*:}"
  if e2e_in_dev_container; then
    command -v socat >/dev/null 2>&1 ||
      e2e_die "socat not found — rebuild the dev image (docker compose build, from docker/)"
    getent hosts "$E2E_BACKEND_HOST" >/dev/null 2>&1 ||
      e2e_die "$E2E_BACKEND_HOST does not resolve — recreate the container from the current docker/docker-compose.yml (extra_hosts): docker compose up -d --force-recreate"
  fi
}

# Succeeds iff the stack's auth health endpoint on 127.0.0.1:<port> answers
# with an HTTP 2xx (retries while a forward is still binding).
e2e_backend_healthy() {
  local code
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 --retry 5 --retry-delay 1 \
    --retry-max-time 15 --retry-connrefused "http://127.0.0.1:$1/auth/v1/health" 2>/dev/null || true)"
  case "$code" in 2??) return 0 ;; *) return 1 ;; esac
}

# Succeeds iff $1 is an executable regular file.
e2e_is_exe() {
  [ -f "$1" ] && [ -x "$1" ]
}

# Prints the first dotted 4-part version in `<binary> --version`, or nothing.
e2e_binary_version() {
  { "$1" --version 2>/dev/null || true; } | grep -oE '[0-9]+(\.[0-9]+){3}' | head -n 1 || true
}

# Resolves Chrome + chromedriver and checks their versions and the driver
# port. Sets E2E_CHROME, E2E_CHROMEDRIVER, E2E_CHROME_VERSION,
# E2E_DRIVER_VERSION.
e2e_preflight_web() {
  command -v curl >/dev/null 2>&1 || e2e_die "curl not found on PATH"

  E2E_CHROME=""
  if [ -n "${CHROME_EXECUTABLE:-}" ]; then
    e2e_is_exe "$CHROME_EXECUTABLE" || e2e_die "CHROME_EXECUTABLE=$CHROME_EXECUTABLE is not an executable file"
    E2E_CHROME="$CHROME_EXECUTABLE"
  else
    local candidate cft_root
    # Newest Chrome for Testing install (see docs/testing/e2e-framework-decision.md):
    # the user's cache first, then the dev image's system root (#489). The
    # newest is picked within one root only (sort -V across roots would compare
    # path prefixes, not versions).
    for cft_root in "$HOME/.cache/chrome-for-testing" "${E2E_CFT_SYSTEM_ROOT:-/opt/chrome-for-testing}"; do
      E2E_CHROME="$(
        for candidate in "$cft_root"/*/chrome-linux64/chrome; do
          if e2e_is_exe "$candidate"; then printf '%s\n' "$candidate"; fi
        done | sort -V | tail -n 1
      )"
      if [ -n "$E2E_CHROME" ]; then break; fi
    done
    if [ -z "$E2E_CHROME" ]; then
      for candidate in google-chrome google-chrome-stable chromium chromium-browser; do
        if command -v "$candidate" >/dev/null 2>&1; then
          E2E_CHROME="$(command -v "$candidate")"
          break
        fi
      done
    fi
    [ -n "$E2E_CHROME" ] ||
      e2e_die "Chrome not found — set CHROME_EXECUTABLE or install Chrome for Testing (docs/testing/e2e-framework-decision.md)"
  fi

  E2E_CHROMEDRIVER=""
  if [ -n "${CHROMEDRIVER:-}" ]; then
    e2e_is_exe "$CHROMEDRIVER" || e2e_die "CHROMEDRIVER=$CHROMEDRIVER is not an executable file"
    E2E_CHROMEDRIVER="$CHROMEDRIVER"
  else
    case "$E2E_CHROME" in
      */chrome-linux64/chrome)
        local sibling="${E2E_CHROME%/chrome-linux64/chrome}/chromedriver-linux64/chromedriver"
        if e2e_is_exe "$sibling"; then E2E_CHROMEDRIVER="$sibling"; fi
        ;;
    esac
    if [ -z "$E2E_CHROMEDRIVER" ] && command -v chromedriver >/dev/null 2>&1; then
      E2E_CHROMEDRIVER="$(command -v chromedriver)"
    fi
    if [ -z "$E2E_CHROMEDRIVER" ] && [ -n "${CHROMEWEBDRIVER:-}" ] && e2e_is_exe "$CHROMEWEBDRIVER/chromedriver"; then
      E2E_CHROMEDRIVER="$CHROMEWEBDRIVER/chromedriver"
    fi
    [ -n "$E2E_CHROMEDRIVER" ] ||
      e2e_die "chromedriver not found — set CHROMEDRIVER or install it next to Chrome for Testing"
  fi

  E2E_CHROME_VERSION="$(e2e_binary_version "$E2E_CHROME")"
  [ -n "$E2E_CHROME_VERSION" ] || e2e_die "cannot read the version of $E2E_CHROME"
  E2E_DRIVER_VERSION="$(e2e_binary_version "$E2E_CHROMEDRIVER")"
  [ -n "$E2E_DRIVER_VERSION" ] || e2e_die "cannot read the version of $E2E_CHROMEDRIVER"
  if [ "${E2E_CHROME_VERSION%%.*}" != "${E2E_DRIVER_VERSION%%.*}" ]; then
    e2e_die "Chrome $E2E_CHROME_VERSION and chromedriver $E2E_DRIVER_VERSION have different major versions — install matching versions (docs/testing/e2e-framework-decision.md)"
  fi

  local port="${E2E_CHROMEDRIVER_PORT:-4444}"
  if e2e_port_open "$port"; then
    e2e_die "chromedriver port $port is busy — stop the process holding it or set E2E_CHROMEDRIVER_PORT"
  fi
}

# Prints the serial of the first booted emulator in `adb devices`, or nothing.
e2e_running_emulator() {
  { adb devices 2>/dev/null || true; } |
    awk 'NR>1 && $1 ~ /^emulator-/ && $2=="device" {print $1; exit}'
}

# adb, then (unless an emulator is already running and will be reused) the
# emulator binary, KVM and the AVD. Sets E2E_EMULATOR_BIN when booting.
e2e_preflight_android() {
  command -v adb >/dev/null 2>&1 || e2e_die "adb not found on PATH (Android SDK platform-tools)"
  if [ -n "$(e2e_running_emulator)" ]; then
    return 0
  fi

  E2E_EMULATOR_BIN=""
  local candidate
  for candidate in \
    ${ANDROID_HOME:+"$ANDROID_HOME/emulator/emulator"} \
    ${ANDROID_SDK_ROOT:+"$ANDROID_SDK_ROOT/emulator/emulator"} \
    ${HOME:+"$HOME/Android/Sdk/emulator/emulator"}; do
    if e2e_is_exe "$candidate"; then
      E2E_EMULATOR_BIN="$candidate"
      break
    fi
  done
  if [ -z "$E2E_EMULATOR_BIN" ] && command -v emulator >/dev/null 2>&1; then
    E2E_EMULATOR_BIN="$(command -v emulator)"
  fi
  [ -n "$E2E_EMULATOR_BIN" ] ||
    e2e_die "Android emulator binary not found (looked in \$ANDROID_HOME/emulator, \$ANDROID_SDK_ROOT/emulator, \$HOME/Android/Sdk/emulator and PATH)"

  local kvm="${E2E_KVM_DEVICE:-/dev/kvm}"
  [ -e "$kvm" ] ||
    e2e_die "KVM unavailable: $kvm does not exist — enable virtualization (VT-x/AMD-V) in the BIOS and load the kvm module"
  if ! { [ -r "$kvm" ] && [ -w "$kvm" ]; }; then
    e2e_die "KVM unavailable: no read/write access to $kvm — add yourself to the kvm group and log in again"
  fi

  local avd="${E2E_AVD:-pixel}" avds
  avds="$("$E2E_EMULATOR_BIN" -list-avds 2>/dev/null || true)"
  grep -Fxq "$avd" <<<"$avds" ||
    e2e_die "AVD '$avd' not found (emulator -list-avds) — create it in Android Studio or set E2E_AVD"
}
