# x0vnc-wrapper

A small Bash toolkit to start, stop and debug **TigerVNC's `x0vncserver`**, which shares the **desktop that is currently running** on a Linux machine (screen sharing) with a VNC viewer on another computer.

- **Host:** any Linux desktop running an **X11 (Xorg)** session
- **Client:** any VNC viewer (TigerVNC Viewer, RealVNC, Remmina, …) on Windows, macOS or Linux
- **Typical use:** both machines are on the same local network (LAN/Wi-Fi)

> **Example setup (what I use it for):** An Ubuntu 22.04 GNOME machine (X11 session) shares its screen with a Windows PC that runs TigerVNC Viewer, both on the same home network. The examples below use this setup, but nothing in the scripts depends on Ubuntu or Windows.

---

## Files

| File | Description |
| --- | --- |
| `x0vnc-wrapper.sh` | Main wrapper: `start` / `stop` / `status` / `ip` |
| `x0vnc-cleanup.sh` | Emergency stop: kills all of your `x0vncserver` / `X0tigervnc` processes and removes PID files |
| `x0vnc-troubleshoot.sh` | Diagnostics: checks binaries, session, display, password file, process, port, firewall and logs |

---

## Why `x0vncserver`?

TigerVNC can run in two modes:

- **Virtual session** (`vncserver :1`, …): starts a *separate* desktop, not the one on your monitor
- **Share the existing display**: `x0vncserver` mirrors the desktop you are logged into

This toolkit is for the **second** mode: the viewer sees exactly what is on the host's screen.

---

## Requirements

### X11 session

`x0vncserver` scrapes an X11 display. It does not work on Wayland.

```bash
echo $XDG_SESSION_TYPE   # must print "x11"
```

- `x11` ✅ works
- `wayland` ❌ log out, pick an Xorg session at the login screen (on Ubuntu: gear icon → **"Ubuntu on Xorg"**) and log in again

### Network

