# x0vnc-wrapper (Ubuntu 22.04 GNOME → Windows VNC Viewer)

Ein Bash-Wrapper-Toolkit, um **TigerVNC `x0vncserver`** manuell zu starten/stoppen und dabei **den aktuell laufenden Desktop** (Screen Sharing) zu teilen.

- **Ziel:** Windows (TigerVNC Viewer) verbindet sich im selben LAN/WLAN mit Ubuntu und sieht **genau den laufenden Bildschirm**.
- **Getestetes Setup:** Ubuntu **22.04** mit **GNOME**, Session **X11** (Xorg).

---

## Dateien im Repo

| Datei | Beschreibung |
|---|---|
| `x0vnc-wrapper.sh` | Haupt-Wrapper: start / stop / status / ip |
| `x0vnc-cleanup.sh` | Notfall-Stopp: beendet alle laufenden VNC-Prozesse und räumt PID-Dateien auf |
| `x0vnc-troubleshoot.sh` | Diagnose-Skript: prüft Port, Firewall, Prozess, Display, Passwortdatei u. v. m. |

---

## Warum `x0vncserver`?

TigerVNC hat zwei grundsätzliche Modi:

- **Virtuelle Sitzung** (`vncserver :1` …): eigener Desktop (nicht dein lokaler Monitor)
- **Aktuellen Bildschirm teilen** (**Variante 2**): `x0vncserver` teilt das **existierende Display**

Dieses Repo ist für **Variante 2**.

---

## Vorbedingungen

### X11 (Xorg) ist Pflicht

```bash
echo $XDG_SESSION_TYPE   # muss "x11" ausgeben
```

- `x11` ✅ → funktioniert
- `wayland` ❌ → Abmelden → Login-Zahnrad → **"Ubuntu on Xorg"** → einloggen

### Netzwerk
Am einfachsten im selben LAN/WLAN. Für externen Zugriff: **SSH-Tunnel** empfohlen, kein Port-Forwarding.

---

## Installation (Ubuntu)

```bash
sudo apt update
sudo apt install tigervnc-scraping-server tigervnc-tools
```

Skripte ausführbar machen:
```bash
chmod +x x0vnc-wrapper.sh x0vnc-cleanup.sh x0vnc-troubleshoot.sh
```

---

## VNC Passwort setzen (einmalig, manuell)

```bash
mkdir -p ~/.vnc
vncpasswd ~/.vnc/passwd
chmod 600 ~/.vnc/passwd
```

---

## Nutzung

### Start — Foreground (Standard)

Der Server läuft im Terminal, Logs erscheinen direkt auf dem Bildschirm.  
**CTRL+C** beendet den Server sauber.

```bash
./x0vnc-wrapper.sh start
```

Ausgabe nach dem Start:

```
  ┌─────────────────────────────────────────────────┐
  │           VNC Viewer (Windows) — connect with:  │
  │                                                  │
  │  Host/IP  : 192.168.0.125                        │
  │  Port     : 5900                                 │
  │  Address  : 192.168.0.125:5900                   │
  │                                                  │
  │  Password : see ~/.vnc/passwd (set via vncpasswd)│
  └─────────────────────────────────────────────────┘
```

### Start — Background (Headless)

Der Server läuft im Hintergrund (nohup), das Terminal ist danach wieder frei.

```bash
./x0vnc-wrapper.sh start --background
```

### Stop (nur Background-Modus)

```bash
./x0vnc-wrapper.sh stop
```

### Status (nur Background-Modus)

```bash
./x0vnc-wrapper.sh status
```

### IP anzeigen

```bash
./x0vnc-wrapper.sh ip              # automatisch
./x0vnc-wrapper.sh ip --net wlan   # nur WLAN-IPs
```

---

## Cleanup (Notfall-Stopp)

Beendet **alle** laufenden VNC-Prozesse und räumt alle PID-Dateien auf — unabhängig vom Modus:

```bash
./x0vnc-cleanup.sh              # SIGTERM, wartet bis zu 3 Sek., dann SIGKILL
./x0vnc-cleanup.sh --force      # sofort SIGKILL
```

Nützlich wenn:
- CTRL+C nicht reagiert hat
- Der Server im Hintergrund lief und `stop` einen stale PID meldet
- Mehrere VNC-Prozesse gleichzeitig laufen

---

## Diagnose / Troubleshoot

