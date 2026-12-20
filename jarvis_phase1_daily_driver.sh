#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v4.0 // PHASE 1 DAILY-DRIVER UPGRADE
#
# Fixes all Tier 1 daily-driver blockers & upgrades the Radial App Hub:
#   1. Polkit GUI Auth Agent (polkit-kde-agent) -> clean password prompts
#   2. XDG Desktop Portals (wlr + gtk) + sway-portals.conf + XWayland -> screen
#      sharing (Meet/Discord/OBS) & native dark file pickers
#   3. USB & Phone Auto-Mounting (udiskie + gvfs + gvfs-mtp) with notifications
#   4. Power, Battery & Auto-Sleep (upower + swayidle) + laptop Battery Pill
#   5. Bluetooth stack (bluez + bluez-utils) + Quick Settings Bluetooth card
#   6. Inline Wi-Fi Password UI right inside Quick Settings (no terminal nmtui)
#   7. GPU Auto-Detect (/usr/local/bin/jarvis-os-session): VirtualBox software
#      rendering in VMs, full hardware GPU acceleration on bare metal
#   8. Dynamic Auto-Discovering Smartwatch Radial App Hub + Live Search Bar +
#      Pages + Running-App Dots + Safe Shutdown/Restart/Logout Confirmation
#   9. CPU-Saving Arc Reactor Canvas Pause whenever app windows cover desktop
# ==============================================================================
set -euo pipefail

JARVIS_HOME="$HOME/.jarvis-os"
JARVIS_DATA="$HOME/.local/share/jarvis"
JARVIS_CFG="$HOME/.config/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"
BIN_DIR="$HOME/.local/bin"

echo ""
echo "=============================================================="
echo "   J.A.R.V.I.S  O S  v4.0  //  PHASE 1 DAILY-DRIVER UPGRADE   "
echo "=============================================================="
echo ""

echo "[1/7] Installing Tier 1 daily-driver system packages..."
sudo pacman -S --noconfirm --needed \
  polkit-kde-agent \
  xdg-desktop-portal xdg-desktop-portal-wlr xdg-desktop-portal-gtk \
  xorg-xwayland \
  udiskie gvfs gvfs-mtp \
  bluez bluez-utils \
  swayidle upower \
  networkmanager jq

echo "[2/7] Enabling Bluetooth & UPower system services..."
sudo systemctl enable --now bluetooth.service || true
sudo systemctl enable --now upower.service || true

echo "[3/7] Configuring XDG Desktop Portals for Sway (screen sharing & dark pickers)..."
mkdir -p "$HOME/.config/xdg-desktop-portal" "$QS_DIR" "$BIN_DIR" "$JARVIS_CFG" "$JARVIS_DATA"
cat <<'EOF' > "$HOME/.config/xdg-desktop-portal/sway-portals.conf"
[preferred]
default=wlr;gtk
EOF

echo "[4/7] Installing GPU Auto-Detect session launcher (/usr/local/bin/jarvis-os-session)..."
cat <<'EOF' | sudo tee /usr/local/bin/jarvis-os-session >/dev/null
#!/usr/bin/env bash
export XDG_CURRENT_DESKTOP=sway
export XDG_SESSION_TYPE=wayland
export MOZ_ENABLE_WAYLAND=1
export QT_QPA_PLATFORM=wayland
export QT_QPA_PLATFORMTHEME=qt6ct
export GTK_THEME=Adwaita:dark

# Auto-detect VM vs real bare-metal GPU
VIRT_TYPE="$(systemd-detect-virt 2>/dev/null || echo none)"
if [[ "$VIRT_TYPE" != "none" && -n "$VIRT_TYPE" ]]; then
  export WLR_RENDERER=pixman
  export WLR_RENDERER_ALLOW_SOFTWARE=1
  export WLR_NO_HARDWARE_CURSORS=1
  export WLR_DRM_NO_ATOMIC=1
  export LIBGL_ALWAYS_SOFTWARE=1
fi

exec sway -d > /tmp/jarvis-sway.log 2>&1
EOF
sudo chmod +x /usr/local/bin/jarvis-os-session

echo "[5/7] Installing JARVIS OS helper scripts (Wi-Fi connector, Bluetooth helper, toggles)..."
cat <<'EOF' > "$BIN_DIR/jarvis-apps"
#!/usr/bin/env bash
date +%s%N > /tmp/jarvis_apps_toggle
EOF
cat <<'EOF' > "$BIN_DIR/jarvis-settings"
#!/usr/bin/env bash
date +%s%N > /tmp/jarvis_settings_toggle
EOF
chmod +x "$BIN_DIR/jarvis-apps" "$BIN_DIR/jarvis-settings"
date +%s%N > /tmp/jarvis_apps_toggle
date +%s%N > /tmp/jarvis_settings_toggle

cat <<'WIFI_EOF' > "$BIN_DIR/jarvis-wifi-connect"
#!/usr/bin/env bash
# Safe Wi-Fi connector for JARVIS OS Quick Settings (no shell-injection quoting bugs)
SSID="${1:-}"
PASS="${2:-}"
[[ -n "$SSID" ]] || { echo "No network selected"; exit 1; }
if [[ -n "$PASS" ]]; then
  if nmcli device wifi connect "$SSID" password "$PASS" >/dev/null 2>&1; then
    notify-send "JARVIS Wi-Fi" "Connected to $SSID" 2>/dev/null || true
    echo "Connected to $SSID"
  else
    nmcli connection delete "$SSID" >/dev/null 2>&1 || true
    echo "Connection failed (check password)"
    exit 1
  fi
else
  if nmcli connection up "$SSID" >/dev/null 2>&1 || nmcli device wifi connect "$SSID" >/dev/null 2>&1; then
    notify-send "JARVIS Wi-Fi" "Connected to $SSID" 2>/dev/null || true
    echo "Connected to $SSID"
  else
    echo "Connection failed"
    exit 1
  fi
fi
WIFI_EOF
chmod +x "$BIN_DIR/jarvis-wifi-connect"

cat <<'BT_EOF' > "$BIN_DIR/jarvis-bt-helper"
#!/usr/bin/env python3
"""Safe Bluetooth JSON status & control helper for JARVIS OS Quick Settings."""
import json
import shutil
import subprocess
import sys


def run_bt(*args, timeout=4.0):
    try:
        p = subprocess.run(["bluetoothctl", *args], capture_output=True, text=True, timeout=timeout)
        return p.returncode == 0, p.stdout + p.stderr
    except Exception as err:
        return False, str(err)


def get_status():
    if not shutil.which("bluetoothctl"):
        return {"available": False, "powered": False, "devices": []}
    ok, out = run_bt("show")
    if not ok or "No default controller available" in out:
        return {"available": False, "powered": False, "devices": []}
    powered = ("Powered: yes" in out)
    devices = []
    if powered:
        _, dev_out = run_bt("devices")
        _, conn_out = run_bt("devices", "Connected")
        connected_macs = set()
        for line in conn_out.splitlines():
            parts = line.strip().split(" ", 2)
            if len(parts) >= 2 and parts[0] == "Device":
                connected_macs.add(parts[1])
        for line in dev_out.splitlines():
            parts = line.strip().split(" ", 2)
            if len(parts) >= 3 and parts[0] == "Device":
                mac, name = parts[1], parts[2].strip()
                devices.append({"mac": mac, "name": name, "connected": mac in connected_macs})
        devices.sort(key=lambda d: (not d["connected"], d["name"].lower()))
    return {"available": True, "powered": powered, "devices": devices[:6]}


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
    if cmd == "status":
        print(json.dumps(get_status()))
    elif cmd == "on":
        run_bt("power", "on")
    elif cmd == "off":
        run_bt("power", "off")
    elif cmd == "scan":
        run_bt("--timeout", "5", "scan", "on", timeout=7.0)
    elif cmd == "connect" and len(sys.argv) > 2:
        mac = sys.argv[2]
        run_bt("trust", mac)
        run_bt("connect", mac, timeout=10.0)
    elif cmd == "disconnect" and len(sys.argv) > 2:
        run_bt("disconnect", sys.argv[2], timeout=6.0)


if __name__ == "__main__":
    main()
BT_EOF
chmod +x "$BIN_DIR/jarvis-bt-helper"

