#!/usr/bin/env bash
set -euo pipefail

# DroidClaw local service manager for OpenClaw skills.
# Commands:
#   setup          Clone/update repo, install deps, initialize env files.
#   start          Start DroidClaw server in background.
#   start --with-web  Also start web dev server in background.
#   ensure         Start server only if health check fails.
#   stop           Stop managed background processes.
#   status         Show pid, port, and health state.
#   logs [server|web]

REPO="${DROIDCLAW_REPO:-$HOME/droidclaw}"
REPO_URL="${DROIDCLAW_REPO_URL:-https://github.com/unitedbyai/droidclaw.git}"
STATE_DIR="${DROIDCLAW_STATE_DIR:-$HOME/.droidclaw-local}"
PID_DIR="$STATE_DIR/pids"
LOG_DIR="$STATE_DIR/logs"

BASE_URL="${DROIDCLAW_BASE_URL:-http://127.0.0.1:8080}"
SERVER_PORT="${DROIDCLAW_SERVER_PORT:-8080}"
WEB_PORT="${DROIDCLAW_WEB_PORT:-5173}"

SERVER_PID_FILE="$PID_DIR/server.pid"
WEB_PID_FILE="$PID_DIR/web.pid"
SERVER_LOG="$LOG_DIR/server.log"
WEB_LOG="$LOG_DIR/web.log"

mkdir -p "$PID_DIR" "$LOG_DIR"

say() { printf '%s\n' "$*"; }
err() { printf '[ERR] %s\n' "$*" >&2; }
ok() { printf '[OK] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*"; }

need_cmd() {
  local cmd="$1"
  if ! command -v "$cmd" >/dev/null 2>&1; then
    err "missing command: $cmd"
    exit 1
  fi
}

pid_is_running() {
  local pid="$1"
  kill -0 "$pid" >/dev/null 2>&1
}

read_pid() {
  local file="$1"
  [[ -f "$file" ]] || return 1
  cat "$file"
}

port_has_listener() {
  local port="$1"
  lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1
}

health_ok() {
  curl -fsS "$BASE_URL/health" >/dev/null 2>&1
}

clone_or_update_repo() {
  if [[ -d "$REPO/.git" ]]; then
    ok "updating repo: $REPO"
    git -C "$REPO" pull --ff-only
  elif [[ -d "$REPO" ]]; then
    err "directory exists but is not a git repo: $REPO"
    exit 1
  else
    ok "cloning repo: $REPO_URL -> $REPO"
    git clone "$REPO_URL" "$REPO"
  fi
}

ensure_env_files() {
  if [[ ! -f "$REPO/server/.env" && -f "$REPO/server/.env.example" ]]; then
    cp "$REPO/server/.env.example" "$REPO/server/.env"
    warn "created $REPO/server/.env from example; edit DATABASE_URL and INTERNAL_SECRET"
  fi
  if [[ ! -f "$REPO/web/.env" && -f "$REPO/web/.env.example" ]]; then
    cp "$REPO/web/.env.example" "$REPO/web/.env"
    warn "created $REPO/web/.env from example; edit DATABASE_URL, SERVER_URL, PUBLIC_SERVER_WS_URL, INTERNAL_SECRET"
  fi
}

setup_cmd() {
  need_cmd git
  need_cmd bun
  clone_or_update_repo
  ok "installing dependencies"
  (cd "$REPO" && bun install)
  ensure_env_files

  if [[ -f "$REPO/web/.env" ]]; then
    ok "attempting DB push (web db:push)"
    if (cd "$REPO" && bun run --cwd web db:push); then
      ok "DB push completed"
    else
      warn "DB push failed. Verify DATABASE_URL in web/.env and postgres availability."
    fi
  fi

  ok "setup complete"
}

start_server() {
  need_cmd bun
  need_cmd curl

  if health_ok; then
    ok "server already healthy at $BASE_URL"
    return 0
  fi

  if [[ ! -d "$REPO" ]]; then
    err "repo not found: $REPO (run: $0 setup)"
    exit 1
  fi

  if [[ -f "$SERVER_PID_FILE" ]]; then
    local old_pid
    old_pid="$(cat "$SERVER_PID_FILE")"
    if pid_is_running "$old_pid"; then
      warn "server pid file exists and process is running (pid=$old_pid), waiting for health"
    else
      rm -f "$SERVER_PID_FILE"
    fi
  fi

  ok "starting DroidClaw server (logs: $SERVER_LOG)"
  (
    cd "$REPO"
    nohup bun run --cwd server start >>"$SERVER_LOG" 2>&1 &
    echo $! >"$SERVER_PID_FILE"
  )

  local waited=0
  local max_wait=25
  until health_ok; do
    sleep 1
    waited=$((waited + 1))
    if (( waited >= max_wait )); then
      err "server did not become healthy at $BASE_URL within ${max_wait}s"
      warn "check logs: $SERVER_LOG"
      return 1
    fi
  done

  ok "server healthy at $BASE_URL"
}

start_web() {
  need_cmd bun
  if [[ ! -d "$REPO" ]]; then
    err "repo not found: $REPO (run: $0 setup)"
    exit 1
  fi

  if [[ -f "$WEB_PID_FILE" ]]; then
    local old_pid
    old_pid="$(cat "$WEB_PID_FILE")"
    if pid_is_running "$old_pid"; then
      ok "web already running (pid=$old_pid)"
      return 0
    fi
    rm -f "$WEB_PID_FILE"
  fi

  ok "starting DroidClaw web dev server (logs: $WEB_LOG)"
  (
    cd "$REPO"
    nohup bun run --cwd web dev >>"$WEB_LOG" 2>&1 &
    echo $! >"$WEB_PID_FILE"
  )
}

stop_one() {
  local name="$1"
  local file="$2"

  if [[ ! -f "$file" ]]; then
    warn "$name not managed by this script (no pid file)"
    return 0
  fi

  local pid
  pid="$(cat "$file")"
  if pid_is_running "$pid"; then
    ok "stopping $name (pid=$pid)"
    kill "$pid" || true
    sleep 1
    if pid_is_running "$pid"; then
      warn "$name still running; sending SIGKILL (pid=$pid)"
      kill -9 "$pid" || true
    fi
  else
    warn "$name pid not running (pid=$pid)"
  fi

  rm -f "$file"
}

status_cmd() {
  say "DroidClaw service status"
  say "REPO=$REPO"
  say "BASE_URL=$BASE_URL"
  say "STATE_DIR=$STATE_DIR"

  if [[ -f "$SERVER_PID_FILE" ]]; then
    local pid
    pid="$(cat "$SERVER_PID_FILE")"
    if pid_is_running "$pid"; then
      ok "server pid running: $pid"
    else
      warn "server pid file stale: $pid"
    fi
  else
    warn "server pid file missing"
  fi

  if [[ -f "$WEB_PID_FILE" ]]; then
    local pid
    pid="$(cat "$WEB_PID_FILE")"
    if pid_is_running "$pid"; then
      ok "web pid running: $pid"
    else
      warn "web pid file stale: $pid"
    fi
  else
    warn "web pid file missing"
  fi

  if port_has_listener "$SERVER_PORT"; then
    ok "port listening: $SERVER_PORT"
  else
    warn "port not listening: $SERVER_PORT"
  fi

  if health_ok; then
    ok "health endpoint reachable: $BASE_URL/health"
  else
    warn "health endpoint unreachable: $BASE_URL/health"
  fi

  if port_has_listener "$WEB_PORT"; then
    ok "web port listening: $WEB_PORT"
  else
    warn "web port not listening: $WEB_PORT"
  fi
}

logs_cmd() {
  local target="${1:-server}"
  case "$target" in
    server)
      tail -n 120 "$SERVER_LOG"
      ;;
    web)
      tail -n 120 "$WEB_LOG"
      ;;
    *)
      err "unknown log target: $target (use server|web)"
      exit 1
      ;;
  esac
}

