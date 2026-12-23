#!/usr/bin/env bash
# x0vnc-wrapper.sh — manual start/stop wrapper for TigerVNC's x0vncserver
# Extended: can print/choose a suitable local IP (e.g., WLAN) via --net/--iface/--ip.
#
# Notes:
# - This script does NOT set the VNC password automatically (you said you'll do it manually).
# - Wayland self-test included (expects X11 for x0vncserver screen sharing).

set -Eeuo pipefail

########################################
# Defaults (override via ENV or CLI)
########################################
DEFAULT_CMD="start"
DEFAULT_DISPLAY="${DISPLAY:-:0}"
DEFAULT_PORT="5900"
DEFAULT_LISTEN="0.0.0.0"
DEFAULT_PASSWD_FILE="$HOME/.vnc/passwd"
DEFAULT_PID_FILE="$HOME/.vnc/x0vncserver.pid"
DEFAULT_LOG_FILE="$HOME/.vnc/x0vncserver.log"
DEFAULT_FORCE_WAYLAND="0"
DEFAULT_BACKGROUND="0"      # 0=foreground (default), 1=headless/nohup background
DEFAULT_LOCALHOST="no"      # no=listen on all interfaces (default), yes=loopback only

# New: local IP selection
DEFAULT_NET="auto"          # auto|wlan|lan|iface
DEFAULT_IFACE=""            # e.g. wlp3s0
DEFAULT_IP=""               # if user wants to force IP used in printed connection hint

########################################
# Helpers
########################################
ts() { date +"%Y-%m-%d %H:%M:%S%z"; }
info() { echo "[$(ts)] [INFO] $*"; }
warn() { echo "[$(ts)] [WARN] $*" >&2; }
err()  { echo "[$(ts)] [ERROR] $*" >&2; }

die() { err "$*"; exit 1; }

have_cmd() { command -v "$1" >/dev/null 2>&1; }

usage() {
  cat <<'EOF'
Usage:
  x0vnc-wrapper.sh [start|stop|status|ip] [options]

Commands:
  start                Start x0vncserver (default: foreground, Ctrl+C to stop)
  stop                 Stop x0vncserver using PID file (only useful in --background mode)
  status               Show status from PID file (only useful in --background mode)
  ip                   Print detected local IP (useful for Windows viewer)

Options (CLI overrides ENV; ENV overrides defaults):
  --display <DISPLAY>        X display to share (default: $DISPLAY or :0)
  --port <PORT>              RFB port (default: 5900)
  --listen <IP>              Listen address (default: 0.0.0.0)
  --passwd-file <PATH>       VNC password file (default: ~/.vnc/passwd)
  --pid-file <PATH>          PID file path (default: ~/.vnc/x0vncserver.pid)
  --log-file <PATH>          Log file path (default: ~/.vnc/x0vncserver.log)
  --x0vnc-bin <PATH|CMD>     x0vncserver binary/command (default: auto-detect)
  --force-wayland            Allow running even if session is Wayland (not recommended)
  --background               Run in background (nohup/headless); default is foreground
  --localhost <yes|no>       Pass -localhost flag to x0vncserver (default: no = all interfaces)

  --net <auto|wlan|lan|iface>  How to pick local IP for connection hint (default: auto)
  --iface <IFACE>              Interface name when --net iface (e.g., wlp3s0)
  --ip <IP>                     Force the IP shown in connection hint (skips detection)

  -h, --help                 Show help

ENV overrides (same names, all optional):
  X0VNC_DISPLAY
  X0VNC_PORT
  X0VNC_LISTEN
  X0VNC_PASSWD_FILE
  X0VNC_PID_FILE
  X0VNC_LOG_FILE
  X0VNC_BIN             (optional; path/command for x0vncserver binary)
  X0VNC_FORCE_WAYLAND   (0/1)
  X0VNC_BACKGROUND      (0/1)
  X0VNC_LOCALHOST       (yes/no)

  X0VNC_NET              (auto|wlan|lan|iface)
  X0VNC_IFACE
  X0VNC_IP

Examples:
  ./x0vnc-wrapper.sh start                          # foreground, Ctrl+C stops
  ./x0vnc-wrapper.sh start --background             # background/headless (nohup)
  ./x0vnc-wrapper.sh ip --net wlan
  ./x0vnc-wrapper.sh start --net wlan
  ./x0vnc-wrapper.sh start --net iface --iface wlp3s0
  ./x0vnc-wrapper.sh start --ip 192.168.1.23
EOF
}

