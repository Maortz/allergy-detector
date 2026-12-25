#!/usr/bin/env bash
# Proves email-code sign-in (#647) on a LOCAL Supabase stack, reading codes
# from its mail catcher (Mailpit; Inbucket API as fallback):
#   1 a guest's email change is not applied before the code
#     (fails when [auth.email] enable_confirmations = false)
#   2 a wrong code is refused
#   3 a resent code upgrades the same guest in place (same user id)
#   4 a second guest using that address signs in to the existing account
#   5 the sign-in route never creates an account
# It creates users: run it on a scratch stack, never on a shared one.
# Tokens and codes are never printed.
#
# Usage: supabase status -o env --workdir <dir> | scripts/auth/check-email-otp.sh
#        (MAIL_URL overrides the mail catcher URL)
set -euo pipefail

status_env="$(cat)"
env_value() {
  local line
  line="$(grep -m1 -E "^$1=" <<<"$status_env" || true)"
  line="${line#*=}"; line="${line#\"}"
  printf '%s' "${line%\"}"
}
api="$(env_value API_URL)"
key="$(env_value ANON_KEY)"; [ -n "$key" ] || key="$(env_value PUBLISHABLE_KEY)"
mail="${MAIL_URL:-$(env_value MAILPIT_URL)}"; [ -n "$mail" ] || mail="$(env_value INBUCKET_URL)"
if [ -z "$api" ] || [ -z "$key" ] || [ -z "$mail" ]; then
  echo "check-email-otp: API_URL, ANON_KEY or the mail catcher URL missing (is the stack running?)" >&2
  exit 2
fi
for url in "$api" "$mail"; do
  case "$url" in
    http://127.0.0.1:* | http://localhost:*) ;;
    *) echo "check-email-otp: refusing non-local URL '$url'" >&2; exit 2 ;;
  esac
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "OK $*"; }
challenge() { head -c 32 /dev/urandom | base64 | tr '+/' '-_' | tr -d '=\n'; }

# call METHOD PATH [TOKEN] [JSON] -> $status, body in $tmp/body
call() {
  local args=(-sS -o "$tmp/body" -w '%{http_code}' -X "$1" "$api/auth/v1$2"
    -H "apikey: $key" -H 'Content-Type: application/json'
    -H 'X-Supabase-Api-Version: 2024-01-01')
  if [ -n "${3:-}" ]; then args+=(-H "Authorization: Bearer $3"); fi
  if [ -n "${4:-}" ]; then args+=(--data "$4"); fi
  status="$(curl "${args[@]}")"
}
# Prints the value, nothing when null or missing. Not `// empty`: that would
# also swallow `false` (e.g. is_anonymous after the upgrade).
field() { jq -r "($1) | select(. != null)" "$tmp/body"; }

new_guest() {
  call POST /signup "" '{}'
  [ "$status" = 200 ] || fail "anonymous sign-in: HTTP $status"
  token="$(field .access_token)"; user_id="$(field .user.id)"
}

# fetch_latest EMAIL -> $msg_id and $tmp/html; non-zero when no message yet
fetch_latest() {
  local box="${1%@*}"
  if curl -sf -G "$mail/api/v1/search" --data-urlencode "query=to:$1" -o "$tmp/list"; then
    msg_id="$(jq -r '.messages[0].ID // empty' "$tmp/list")"
    [ -n "$msg_id" ] || return 1
    curl -sf "$mail/api/v1/message/$msg_id" | jq -r '.HTML' >"$tmp/html"
  else
    curl -sf "$mail/api/v1/mailbox/$box" -o "$tmp/list" || return 1
    msg_id="$(jq -r 'last.id // empty' "$tmp/list")"
    [ -n "$msg_id" ] || return 1
    curl -sf "$mail/api/v1/mailbox/$box/$msg_id" | jq -r '.body.html' >"$tmp/html"
  fi
}

# wait_code EMAIL PREVIOUS_MSG_ID -> $code, $msg_id (a message newer than PREVIOUS)
wait_code() {
  local i
  for i in $(seq 1 20); do
    if fetch_latest "$1" && [ "$msg_id" != "$2" ]; then
      code="$(grep -oE '>[[:space:]]*[0-9]{6}[[:space:]]*<' "$tmp/html" | head -n1 | tr -dc '0-9')"
      [ "${#code}" = 6 ] || fail "no 6-digit code in the email to $1 (template?)"
      if grep -q -e 'ConfirmationURL' -e 'verify?token' "$tmp/html"; then
        fail "the email still carries a link"
      fi
      return 0
    fi
    sleep 0.5
  done
  fail "no new email to $1 within 10 s"
}

email="otp-check-$(date +%s)-$RANDOM@example.com"
email_json="$(jq -nc --arg e "$email" --arg c "$(challenge)" '{email:$e,code_challenge:$c,code_challenge_method:"s256"}')"

new_guest; first_id="$user_id"; first_token="$token"
call PUT /user "$first_token" "$email_json"
[ "$status" = 200 ] || fail "email change request: HTTP $status"
call GET /user "$first_token"
if [ "$(field .is_anonymous)" != true ] || [ -n "$(field .email)" ]; then
  fail "the email change was applied without a code ([auth.email] enable_confirmations must be true)"
fi
ok "1 a guest stays a guest until the code is verified"

wait_code "$email" ""; first_msg="$msg_id"
sleep 2
call PUT /user "$first_token" "$email_json"
[ "$status" = 200 ] || fail "resend: HTTP $status"
wait_code "$email" "$first_msg"
wrong="$(printf '%06d' $(( (10#$code + 1) % 1000000 )))"
call POST /verify "" "$(jq -nc --arg e "$email" --arg t "$wrong" '{type:"email_change",email:$e,token:$t}')"
[ "$status" = 403 ] && [ "$(field .code)" = otp_expired ] || fail "a wrong code was not refused (HTTP $status)"
call GET /user "$first_token"
[ "$(field .is_anonymous)" = true ] || fail "a wrong code registered the account"
ok "2 a wrong code is refused"

call POST /verify "" "$(jq -nc --arg e "$email" --arg t "$code" '{type:"email_change",email:$e,token:$t}')"
[ "$status" = 200 ] || fail "the resent code was refused (HTTP $status)"
if [ "$(field .user.id)" != "$first_id" ] || [ "$(field .user.is_anonymous)" != false ] || [ "$(field .user.email)" != "$email" ]; then
  fail "verification did not upgrade the same user"
fi
ok "3 the resent code upgrades the guest in place (same user id)"

last_msg="$msg_id"
new_guest
call PUT /user "$token" "$email_json"
[ "$status" = 422 ] && [ "$(field .code)" = email_exists ] || fail "a taken address was not reported as email_exists (HTTP $status)"
call POST /otp "" "$(jq -nc --arg e "$email" --arg c "$(challenge)" '{email:$e,create_user:false,code_challenge:$c,code_challenge_method:"s256"}')"
[ "$status" = 200 ] || fail "sign-in code request: HTTP $status"
wait_code "$email" "$last_msg"
call POST /verify "" "$(jq -nc --arg e "$email" --arg t "$code" '{type:"email",email:$e,token:$t}')"
[ "$status" = 200 ] && [ "$(field .user.id)" = "$first_id" ] || fail "the second guest did not sign in to the existing account (HTTP $status)"
ok "4 a second guest with the same address signs in to the existing account"

call POST /otp "" "$(jq -nc --arg e "otp-unknown-$(date +%s)-$RANDOM@example.com" '{email:$e,create_user:false}')"
[ "$status" != 200 ] || fail "an unknown address got a sign-in code"
ok "5 the sign-in route never creates an account"