usage() {
  cat <<EOF
Usage: $0 <command> [options]

Commands:
  setup
  start [--with-web]
  ensure [--with-web]
  stop
  status
  logs [server|web]

Environment:
  DROIDCLAW_REPO (default: $HOME/droidclaw)
  DROIDCLAW_REPO_URL (default: https://github.com/unitedbyai/droidclaw.git)
  DROIDCLAW_BASE_URL (default: http://127.0.0.1:8080)
  DROIDCLAW_SERVER_PORT (default: 8080)
  DROIDCLAW_WEB_PORT (default: 5173)
  DROIDCLAW_STATE_DIR (default: $HOME/.droidclaw-local)
EOF
}

main() {
  local cmd="${1:-}"
  shift || true

  case "$cmd" in
    setup)
      setup_cmd
      ;;
    start)
      start_server
      if [[ "${1:-}" == "--with-web" ]]; then
        start_web
      fi
      ;;
    ensure)
      if health_ok; then
        ok "server already healthy"
      else
        start_server
      fi
      if [[ "${1:-}" == "--with-web" ]]; then
        start_web
      fi
      ;;
    stop)
      stop_one "web" "$WEB_PID_FILE"
      stop_one "server" "$SERVER_PID_FILE"
      ;;
    status)
      status_cmd
      ;;
    logs)
      logs_cmd "${1:-server}"
      ;;
    -h|--help|help|"")
      usage
      ;;
    *)
      err "unknown command: $cmd"
      usage
      exit 1
      ;;
  esac
}

main "$@"
