#!/usr/bin/env bash
# x0vnc-troubleshoot.sh — Diagnose common issues with x0vncserver setup
#
# Checks:
#   1. Required binaries (x0vncserver, ip, ss, vncpasswd)
#   2. X11 / Wayland session
#   3. DISPLAY & X11 socket
#   4. VNC password file
#   5. VNC process running?
#   6. Port listening (ss)?
#   7. UFW firewall rules for VNC port
#   8. Local network reachability (loopback connect)
#   9. IP / interface summary
#  10. Log file tail (last errors)
#
# Usage:
#   ./x0vnc-troubleshoot.sh [--port PORT]   (default: 5900)

set -Eeuo pipefail

PORT="5900"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --port) PORT="${2:?Missing value for --port}"; shift 2 ;;
    -h|--help)
      echo "Usage: $0 [--port PORT]"
      exit 0 ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Usage: $0 [--port PORT]" >&2
      exit 1 ;;
  esac
done

if ! [[ "$PORT" =~ ^[0-9]+$ ]] || (( PORT < 1 || PORT > 65535 )); then
  echo "Invalid port: $PORT (expected 1-65535)" >&2
  exit 1
fi

VNC_DIR="${HOME}/.vnc"
PASSWD_FILE="${VNC_DIR}/passwd"
PID_FILE="${VNC_DIR}/x0vncserver.pid"
LOG_FILE="${VNC_DIR}/x0vncserver.log"

########################################
# Output helpers
########################################
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

PASS=0
WARN=0
FAIL=0

ok()   { echo -e "  ${GREEN}✔${NC}  $*";  (( PASS++ )) || true; }
warn() { echo -e "  ${YELLOW}⚠${NC}  $*"; (( WARN++ )) || true; }
fail() { echo -e "  ${RED}✘${NC}  $*";    (( FAIL++ )) || true; }
info() { echo -e "  ${CYAN}ℹ${NC}  $*"; }
section() { echo -e "\n${BOLD}── $* ${NC}"; }

########################################
# 1. Required binaries
########################################
section "Binaries"

check_bin() {
  local bin="$1" hint="$2"
  if command -v "$bin" >/dev/null 2>&1; then
    ok "$bin → $(command -v "$bin")"
  else
    fail "$bin not found.  $hint"
  fi
}