########################################
# Resolve config with precedence:
# CLI > ENV > Default
########################################
CMD="${1:-$DEFAULT_CMD}"
case "$CMD" in
  start|stop|status|ip) shift || true ;;
  -h|--help) usage; exit 0 ;;
  *)
     if [[ "${CMD:-}" == --* || "${CMD:-}" == -* ]]; then
       CMD="start"
     else
       die "Unknown command: $CMD (expected start|stop|status|ip)"
     fi
     ;;
esac

DISPLAY_TO_SHARE="${X0VNC_DISPLAY:-$DEFAULT_DISPLAY}"
PORT="${X0VNC_PORT:-$DEFAULT_PORT}"
LISTEN="${X0VNC_LISTEN:-$DEFAULT_LISTEN}"
PASSWD_FILE="${X0VNC_PASSWD_FILE:-$DEFAULT_PASSWD_FILE}"
PID_FILE="${X0VNC_PID_FILE:-$DEFAULT_PID_FILE}"
LOG_FILE="${X0VNC_LOG_FILE:-$DEFAULT_LOG_FILE}"
X0VNC_SERVER_BIN="${X0VNC_BIN:-}"
FORCE_WAYLAND="${X0VNC_FORCE_WAYLAND:-$DEFAULT_FORCE_WAYLAND}"
BACKGROUND="${X0VNC_BACKGROUND:-$DEFAULT_BACKGROUND}"
LOCALHOST="${X0VNC_LOCALHOST:-$DEFAULT_LOCALHOST}"

NET_MODE="${X0VNC_NET:-$DEFAULT_NET}"
IFACE="${X0VNC_IFACE:-$DEFAULT_IFACE}"
FORCED_IP="${X0VNC_IP:-$DEFAULT_IP}"

# Parse CLI options
while [[ $# -gt 0 ]]; do
  case "$1" in
    --display)      DISPLAY_TO_SHARE="${2:?Missing value for --display}"; shift 2 ;;
    --port)         PORT="${2:?Missing value for --port}"; shift 2 ;;
    --listen)       LISTEN="${2:?Missing value for --listen}"; shift 2 ;;
    --passwd-file)  PASSWD_FILE="${2:?Missing value for --passwd-file}"; shift 2 ;;
    --pid-file)     PID_FILE="${2:?Missing value for --pid-file}"; shift 2 ;;
    --log-file)     LOG_FILE="${2:?Missing value for --log-file}"; shift 2 ;;
    --x0vnc-bin)    X0VNC_SERVER_BIN="${2:?Missing value for --x0vnc-bin}"; shift 2 ;;
    --force-wayland) FORCE_WAYLAND="1"; shift 1 ;;
    --background)   BACKGROUND="1"; shift 1 ;;
    --localhost)    LOCALHOST="${2:?Missing value for --localhost (yes|no)}"; shift 2 ;;

    --net)          NET_MODE="${2:?Missing value for --net}"; shift 2 ;;
    --iface)        IFACE="${2:?Missing value for --iface}"; shift 2 ;;
    --ip)           FORCED_IP="${2:?Missing value for --ip}"; shift 2 ;;

    -h|--help)      usage; exit 0 ;;
    *) die "Unknown option: $1 (use --help)" ;;
  esac
done

########################################
# Validation / self-tests
########################################
resolve_x0vncserver_bin() {
  local cand

  if [[ -n "$X0VNC_SERVER_BIN" ]]; then
    if [[ "$X0VNC_SERVER_BIN" == */* ]]; then
      [[ -x "$X0VNC_SERVER_BIN" ]] || die "Configured --x0vnc-bin is not executable: $X0VNC_SERVER_BIN"
      return 0
    fi
    have_cmd "$X0VNC_SERVER_BIN" || die "Configured --x0vnc-bin not found in PATH: $X0VNC_SERVER_BIN"
    X0VNC_SERVER_BIN="$(command -v "$X0VNC_SERVER_BIN")"
    return 0
  fi

  local candidates=(
    x0vncserver
    x0tigervncserver
    X0tigervnc
    /usr/libexec/x0vncserver
    /usr/lib/tigervnc/x0vncserver
  )
  for cand in "${candidates[@]}"; do
    if [[ "$cand" == */* ]]; then
      if [[ -x "$cand" ]]; then
        X0VNC_SERVER_BIN="$cand"
        return 0
      fi
    elif have_cmd "$cand"; then
      X0VNC_SERVER_BIN="$(command -v "$cand")"
      return 0
    fi
  done

  die "x0vncserver binary not found.
TigerVNC can be installed without screen-scraping support.
Install the required package(s):
  sudo apt install tigervnc-scraping-server tigervnc-tools
Then verify:
  command -v x0vncserver"
}

