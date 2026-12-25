#!/usr/bin/env bash
# Validated APK build for .github/workflows/android-build.yml (issue #635).
# Run from app/ with no arguments: ../scripts/ci/android-build-apk.sh
#
# Env:
#   BUILD_ID      required; letters, digits, '.', '_' and '-' only (a file name)
#   BUILD_TYPE    debug or release
#   SUPABASE_URL  Supabase API URL, baked in with --dart-define (https:// for
#                 release: release builds block cleartext HTTP)
#   SUPABASE_KEY  Supabase publishable (anon) key. Secret (sb_secret_...) and
#                 legacy service_role JWT keys are refused and never printed.
#   Set both SUPABASE_URL and SUPABASE_KEY, or neither. A release needs both,
#   because an APK without them cannot reach any backend.
#
# Builds with `flutter build apk --<type>`, copies the APK to
# build/dist/<BUILD_ID>.apk and prints its path and size. Exits 2 on bad input
# without calling flutter; a flutter failure fails the script.
set -euo pipefail

die() {
  echo "android-build-apk: $*" >&2
  exit 2
}

build_id="${BUILD_ID:-}"
build_type="${BUILD_TYPE:-}"
supabase_url="${SUPABASE_URL:-}"
supabase_key="${SUPABASE_KEY:-}"

[ -n "$build_id" ] || die "BUILD_ID is not set"
[[ "$build_id" =~ ^[A-Za-z0-9._-]+$ ]] \
  || die "BUILD_ID may only contain letters, digits, '.', '_' and '-'"

case "$build_type" in
  debug | release) ;;
  *) die "BUILD_TYPE must be debug or release, got '$build_type'" ;;
esac

if { [ -n "$supabase_url" ] && [ -z "$supabase_key" ]; } \
  || { [ -z "$supabase_url" ] && [ -n "$supabase_key" ]; }; then
  die "set both SUPABASE_URL and SUPABASE_KEY, or neither"
fi

# True when the key is a legacy JWT whose payload has "role":"service_role".
is_service_role_jwt() {
  local key="$1" seg decoded
  [[ "$key" == *.*.* ]] || return 1
  seg="${key#*.}"
  seg="${seg%%.*}"
  seg="$(printf '%s' "$seg" | tr '_-' '/+')"
  while [ $(( ${#seg} % 4 )) -ne 0 ]; do
    seg="${seg}="
  done
  decoded="$(printf '%s' "$seg" | base64 -d 2>/dev/null)" || decoded=""
  [[ "$decoded" =~ \"role\"[[:space:]]*:[[:space:]]*\"service_role\" ]]
}

if [[ "$supabase_key" == sb_secret_* ]] || is_service_role_jwt "$supabase_key"; then
  die "SUPABASE_KEY is a secret/service-role key; pass the publishable (anon) key"
fi

if [ "$build_type" = release ]; then
  [ -n "$supabase_url" ] \
    || die "a release build needs SUPABASE_URL and SUPABASE_KEY (workflow inputs supabase_url/supabase_key, or repository variables SUPABASE_URL/SUPABASE_KEY)"
  [[ "$supabase_url" == https://?* ]] \
    || die "a release build needs an https:// SUPABASE_URL (release builds block cleartext HTTP), got '$supabase_url'"
fi

args=(build apk "--$build_type")
if [ -n "$supabase_url" ]; then
  args+=("--dart-define=SUPABASE_URL=$supabase_url" "--dart-define=SUPABASE_KEY=$supabase_key")
fi

flutter "${args[@]}"

src="build/app/outputs/flutter-apk/app-$build_type.apk"
dest="build/dist/$build_id.apk"
mkdir -p build/dist
cp "$src" "$dest"
echo "APK: $dest ($(du -h "$dest" | cut -f1))"