# Check x0vncserver (including common alternative paths)
X0VNC_BIN=""
for cand in x0vncserver x0tigervncserver X0tigervnc \
            /usr/libexec/x0vncserver /usr/lib/tigervnc/x0vncserver; do
  if [[ "$cand" == */* ]]; then
    if [[ -x "$cand" ]]; then X0VNC_BIN="$cand"; break; fi
  elif command -v "$cand" >/dev/null 2>&1; then
    X0VNC_BIN="$(command -v "$cand")"; break
  fi
done

if [[ -n "$X0VNC_BIN" ]]; then
  ok "x0vncserver → $X0VNC_BIN"
else
  fail "x0vncserver not found.  Install: sudo apt install tigervnc-scraping-server tigervnc-tools"
fi

check_bin "vncpasswd" "Install: sudo apt install tigervnc-tools"
check_bin "ip"        "Install: sudo apt install iproute2"
check_bin "ss"        "Install: sudo apt install iproute2"

########################################
# 2. Session type (X11 vs Wayland)
########################################
section "Session / Display"

SESSION="${XDG_SESSION_TYPE:-unknown}"
case "$SESSION" in
  x11)     ok "Session type: x11 ✔ (x0vncserver works)" ;;
  wayland) fail "Session type: wayland — x0vncserver typically does NOT work on Wayland.
        → Log in with 'Ubuntu on Xorg' at the login screen." ;;
  *)       warn "XDG_SESSION_TYPE not set (value: '$SESSION') — cannot auto-detect session type." ;;
esac

########################################
# 3. DISPLAY & X11 socket
########################################
DISP="${DISPLAY:-}"
if [[ -z "$DISP" ]]; then
  fail "\$DISPLAY is not set."
else
  ok "\$DISPLAY = $DISP"
  DISP_NUM="${DISP#:}"
  DISP_NUM="${DISP_NUM%%.*}"
  SOCK="/tmp/.X11-unix/X${DISP_NUM}"
  if [[ -S "$SOCK" ]]; then
    ok "X11 socket exists: $SOCK"
  else
    fail "X11 socket missing: $SOCK  (is the X server running?)"
  fi
fi

########################################
# 4. VNC password file
########################################
section "VNC Password File"

if [[ -f "$PASSWD_FILE" ]]; then
  PERMS="$(stat -c '%a' "$PASSWD_FILE")"
  ok "Password file exists: $PASSWD_FILE"
  if [[ "$PERMS" == "600" ]]; then
    ok "Permissions: $PERMS (correct)"
  else
    warn "Permissions: $PERMS (should be 600) — run: chmod 600 $PASSWD_FILE"
  fi
  SIZE="$(stat -c '%s' "$PASSWD_FILE")"
  if [[ "$SIZE" -ge 8 ]]; then
    ok "File size looks valid ($SIZE bytes)"
  else
    fail "File size too small ($SIZE bytes) — may be empty or corrupt. Run: vncpasswd $PASSWD_FILE"
  fi
else
  fail "Password file not found: $PASSWD_FILE
        → Create it:  mkdir -p ~/.vnc && vncpasswd ~/.vnc/passwd && chmod 600 ~/.vnc/passwd"
fi

########################################
# 5. VNC process running?
########################################
section "VNC Process"

VNC_PROCS="$(pgrep -u "$(id -u)" -a -f 'x0vncserver|X0tigervnc' 2>/dev/null || true)"
if [[ -n "$VNC_PROCS" ]]; then
  ok "VNC process(es) found:"
  while IFS= read -r line; do
    info "  $line"
  done <<< "$VNC_PROCS"
else
  warn "No running x0vncserver / X0tigervnc process found."
  info "Start it with: ./x0vnc-wrapper.sh start"
fi

# PID file
if [[ -f "$PID_FILE" ]]; then
  PID="$(tr -d ' \t\n' < "$PID_FILE")"
  if kill -0 "$PID" 2>/dev/null; then
    ok "Wrapper PID file: $PID_FILE  (PID $PID is alive)"
  else
    warn "Wrapper PID file exists but PID $PID is not running (stale).
        → Remove with: rm -f $PID_FILE"
  fi
else
  info "No wrapper PID file at $PID_FILE (normal in foreground mode)"
fi

########################################
# 6. Port listening
########################################
section "Port ${PORT} (listening)"

LISTEN_ENTRY="$(ss -tlnp 2>/dev/null | grep ":${PORT} " || true)"
if [[ -n "$LISTEN_ENTRY" ]]; then
  ok "Port $PORT is OPEN and listening:"
  while IFS= read -r line; do info "  $line"; done <<< "$LISTEN_ENTRY"

  # Check whether it's bound only to localhost or to all interfaces
  if echo "$LISTEN_ENTRY" | grep -qE '^\s*LISTEN.*127\.0\.0\.1:'"${PORT}"'|^\s*LISTEN.*\[::1\]:'"${PORT}"; then
    if echo "$LISTEN_ENTRY" | grep -qE '0\.0\.0\.0:'"${PORT}"'|\[::\]:'"${PORT}"; then
      ok "Bound to both loopback and all interfaces (0.0.0.0 / [::]) — reachable from network"
    else
      warn "Server is listening on LOCALHOST ONLY (127.0.0.1 / ::1).
        → Windows VNC Viewer cannot reach this from the network!
        → Fix: start with  ./x0vnc-wrapper.sh start  (default has -localhost no)
        → Or:  X0VNC_LOCALHOST=no ./x0vnc-wrapper.sh start"
    fi
  else
    ok "Bound to all interfaces (0.0.0.0 / [::]) — reachable from network ✔"
  fi
else
  warn "Port $PORT is NOT listening right now.
        → Start x0vncserver first: ./x0vnc-wrapper.sh start"
fi

########################################
# 7. UFW firewall
########################################
section "Firewall (UFW)"

if command -v ufw >/dev/null 2>&1; then
  UFW_STATUS="$(ufw status 2>/dev/null | head -1 || true)"
  if echo "$UFW_STATUS" | grep -q "inactive"; then
    ok "UFW is inactive (no firewall blocking)"
  else
    info "UFW status: $UFW_STATUS"
    UFW_RULES="$(ufw status 2>/dev/null | grep -E "${PORT}|vnc|VNC" || true)"
    if [[ -n "$UFW_RULES" ]]; then
      ok "UFW rule for port $PORT found:"
      while IFS= read -r line; do info "  $line"; done <<< "$UFW_RULES"
    else
      warn "No UFW rule found for port $PORT.
        → To allow: sudo ufw allow ${PORT}/tcp
        → Or allow from specific subnet: sudo ufw allow from 192.168.0.0/24 to any port ${PORT}"
    fi
  fi
else
  info "UFW not installed — skipping firewall check."
fi

########################################
# 8. Local loopback connect test
########################################
section "Loopback Connection Test (port ${PORT})"

if command -v nc >/dev/null 2>&1; then
  if nc -z -w2 127.0.0.1 "$PORT" 2>/dev/null; then
    ok "localhost:${PORT} is reachable (TCP connect successful)"
  else
    warn "localhost:${PORT} is NOT reachable — server may not be running or port is blocked."
  fi
else
  info "nc (netcat) not available — skipping loopback test."
fi

########################################
# 9. IP / interface summary
########################################
section "Network Interfaces"

if command -v ip >/dev/null 2>&1; then
  info "All global IPv4 addresses:"
  while read -r iface addr; do
    printf "    %-12s %s\n" "$iface" "$addr"
  done < <(ip -o -4 addr show scope global | awk '{print $2, $4}' | sed 's#/.*##')

  # Suggested connection IP (route-based)
  SUGGESTED="$(ip route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]\+\).*/\1/p' | head -n1 || true)"
  if [[ -n "$SUGGESTED" ]]; then
    echo ""
    echo -e "  ${BOLD}Suggested Windows VNC address:  ${GREEN}${SUGGESTED}:${PORT}${NC}"
  fi
fi

########################################
# 10. Log file tail
########################################
section "Log File  ($LOG_FILE)"

if [[ -f "$LOG_FILE" ]]; then
  ERRORS="$(grep -iE 'error|fail|fatal|cannot|refused|already running' "$LOG_FILE" | tail -5 || true)"
  info "Last 10 lines:"
  tail -n 10 "$LOG_FILE" | while IFS= read -r line; do echo "    $line"; done
  if [[ -n "$ERRORS" ]]; then
    echo ""
    warn "Notable errors/warnings in log:"
    while IFS= read -r line; do echo -e "    ${RED}${line}${NC}"; done <<< "$ERRORS"
  fi
else
  info "No log file found at $LOG_FILE  (server has not been started yet)"
fi

########################################
# Summary
########################################
echo ""
echo -e "${BOLD}── Summary ──────────────────────────────────────────${NC}"
echo -e "  ${GREEN}✔ Passed : $PASS${NC}   ${YELLOW}⚠ Warnings: $WARN${NC}   ${RED}✘ Failed: $FAIL${NC}"
echo ""

if [[ $FAIL -gt 0 ]]; then
  exit 1
elif [[ $WARN -gt 0 ]]; then
  exit 2
else
  exit 0
fi