echo "[6/7] Deploying JARVIS OS v4.0 Quickshell HUD (Dynamic Radial Hub + Quick Settings + CPU Saver)..."
cat <<'JARVIS_QML_EOF' > "$QS_DIR/shell.qml"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// ============================================================================
//  J.A.R.V.I.S  O S  v4.0  //  PHASE 1 DAILY-DRIVER SHELL
//  - CPU-Saving Arc Reactor Desktop Layer (auto-pauses when windows are open!)
//  - Friendly Top Bar (Hand Status, Workspaces, Clock, Battery, Quick Settings, Close)
//  - Clean Floating Bottom Dock (APPS, Web, Files, Notes, Tabs, Close, QUICK)
//  - Dynamic Auto-Discovering Smartwatch Radial App Hub + Live Search + Pages
//    + Running-App Dots + Safe Power/Restart/Logout Confirmation Modal
//  - Complete Smartwatch Quick Settings (Hands, Wi-Fi + Inline Password UI,
//    Bluetooth + Device List, Cam View, E-Stop, Volume Slider, Hand Speed, Camera)
// ============================================================================
ShellRoot {
    id: root

    // ---- Shared JARVIS Telemetry State ----
    property string jarvisState: "BOOTING"     // AWAKE | ASLEEP | STOPPED | BOOTING
    property string jarvisMode: "NO HAND"      // CURSOR | PINCH | SCROLL | PAUSED | NO HAND
    property string jarvisProfile: "default"
    property real jarvisFps: 0.0
    property bool jarvisCamOk: false
    property string jarvisMsg: ""
    property real jarvisPinch: 0.0
    property real jarvisSens: 1.0
    property string jarvisCamera: "0"
    property string savedDroidcam: "http://192.168.1.5:4747/mjpegfeed?640x480"

    // ---- Overlays & Modal State ----
    property bool launcherOpen: false
    property bool settingsOpen: false
    property string lastAppsToken: ""
    property string lastSettingsToken: ""
    property string hoveredTitle: "APPS"
    property string hoveredDesc: "Pinch or click a circle to launch"
    property color hoveredColor: colCyan

    // ---- Safe Power Confirmation Modal ----
    property string confirmTitle: ""
    property string confirmBody: ""
    property var confirmCmd: []
    property color confirmCol: colRed

    // ---- Radial App Hub Dynamic Discovery, Search & Paging ----
    property string appSearch: ""
    property int outerPage: 0

    // ---- System, Battery, Window & Running-App State ----
    property int cpuPct: 0
    property int ramPct: 0
    property int volPct: 50
    property bool volMuted: false
    property bool hasBattery: false
    property int batPct: 100
    property string batStatus: ""
    property bool hasVisibleWindows: false
    property string activeWin: ""
    property var runningIds: []
    property string clockTime: "--:--"
    property string clockDate: "--- -- ---"
    property var workspaces: [
        { num: 1, focused: true, exists: true },
        { num: 2, focused: false, exists: false },
        { num: 3, focused: false, exists: false },
        { num: 4, focused: false, exists: false },
        { num: 5, focused: false, exists: false }
    ]

    // ---- Wi-Fi & Inline Password State ----
    property bool wifiEnabled: true
    property string netKind: "Checking..."
    property string netName: ""
    property string netIp: ""
    property var wifiList: []
    property bool wifiScanning: false
    property string wifiPromptSsid: ""
    property bool wifiShowPass: false
    property string wifiStatusMsg: ""

    // ---- Bluetooth State ----
    property bool btAvailable: false
    property bool btPowered: false
    property bool btScanning: false
    property var btDevices: []

    // ---- Pinned Inner Ring (6 Everyday Favorites) ----
    readonly property var pinnedInnerApps: [
        { id: "firefox",     name: "Browser", icon: "󰈹", iconName: "firefox",     desc: "Surf the web with Firefox",   col: "#FF8A3D", cmd: ["firefox"] },
        { id: "dolphin",     name: "Files",   icon: "󰉋", iconName: "system-file-manager", desc: "Browse folders & downloads", col: "#00DCFF", cmd: ["dolphin"] },
        { id: "kate",        name: "Notes",   icon: "󰎚", iconName: "kate",        desc: "Write & edit text files",     col: "#5CE1FF", cmd: ["kate"] },
        { id: "kcalc",       name: "Calc",    icon: "󰪚", iconName: "accessories-calculator", desc: "Quick calculator",   col: "#78FF78", cmd: ["kcalc"] },
        { id: "gwenview",    name: "Photos",  icon: "󰋩", iconName: "gwenview",    desc: "View pictures & screenshots", col: "#C084FC", cmd: ["gwenview"] },
        { id: "pavucontrol", name: "Sound",   icon: "󰕾", iconName: "multimedia-volume-control", desc: "Audio & mic mixer", col: "#FFBE00", cmd: ["pavucontrol"] }
    ]

    // ---- Dev-clutter filter keywords (hidden in default rings, still searchable!) ----
    readonly property var junkKeywords: [
        "lstopo", "qdbus", "designer", "assistant", "linguist", "foot-server",
        "avahi", "bssh", "bvnc", "qv4l2", "qvidcap", "qt6ct", "qt5ct", "cmake",
        "uuctl", "icon browser", "hardware locality", "kuserfeedback",
        "drkonqi", "kwallet", "polkit", "xdg", "welcome", "eos-", "reflector",
        "calamares", "gparted", "xterm", "uxterm"
    ]

    readonly property var ringPalette: [
        "#00DCFF", "#FF8A3D", "#78FF78", "#C084FC", "#FFBE00",
        "#38BDF8", "#F472B6", "#FF5252", "#5CE1FF", "#A3E635"
    ]

    function isAppRunning(key) {
        if (!key) return false;
        const k = String(key).toLowerCase();
        for (let i = 0; i < root.runningIds.length; i++) {
            const r = root.runningIds[i];
            if (r === k || r.indexOf(k) !== -1 || k.indexOf(r) !== -1) return true;
        }
        return false;
    }

    function safeIconPath(iconName) {
        if (!iconName || String(iconName).length === 0) return "";
        try {
            const p = Quickshell.iconPath(String(iconName), true);
            return (p && p.length > 0) ? p : "";
        } catch (err) {
            return "";
        }
    }

    // ---- Auto-Discovered Desktop Entries (Filtered & Sorted) ----
    readonly property var discoveredApps: {
        const vals = (DesktopEntries && DesktopEntries.applications && DesktopEntries.applications.values)
            ? DesktopEntries.applications.values : [];
        const q = root.appSearch.trim().toLowerCase();
        const pinnedIds = { "firefox": 1, "org.kde.dolphin": 1, "dolphin": 1, "org.kde.kate": 1, "kate": 1,
                            "org.kde.kcalc": 1, "kcalc": 1, "org.kde.gwenview": 1, "gwenview": 1,
                            "org.pulseaudio.pavucontrol": 1, "pavucontrol": 1 };
        const seen = {};
        const out = [];

        for (let i = 0; i < vals.length; i++) {
            const e = vals[i];
            if (!e || e.noDisplay) continue;
            const nm = String(e.name || "").trim();
            if (!nm) continue;
            const idLow = String(e.id || "").toLowerCase();
            const nmLow = nm.toLowerCase();
            if (seen[nmLow]) continue;

            // Hide dev-clutter unless user explicitly searches for it
            if (q.length === 0) {
                if (pinnedIds[idLow] || pinnedIds[nmLow]) continue;
                let junk = false;
                for (let j = 0; j < root.junkKeywords.length; j++) {
                    const jk = root.junkKeywords[j];
                    if (nmLow.indexOf(jk) !== -1 || idLow.indexOf(jk) !== -1) {
                        junk = true;
                        break;
                    }
                }
                if (junk) continue;
            } else {
                const descLow = String(e.comment || e.genericName || "").toLowerCase();
                if (nmLow.indexOf(q) === -1 && idLow.indexOf(q) === -1 && descLow.indexOf(q) === -1) {
                    continue;
                }
            }

            seen[nmLow] = true;
            const col = root.ringPalette[out.length % root.ringPalette.length];
            out.push({
                id: idLow,
                name: nm.length > 11 ? nm.slice(0, 10) + "…" : nm,
                fullName: nm,
                desc: String(e.comment || e.genericName || ("Launch " + nm)),
                iconName: String(e.icon || ""),
                icon: nm.charAt(0).toUpperCase(),
                col: col,
                entry: e,
                cmd: null
            });
        }

        out.sort((a, b) => a.fullName.localeCompare(b.fullName));
        return out;
    }

    // ---- Inner Ring Model (Pinned when idle, Top 6 Search Matches when searching) ----
    readonly property var activeInnerApps: {
        const q = root.appSearch.trim().toLowerCase();
        if (q.length === 0) return root.pinnedInnerApps;
        return root.discoveredApps.slice(0, 6);
    }

    // ---- Outer Ring Model (Auto-discovered apps paged in rings of 10 + Quick Tools on Page 0) ----
    readonly property var allOuterItems: {
        const q = root.appSearch.trim().toLowerCase();
        if (q.length > 0) return root.discoveredApps.slice(6, 16);

        // Put everyday utility bubbles + every auto-discovered installed app together
        const extras = [
            { id: "youtube",  name: "YouTube",  fullName: "YouTube",  icon: "󰗃", iconName: "", desc: "Watch videos in browser",      col: "#FF5252", entry: null, cmd: ["firefox", "https://www.youtube.com"] },
            { id: "capture",  name: "Capture",  fullName: "Capture",  icon: "󰹑", iconName: "", desc: "Save screenshot to Pictures",  col: "#78FF78", entry: null, cmd: ["sh", "-c", "mkdir -p ~/Pictures && f=~/Pictures/jarvis_$(date +%Y%m%d_%H%M%S).png && grim \"$f\" && notify-send 'JARVIS OS' \"Screenshot saved: $(basename $f)\""] },
            { id: "settings", name: "Settings", fullName: "Settings", icon: "󰒓", iconName: "", desc: "Open Quick Settings panel",    col: "#00DCFF", entry: null, cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-settings"] }
        ];
        return root.discoveredApps.concat(extras);
    }

    readonly property int outerPageCount: Math.max(1, Math.ceil(root.allOuterItems.length / 10))

    readonly property var activeOuterApps: {
        const p = Math.max(0, Math.min(root.outerPage, root.outerPageCount - 1));
        return root.allOuterItems.slice(p * 10, p * 10 + 10);
    }

    // ---- Palette ----
    readonly property color colBg: "#E3050D17"
    readonly property color colBgSolid: "#050D17"
    readonly property color colCyan: "#00DCFF"
    readonly property color colAmber: "#FFBE00"
    readonly property color colGreen: "#78FF78"
    readonly property color colRed: "#FF3C3C"
    readonly property color colText: "#E6FAFF"
    readonly property color colSub: "#86B8CA"
    readonly property string monoFont: "JetBrainsMono Nerd Font"

    readonly property color accentColor: {
        if (!jarvisCamOk || jarvisState === "STOPPED") return colRed;
        if (jarvisState !== "AWAKE") return "#527585";
        if (jarvisMode === "PINCH") return colGreen;
        if (jarvisMode === "SCROLL") return colAmber;
        if (jarvisMode === "PAUSED") return colRed;
        return colCyan;
    }

    readonly property string friendlyHandLabel: {
        if (!jarvisCamOk) return "Camera Offline";
        if (jarvisState === "STOPPED") return "Emergency Stop";
        if (jarvisState !== "AWAKE") return "Hands: Sleeping";
        if (jarvisMode === "PINCH") return "Hands: Clicking";
        if (jarvisMode === "SCROLL") return "Hands: Scrolling";
        if (jarvisMode === "PAUSED") return "Hands: Paused";
        return "Hands: Active";
    }

    // ---- Detached Process Runner ----
    Process { id: launcherProc }
    function runCmd(argv) {
        launcherProc.command = argv;
        launcherProc.startDetached();
    }

    function openAppsHub() {
        root.settingsOpen = false;
        root.confirmTitle = "";
        root.launcherOpen = !root.launcherOpen;
        if (root.launcherOpen) {
            root.appSearch = "";
            root.outerPage = 0;
            root.hoveredTitle = "APPS";
            root.hoveredDesc = "Pinch a circle or type to search installed apps";
            root.hoveredColor = root.colCyan;
        }
    }

    function openQuickSettings() {
        root.launcherOpen = false;
        root.confirmTitle = "";
        root.wifiPromptSsid = "";
        root.wifiStatusMsg = "";
        root.settingsOpen = !root.settingsOpen;
        if (root.settingsOpen) {
            refreshNetwork();
            refreshBluetooth();
            droidcamFile.reload();
        }
    }

    function launchItem(app) {
        root.launcherOpen = false;
        root.appSearch = "";
        root.hoveredTitle = "APPS";
        root.hoveredDesc = "Pinch or click a circle to launch";
        root.hoveredColor = root.colCyan;
        if (app.entry) {
            if (app.entry.runInTerminal && app.entry.execString) {
                root.runCmd(["foot", "-e", "sh", "-c", app.entry.execString]);
            } else {
                app.entry.execute();
            }
        } else if (app.cmd) {
            root.runCmd(app.cmd);
        }
    }

    function askConfirm(title, body, col, cmd) {
        root.confirmTitle = title;
        root.confirmBody = body;
        root.confirmCol = col;
        root.confirmCmd = cmd;
    }

    // ---- Throttled Volume & Sensitivity Setters ----
    property int pendingVol: -1
    property real pendingSens: -1.0

    Timer {
        id: volApplyTimer
        interval: 60
        repeat: false
        onTriggered: {
            if (root.pendingVol >= 0) {
                const v = Math.max(0, Math.min(100, root.pendingVol));
                root.volPct = v;
                root.volMuted = (v === 0);
                root.runCmd(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", v + "%"]);
                root.pendingVol = -1;
            }
        }
    }
    function setVolumePct(pct) {
        root.volPct = Math.max(0, Math.min(100, Math.round(pct)));
        root.pendingVol = root.volPct;
        volApplyTimer.restart();
    }

    Timer {
        id: sensApplyTimer
        interval: 80
        repeat: false
        onTriggered: {
            if (root.pendingSens > 0) {
                const sv = Math.round(Math.max(0.4, Math.min(2.4, root.pendingSens)) * 20) / 20;
                root.jarvisSens = sv;
                root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "sens", sv.toFixed(2)]);
                root.pendingSens = -1.0;
            }
        }
    }
    function setSensitivity(val) {
        const clamped = Math.round(Math.max(0.4, Math.min(2.4, val)) * 20) / 20;
        root.jarvisSens = clamped;
        root.pendingSens = clamped;
        sensApplyTimer.restart();
    }

    function switchCamera(src) {
        const clean = String(src).trim();
        if (!clean) return;
        root.jarvisCamera = clean;
        if (clean.indexOf("http") === 0) root.savedDroidcam = clean;
        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "camera", clean]);
    }

    // ---- Poll /tmp/jarvis_status.json & Toggle Triggers ----
    FileView {
        id: jarvisStatusFile
        path: "/tmp/jarvis_status.json"
        onLoaded: {
            try {
                const raw = jarvisStatusFile.text();
                if (!raw) return;
                const d = JSON.parse(raw);
                if (d.state !== undefined) root.jarvisState = String(d.state);
                if (d.mode !== undefined) root.jarvisMode = String(d.mode);
                if (d.profile !== undefined) root.jarvisProfile = String(d.profile);
                if (d.fps !== undefined) root.jarvisFps = Number(d.fps) || 0.0;
                if (d.cam_ok !== undefined) root.jarvisCamOk = Boolean(d.cam_ok);
                if (d.msg !== undefined) root.jarvisMsg = String(d.msg);
                if (d.pinch !== undefined) root.jarvisPinch = Number(d.pinch) || 0.0;
                if (d.sens !== undefined && !sensApplyTimer.running) {
                    const sv = Number(d.sens);
                    if (!isNaN(sv) && sv > 0) root.jarvisSens = sv;
                }
                if (d.camera !== undefined && String(d.camera).length > 0) {
                    root.jarvisCamera = String(d.camera);
                    if (root.jarvisCamera.indexOf("http") === 0) root.savedDroidcam = root.jarvisCamera;
                }
            } catch (err) {}
        }
    }

    FileView {
        id: droidcamFile
        path: Quickshell.env("HOME") + "/.config/jarvis/last_droidcam.txt"
        onLoaded: {
            const url = droidcamFile.text().trim();
            if (url.indexOf("http") === 0) root.savedDroidcam = url;
        }
    }

    FileView {
        id: appsToggleFile
        path: "/tmp/jarvis_apps_toggle"
        onLoaded: {
            const tok = appsToggleFile.text().trim();
            if (!tok) return;
            if (root.lastAppsToken === "") root.lastAppsToken = tok;
            else if (tok !== root.lastAppsToken) {
                root.lastAppsToken = tok;
                root.openAppsHub();
            }
        }
    }

    FileView {
        id: settingsToggleFile
        path: "/tmp/jarvis_settings_toggle"
        onLoaded: {
            const tok = settingsToggleFile.text().trim();
            if (!tok) return;
            if (root.lastSettingsToken === "") root.lastSettingsToken = tok;
            else if (tok !== root.lastSettingsToken) {
                root.lastSettingsToken = tok;
                root.openQuickSettings();
            }
        }
    }

    Timer {
        interval: 150
        running: true
        repeat: true
        onTriggered: {
            jarvisStatusFile.reload();
            appsToggleFile.reload();
            settingsToggleFile.reload();
        }
    }

    // ---- Live Clock ----
    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            const now = new Date();
            const pad = (n) => (n < 10 ? "0" + n : "" + n);
            const days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
            const mons = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
            root.clockTime = pad(now.getHours()) + ":" + pad(now.getMinutes());
            root.clockDate = days[now.getDay()] + " " + pad(now.getDate()) + " " + mons[now.getMonth()];
        }
    }

    // ---- System, Battery, Workspaces & Visible-Windows Poller (drives CPU-saving Canvas pause!) ----
    Process {
        id: sysProc
        command: [
            "sh", "-c",
            "vol=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || echo 'Volume: 0.50'); " +
            "ws=$(swaymsg -t get_workspaces 2>/dev/null | jq -c '[.[] | {num:.num, focused:.focused}]' 2>/dev/null || echo '[]'); " +
            "tree=$(swaymsg -t get_tree 2>/dev/null || echo '{}'); " +
            "win=$(printf '%s' \"$tree\" | jq -r '.. | select(.focused? == true) | (.app_id // .window_properties.class // .name // \"\")' 2>/dev/null | head -n1 | tr '|' ' '); " +
            "vis=$(printf '%s' \"$tree\" | jq -r '[.. | select(.type? == \"workspace\" and .focused? == true) | (.. | select((.type? == \"con\" or .type? == \"floating_con\") and .pid? != null))] | length' 2>/dev/null || echo 0); " +
            "rids=$(printf '%s' \"$tree\" | jq -c '[.. | select(.pid? != null) | (.app_id // .window_properties.class // \"\") | ascii_downcase | select(length > 0)] | unique' 2>/dev/null || echo '[]'); " +
            "bat_cap=''; bat_st=''; for b in /sys/class/power_supply/BAT*; do if [ -r \"$b/capacity\" ]; then bat_cap=$(cat \"$b/capacity\"); bat_st=$(cat \"$b/status\" 2>/dev/null); break; fi; done; " +
            "printf '%s|%s|%s|%s|%s|%s|%s' \"$vol\" \"$ws\" \"$win\" \"$vis\" \"$rids\" \"$bat_cap\" \"$bat_st\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = this.text.trim().split("|");
                if (parts.length >= 7) {
                    if (!volApplyTimer.running) {
                        const vtxt = parts[0];
                        root.volMuted = vtxt.indexOf("MUTED") !== -1;
                        const m = vtxt.match(/([0-9]+\.[0-9]+)/);
                        if (m) root.volPct = Math.min(100, Math.round(parseFloat(m[1]) * 100));
                    }
                    try {
                        const arr = JSON.parse(parts[1]);
                        const map = {};
                        for (let i = 0; i < arr.length; i++) map[arr[i].num] = arr[i].focused;
                        const out = [];
                        for (let n = 1; n <= 5; n++) out.push({ num: n, focused: Boolean(map[n]), exists: (n in map) });
                        root.workspaces = out;
                    } catch (err) {}

                    root.activeWin = parts[2] ? parts[2].slice(0, 18) : "";
                    root.hasVisibleWindows = (parseInt(parts[3], 10) || 0) > 0;

                    try {
                        const r = JSON.parse(parts[4]);
                        if (Array.isArray(r)) root.runningIds = r;
                    } catch (err) {}

                    if (parts[5] && parts[5].length > 0) {
                        root.hasBattery = true;
                        root.batPct = Math.max(0, Math.min(100, parseInt(parts[5], 10) || 0));
                        root.batStatus = parts[6] || "";
                    } else {
                        root.hasBattery = false;
                    }
                }
            }
        }
    }

    Timer {
        interval: 750
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: { if (!sysProc.running) sysProc.running = true; }
    }

    // ---- Network / Wi-Fi Poller (with security & saved-profile flags) ----
    Process {
        id: netProc
        command: [
            "sh", "-c",
            "radio=$(nmcli radio wifi 2>/dev/null || echo disabled); " +
            "act=$(nmcli -t -f TYPE,NAME,DEVICE connection show --active 2>/dev/null | grep -v '^loopback' | head -n1); " +
            "ip=$(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n1); " +
            "saved=$(nmcli -t -f NAME connection show 2>/dev/null | paste -sd '|' -); " +
            "nets=$(nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY device wifi list 2>/dev/null | awk -F: -v sv=\"|$saved|\" 'NF>=4 && $2!=\"\" && !seen[$2]++ {is_sv=(index(sv, \"|\" $2 \"|\")>0 ? 1 : 0); print $1 \"~\" $2 \"~\" $3 \"~\" $4 \"~\" is_sv}' | head -n 5 | paste -sd ';' -); " +
            "printf '%s|%s|%s|%s' \"$radio\" \"$act\" \"$ip\" \"$nets\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                root.wifiScanning = false;
                const parts = this.text.trim().split("|");
                if (parts.length >= 3) {
                    root.wifiEnabled = (parts[0].trim() === "enabled");
                    const act = parts[1].trim();
                    root.netIp = parts[2].trim();
                    if (!act) {
                        root.netKind = "Offline";
                        root.netName = "Not connected";
                    } else {
                        const a = act.split(":");
                        const t = a[0] || "";
                        const nm = a[1] || "Connected";
                        root.netKind = (t.indexOf("wireless") !== -1 || t.indexOf("wifi") !== -1) ? "Wi-Fi" : "Wired";
                        root.netName = nm;
                    }
                    const list = [];
                    const rawNets = (parts.length >= 4) ? parts[3].trim() : "";
                    if (rawNets.length > 0) {
                        const rows = rawNets.split(";");
                        for (let i = 0; i < rows.length; i++) {
                            const f = rows[i].split("~");
                            if (f.length >= 5 && f[1].length > 0) {
                                const sec = f[3].trim();
                                list.push({
                                    active: (f[0] === "*"),
                                    ssid: f[1],
                                    signal: parseInt(f[2], 10) || 0,
                                    secured: (sec.length > 0 && sec !== "--"),
                                    saved: (f[4] === "1")
                                });
                            }
                        }
                    }
                    root.wifiList = list;
                }
            }
        }
    }

    // ---- Inline Wi-Fi Connect Runner (reports live status back into Quick Settings!) ----
    Process {
        id: wifiConnectProc
        stdout: StdioCollector {
            onStreamFinished: {
                const out = this.text.trim();
                root.wifiStatusMsg = out || "Connected";
                if (out.toLowerCase().indexOf("connected") !== -1) {
                    root.wifiPromptSsid = "";
                }
                netRefreshDelay.restart();
            }
        }
    }

    function connectWifi(ssid, password) {
        root.wifiStatusMsg = "Connecting to " + ssid + "...";
        wifiConnectProc.command = [Quickshell.env("HOME") + "/.local/bin/jarvis-wifi-connect", ssid, password || ""];
        wifiConnectProc.running = true;
    }

    function refreshNetwork() {
        root.wifiScanning = true;
        if (!netProc.running) netProc.running = true;
    }

    // ---- Bluetooth Poller ----
    Process {
        id: btProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-bt-helper", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.btScanning = false;
                try {
                    const d = JSON.parse(this.text.trim());
                    root.btAvailable = Boolean(d.available);
                    root.btPowered = Boolean(d.powered);
                    root.btDevices = Array.isArray(d.devices) ? d.devices : [];
                } catch (err) {}
            }
        }
    }

    function refreshBluetooth() {
        if (!btProc.running) btProc.running = true;
    }

    Timer {
        interval: 4500
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!netProc.running) netProc.running = true;
            if (root.settingsOpen && !btProc.running) btProc.running = true;
        }
    }

    // ========================================================================
    // 1) CPU-SAVING ANIMATED ARC REACTOR DESKTOP LAYER (WlrLayer.Bottom)
    //    Automatically pauses animation when windows or overlays cover it!
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: root.colBgSolid

            Canvas {
                id: hudCanvas
                anchors.fill: parent
                property real phase: 0.0

                Timer {
                    interval: 55
                    // CPU-SAVER: stops repainting whenever any app window or overlay is open!
                    running: !root.hasVisibleWindows && !root.launcherOpen && !root.settingsOpen
                    repeat: true
                    onTriggered: {
                        hudCanvas.phase = (hudCanvas.phase + 0.022) % (Math.PI * 2);
                        hudCanvas.requestPaint();
                    }
                }

                onPaint: {
                    const ctx = getContext("2d");
                    const w = width;
                    const h = height;
                    const cx = w * 0.5;
                    const cy = h * 0.49;
                    ctx.reset();

                    const grad = ctx.createRadialGradient(cx, cy, 40, cx, cy, Math.max(w, h) * 0.65);
                    grad.addColorStop(0.0, "#0D2438");
                    grad.addColorStop(0.55, "#06111E");
                    grad.addColorStop(1.0, "#030810");
                    ctx.fillStyle = grad;
                    ctx.fillRect(0, 0, w, h);

                    ctx.strokeStyle = "rgba(0, 220, 255, 0.045)";
                    ctx.lineWidth = 1;
                    const step = 64;
                    ctx.beginPath();
                    for (let x = 0; x < w; x += step) { ctx.moveTo(x, 0); ctx.lineTo(x, h); }
                    for (let y = 0; y < h; y += step) { ctx.moveTo(0, y); ctx.lineTo(w, y); }
                    ctx.stroke();

                    const R = Math.min(w, h) * 0.25;
                    const active = (root.jarvisState === "AWAKE" && root.jarvisCamOk);
                    const ringCol = active ? "rgba(0, 220, 255, 0.80)" : "rgba(0, 220, 255, 0.30)";
                    const amberCol = "rgba(255, 190, 0, 0.72)";

                    ctx.save();
                    ctx.translate(cx, cy);
                    ctx.rotate(phase * 0.6);
                    ctx.strokeStyle = "rgba(0, 220, 255, 0.22)";
                    ctx.lineWidth = 2;
                    for (let i = 0; i < 36; i++) {
                        const a = (i / 36) * Math.PI * 2;
                        const r1 = (i % 3 === 0) ? R * 0.90 : R * 0.94;
                        const r2 = R * 1.02;
                        ctx.beginPath();
                        ctx.moveTo(Math.cos(a) * r1, Math.sin(a) * r1);
                        ctx.lineTo(Math.cos(a) * r2, Math.sin(a) * r2);
                        ctx.stroke();
                    }
                    ctx.strokeStyle = ringCol;
                    ctx.lineWidth = 3;
                    ctx.beginPath(); ctx.arc(0, 0, R * 1.10, 0.2, 1.5); ctx.stroke();
                    ctx.beginPath(); ctx.arc(0, 0, R * 1.10, 3.3, 4.6); ctx.stroke();
                    ctx.strokeStyle = amberCol;
                    ctx.lineWidth = 2;
                    ctx.beginPath(); ctx.arc(0, 0, R * 1.10, 1.9, 2.9); ctx.stroke();
                    ctx.restore();

                    ctx.save();
                    ctx.translate(cx, cy);
                    ctx.rotate(-phase * 1.0);
                    ctx.strokeStyle = active ? "rgba(120, 255, 120, 0.55)" : "rgba(0, 220, 255, 0.38)";
                    ctx.lineWidth = 2;
                    ctx.beginPath(); ctx.arc(0, 0, R * 0.74, 0, Math.PI * 1.35); ctx.stroke();
                    ctx.restore();

                    if (root.jarvisPinch > 0.05) {
                        ctx.strokeStyle = "rgba(120, 255, 120, 0.90)";
                        ctx.lineWidth = 4;
                        ctx.beginPath();
                        ctx.arc(cx, cy, R * 0.84, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * root.jarvisPinch);
                        ctx.stroke();
                    }
                }
            }

            Column {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -6
                spacing: 6

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "J.A.R.V.I.S  OS"
                    color: root.colCyan
                    font.family: root.monoFont; font.pixelSize: 22; font.bold: true; font.letterSpacing: 3
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.friendlyHandLabel + (root.jarvisCamOk && root.jarvisState === "AWAKE" ? ("  ·  " + root.jarvisFps.toFixed(0) + " FPS") : "")
                    color: root.jarvisCamOk ? root.colAmber : root.colRed
                    font.family: root.monoFont; font.pixelSize: 11; font.bold: true
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Super+Space = Radial Apps   ·   Super+S = Quick Settings"
                    color: root.colSub
                    font.family: root.monoFont; font.pixelSize: 10
                }
            }
        }
    }

    // ========================================================================
    // 2) USER-FRIENDLY FLOATING TOP BAR (WlrLayer.Top)
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { top: true; left: true; right: true }
            margins { top: 8; left: 12; right: 12 }
            implicitHeight: 42
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: "transparent"

            Rectangle {
                anchors.fill: parent
                radius: 21
                color: root.colBg
                border.color: root.accentColor
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 8

                    // --- Friendly Hand Control Status Pill ---
                    Rectangle {
                        Layout.preferredHeight: 28
                        Layout.preferredWidth: coreRow.implicitWidth + 22
                        radius: 14
                        color: root.jarvisState === "AWAKE" ? "#2600DCFF" : "#181C2836"
                        border.color: root.accentColor
                        border.width: 1

                        Row {
                            id: coreRow
                            anchors.centerIn: parent
                            spacing: 7
                            Rectangle {
                                width: 9; height: 9; radius: 5
                                anchors.verticalCenter: parent.verticalCenter
                                color: root.accentColor
                                SequentialAnimation on opacity {
                                    loops: Animation.Infinite
                                    running: root.jarvisState === "AWAKE"
                                    NumberAnimation { to: 0.35; duration: 750 }
                                    NumberAnimation { to: 1.0; duration: 750 }
                                }
                            }
                            Text {
                                text: root.friendlyHandLabel
                                color: root.colText; font.family: root.monoFont; font.pixelSize: 11; font.bold: true
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton) root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"]);
                                else root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "toggle"]);
                            }
                        }
                    }

                    // --- Clean Round Desktop Switcher ---
                    Row {
                        spacing: 5
                        Repeater {
                            model: root.workspaces
                            Rectangle {
                                required property var modelData
                                width: 26; height: 26; radius: 13
                                color: modelData.focused ? root.colCyan : (modelData.exists ? "#2200DCFF" : "transparent")
                                border.color: modelData.focused ? root.colCyan : "#3800DCFF"
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: String(modelData.num)
                                    color: modelData.focused ? "#04101B" : (modelData.exists ? root.colText : "#537C8E")
                                    font.family: root.monoFont; font.pixelSize: 11; font.bold: true
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.runCmd(["swaymsg", "workspace", "number", String(modelData.num)])
                                }
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // --- Center Clean Clock Pill ---
                    Rectangle {
                        Layout.preferredHeight: 28
                        Layout.preferredWidth: clockRow.implicitWidth + 24
                        radius: 14
                        color: "#1400DCFF"
                        border.color: "#3800DCFF"
                        border.width: 1

                        Row {
                            id: clockRow
                            anchors.centerIn: parent
                            spacing: 8
                            Text { text: root.clockTime; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                            Text { text: "·"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                            Text { text: root.clockDate; color: root.colText; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // --- Laptop Battery Pill (auto-shown whenever hardware has a battery) ---
                    Rectangle {
                        visible: root.hasBattery
                        Layout.preferredHeight: 28
                        Layout.preferredWidth: batRow.implicitWidth + 18
                        radius: 14
                        color: root.batPct <= 20 && root.batStatus !== "Charging" ? "#35FF3C3C" : "#1600DCFF"
                        border.color: root.batPct <= 20 && root.batStatus !== "Charging" ? root.colRed : (root.batStatus === "Charging" ? root.colGreen : "#4500DCFF")
                        border.width: 1

                        Row {
                            id: batRow
                            anchors.centerIn: parent
                            spacing: 5
                            Text {
                                text: root.batStatus === "Charging" ? "󰂄" : (root.batPct <= 20 ? "󰁻" : "󰁹")
                                color: root.batStatus === "Charging" ? root.colGreen : (root.batPct <= 20 ? root.colRed : root.colCyan)
                                font.family: root.monoFont; font.pixelSize: 12
                            }
                            Text {
                                text: root.batPct + "%"
                                color: root.colText; font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                            }
                        }
                    }

                    // --- Quick Settings Pill (Wi-Fi + Bluetooth + Sound + Gear) ---
                    Rectangle {
                        Layout.preferredHeight: 28
                        Layout.preferredWidth: qsRow.implicitWidth + 20
                        radius: 14
                        color: root.settingsOpen ? root.colCyan : (qsTopMa.containsMouse ? "#3000DCFF" : "#1600DCFF")
                        border.color: root.settingsOpen ? root.colCyan : "#5500DCFF"
                        border.width: 1

                        Row {
                            id: qsRow
                            anchors.centerIn: parent
                            spacing: 7
                            Text {
                                text: root.netKind === "Offline" ? "󰤭" : (root.netKind === "Wi-Fi" ? "󰖩" : "󰈀")
                                color: root.settingsOpen ? "#04101B" : (root.netKind === "Offline" ? root.colRed : root.colCyan)
                                font.family: root.monoFont; font.pixelSize: 12
                            }
                            Text {
                                visible: root.btAvailable
                                text: root.btPowered ? "󰂯" : "󰂲"
                                color: root.settingsOpen ? "#04101B" : (root.btPowered ? "#5CE1FF" : "#567B8C")
                                font.family: root.monoFont; font.pixelSize: 12
                            }
                            Text {
                                text: root.volMuted ? "󰖁" : ("󰕾 " + root.volPct + "%")
                                color: root.settingsOpen ? "#04101B" : (root.volMuted ? root.colRed : root.colText)
                                font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                            }
                            Text {
                                text: "󰒓"
                                color: root.settingsOpen ? "#04101B" : root.colAmber
                                font.family: root.monoFont; font.pixelSize: 12
                            }
                        }

                        MouseArea {
                            id: qsTopMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.openQuickSettings()
                        }
                    }

                    // --- Active Window Controls ---
                    Row {
                        spacing: 5
                        visible: root.activeWin.length > 0

                        Rectangle {
                            width: 28; height: 26; radius: 13
                            color: floatMa.containsMouse ? "#3500DCFF" : "#1400DCFF"
                            border.color: "#4500DCFF"; border.width: 1
                            Text { anchors.centerIn: parent; text: "⧉"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                            MouseArea { id: floatMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "floating", "toggle"]) }
                        }

                        Rectangle {
                            width: 28; height: 26; radius: 13
                            color: fullMa.containsMouse ? "#3500DCFF" : "#1400DCFF"
                            border.color: "#4500DCFF"; border.width: 1
                            Text { anchors.centerIn: parent; text: "▢"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                            MouseArea { id: fullMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "fullscreen", "toggle"]) }
                        }

                        Rectangle {
                            width: 68; height: 26; radius: 13
                            color: closeMa.containsMouse ? "#DDFF3C3C" : "#45FF3C3C"
                            border.color: root.colRed; border.width: 1.2
                            Text { anchors.centerIn: parent; text: "✕ Close"; color: closeMa.containsMouse ? "#FFFFFF" : "#FFB4B4"; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                            MouseArea { id: closeMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "kill"]) }
                        }
                    }

                    // --- Lock Button ---
                    Rectangle {
                        Layout.preferredHeight: 26; Layout.preferredWidth: 32; radius: 13
                        color: "#18FFBE00"; border.color: "#80FFBE00"
                        Text { anchors.centerIn: parent; text: "󰌾"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaylock"]) }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 3) CLEAN EVERYDAY FLOATING BOTTOM DOCK
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { bottom: true }
            margins { bottom: 10 }
            implicitWidth: 680
            implicitHeight: 54
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: "transparent"

            Rectangle {
                anchors.fill: parent
                radius: 27
                color: root.colBg
                border.color: "#5500DCFF"
                border.width: 1

                Row {
                    anchors.centerIn: parent
                    spacing: 9

                    Rectangle {
                        width: 92; height: 38; radius: 19
                        color: root.launcherOpen ? root.colCyan : (appsMa.containsMouse ? "#4500DCFF" : "#2400DCFF")
                        border.color: root.colCyan; border.width: 1.5
                        Text {
                            anchors.centerIn: parent
                            text: root.launcherOpen ? "✕ CLOSE" : "◉ APPS"
                            color: root.launcherOpen ? "#04101B" : "#FFFFFF"
                            font.family: root.monoFont; font.pixelSize: 11; font.bold: true
                        }
                        MouseArea { id: appsMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openAppsHub() }
                    }

                    Repeater {
                        model: [
                            { id: "firefox", label: "󰈹 Web",   col: "#FF8A3D", cmd: ["firefox"] },
                            { id: "dolphin", label: "󰉋 Files", col: "#00DCFF", cmd: ["dolphin"] },
                            { id: "kate",    label: "󰎚 Notes", col: "#5CE1FF", cmd: ["kate"] },
                            { id: "",        label: "󰕰 Tabs",  col: "#FFBE00", cmd: ["swaymsg", "layout", "toggle", "tabbed", "split"] },
                            { id: "",        label: "✕ Win",   col: "#FF5252", cmd: ["swaymsg", "kill"] }
                        ]

                        Rectangle {
                            required property var modelData
                            width: 74; height: 36; radius: 18
                            color: dockMouse.containsMouse ? "#3200DCFF" : "#1200DCFF"
                            border.color: dockMouse.containsMouse ? modelData.col : "#3500DCFF"
                            border.width: 1

                            Text {
                                anchors.centerIn: parent
                                text: modelData.label
                                color: modelData.col
                                font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                            }
                            // Running indicator dot on dock items
                            Rectangle {
                                visible: modelData.id.length > 0 && root.isAppRunning(modelData.id)
                                width: 6; height: 6; radius: 3
                                anchors.bottom: parent.bottom; anchors.bottomMargin: 3
                                anchors.horizontalCenter: parent.horizontalCenter
                                color: root.colGreen
                            }
                            MouseArea {
                                id: dockMouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.runCmd(modelData.cmd)
                            }
                        }
                    }

                    Rectangle {
                        width: 92; height: 38; radius: 19
                        color: root.settingsOpen ? root.colAmber : (qsDockMa.containsMouse ? "#40FFBE00" : "#1EFFBE00")
                        border.color: root.colAmber; border.width: 1.4
                        Text {
                            anchors.centerIn: parent
                            text: root.settingsOpen ? "✕ DONE" : "󰒓 QUICK"
                            color: root.settingsOpen ? "#04101B" : root.colAmber
                            font.family: root.monoFont; font.pixelSize: 11; font.bold: true
                        }
                        MouseArea { id: qsDockMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openQuickSettings() }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 4) DYNAMIC AUTO-DISCOVERING SMARTWATCH RADIAL APP HUB (WlrLayer.Overlay)
    //    Live Search + Pinned Inner Ring + Auto-Discovered Outer Ring + Pages
    //    + Running Dots + Safe Power Confirmation Modal
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            visible: root.launcherOpen
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.launcherOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            Item {
                id: hubRoot
                anchors.fill: parent
                focus: root.launcherOpen
                Keys.onEscapePressed: {
                    if (root.confirmTitle.length > 0) root.confirmTitle = "";
                    else if (root.appSearch.length > 0) root.appSearch = "";
                    else root.launcherOpen = false;
                }

                // Dim glass backdrop
                Rectangle {
                    anchors.fill: parent
                    color: "#CF030912"
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (root.confirmTitle.length > 0) root.confirmTitle = "";
                            else root.launcherOpen = false;
                        }
                    }
                }

                // ---- TOP SEARCH BAR + PAGE SWITCHER ----
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: 24
                    spacing: 10
                    z: 30

                    Rectangle {
                        width: 340; height: 38; radius: 19
                        color: "#EE071626"
                        border.color: searchInput.activeFocus ? root.colCyan : "#5500DCFF"
                        border.width: 1.4

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 10
                            spacing: 8

                            Text { text: "󰍉"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 15 }

                            TextInput {
                                id: searchInput
                                Layout.fillWidth: true
                                text: root.appSearch
                                color: "#FFFFFF"
                                selectionColor: root.colCyan
                                selectedTextColor: "#04101B"
                                font.family: root.monoFont; font.pixelSize: 12
                                clip: true
                                onTextChanged: {
                                    root.appSearch = text;
                                    root.outerPage = 0;
                                }
                                onAccepted: {
                                    if (root.activeInnerApps.length > 0) root.launchItem(root.activeInnerApps[0]);
                                }
                                Text {
                                    visible: searchInput.text.length === 0
                                    text: "Search all installed apps..."
                                    color: "#5E8CA0"
                                    font.family: root.monoFont; font.pixelSize: 11
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            Rectangle {
                                visible: root.appSearch.length > 0
                                Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 11
                                color: "#35FF3C3C"
                                Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: { root.appSearch = ""; searchInput.text = ""; }
                                }
                            }
                        }
                    }

                    // Outer Ring Page Controls (shown automatically when 10+ apps installed)
                    Row {
                        visible: root.appSearch.length === 0 && root.outerPageCount > 1
                        spacing: 6
                        anchors.verticalCenter: parent.verticalCenter

                        Rectangle {
                            width: 34; height: 34; radius: 17
                            color: "#EE071626"; border.color: "#5500DCFF"
                            Text { anchors.centerIn: parent; text: "◀"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: root.outerPage = (root.outerPage - 1 + root.outerPageCount) % root.outerPageCount
                            }
                        }
                        Rectangle {
                            width: 66; height: 34; radius: 17
                            color: "#EE071626"; border.color: "#4500DCFF"
                            Text {
                                anchors.centerIn: parent
                                text: (root.outerPage + 1) + " / " + root.outerPageCount
                                color: root.colText; font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                            }
                        }
                        Rectangle {
                            width: 34; height: 34; radius: 17
                            color: "#EE071626"; border.color: "#5500DCFF"
                            Text { anchors.centerIn: parent; text: "▶"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: root.outerPage = (root.outerPage + 1) % root.outerPageCount
                            }
                        }
                    }
                }

                // ---- CENTERED SMARTWATCH RADIAL CONSTELLATION ----
                Item {
                    id: radialField
                    width: 630
                    height: 630
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 2
                    scale: root.launcherOpen ? 1.0 : 0.80
                    opacity: root.launcherOpen ? 1.0 : 0.0
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
                    Behavior on opacity { NumberAnimation { duration: 150 } }

                    Canvas {
                        anchors.fill: parent
                        onPaint: {
                            const ctx = getContext("2d");
                            const cx = width / 2, cy = height / 2;
                            ctx.reset();
                            ctx.strokeStyle = "rgba(0, 220, 255, 0.22)";
                            ctx.lineWidth = 1.5;
                            ctx.beginPath(); ctx.arc(cx, cy, 134, 0, Math.PI * 2); ctx.stroke();
                            ctx.strokeStyle = "rgba(0, 220, 255, 0.14)";
                            ctx.beginPath(); ctx.arc(cx, cy, 242, 0, Math.PI * 2); ctx.stroke();
                            ctx.strokeStyle = "rgba(255, 190, 0, 0.20)";
                            ctx.setLineDash([6, 10]);
                            ctx.beginPath(); ctx.arc(cx, cy, 290, 0, Math.PI * 2); ctx.stroke();
                        }
                    }

                    // --- CENTER CORE ---
                    Rectangle {
                        id: centerHub
                        width: 116; height: 116; radius: 58
                        anchors.centerIn: parent
                        color: centerMa.containsMouse ? "#EE1A2B3D" : "#EE071626"
                        border.color: centerMa.containsMouse ? root.colRed : root.hoveredColor
                        border.width: 2.5
                        scale: centerMa.containsMouse ? 1.07 : 1.0
                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }

                        Column {
                            anchors.centerIn: parent
                            spacing: 4
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: centerMa.containsMouse ? "✕" : "◉"
                                color: centerMa.containsMouse ? root.colRed : root.hoveredColor
                                font.family: root.monoFont; font.pixelSize: 22; font.bold: true
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: centerMa.containsMouse ? "CLOSE" : root.hoveredTitle
                                color: "#FFFFFF"
                                font.family: root.monoFont; font.pixelSize: 11; font.bold: true
                            }
                        }
                        MouseArea {
                            id: centerMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.launcherOpen = false
                        }
                    }

                    // --- INNER RING (6 Big 90px Circles) ---
                    Repeater {
                        model: root.activeInnerApps
                        Rectangle {
                            required property var modelData
                            required property int index
                            readonly property int totalCount: Math.max(1, root.activeInnerApps.length)
                            readonly property real ang: (index / totalCount) * Math.PI * 2 - Math.PI / 2
                            readonly property real ringR: 134
                            readonly property string resolvedIcon: root.safeIconPath(modelData.iconName)
                            width: 90; height: 90; radius: 45
                            x: radialField.width / 2 + Math.cos(ang) * ringR - width / 2
                            y: radialField.height / 2 + Math.sin(ang) * ringR - height / 2
                            z: innerMa.containsMouse ? 20 : 10
                            scale: innerMa.containsMouse ? 1.22 : 1.0
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                            color: innerMa.containsMouse ? "#F2102B42" : "#EA081829"
                            border.color: innerMa.containsMouse ? modelData.col : "#6600DCFF"
                            border.width: innerMa.containsMouse ? 2.5 : 1.5

                            Column {
                                anchors.centerIn: parent
                                spacing: 3
                                Image {
                                    visible: resolvedIcon.length > 0
                                    source: resolvedIcon
                                    width: 30; height: 30
                                    sourceSize.width: 32; sourceSize.height: 32
                                    fillMode: Image.PreserveAspectFit
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                                Text {
                                    visible: resolvedIcon.length === 0
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.icon
                                    color: modelData.col
                                    font.family: root.monoFont; font.pixelSize: 26
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.name
                                    color: "#FFFFFF"
                                    font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                                }
                            }

                            // Glowing Green Running Dot
                            Rectangle {
                                visible: root.isAppRunning(modelData.id)
                                width: 8; height: 8; radius: 4
                                anchors.bottom: parent.bottom; anchors.bottomMargin: 6
                                anchors.horizontalCenter: parent.horizontalCenter
                                color: root.colGreen
                            }

                            MouseArea {
                                id: innerMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onEntered: {
                                    root.hoveredTitle = String(modelData.fullName || modelData.name).toUpperCase().slice(0, 12);
                                    root.hoveredDesc = modelData.desc;
                                    root.hoveredColor = modelData.col;
                                }
                                onExited: {
                                    root.hoveredTitle = "APPS";
                                    root.hoveredDesc = "Pinch a circle or type to search installed apps";
                                    root.hoveredColor = root.colCyan;
                                }
                                onClicked: root.launchItem(modelData)
                            }
                        }
                    }

                    // --- OUTER RING (Up to 10 Auto-Discovered Apps, 76px Circles) ---
                    Repeater {
                        model: root.activeOuterApps
                        Rectangle {
                            required property var modelData
                            required property int index
                            readonly property int totalCount: Math.max(1, root.activeOuterApps.length)
                            readonly property real ang: ((index + 0.5) / totalCount) * Math.PI * 2 - Math.PI / 2
                            readonly property real ringR: 242
                            readonly property string resolvedIcon: root.safeIconPath(modelData.iconName)
                            width: 76; height: 76; radius: 38
                            x: radialField.width / 2 + Math.cos(ang) * ringR - width / 2
                            y: radialField.height / 2 + Math.sin(ang) * ringR - height / 2
                            z: outerMa.containsMouse ? 20 : 5
                            scale: outerMa.containsMouse ? 1.24 : 1.0
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                            color: outerMa.containsMouse ? "#F2122E46" : "#E0061422"
                            border.color: outerMa.containsMouse ? modelData.col : "#4400DCFF"
                            border.width: outerMa.containsMouse ? 2.5 : 1.2

                            Column {
                                anchors.centerIn: parent
                                spacing: 2
                                Image {
                                    visible: resolvedIcon.length > 0
                                    source: resolvedIcon
                                    width: 24; height: 24
                                    sourceSize.width: 28; sourceSize.height: 28
                                    fillMode: Image.PreserveAspectFit
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                                Text {
                                    visible: resolvedIcon.length === 0
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.icon
                                    color: modelData.col
                                    font.family: root.monoFont; font.pixelSize: 20; font.bold: true
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.name
                                    color: root.colText
                                    font.family: root.monoFont; font.pixelSize: 8; font.bold: true
                                }
                            }

                            Rectangle {
                                visible: root.isAppRunning(modelData.id)
                                width: 7; height: 7; radius: 3.5
                                anchors.bottom: parent.bottom; anchors.bottomMargin: 5
                                anchors.horizontalCenter: parent.horizontalCenter
                                color: root.colGreen
                            }

                            MouseArea {
                                id: outerMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onEntered: {
                                    root.hoveredTitle = String(modelData.fullName || modelData.name).toUpperCase().slice(0, 12);
                                    root.hoveredDesc = modelData.desc;
                                    root.hoveredColor = modelData.col;
                                }
                                onExited: {
                                    root.hoveredTitle = "APPS";
                                    root.hoveredDesc = "Pinch a circle or type to search installed apps";
                                    root.hoveredColor = root.colCyan;
                                }
                                onClicked: root.launchItem(modelData)
                            }
                        }
                    }
                }

                // ---- BOTTOM DESCRIPTION + SAFE POWER BUTTONS ----
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 24
                    spacing: 10

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(540, descText.implicitWidth + 34)
                        height: 32; radius: 16
                        color: "#E8071626"
                        border.color: root.hoveredColor; border.width: 1.2
                        Text {
                            id: descText; anchors.centerIn: parent
                            width: parent.width - 24; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                            text: root.hoveredTitle + "  —  " + root.hoveredDesc
                            color: root.colText; font.family: root.monoFont; font.pixelSize: 11; font.bold: true
                        }
                    }

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 10
                        Repeater {
                            model: [
                                { label: "󰌾 Lock",    col: "#FFBE00", ask: false, title: "",                body: "", cmd: ["swaylock"] },
                                { label: "󰍃 Log Out", col: "#00DCFF", ask: true,  title: "Log Out?",        body: "Close all open apps and return to the login screen.", cmd: ["swaymsg", "exit"] },
                                { label: "󰜉 Restart", col: "#FF8A3D", ask: true,  title: "Restart System?", body: "Save your work first. JARVIS OS will reboot now.", cmd: ["systemctl", "reboot"] },
                                { label: "󰐥 Power",   col: "#FF3C3C", ask: true,  title: "Shut Down?",      body: "Save your work first. The computer will power off.", cmd: ["systemctl", "poweroff"] }
                            ]
                            Rectangle {
                                required property var modelData
                                width: 92; height: 30; radius: 15
                                color: pwrMa.containsMouse ? "#38FF3C3C" : "#D8071524"
                                border.color: pwrMa.containsMouse ? modelData.col : "#4000DCFF"
                                border.width: 1
                                Text { anchors.centerIn: parent; text: modelData.label; color: modelData.col; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                MouseArea {
                                    id: pwrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (modelData.ask) {
                                            root.askConfirm(modelData.title, modelData.body, modelData.col, modelData.cmd);
                                        } else {
                                            root.launcherOpen = false;
                                            root.runCmd(modelData.cmd);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- SAFE POWER / RESTART / LOG OUT CONFIRMATION MODAL ----
                Rectangle {
                    visible: root.confirmTitle.length > 0
                    anchors.fill: parent
                    color: "#B802070E"
                    z: 60

                    MouseArea { anchors.fill: parent; onClicked: root.confirmTitle = "" }

                    Rectangle {
                        width: 380; height: 176; radius: 24
                        anchors.centerIn: parent
                        color: "#F5061221"
                        border.color: root.confirmCol; border.width: 2

                        MouseArea { anchors.fill: parent }

                        Column {
                            anchors.fill: parent; anchors.margins: 22; spacing: 12
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.confirmTitle
                                color: root.confirmCol; font.family: root.monoFont; font.pixelSize: 16; font.bold: true
                            }
                            Text {
                                width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter
                                text: root.confirmBody
                                color: root.colText; font.family: root.monoFont; font.pixelSize: 11
                            }
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 14
                                Rectangle {
                                    width: 128; height: 38; radius: 19
                                    color: cancelMa.containsMouse ? "#3000DCFF" : "#1400DCFF"
                                    border.color: "#5500DCFF"; border.width: 1.2
                                    Text { anchors.centerIn: parent; text: "Cancel"; color: root.colText; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                    MouseArea { id: cancelMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.confirmTitle = "" }
                                }
                                Rectangle {
                                    width: 128; height: 38; radius: 19
                                    color: okMa.containsMouse ? root.confirmCol : "#44FF3C3C"
                                    border.color: root.confirmCol; border.width: 1.5
                                    Text { anchors.centerIn: parent; text: "Yes, Continue"; color: okMa.containsMouse ? "#04101B" : "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                    MouseArea {
                                        id: okMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            const c = root.confirmCmd;
                                            root.confirmTitle = "";
                                            root.launcherOpen = false;
                                            root.runCmd(c);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 5) SMARTWATCH QUICK SETTINGS CONTROL CENTER (WlrLayer.Overlay)
    //    Hands + Wi-Fi (with Inline Password UI!) + Bluetooth + Sound + Speed + Cam
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            visible: root.settingsOpen
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.settingsOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            Item {
                anchors.fill: parent
                focus: root.settingsOpen
                Keys.onEscapePressed: {
                    if (root.wifiPromptSsid.length > 0) root.wifiPromptSsid = "";
                    else root.settingsOpen = false;
                }

                Rectangle {
                    anchors.fill: parent
                    color: "#77020810"
                    MouseArea { anchors.fill: parent; onClicked: root.settingsOpen = false }
                }

                // Floating Smartwatch Quick Settings Card (Scrollable if screen is short)
                Rectangle {
                    id: qsCard
                    width: 416
                    height: Math.min(parent.height - 84, qsCol.implicitHeight + 36)
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: 58
                    anchors.rightMargin: 16
                    radius: 26
                    color: "#F2050F1D"
                    border.color: root.colCyan
                    border.width: 1.5
                    clip: true

                    MouseArea { anchors.fill: parent }

                    Flickable {
                        anchors.fill: parent
                        anchors.margins: 18
                        contentHeight: qsCol.implicitHeight
                        contentWidth: width
                        boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: qsCol
                            width: parent.width
                            spacing: 12

                            // ---- Header ----
                            RowLayout {
                                width: parent.width
                                Text {
                                    text: "◉ QUICK SETTINGS"
                                    color: root.colCyan; font.family: root.monoFont; font.pixelSize: 13; font.bold: true; font.letterSpacing: 1.4
                                }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    width: 30; height: 30; radius: 15
                                    color: qsCloseMa.containsMouse ? "#CCFF3C3C" : "#35FF3C3C"
                                    border.color: root.colRed; border.width: 1
                                    Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                                    MouseArea { id: qsCloseMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.settingsOpen = false }
                                }
                            }

                            // ---- 5 Smartwatch Circular Quick-Toggle Bubbles ----
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter
                                spacing: 11

                                // 1) Hands
                                Column {
                                    spacing: 4
                                    Rectangle {
                                        width: 62; height: 62; radius: 31
                                        scale: t1Ma.containsMouse ? 1.10 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.jarvisState === "AWAKE" ? "#3578FF78" : "#181C2E40"
                                        border.color: root.jarvisState === "AWAKE" ? root.colGreen : "#4400DCFF"; border.width: 2
                                        Text { anchors.centerIn: parent; text: "󰍽"; color: root.jarvisState === "AWAKE" ? root.colGreen : root.colSub; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: t1Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "toggle"]) }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.jarvisState === "AWAKE" ? "Hands" : "Asleep"; color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                }

                                // 2) Wi-Fi
                                Column {
                                    spacing: 4
                                    Rectangle {
                                        width: 62; height: 62; radius: 31
                                        scale: t2Ma.containsMouse ? 1.10 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.wifiEnabled ? "#3000DCFF" : "#181C2E40"
                                        border.color: root.wifiEnabled ? root.colCyan : "#4400DCFF"; border.width: 2
                                        Text { anchors.centerIn: parent; text: root.wifiEnabled ? "󰖩" : "󰖪"; color: root.wifiEnabled ? root.colCyan : root.colSub; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea {
                                            id: t2Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: { root.runCmd(["nmcli", "radio", "wifi", root.wifiEnabled ? "off" : "on"]); netRefreshDelay.restart(); }
                                        }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.wifiEnabled ? "Wi-Fi" : "No Wi-Fi"; color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                }

                                // 3) Bluetooth
                                Column {
                                    spacing: 4
                                    Rectangle {
                                        width: 62; height: 62; radius: 31
                                        scale: tBtMa.containsMouse ? 1.10 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.btPowered ? "#325CE1FF" : "#181C2E40"
                                        border.color: root.btPowered ? "#5CE1FF" : "#4400DCFF"; border.width: 2
                                        Text { anchors.centerIn: parent; text: root.btPowered ? "󰂯" : "󰂲"; color: root.btPowered ? "#5CE1FF" : root.colSub; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea {
                                            id: tBtMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-bt-helper", root.btPowered ? "off" : "on"]);
                                                btRefreshDelay.restart();
                                            }
                                        }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.btPowered ? "BT On" : "BT Off"; color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                }

                                // 4) Cam Preview
                                Column {
                                    spacing: 4
                                    Rectangle {
                                        width: 62; height: 62; radius: 31
                                        scale: t3Ma.containsMouse ? 1.10 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: "#26FFBE00"; border.color: root.colAmber; border.width: 2
                                        Text { anchors.centerIn: parent; text: "󰄀"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: t3Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"]) }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Cam HUD"; color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                }

                                // 5) Emergency Stop
                                Column {
                                    spacing: 4
                                    Rectangle {
                                        width: 62; height: 62; radius: 31
                                        scale: t4Ma.containsMouse ? 1.10 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: "#32FF3C3C"; border.color: root.colRed; border.width: 2
                                        Text { anchors.centerIn: parent; text: "󰚦"; color: root.colRed; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: t4Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "stop"]) }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: "E-Stop"; color: "#FFB4B4"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                }
                            }

                            Timer { id: netRefreshDelay; interval: 800; repeat: false; onTriggered: root.refreshNetwork() }
                            Timer { id: btRefreshDelay;  interval: 800; repeat: false; onTriggered: root.refreshBluetooth() }

                            // ---- SOUND VOLUME SLIDER ----
                            Rectangle {
                                width: parent.width; height: 74; radius: 16
                                color: "#1400DCFF"; border.color: "#3500DCFF"; border.width: 1

                                Column {
                                    anchors.fill: parent; anchors.margins: 10; spacing: 7
                                    RowLayout {
                                        width: parent.width
                                        Text { text: root.volMuted ? "󰖁 SOUND (MUTED)" : "󰕾 SOUND VOLUME"; color: root.volMuted ? root.colRed : root.colCyan; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                        Item { Layout.fillWidth: true }
                                        Text { text: root.volPct + "%"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                    }
                                    RowLayout {
                                        width: parent.width; spacing: 10
                                        Rectangle {
                                            Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                                            color: root.volMuted ? "#45FF3C3C" : "#2200DCFF"; border.color: root.volMuted ? root.colRed : root.colCyan
                                            Text { anchors.centerIn: parent; text: root.volMuted ? "󰖁" : "󰕾"; color: root.volMuted ? root.colRed : root.colCyan; font.family: root.monoFont; font.pixelSize: 13 }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]) }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 26; radius: 13
                                            color: "#091829"; border.color: "#4500DCFF"; border.width: 1
                                            Rectangle { width: Math.max(26, parent.width * (root.volPct / 100.0)); height: parent.height; radius: 13; color: root.volMuted ? "#55FF3C3C" : "#AA00DCFF" }
                                            Rectangle { width: 22; height: 22; radius: 11; y: 2; x: Math.max(2, Math.min(parent.width - 24, parent.width * (root.volPct / 100.0) - 11)); color: "#FFFFFF"; border.color: root.colCyan; border.width: 2 }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                function setX(mx) { root.setVolumePct(Math.round(Math.max(0, Math.min(1, mx / width)) * 100)); }
                                                onPressed: (m) => setX(m.x)
                                                onPositionChanged: (m) => { if (pressed) setX(m.x); }
                                            }
                                        }
                                    }
                                }
                            }

                            // ---- HAND SENSITIVITY SLIDER ----
                            Rectangle {
                                width: parent.width; height: 74; radius: 16
                                color: "#14FFBE00"; border.color: "#40FFBE00"; border.width: 1

                                Column {
                                    anchors.fill: parent; anchors.margins: 10; spacing: 7
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "󰓅 HAND CURSOR SPEED"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                        Item { Layout.fillWidth: true }
                                        Text { text: root.jarvisSens.toFixed(2) + "x"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                    }
                                    RowLayout {
                                        width: parent.width; spacing: 8
                                        Rectangle {
                                            Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14
                                            color: "#22FFBE00"; border.color: root.colAmber
                                            Text { anchors.centerIn: parent; text: "−"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 14; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.setSensitivity(root.jarvisSens - 0.15) }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 26; radius: 13
                                            color: "#091829"; border.color: "#55FFBE00"; border.width: 1
                                            readonly property real norm: Math.max(0.0, Math.min(1.0, (root.jarvisSens - 0.4) / 2.0))
                                            Rectangle { width: Math.max(26, parent.width * parent.norm); height: parent.height; radius: 13; color: "#AAFFBE00" }
                                            Rectangle { width: 22; height: 22; radius: 11; y: 2; x: Math.max(2, Math.min(parent.width - 24, parent.width * parent.norm - 11)); color: "#FFFFFF"; border.color: root.colAmber; border.width: 2 }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                function setX(mx) { root.setSensitivity(0.4 + Math.max(0, Math.min(1, mx / width)) * 2.0); }
                                                onPressed: (m) => setX(m.x)
                                                onPositionChanged: (m) => { if (pressed) setX(m.x); }
                                            }
                                        }
                                        Rectangle {
                                            Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14
                                            color: "#2278FF78"; border.color: root.colGreen
                                            Text { anchors.centerIn: parent; text: "+"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 14; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.setSensitivity(root.jarvisSens + 0.15) }
                                        }
                                    }
                                }
                            }

                            // ---- CAMERA SWITCHER + DROIDCAM URL ----
                            Rectangle {
                                width: parent.width; height: 112; radius: 16
                                color: "#1400DCFF"; border.color: "#3500DCFF"; border.width: 1

                                Column {
                                    anchors.fill: parent; anchors.margins: 10; spacing: 7
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "󰄀 CAMERA SOURCE"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                        Item { Layout.fillWidth: true }
                                        Text { text: root.jarvisCamOk ? ("ONLINE · " + root.jarvisFps.toFixed(0) + " FPS") : "OFFLINE"; color: root.jarvisCamOk ? root.colGreen : root.colRed; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                    }
                                    Row {
                                        spacing: 8; anchors.horizontalCenter: parent.horizontalCenter
                                        Repeater {
                                            model: [
                                                { label: "Cam 0",    src: "0" },
                                                { label: "Cam 1",    src: "1" },
                                                { label: "DroidCam", src: "droidcam" }
                                            ]
                                            Rectangle {
                                                required property var modelData
                                                readonly property bool isCur: (modelData.src === "droidcam") ? (root.jarvisCamera.indexOf("http") === 0) : (root.jarvisCamera === modelData.src)
                                                width: 112; height: 28; radius: 14
                                                color: isCur ? root.colCyan : (cbMa.containsMouse ? "#3000DCFF" : "#0A1B2E")
                                                border.color: isCur ? root.colCyan : "#4500DCFF"; border.width: 1.2
                                                Text { anchors.centerIn: parent; text: modelData.label; color: isCur ? "#04101B" : root.colText; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                                MouseArea {
                                                    id: cbMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    onClicked: root.switchCamera(modelData.src === "droidcam" ? (droidInput.text.trim() || root.savedDroidcam) : modelData.src)
                                                }
                                            }
                                        }
                                    }
                                    RowLayout {
                                        width: parent.width; spacing: 6
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 14
                                            color: "#06111E"; border.color: droidInput.activeFocus ? root.colCyan : "#4000DCFF"
                                            TextInput {
                                                id: droidInput; anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                                verticalAlignment: TextInput.AlignVCenter; clip: true
                                                text: root.savedDroidcam; color: root.colText; selectionColor: root.colCyan; selectedTextColor: "#04101B"
                                                font.family: root.monoFont; font.pixelSize: 9
                                                onAccepted: root.switchCamera(text)
                                            }
                                        }
                                        Rectangle {
                                            Layout.preferredWidth: 50; Layout.preferredHeight: 28; radius: 14
                                            color: "#2878FF78"; border.color: root.colGreen
                                            Text { anchors.centerIn: parent; text: "GO"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.switchCamera(droidInput.text) }
                                        }
                                    }
                                }
                            }

                            // ---- WI-FI & INLINE PASSWORD UI ----
                            Rectangle {
                                width: parent.width
                                height: netCol.implicitHeight + 20
                                radius: 16
                                color: "#1400DCFF"; border.color: "#3500DCFF"; border.width: 1

                                Column {
                                    id: netCol
                                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10
                                    spacing: 7

                                    RowLayout {
                                        width: parent.width
                                        Text {
                                            text: (root.netKind === "Wi-Fi" ? "󰖩 " : "󰈀 ") + root.netKind.toUpperCase()
                                            color: root.netKind === "Offline" ? root.colRed : root.colCyan
                                            font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                                        }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            Layout.preferredWidth: 56; Layout.preferredHeight: 22; radius: 11
                                            color: "#1C00DCFF"; border.color: "#4500DCFF"
                                            Text { anchors.centerIn: parent; text: root.wifiScanning ? "..." : "Scan"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: { root.runCmd(["nmcli", "device", "wifi", "rescan"]); netRefreshDelay.restart(); }
                                            }
                                        }
                                    }

                                    Text {
                                        width: parent.width; elide: Text.ElideRight
                                        text: root.netName + (root.netIp.length > 0 ? ("  ·  " + root.netIp) : "")
                                        color: root.colText; font.family: root.monoFont; font.pixelSize: 10
                                    }

                                    Text {
                                        visible: root.wifiStatusMsg.length > 0
                                        width: parent.width; elide: Text.ElideRight
                                        text: root.wifiStatusMsg
                                        color: root.wifiStatusMsg.toLowerCase().indexOf("fail") !== -1 ? root.colRed : root.colGreen
                                        font.family: root.monoFont; font.pixelSize: 9; font.bold: true
                                    }

                                    // Inline Wi-Fi Password Entry Box (zero terminal needed!)
                                    Rectangle {
                                        visible: root.wifiPromptSsid.length > 0
                                        width: parent.width; height: 76; radius: 12
                                        color: "#E8071626"; border.color: root.colAmber; border.width: 1.2

                                        Column {
                                            anchors.fill: parent; anchors.margins: 8; spacing: 6
                                            Text {
                                                text: "Password for " + root.wifiPromptSsid
                                                color: root.colAmber; font.family: root.monoFont; font.pixelSize: 9; font.bold: true
                                            }
                                            RowLayout {
                                                width: parent.width; spacing: 5
                                                Rectangle {
                                                    Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 14
                                                    color: "#050D17"; border.color: wifiPassInput.activeFocus ? root.colCyan : "#4500DCFF"
                                                    TextInput {
                                                        id: wifiPassInput
                                                        anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                                        verticalAlignment: TextInput.AlignVCenter; clip: true
                                                        echoMode: root.wifiShowPass ? TextInput.Normal : TextInput.Password
                                                        color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 10
                                                        onAccepted: root.connectWifi(root.wifiPromptSsid, wifiPassInput.text)
                                                    }
                                                }
                                                Rectangle {
                                                    Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14
                                                    color: "#2200DCFF"; border.color: "#4500DCFF"
                                                    Text { anchors.centerIn: parent; text: root.wifiShowPass ? "󰈉" : "󰈈"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 12 }
                                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.wifiShowPass = !root.wifiShowPass }
                                                }
                                                Rectangle {
                                                    Layout.preferredWidth: 56; Layout.preferredHeight: 28; radius: 14
                                                    color: "#3278FF78"; border.color: root.colGreen
                                                    Text { anchors.centerIn: parent; text: "Join"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.connectWifi(root.wifiPromptSsid, wifiPassInput.text) }
                                                }
                                                Rectangle {
                                                    Layout.preferredWidth: 26; Layout.preferredHeight: 28; radius: 13
                                                    color: "#32FF3C3C"; border.color: root.colRed
                                                    Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.wifiPromptSsid = "" }
                                                }
                                            }
                                        }
                                    }

                                    // Nearby Wi-Fi Networks
                                    Column {
                                        width: parent.width; spacing: 4
                                        visible: root.wifiList.length > 0

                                        Repeater {
                                            model: root.wifiList
                                            Rectangle {
                                                required property var modelData
                                                width: parent.width; height: 28; radius: 14
                                                color: modelData.active ? "#2E00DCFF" : (wfMa.containsMouse ? "#2000DCFF" : "#081626")
                                                border.color: modelData.active ? root.colCyan : "#3000DCFF"

                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                                    Text {
                                                        text: (modelData.active ? "● " : "○ ") + modelData.ssid
                                                        color: modelData.active ? "#FFFFFF" : root.colText
                                                        font.family: root.monoFont; font.pixelSize: 10; font.bold: modelData.active
                                                        elide: Text.ElideRight; Layout.fillWidth: true
                                                    }
                                                    Text {
                                                        visible: modelData.secured && !modelData.saved
                                                        text: "󰌾"
                                                        color: root.colAmber; font.family: root.monoFont; font.pixelSize: 10
                                                    }
                                                    Text { text: modelData.signal + "%"; color: root.colSub; font.family: root.monoFont; font.pixelSize: 9 }
                                                }
                                                MouseArea {
                                                    id: wfMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        if (modelData.active) return;
                                                        if (modelData.secured && !modelData.saved) {
                                                            root.wifiPromptSsid = modelData.ssid;
                                                            wifiPassInput.text = "";
                                                            wifiPassInput.forceActiveFocus();
                                                        } else {
                                                            root.connectWifi(modelData.ssid, "");
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ---- BLUETOOTH DEVICES CARD ----
                            Rectangle {
                                width: parent.width
                                height: btCol.implicitHeight + 20
                                radius: 16
                                color: "#145CE1FF"; border.color: "#355CE1FF"; border.width: 1

                                Column {
                                    id: btCol
                                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10
                                    spacing: 7

                                    RowLayout {
                                        width: parent.width
                                        Text {
                                            text: root.btPowered ? "󰂯 BLUETOOTH" : "󰂲 BLUETOOTH (OFF)"
                                            color: root.btPowered ? "#5CE1FF" : root.colSub
                                            font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                                        }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            visible: root.btAvailable && root.btPowered
                                            Layout.preferredWidth: 56; Layout.preferredHeight: 22; radius: 11
                                            color: "#1C5CE1FF"; border.color: "#455CE1FF"
                                            Text { anchors.centerIn: parent; text: root.btScanning ? "..." : "Scan"; color: "#5CE1FF"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    root.btScanning = true;
                                                    root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-bt-helper", "scan"]);
                                                    btScanDone.restart();
                                                }
                                            }
                                        }
                                    }

                                    Timer { id: btScanDone; interval: 4500; repeat: false; onTriggered: root.refreshBluetooth() }

                                    Text {
                                        visible: !root.btAvailable || !root.btPowered || root.btDevices.length === 0
                                        text: !root.btAvailable
                                            ? "No Bluetooth adapter detected (pass USB BT in VM or run on laptop)"
                                            : (!root.btPowered ? "Tap the Bluetooth circle above to turn on" : "No paired devices yet — click Scan")
                                        width: parent.width; wrapMode: Text.WordWrap
                                        color: root.colSub; font.family: root.monoFont; font.pixelSize: 9
                                    }

                                    Column {
                                        width: parent.width; spacing: 4
                                        visible: root.btAvailable && root.btPowered && root.btDevices.length > 0

                                        Repeater {
                                            model: root.btDevices
                                            Rectangle {
                                                required property var modelData
                                                width: parent.width; height: 28; radius: 14
                                                color: modelData.connected ? "#2E78FF78" : (btdMa.containsMouse ? "#205CE1FF" : "#081626")
                                                border.color: modelData.connected ? root.colGreen : "#305CE1FF"

                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                                    Text {
                                                        text: (modelData.connected ? "● " : "○ ") + modelData.name
                                                        color: modelData.connected ? "#FFFFFF" : root.colText
                                                        font.family: root.monoFont; font.pixelSize: 10; font.bold: modelData.connected
                                                        elide: Text.ElideRight; Layout.fillWidth: true
                                                    }
                                                    Text {
                                                        text: modelData.connected ? "Connected" : "Connect"
                                                        color: modelData.connected ? root.colGreen : "#5CE1FF"
                                                        font.family: root.monoFont; font.pixelSize: 9; font.bold: true
                                                    }
                                                }
                                                MouseArea {
                                                    id: btdMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-bt-helper", modelData.connected ? "disconnect" : "connect", modelData.mac]);
                                                        btRefreshDelay.restart();
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 6) LIVE GESTURE CALLOUT PILL
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { bottom: true }
            margins { bottom: 72 }
            implicitWidth: 320
            implicitHeight: 34
            visible: !root.launcherOpen && !root.settingsOpen && (
                  root.jarvisState === "STOPPED"
                  || (root.jarvisState === "AWAKE" && (root.jarvisMode === "PINCH" || root.jarvisMode === "SCROLL" || root.jarvisMode === "PAUSED" || root.jarvisMsg.length > 0))
            )
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            Rectangle {
                anchors.fill: parent
                radius: 17
                color: "#E8071525"
                border.color: root.accentColor
                border.width: 1.5

                Row {
                    anchors.centerIn: parent
                    spacing: 10
                    Text {
                        text: root.jarvisState === "STOPPED" ? "EMERGENCY STOP ACTIVE" : root.friendlyHandLabel
                        color: root.accentColor; font.family: root.monoFont; font.pixelSize: 11; font.bold: true
                    }
                    Text {
                        visible: root.jarvisMsg.length > 0 && root.jarvisState !== "STOPPED"
                        text: root.jarvisMsg
                        color: root.colText; font.family: root.monoFont; font.pixelSize: 11
                    }
                }
            }
        }
    }
}
JARVIS_QML_EOF

echo "[7/7] Updating Sway config (Polkit, Portals, USB auto-mount, swayidle, shortcuts)..."
cat <<EOF > "$HOME/.config/sway/config"
# ==================== JARVIS OS v4.0 // DAILY-DRIVER SWAY ====================
set \$mod Mod4
set \$term foot
set \$menu $HOME/.local/bin/jarvis-apps
set \$settings $HOME/.local/bin/jarvis-settings

# Clean full-width tabs by default (toggle split with Super+W or dock Tabs)
workspace_layout tabbed
default_border normal 2
default_floating_border normal 2
titlebar_border_thickness 1
titlebar_padding 8 4
font pango:JetBrainsMono Nerd Font Bold 9
gaps inner 8
gaps outer 6
smart_gaps off

# class                 border    bg        text      indicator child_border
client.focused          #00dcff   #081d30   #e6fbff   #ffbe00   #00dcff
client.focused_inactive #15364a   #06111d   #7fa8b8   #15364a   #15364a
client.unfocused        #0e2433   #050a12   #5a7d8c   #0e2433   #0e2433
client.urgent           #ff3c3c   #2a0a0a   #ffffff   #ff3c3c   #ff3c3c

output * bg $JARVIS_DATA/wallpaper.png fill

# Keep camera preview & polkit dialogs floating neatly
for_window [title="JARVIS OS PREVIEW"] floating enable, resize set 460 360
for_window [app_id="org.kde.polkit-kde-authentication-agent-1"] floating enable

# Middle-click any window titlebar/border to close instantly
bindsym --border button2 kill

# Core App & OS Keybinds
bindsym \$mod+Return exec \$term
bindsym \$mod+space exec \$menu
bindsym \$mod+s exec \$settings
bindsym \$mod+q kill
bindsym Mod1+F4 kill
bindsym \$mod+f fullscreen toggle
bindsym \$mod+w layout toggle tabbed split
bindsym \$mod+l exec swaylock
bindsym \$mod+Shift+space floating toggle
bindsym \$mod+Shift+r reload
bindsym \$mod+Shift+e exec swaynag -t warning -m 'Exit JARVIS OS session?' -B 'Yes, exit' 'swaymsg exit'

# Direct JARVIS Gesture Daemon Controls
bindsym \$mod+j exec $HOME/.local/bin/jarvisctl toggle
bindsym \$mod+p exec $HOME/.local/bin/jarvisctl preview
bindsym \$mod+e exec $HOME/.local/bin/jarvisctl stop
bindsym \$mod+g exec $HOME/.local/bin/jarvisctl profile
bindsym \$mod+equal exec $HOME/.local/bin/jarvisctl faster
bindsym \$mod+minus exec $HOME/.local/bin/jarvisctl slower

# Focus & Workspaces
bindsym \$mod+Left focus left
bindsym \$mod+Right focus right
bindsym \$mod+Up focus up
bindsym \$mod+Down focus down
bindsym \$mod+Shift+Left move left
bindsym \$mod+Shift+Right move right
bindsym \$mod+Shift+Up move up
bindsym \$mod+Shift+Down move down

bindsym \$mod+1 workspace number 1
bindsym \$mod+2 workspace number 2
bindsym \$mod+3 workspace number 3
bindsym \$mod+4 workspace number 4
bindsym \$mod+5 workspace number 5
bindsym \$mod+Shift+1 move container to workspace number 1
bindsym \$mod+Shift+2 move container to workspace number 2
bindsym \$mod+Shift+3 move container to workspace number 3
bindsym \$mod+Shift+4 move container to workspace number 4
bindsym \$mod+Shift+5 move container to workspace number 5

floating_modifier \$mod normal

# --- Daily-Driver Background Plumbing ---
exec dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP=sway SWAYSOCK DISPLAY QT_QPA_PLATFORMTHEME
exec systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP SWAYSOCK DISPLAY QT_QPA_PLATFORMTHEME
exec sh -c "systemctl --user restart xdg-desktop-portal-wlr xdg-desktop-portal-gtk xdg-desktop-portal 2>/dev/null || true"
exec sh -c "pgrep -f polkit-kde-authentication-agent-1 >/dev/null || /usr/lib/polkit-kde-authentication-agent-1 &"
exec sh -c "pgrep -x udiskie >/dev/null || udiskie --automount --notify &"
exec sh -c "pkill -x swayidle 2>/dev/null || true; swayidle -w timeout 600 'swaylock -f' timeout 900 'swaymsg \"output * power off\"' resume 'swaymsg \"output * power on\"' before-sleep 'swaylock -f' &"

# --- JARVIS OS v4.0 Shell & Gesture Daemon ---
exec_always sh -c "pkill -x waybar 2>/dev/null || true; pkill -x wofi 2>/dev/null || true; pkill -x quickshell 2>/dev/null || true; sleep 0.2; quickshell -c jarvis > /tmp/jarvis-quickshell.log 2>&1 &"
exec_always sh -c "pkill -x mako 2>/dev/null || true; mako"
exec_always sh -c "pkill -f VBoxClient 2>/dev/null || true; (VBoxClient --clipboard --session-type wayland || VBoxClient --wayland) 2>/dev/null || true"
exec systemctl --user restart jarvisd.service
EOF

# Start daily-driver daemons live right now if inside Sway
if [[ -n "${SWAYSOCK:-}" ]]; then
  dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP=sway SWAYSOCK DISPLAY QT_QPA_PLATFORMTHEME 2>/dev/null || true
  systemctl --user restart xdg-desktop-portal-wlr xdg-desktop-portal-gtk xdg-desktop-portal 2>/dev/null || true
  pgrep -f polkit-kde-authentication-agent-1 >/dev/null || (/usr/lib/polkit-kde-authentication-agent-1 >/dev/null 2>&1 &)
  pgrep -x udiskie >/dev/null || (udiskie --automount --notify >/dev/null 2>&1 &)
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v4.0 PHASE 1 COMPLETE!"
echo "  * Open APPS (Super+Space): auto-discovers all installed apps"
echo "    with Search Bar, Page arrows, Running Dots & Safe Power UI."
echo "  * Open QUICK SETTINGS (Super+S): Wi-Fi with inline password"
echo "    prompt, Bluetooth toggle/devices, Sound, Speed & Camera."
echo "  * Background Arc Reactor now auto-pauses when windows open!"
echo "  * Polkit, XDG screen sharing, USB auto-mount, swayidle & VM"
echo "    vs bare-metal GPU auto-detect are all active."
echo "=============================================================="