ensure_prereqs() {
  resolve_x0vncserver_bin
  have_cmd ip || die "'ip' command not found (iproute2)."

  # Wayland self-test
  local sess="${XDG_SESSION_TYPE:-unknown}"
  if [[ "$sess" == "wayland" && "$FORCE_WAYLAND" != "1" ]]; then
    die "Session is Wayland (XDG_SESSION_TYPE=wayland). x0vncserver typically won't work. Log in with 'Ubuntu on Xorg' or pass --force-wayland."
  fi
  if [[ "$sess" == "unknown" ]]; then
    warn "XDG_SESSION_TYPE not set; cannot reliably self-test Wayland/X11."
  else
    info "Session type: $sess"
  fi

  [[ "$PORT" =~ ^[0-9]+$ ]] || die "Invalid port: $PORT"
  (( PORT >= 1 && PORT <= 65535 )) || die "Port out of range: $PORT"
  [[ -n "$DISPLAY_TO_SHARE" ]] || die "Empty display value"

  case "$NET_MODE" in
    auto|wlan|lan|iface) ;;
    *) die "Invalid --net value '$NET_MODE' (use auto|wlan|lan|iface)" ;;
  esac
  if [[ "$NET_MODE" == "iface" && -z "$IFACE" ]]; then
    die "--net iface requires --iface <IFACE> (e.g. --iface wlp3s0)"
  fi
}

ensure_password_file_exists() {
  # You said you'll set the password manually; we just validate existence.
  if [[ ! -f "$PASSWD_FILE" ]]; then
    die "Password file not found: $PASSWD_FILE
Create it manually:
  mkdir -p ~/.vnc
  vncpasswd ~/.vnc/passwd
  chmod 600 ~/.vnc/passwd"
  fi
  chmod 600 "$PASSWD_FILE" || true
}

pid_is_running() {
  local pid="$1"
  [[ -n "$pid" ]] && kill -0 "$pid" >/dev/null 2>&1
}

read_pid() {
  [[ -f "$PID_FILE" ]] || return 1
  tr -d ' \t\n' < "$PID_FILE"
}

########################################
# IP detection
########################################
# Print all global IPv4s (iface ip)
list_global_ipv4s() {
  ip -o -4 addr show scope global | awk '{print $2, $4}' | sed 's#/.*##'
}

# Find IP by interface name (single)
ip_for_iface() {
  local iface="$1"
  ip -o -4 addr show dev "$iface" scope global 2>/dev/null | awk '{print $4}' | sed 's#/.*##' | head -n 1
}

# Choose interface by mode (wlan/lan/auto) then resolve IP
detect_local_ip() {
  if [[ -n "$FORCED_IP" ]]; then
    echo "$FORCED_IP"
    return 0
  fi

  if [[ "$NET_MODE" == "iface" ]]; then
    local ipx
    ipx="$(ip_for_iface "$IFACE")"
    [[ -n "$ipx" ]] || die "No IPv4 found on interface '$IFACE'. Check: ip -br addr"
    echo "$ipx"
    return 0
  fi

  # Helper: choose interface by name heuristics + state UP
  local ifaces=()
  while read -r name _; do
    ifaces+=("$name")
  done < <(ip -br link show up | awk '{print $1}')

  local candidates=()
  case "$NET_MODE" in
    wlan)
      # common wifi prefixes: wl, wlan
      for n in "${ifaces[@]}"; do
        [[ "$n" == wl* || "$n" == wlan* ]] && candidates+=("$n")
      done
      ;;
    lan)
      # common wired prefixes: en, eth
      for n in "${ifaces[@]}"; do
        [[ "$n" == en* || "$n" == eth* ]] && candidates+=("$n")
      done
      ;;
    auto)
      # Prefer route-based source IP (most accurate)
      local src
      src="$(ip route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]\+\).*/\1/p' | head -n 1)"
      if [[ -n "$src" ]]; then
        echo "$src"
        return 0
      fi
      # fallback: take first UP iface with a global IPv4
      candidates=("${ifaces[@]}")
      ;;
  esac

  # Resolve candidates to IPs
  local ips=()
  local n ipx
  for n in "${candidates[@]}"; do
    ipx="$(ip_for_iface "$n")"
    [[ -n "$ipx" ]] && ips+=("$n:$ipx")
  done

  if [[ "${#ips[@]}" -eq 0 ]]; then
    die "Could not detect a suitable IP (mode=$NET_MODE).