Meant for a **trusted** local network (LAN/Wi-Fi). For anything else, such as public Wi-Fi or access over the internet, use an **SSH tunnel** and never forward the VNC port on your router. See [Security](#security).

---

## Installation

On the host (Debian/Ubuntu package names):

```bash
sudo apt update
sudo apt install tigervnc-scraping-server tigervnc-tools
```

Get the scripts:

```bash
git clone <repo-url> x0vnc-wrapper
cd x0vnc-wrapper
chmod +x x0vnc-wrapper.sh x0vnc-cleanup.sh x0vnc-troubleshoot.sh
```

### Set a VNC password (once)

The scripts never set a password for you:

```bash
mkdir -p ~/.vnc
vncpasswd ~/.vnc/passwd
chmod 600 ~/.vnc/passwd
```

---

## Usage

### Start in the foreground (default)

The server runs in your terminal and logs go to the screen. **Ctrl+C** stops it cleanly.

```bash
./x0vnc-wrapper.sh start
```

After starting, the script prints the address to enter in the viewer:

```text
  ┌──────────────────────────────────────────────────┐
  │           VNC Viewer - connect with:             │
  │                                                  │
  │  Host/IP  : 192.168.0.125                        │
  │  Port     : 5900                                 │
  │  Address  : 192.168.0.125:5900                   │
  │                                                  │
  │  Password : the one set with vncpasswd           │
  └──────────────────────────────────────────────────┘
```

### Start in the background

The server runs detached (`nohup`) and the terminal is free again. Logs go to `~/.vnc/x0vncserver.log`.

```bash
./x0vnc-wrapper.sh start --background
```

### Stop / status (background mode)

```bash
./x0vnc-wrapper.sh stop
./x0vnc-wrapper.sh status
```

### Show the host's IP

```bash
./x0vnc-wrapper.sh ip              # auto-detect
./x0vnc-wrapper.sh ip --net wlan   # Wi-Fi interfaces only
```

---

## Connecting from the client

1. Open a VNC viewer on the other computer (in the example: **TigerVNC Viewer on Windows**)
2. Enter the address the script printed, e.g. `192.168.0.125:5900`
3. Enter the password you set with `vncpasswd`
4. Optional: save the connection in the viewer

---

## Configuration (CLI / environment)

Every setting can be passed as a CLI option **or** an environment variable. Precedence: CLI > ENV > default.

| Option | ENV | Default |
| --- | --- | --- |
| `--display` | `X0VNC_DISPLAY` | `$DISPLAY` or `:0` |
| `--port` | `X0VNC_PORT` | `5900` |
| `--listen` | `X0VNC_LISTEN` | `0.0.0.0` |
| `--localhost <yes\|no>` | `X0VNC_LOCALHOST` | `no` (all interfaces) |
| `--passwd-file` | `X0VNC_PASSWD_FILE` | `~/.vnc/passwd` |
| `--pid-file` | `X0VNC_PID_FILE` | `~/.vnc/x0vncserver.pid` |
| `--log-file` | `X0VNC_LOG_FILE` | `~/.vnc/x0vncserver.log` |
| `--x0vnc-bin` | `X0VNC_BIN` | auto-detect |
| `--force-wayland` | `X0VNC_FORCE_WAYLAND` | `0` |
| `--background` | `X0VNC_BACKGROUND` | `0` (foreground) |
| `--net <auto\|wlan\|lan\|iface>` | `X0VNC_NET` | `auto` |
| `--iface` | `X0VNC_IFACE` | (empty) |
| `--ip` | `X0VNC_IP` | (empty) |

`--net`, `--iface` and `--ip` only affect which IP address is **shown** in the connection hint. Which interfaces the server listens on is controlled by `--listen` and `--localhost`.

```bash
./x0vnc-wrapper.sh start --net wlan
./x0vnc-wrapper.sh start --net iface --iface wlp3s0
./x0vnc-wrapper.sh start --ip 192.168.0.125
./x0vnc-wrapper.sh start --background --port 5901
X0VNC_BACKGROUND=1 ./x0vnc-wrapper.sh start
```

Run `./x0vnc-wrapper.sh --help` for the full list.

---

## Cleanup (emergency stop)

Stops **all** `x0vncserver` / `X0tigervnc` processes of the current user and removes the PID files in `~/.vnc`, regardless of how the server was started:

```bash
./x0vnc-cleanup.sh              # SIGTERM, waits up to 3 s, then SIGKILL
./x0vnc-cleanup.sh --force      # SIGKILL right away
```

Useful when:

- Ctrl+C did not stop the server
- `stop` reports a stale PID
- several VNC processes are running at once

---

## Troubleshooting script

Checks everything at a glance:

```bash
./x0vnc-troubleshoot.sh
./x0vnc-troubleshoot.sh --port 5901   # check a different port
```

**Checks:**

| # | Check |
| --- | --- |
| 1 | Binaries present (`x0vncserver`, `vncpasswd`, `ip`, `ss`) |
| 2 | Session type (X11 or Wayland) |
| 3 | `$DISPLAY` set and X11 socket present |
| 4 | Password file exists, mode 600, not empty |
| 5 | VNC process running |
| 6 | Port listening (`ss`), and on which interfaces |
| 7 | UFW firewall rule for the port |
| 8 | TCP connect to `localhost:<port>` |
| 9 | All network IPs + suggested address for the viewer |
| 10 | Log file (last lines + highlighted errors) |

**Exit codes:**

- `0`: all good
- `2`: warnings only
- `1`: errors found (or invalid arguments)

---

## Security

Plain VNC is **not** a secure protocol. Know these limits before you use it:

- **Weak password scheme.** `VncAuth` only uses the first **8 characters** of the password, and its challenge-response scheme is old and easy to brute-force.
- **No encryption.** Screen content and keystrokes, including anything you type into the shared desktop, travel unencrypted over the network.
- **Open to the whole network by default.** The server listens on all interfaces (`0.0.0.0`). Anyone on the same network can try to connect.

**Recommendations:**

- Use it only on networks you trust, such as your home LAN, and stop the server when you are done.
- Use a password that is not used anywhere else.
- Restrict the firewall to your local subnet (see [Firewall](#firewall-ufw)).
- Never forward port 5900 on your router.
- On untrusted networks or over the internet, use an SSH tunnel (below).

### Connecting through an SSH tunnel

This encrypts the connection and keeps the VNC port closed to the network. The host needs an SSH server (`sudo apt install openssh-server`).

On the **host**, start the server on loopback only:

```bash
./x0vnc-wrapper.sh start --localhost yes
```

On the **client**, open the tunnel and keep the window open (OpenSSH is built into Windows 10/11, macOS and Linux):

```bash
ssh -L 5900:localhost:5900 <user>@<host-ip>
```

Then connect the VNC viewer to `localhost:5900`, not to the IP printed by the script. If port 5900 is already in use on the client, pick another local port, e.g. `ssh -L 5901:localhost:5900 …`, and connect to `localhost:5901`.

---

## Firewall (UFW)

If UFW is active, open the port only for your local subnet:

```bash
sudo ufw allow from 192.168.0.0/24 to any port 5900 proto tcp
```

Adjust `192.168.0.0/24` to your network. When you use an SSH tunnel, you do not need to open port 5900 at all; only SSH (port 22) has to be reachable.

---

## Common problems

### Black screen in the viewer

The host session is Wayland. Log out and choose an Xorg session (Ubuntu: **"Ubuntu on Xorg"**).

### `x0vncserver binary not found`

```bash
sudo apt install tigervnc-scraping-server tigervnc-tools
command -v x0vncserver   # verify
```

### `Password file not found`

```bash
mkdir -p ~/.vnc && vncpasswd ~/.vnc/passwd && chmod 600 ~/.vnc/passwd
```

### Server is running but the client cannot connect

```bash
./x0vnc-troubleshoot.sh   # shows port status, firewall and loopback test
```

### Stale PID / "Already running"

```bash
./x0vnc-cleanup.sh
```

### Several IPs / wrong IP shown

```bash
./x0vnc-wrapper.sh ip --net wlan
./x0vnc-wrapper.sh start --net iface --iface wlp3s0
```

---

## License

[MIT](LICENSE)
