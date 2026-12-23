#!/usr/bin/env bash
# x0vnc-cleanup.sh — Stop all running x0vncserver / X0tigervnc processes
# and remove any leftover PID/lock files in ~/.vnc.
#
# Usage:
#   ./x0vnc-cleanup.sh          # gentle SIGTERM first, then SIGKILL if needed
#   ./x0vnc-cleanup.sh --force  # skip SIGTERM, go straight to SIGKILL

set -Eeuo pipefail

VNC_DIR="${HOME}/.vnc"
FORCE="${1:-}"

ts()   { date +"%Y-%m-%d %H:%M:%S%z"; }
info() { echo "[$(ts)] [INFO] $*"; }
warn() { echo "[$(ts)] [WARN] $*" >&2; }

kill_pid() {
  local pid="$1" name="$2"
  if ! kill -0 "$pid" 2>/dev/null; then
    info "  PID $pid ($name) already gone."
    return 0
  fi

  if [[ "$FORCE" == "--force" ]]; then
    info "  SIGKILL → PID $pid ($name)"
    kill -9 "$pid" 2>/dev/null || true
  else
    info "  SIGTERM → PID $pid ($name)"
    kill "$pid" 2>/dev/null || true
    local i
    for i in {1..30}; do
      sleep 0.1
      if ! kill -0 "$pid" 2>/dev/null; then
        info "  PID $pid stopped."
        return 0
      fi
    done
    warn "  PID $pid still alive after 3s — sending SIGKILL."
    kill -9 "$pid" 2>/dev/null || true
  fi
}

info "=== x0vnc-cleanup ==="

########################################
# 1. Stop via wrapper PID file (cleanest)
########################################
WRAPPER_PID_FILE="${VNC_DIR}/x0vncserver.pid"
if [[ -f "$WRAPPER_PID_FILE" ]]; then
  pid="$(tr -d ' \t\n' < "$WRAPPER_PID_FILE")"
  info "Found wrapper PID file: $WRAPPER_PID_FILE (PID $pid)"
  kill_pid "$pid" "x0vncserver"
  rm -f "$WRAPPER_PID_FILE"
  info "Removed: $WRAPPER_PID_FILE"
else
  info "No wrapper PID file found at $WRAPPER_PID_FILE."
fi

########################################
# 2. Stop via TigerVNC's own PID files
########################################
shopt -s nullglob
tigervnc_pids=("${VNC_DIR}"/*.pid)
shopt -u nullglob

if [[ ${#tigervnc_pids[@]} -gt 0 ]]; then
  for pidfile in "${tigervnc_pids[@]}"; do
    pid="$(tr -d ' \t\n' < "$pidfile" 2>/dev/null)" || continue
    [[ -z "$pid" ]] && continue
    info "Found TigerVNC PID file: $pidfile (PID $pid)"
    kill_pid "$pid" "X0tigervnc"
    rm -f "$pidfile"
    info "Removed: $pidfile"
  done
else
  info "No TigerVNC PID files found in $VNC_DIR."
fi

########################################
# 3. Kill any leftover processes by name
########################################
leftover_pids=()
while read -r pid; do
  leftover_pids+=("$pid")
done < <(pgrep -u "$(id -u)" -f 'x0vncserver|X0tigervnc' 2>/dev/null || true)

if [[ ${#leftover_pids[@]} -gt 0 ]]; then
  warn "Found leftover VNC processes:"
  for pid in "${leftover_pids[@]}"; do
    cmdline="$(ps -p "$pid" -o cmd= 2>/dev/null || echo '?')"
    warn "  PID $pid: $cmdline"
    kill_pid "$pid" "leftover"
  done
else
  info "No leftover x0vncserver/X0tigervnc processes found."
fi

########################################
# 4. Remove stale lock/log files (optional)
########################################
# Only remove *.pid files (already done above); keep logs.
info "Cleanup complete."