Das Diagnose-Skript prüft alles auf einen Blick:

```bash
./x0vnc-troubleshoot.sh
./x0vnc-troubleshoot.sh --port 5901   # anderen Port prüfen
```

**Geprüft wird:**

| # | Check |
|---|---|
| 1 | Binaries vorhanden (`x0vncserver`, `vncpasswd`, `ip`, `ss`) |
| 2 | Session-Typ (X11 oder Wayland?) |
| 3 | `$DISPLAY` gesetzt und X11-Socket vorhanden? |
| 4 | Passwortdatei: existiert, Rechte 600, nicht leer? |
| 5 | VNC-Prozess läuft? |
| 6 | Port lauscht (`ss`)? |
| 7 | UFW-Firewall-Regel für den Port? |
| 8 | TCP-Loopback-Connect auf `localhost:5900`? |
| 9 | Alle Netzwerk-IPs + empfohlene Windows-Adresse |
| 10 | Log-Datei (letzte Zeilen + hervorgehobene Fehler) |

**Exit-Codes:**
- `0` — alles OK
- `2` — Warnungen vorhanden (aber kein harter Fehler)
- `1` — Fehler gefunden

---

## Windows Setup

1. **TigerVNC Viewer** installieren / öffnen
2. Adresse eingeben, die das Skript ausgibt, z. B.: `192.168.0.125:5900`
3. Passwort eingeben (das aus `vncpasswd` gesetzte)
4. Optional: Verbindung im Viewer speichern

---

## Konfiguration (CLI / ENV)

Alle Werte sind per CLI-Option **oder** Umgebungsvariable setzbar (Priorität: CLI > ENV > Default):

| Option | ENV | Default |
|---|---|---|
| `--display` | `X0VNC_DISPLAY` | `$DISPLAY` oder `:0` |
| `--port` | `X0VNC_PORT` | `5900` |
| `--listen` | `X0VNC_LISTEN` | `0.0.0.0` |
| `--passwd-file` | `X0VNC_PASSWD_FILE` | `~/.vnc/passwd` |
| `--pid-file` | `X0VNC_PID_FILE` | `~/.vnc/x0vncserver.pid` |
| `--log-file` | `X0VNC_LOG_FILE` | `~/.vnc/x0vncserver.log` |
| `--x0vnc-bin` | `X0VNC_BIN` | auto-detect |
| `--force-wayland` | `X0VNC_FORCE_WAYLAND` | `0` |
| `--background` | `X0VNC_BACKGROUND` | `0` (Foreground) |
| `--net` | `X0VNC_NET` | `auto` |
| `--iface` | `X0VNC_IFACE` | (leer) |
| `--ip` | `X0VNC_IP` | (leer) |

```bash
./x0vnc-wrapper.sh start --net wlan
./x0vnc-wrapper.sh start --net iface --iface wlp3s0
./x0vnc-wrapper.sh start --ip 192.168.0.125
./x0vnc-wrapper.sh start --background --port 5901
X0VNC_BACKGROUND=1 ./x0vnc-wrapper.sh start
```

---

## Firewall (UFW)

Wenn UFW aktiv ist, Port freigeben (am besten nur fürs LAN/Subnetz):

```bash
sudo ufw allow from 192.168.0.0/24 to any port 5900 proto tcp
# oder offen für alle (weniger sicher):
sudo ufw allow 5900/tcp
```

---

## Häufige Probleme

### Schwarzer Bildschirm im Viewer
Session ist Wayland → Abmelden → Login-Zahnrad → **"Ubuntu on Xorg"** → einloggen

### `x0vncserver not found`
```bash
sudo apt install tigervnc-scraping-server tigervnc-tools
command -v x0vncserver   # Prüfen
```

### `Password file not found`
```bash
mkdir -p ~/.vnc && vncpasswd ~/.vnc/passwd && chmod 600 ~/.vnc/passwd
```

### Server startet, aber Port ist nicht erreichbar
```bash
./x0vnc-troubleshoot.sh   # zeigt Port-Status, Firewall und Loopback-Test
```

### Stale PID / "already running"-Fehler
```bash
./x0vnc-cleanup.sh        # räumt alles auf
```

### Mehrere WLAN-IPs / falsche IP
```bash
./x0vnc-wrapper.sh ip --net wlan
./x0vnc-wrapper.sh start --net iface --iface wlp3s0
```



---

## Lizenz

[MIT](LICENSE)
