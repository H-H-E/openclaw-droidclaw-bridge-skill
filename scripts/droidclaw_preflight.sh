#!/usr/bin/env bash
set -euo pipefail

BASE_URL="${DROIDCLAW_BASE_URL:-http://127.0.0.1:8080}"
INTERNAL_SECRET="${DROIDCLAW_INTERNAL_SECRET:-}"
USER_ID="${DROIDCLAW_USER_ID:-}"

ok=1

print_ok() {
  printf '[OK] %s\n' "$1"
}

print_warn() {
  printf '[WARN] %s\n' "$1"
}

print_err() {
  printf '[ERR] %s\n' "$1"
  ok=0
}

check_cmd() {
  local cmd="$1"
  if command -v "$cmd" >/dev/null 2>&1; then
    print_ok "command found: $cmd"
  else
    print_err "command missing: $cmd"
  fi
}

printf 'DroidClaw preflight\n'
printf 'BASE_URL=%s\n' "$BASE_URL"

check_cmd curl
check_cmd bun

if command -v adb >/dev/null 2>&1; then
  print_ok "command found: adb"
else
  print_warn "adb not found (required for local agent mode, not required for server-only mode)"
fi

health_code="$(curl -sS -o /tmp/droidclaw-health.json -w '%{http_code}' "$BASE_URL/health" || true)"
if [[ "$health_code" == "200" ]]; then
  print_ok "health endpoint reachable: $BASE_URL/health"
else
  print_err "health endpoint unavailable (HTTP $health_code): $BASE_URL/health"
fi

if [[ -n "$INTERNAL_SECRET" ]]; then
  print_ok 'DROIDCLAW_INTERNAL_SECRET is set'
else
  print_warn 'DROIDCLAW_INTERNAL_SECRET is not set (required for authenticated control endpoints)'
fi

if [[ -n "$USER_ID" ]]; then
  print_ok 'DROIDCLAW_USER_ID is set'
else
  print_warn 'DROIDCLAW_USER_ID is not set (required for authenticated control endpoints)'
fi

if [[ -n "$INTERNAL_SECRET" && -n "$USER_ID" ]]; then
  code="$(curl -sS -o /tmp/droidclaw-devices.json -w '%{http_code}' \
    -H "x-internal-secret: $INTERNAL_SECRET" \
    -H "x-internal-user-id: $USER_ID" \
    "$BASE_URL/devices" || true)"
  if [[ "$code" == "200" ]]; then
    print_ok 'internal auth check passed for /devices'
  else
    print_err "internal auth check failed for /devices (HTTP $code)"
  fi
fi

if [[ "$ok" -eq 1 ]]; then
  print_ok 'preflight complete'
  exit 0
fi

print_err 'preflight failed'
exit 1