Try:
  $0 ip
  $0 ip --net wlan
  $0 start --net iface --iface <IFACE>
Or force it:
  $0 start --ip <IP>"
  fi

  if [[ "${#ips[@]}" -gt 1 ]]; then
    warn "Multiple candidate IPs found for mode=$NET_MODE:"
    for x in "${ips[@]}"; do warn "  $x"; done
    die "Please specify one explicitly with --net iface --iface <IFACE> or --ip <IP>."
  fi

  echo "${ips[0]#*:}"
}

########################################
# Commands
########################################
do_start() {
  ensure_prereqs
  ensure_password_file_exists
  mkdir -p "$(dirname "$PID_FILE")"
  mkdir -p "$(dirname "$LOG_FILE")"

  local existing_pid=""
  if existing_pid="$(read_pid 2>/dev/null)"; then
    if pid_is_running "$existing_pid"; then
      die "Already running (PID $existing_pid). Use: $0 status | $0 stop"
    else
      warn "Stale PID file found (PID $existing_pid not running). Removing $PID_FILE"
      rm -f "$PID_FILE"
    fi
  fi

  local local_ip
  local_ip="$(detect_local_ip)"

  info "Starting x0vncserver with:"
  info "  display      = $DISPLAY_TO_SHARE"
  info "  server_bin   = $X0VNC_SERVER_BIN"
  info "  listen       = $LISTEN"
  info "  port         = $PORT"
  info "  passwd_file  = $PASSWD_FILE"
  info "  pid_file     = $PID_FILE"
  info "  log_file     = $LOG_FILE"
  info "  net_mode     = $NET_MODE"
  [[ -n "$IFACE" ]] && info "  iface        = $IFACE"
  [[ -n "$FORCED_IP" ]] && info "  forced_ip    = $FORCED_IP"
  info "  localhost    = $LOCALHOST"
  info "  mode         = $([ "$BACKGROUND" = "1" ] && echo background || echo foreground)"

  # ── FOREGROUND mode (default) ─────────────────────────────────────────────
  # Run attached to the terminal; Ctrl+C / terminal close stops the server.
  # x0vncserver is a Perl wrapper that spawns X0tigervnc as a child and exits.
  # We track the real X0tigervnc PID via its own PID file and wait on it directly.
  if [[ "$BACKGROUND" != "1" ]]; then
    local fg_tigervnc_pidfile
    fg_tigervnc_pidfile="$(dirname "$PID_FILE")/$(hostname):${PORT}.pid"

    # Remove stale TigerVNC PID file before starting
    if [[ -f "$fg_tigervnc_pidfile" ]]; then
      local old_pid
      old_pid="$(tr -d ' \t\n' < "$fg_tigervnc_pidfile")"
      if ! kill -0 "$old_pid" 2>/dev/null; then
        warn "Removing stale TigerVNC PID file: $fg_tigervnc_pidfile"
        rm -f "$fg_tigervnc_pidfile"
      fi
    fi

    "$X0VNC_SERVER_BIN" \
      -display "$DISPLAY_TO_SHARE" \
      -rfbport "$PORT" \
      -interface "$LISTEN" \
      -localhost "$LOCALHOST" \
      -PasswordFile "$PASSWD_FILE" \
      -SecurityTypes VncAuth &
    local wrapper_pid="$!"

    # Wait for X0tigervnc's own PID file (up to 3s)
    local fg_real_pid=""
    local i
    for i in {1..30}; do
      sleep 0.1
      if [[ -f "$fg_tigervnc_pidfile" ]]; then
        fg_real_pid="$(tr -d ' \t\n' < "$fg_tigervnc_pidfile")"
        break
      fi
    done

    if [[ -z "$fg_real_pid" ]]; then
      fg_real_pid="$(pgrep -f "X0tigervnc.*-rfbport $PORT" 2>/dev/null | head -n1 || true)"
    fi

    if [[ -z "$fg_real_pid" ]]; then
      wait "$wrapper_pid" 2>/dev/null || true
      die "x0vncserver did not start. Check logs: $LOG_FILE"
    fi

    cleanup_fg() {
      echo ""
      info "Stopping x0vncserver (PID $fg_real_pid)..."
      kill "$fg_real_pid" 2>/dev/null || true
      # Give it up to 2s to exit cleanly
      local j
      for j in {1..20}; do
        kill -0 "$fg_real_pid" 2>/dev/null || break
        sleep 0.1
      done
      kill -0 "$fg_real_pid" 2>/dev/null && kill -9 "$fg_real_pid" 2>/dev/null || true
      wait "$wrapper_pid" 2>/dev/null || true
      rm -f "$fg_tigervnc_pidfile"
      info "Stopped."
    }
    trap 'cleanup_fg; trap - EXIT; exit 0' INT TERM
    trap 'cleanup_fg' EXIT

    info "Running (PID $fg_real_pid) — press Ctrl+C to stop."
    echo ""
    echo "  ┌─────────────────────────────────────────────────┐"
    echo "  │           VNC Viewer (Windows) — connect with:  │"
    echo "  │                                                  │"
    printf "  │  Host/IP  : %-36s│\n" "${local_ip}"
    printf "  │  Port     : %-36s│\n" "${PORT}"
    printf "  │  Address  : %-36s│\n" "${local_ip}:${PORT}"
    echo "  │                                                  │"
    echo "  │  Password : see ~/.vnc/passwd (set via vncpasswd)│"
    echo "  └─────────────────────────────────────────────────┘"
    echo ""
    # Poll until X0tigervnc exits (it's not a direct child of this shell)
    while kill -0 "$fg_real_pid" 2>/dev/null; do
      sleep 0.5
    done
    trap - INT TERM EXIT
    info "Server exited."
    rm -f "$fg_tigervnc_pidfile" 2>/dev/null || true
    return 0
  fi

  # ── BACKGROUND / headless mode (--background) ─────────────────────────────
  # x0vncserver is a Perl wrapper that spawns the real X0tigervnc child and
  # writes its own PID file at ~/.vnc/<hostname>:<port>.pid.
  # We launch it detached, then read TigerVNC's own PID file for reliable tracking.
  local tigervnc_pidfile
  tigervnc_pidfile="$(dirname "$PID_FILE")/$(hostname):${PORT}.pid"

  # Remove stale TigerVNC PID file before starting (avoids "already running" error)
  if [[ -f "$tigervnc_pidfile" ]]; then
    local old_tvnc_pid
    old_tvnc_pid="$(tr -d ' \t\n' < "$tigervnc_pidfile")"
    if ! kill -0 "$old_tvnc_pid" 2>/dev/null; then
      warn "Removing stale TigerVNC PID file: $tigervnc_pidfile (PID $old_tvnc_pid not running)"
      rm -f "$tigervnc_pidfile"
    fi
  fi

  nohup "$X0VNC_SERVER_BIN" \
    -display "$DISPLAY_TO_SHARE" \
    -rfbport "$PORT" \
    -interface "$LISTEN" \
    -localhost "$LOCALHOST" \
    -PasswordFile "$PASSWD_FILE" \
    -SecurityTypes VncAuth \
    >>"$LOG_FILE" 2>&1 &

  # Wait for TigerVNC's own PID file to appear (up to 3s)
  local real_pid=""
  local attempts=0
  while [[ $attempts -lt 30 ]]; do
    sleep 0.1
    if [[ -f "$tigervnc_pidfile" ]]; then
      real_pid="$(tr -d ' \t\n' < "$tigervnc_pidfile")"
      break
    fi
    attempts=$((attempts + 1))
  done

  if [[ -z "$real_pid" ]]; then
    # Fallback: find by port
    real_pid="$(pgrep -f "X0tigervnc.*-rfbport $PORT" 2>/dev/null | head -n1 || true)"
  fi

  if [[ -z "$real_pid" ]]; then
    die "x0vncserver did not start successfully. Check logs: $LOG_FILE"
  fi

  echo "$real_pid" > "$PID_FILE"

  info "Started (PID $real_pid)."
  echo ""
  echo "  ┌─────────────────────────────────────────────────┐"
  echo "  │           VNC Viewer (Windows) — connect with:  │"
  echo "  │                                                  │"
  printf "  │  Host/IP  : %-36s│\n" "${local_ip}"
  printf "  │  Port     : %-36s│\n" "${PORT}"
  printf "  │  Address  : %-36s│\n" "${local_ip}:${PORT}"
  echo "  │                                                  │"
  echo "  │  Password : see ~/.vnc/passwd (set via vncpasswd)│"
  echo "  └─────────────────────────────────────────────────┘"
  echo ""
  info "Logs: $LOG_FILE"
}

do_status() {
  local pid=""
  if ! pid="$(read_pid 2>/dev/null)"; then
    info "Not running (no PID file: $PID_FILE)."
    exit 0
  fi

  if pid_is_running "$pid"; then
    info "Running (PID $pid)."
    info "Tail logs: tail -n 50 '$LOG_FILE'"
  else
    warn "Not running, but PID file exists (PID $pid)."
    warn "Remove stale PID file: rm -f '$PID_FILE'"
    exit 1
  fi
}

do_stop() {
  local pid=""

  # Try PID file first
  if pid="$(read_pid 2>/dev/null)" && pid_is_running "$pid"; then
    info "Stopping PID $pid ..."
    kill "$pid" || true
    for _ in {1..20}; do
      if ! pid_is_running "$pid"; then
        rm -f "$PID_FILE"
        info "Stopped."
        return 0
      fi
      sleep 0.1
    done
    warn "Process still running; sending SIGKILL."
    kill -9 "$pid" || true
    rm -f "$PID_FILE"
    info "Stopped (SIGKILL)."
    return 0
  fi

  # PID file missing or stale — fall back to pgrep
  rm -f "$PID_FILE" 2>/dev/null || true
  local pgrep_pids=()
  mapfile -t pgrep_pids < <(pgrep -f 'X0tigervnc|x0vncserver' 2>/dev/null || true)
  if [[ ${#pgrep_pids[@]} -eq 0 ]]; then
    info "Not running (no PID file and no matching process found)."
    exit 0
  fi

  info "No PID file — found ${#pgrep_pids[*]} process(es) via pgrep; stopping..."
  for p in "${pgrep_pids[@]}"; do
    kill "$p" 2>/dev/null || true
  done
  sleep 0.5
  # SIGKILL any survivors
  for p in "${pgrep_pids[@]}"; do
    if pid_is_running "$p"; then
      kill -9 "$p" 2>/dev/null || true
    fi
  done
  info "Stopped."
}

do_ip() {
  have_cmd ip || die "'ip' command not found (iproute2)."
  if [[ -n "$FORCED_IP" ]]; then
    echo "$FORCED_IP"
    exit 0
  fi

  # For ip command, be more forgiving (don't require x0vncserver)
  case "$NET_MODE" in
    auto|wlan|lan|iface) ;;
    *) die "Invalid --net value '$NET_MODE' (use auto|wlan|lan|iface)" ;;
  esac
  if [[ "$NET_MODE" == "iface" && -z "$IFACE" ]]; then
    die "--net iface requires --iface <IFACE>"
  fi

  if [[ "$NET_MODE" == "iface" ]]; then
    ip_for_iface "$IFACE" || true
    exit 0
  fi

  # Print all candidates with iface names (user can decide)
  info "All global IPv4 addresses (iface ip):"
  list_global_ipv4s | while read -r a b; do echo "$a $b"; done

  info "Suggested IP for mode=$NET_MODE:"
  detect_local_ip
}

########################################
# Main
########################################
case "$CMD" in
  start)  do_start ;;
  stop)   do_stop ;;
  status) do_status ;;
  ip)     do_ip ;;
  *) die "Unexpected command: $CMD" ;;
esac
