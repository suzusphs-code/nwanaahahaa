#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v3.1 - SMARTWATCH QUICK SETTINGS CONTROL CENTER + RADIAL APP HUB
#
# Adds a gesture-friendly smartwatch Quick Settings panel directly inside
# Quickshell (no reboot needed, applies live in ~2 seconds):
#   * 4 circular smartwatch toggles: Hands On/Off, Wi-Fi On/Off, Cam View, E-Stop
#   * Pinch-draggable Sound Volume slider + Mute button (PipeWire wpctl)
#   * Pinch-draggable Hand Cursor Speed slider (0.4x - 2.4x) + fine -/+ buttons
#   * 1-click Camera Switcher (Cam 0, Cam 1, DroidCam) + editable DroidCam URL
#   * Wi-Fi & Network card (live SSID/IP, Scan, 1-click connect, full Wi-Fi UI)
#   * Adds Super+S shortcut & ~/.local/bin/jarvis-settings CLI toggle
#   * Upgrades jarvisd + jarvisctl to support live `jarvisctl sens <value>`
#     and auto-remembers your last DroidCam URL
# ==============================================================================
set -euo pipefail

JARVIS_HOME="$HOME/.jarvis-os"
JARVIS_CFG="$HOME/.config/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"
BIN_DIR="$HOME/.local/bin"

echo ""
echo "=============================================================="
echo "   J.A.R.V.I.S  O S  v3.1  //  SMARTWATCH QUICK SETTINGS      "
echo "=============================================================="
echo ""

mkdir -p "$QS_DIR" "$BIN_DIR" "$JARVIS_CFG"

echo "[1/4] Creating jarvis-settings toggle helper & upgrading jarvisctl/jarvisd..."
cat <<'EOF' > "$BIN_DIR/jarvis-settings"
#!/usr/bin/env bash
date +%s%N > /tmp/jarvis_settings_toggle
EOF
chmod +x "$BIN_DIR/jarvis-settings"
date +%s%N > /tmp/jarvis_settings_toggle
[[ -f /tmp/jarvis_apps_toggle ]] || date +%s%N > /tmp/jarvis_apps_toggle

if [[ -x "$JARVIS_HOME/venv/bin/python" ]]; then
  "$JARVIS_HOME/venv/bin/python" - <<'PYEOF'
import json
import os

# 1) Patch jarvisctl.py to accept `jarvisctl sens <value>`
p_ctl = os.path.expanduser("~/.jarvis-os/jarvisctl.py")
if os.path.isfile(p_ctl):
    src = open(p_ctl, "r", encoding="utf-8").read()
    if 'elif cmd == "sens"' not in src:
        target = '    elif cmd == "exec" and len(args) > 1:\n        req["action"] = args[1]'
        repl = (
            '    elif cmd == "sens" and len(args) > 1:\n'
            '        req["value"] = float(args[1])\n'
            '    elif cmd == "exec" and len(args) > 1:\n'
            '        req["action"] = args[1]'
        )
        if target in src:
            open(p_ctl, "w", encoding="utf-8").write(src.replace(target, repl, 1))
            print("      Upgraded jarvisctl.py with direct `sens <value>` command.")

# 2) Patch jarvisd_linux.py with live sens/camera telemetry, `sens` op, and DroidCam URL memory
p_d = os.path.expanduser("~/.jarvis-os/jarvisd_linux.py")
if os.path.isfile(p_d):
    src = open(p_d, "r", encoding="utf-8").read()
    changed = False
    replacements = [
        (
            'def write_hud_status(state, mode, profile, fps, cam_ok, msg="", pinch_prog=0.0):',
            'def write_hud_status(state, mode, profile, fps, cam_ok, msg="", pinch_prog=0.0, sens=1.0, camera="0"):',
        ),
        (
            '        "ts": round(time.time(), 2),',
            '        "sens": round(float(sens), 2),\n        "camera": str(camera),\n        "ts": round(time.time(), 2),',
        ),
        (
            'write_hud_status(st, D.mode, actions.profile, fps, True, status_msg[0], p_prog)',
            'write_hud_status(st, D.mode, actions.profile, fps, True, status_msg[0], p_prog, S.sens, S.camera)',
        ),
        (
            '                                     "NO CAM", actions.profile, 0.0, False, f"Reconnecting {S.camera}...")',
            '                                     "NO CAM", actions.profile, 0.0, False, f"Reconnecting {S.camera}...", 0.0, S.sens, S.camera)',
        ),
    ]
    for old, new in replacements:
        if old in src and (old != '        "ts": round(time.time(), 2),' or '"sens":' not in src):
            src = src.replace(old, new, 1)
            changed = True

    old_slower = (
        '        if op == "slower":\n'
        '            S.sens = round(max(0.3, S.sens / 1.2), 2)\n'
        '            S.save()\n'
        '            osys.notify("JARVIS", f"Sensitivity x{S.sens}")\n'
        '            return {"ok": True, "sens": S.sens}'
    )
    new_slower = (
        old_slower + '\n'
        '        if op == "sens" and req.get("value") is not None:\n'
        '            S.sens = round(min(3.0, max(0.3, float(req["value"]))), 2)\n'
        '            S.save()\n'
        '            return {"ok": True, "sens": S.sens}'
    )
    if 'if op == "sens"' not in src and old_slower in src:
        src = src.replace(old_slower, new_slower, 1)
        changed = True

    old_cam = (
        '        if op == "camera" and req.get("source") is not None:\n'
        '            S.camera = parse_camera_arg(req["source"])\n'
        '            S.save()\n'
        '            cam.restart(S.camera)\n'
        '            return {"ok": True, "camera": S.camera}'
    )
    new_cam = (
        '        if op == "camera" and req.get("source") is not None:\n'
        '            S.camera = parse_camera_arg(req["source"])\n'
        '            S.save()\n'
        '            if isinstance(S.camera, str) and S.camera.startswith("http"):\n'
        '                try:\n'
        '                    os.makedirs(CONFIG_DIR, exist_ok=True)\n'
        '                    open(os.path.join(CONFIG_DIR, "last_droidcam.txt"), "w", encoding="utf-8").write(S.camera + "\\n")\n'
        '                except Exception:\n'
        '                    pass\n'
        '            cam.restart(S.camera)\n'
        '            osys.notify("JARVIS Camera", f"Switched to {S.camera}")\n'
        '            return {"ok": True, "camera": S.camera}'
    )
    if 'last_droidcam.txt' not in src and old_cam in src:
        src = src.replace(old_cam, new_cam, 1)
        changed = True

    if changed:
        open(p_d, "w", encoding="utf-8").write(src)
        print("      Upgraded jarvisd_linux.py with live sensitivity & camera telemetry.")
    else:
        print("      (jarvisd_linux.py already up to date)")

# 3) Seed last_droidcam.txt from existing config.json if present
cfg_p = os.path.expanduser("~/.config/jarvis/config.json")
dc_p = os.path.expanduser("~/.config/jarvis/last_droidcam.txt")
if os.path.isfile(cfg_p) and not os.path.isfile(dc_p):
    try:
        c = json.load(open(cfg_p, "r", encoding="utf-8")).get("camera", "")
        if isinstance(c, str) and c.startswith("http"):
            open(dc_p, "w", encoding="utf-8").write(c + "\n")
            print("      Saved your existing DroidCam URL for 1-click switching.")
    except Exception:
        pass
PYEOF
fi

echo "[2/4] Deploying JARVIS OS v3.1 Quickshell HUD + Quick Settings -> $QS_DIR/shell.qml..."
cat <<'JARVIS_QML_EOF' > "$QS_DIR/shell.qml"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// ============================================================================
//  J.A.R.V.I.S  O S  v3.1  //  SMARTWATCH RADIAL HUB + QUICK SETTINGS PANEL
//  - Animated Arc Reactor Desktop Layer (WlrLayer.Bottom)
//  - Friendly Top Bar (Hand Status, Desktops, Clock, Vol, Quick Settings, Close)
//  - Clean Floating Bottom Dock (Big easy-to-pinch everyday buttons)
//  - Smartwatch-Style Circular Radial App Hub (Inner + Outer Honeycomb Rings)
//  - Smartwatch-Style Quick Settings Control Center (Wi-Fi, Sound Slider,
//    Hand Sensitivity Slider, Camera Switcher + DroidCam IP editor)
//  - Non-Blocking Gesture Status Pill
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

    // ---- Overlays State ----
    property bool launcherOpen: false
    property bool settingsOpen: false
    property string lastAppsToken: ""
    property string lastSettingsToken: ""
    property string hoveredTitle: "APPS"
    property string hoveredDesc: "Pinch or click a circle to launch"
    property color hoveredColor: colCyan

    // ---- System & Network State ----
    property int cpuPct: 0
    property int ramPct: 0
    property int volPct: 50
    property bool volMuted: false
    property bool wifiEnabled: true
    property string netKind: "Checking..."
    property string netName: ""
    property string netIp: ""
    property var wifiList: []
    property bool wifiScanning: false
    property string clockTime: "--:--"
    property string clockDate: "--- -- ---"
    property string activeWin: ""
    property var workspaces: [
        { num: 1, focused: true, exists: true },
        { num: 2, focused: false, exists: false },
        { num: 3, focused: false, exists: false },
        { num: 4, focused: false, exists: false },
        { num: 5, focused: false, exists: false }
    ]

    // ---- Everyday Human Apps: Inner Ring (6 Primary) ----
    readonly property var innerApps: [
        { name: "Browser",  icon: "󰈹", desc: "Surf the web with Firefox",     col: "#FF8A3D", cmd: ["firefox"] },
        { name: "Files",    icon: "󰉋", desc: "Browse folders & downloads",    col: "#00DCFF", cmd: ["dolphin"] },
        { name: "Notes",    icon: "󰎚", desc: "Write & edit text files",       col: "#5CE1FF", cmd: ["kate"] },
        { name: "Calc",     icon: "󰪚", desc: "Quick calculator",              col: "#78FF78", cmd: ["kcalc"] },
        { name: "Photos",   icon: "󰋩", desc: "View pictures & screenshots",   col: "#C084FC", cmd: ["gwenview"] },
        { name: "Sound",    icon: "󰕾", desc: "Audio & microphone settings",   col: "#FFBE00", cmd: ["pavucontrol"] }
    ]

    // ---- Everyday Tools & OS Controls: Outer Ring (10 Secondary) ----
    readonly property var outerApps: [
        { name: "YouTube",  icon: "󰗃", desc: "Watch videos in browser",       col: "#FF5252", cmd: ["firefox", "https://www.youtube.com"] },
        { name: "Media",    icon: "󰕼", desc: "Play music & videos (VLC)",     col: "#FF9F43", cmd: ["vlc"] },
        { name: "Terminal", icon: "󰆍", desc: "Open command terminal",         col: "#00DCFF", cmd: ["foot"] },
        { name: "Monitor",  icon: "󰍛", desc: "Live CPU & memory monitor",     col: "#38BDF8", cmd: ["foot", "-e", "btop"] },
        { name: "Capture",  icon: "󰹑", desc: "Save screenshot to Pictures",   col: "#78FF78", cmd: ["sh", "-c", "mkdir -p ~/Pictures && f=~/Pictures/jarvis_$(date +%Y%m%d_%H%M%S).png && grim \"$f\" && notify-send 'JARVIS OS' \"Screenshot saved: $(basename $f)\""] },
        { name: "Cam HUD",  icon: "󰄀", desc: "Toggle hand-tracking camera",   col: "#FFBE00", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"] },
        { name: "Layout",   icon: "󰕰", desc: "Switch Tabs / Split windows",   col: "#00DCFF", cmd: ["swaymsg", "layout", "toggle", "tabbed", "split"] },
        { name: "Settings", icon: "󰒓", desc: "Open Quick Settings panel",     col: "#00DCFF", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-settings"] },
        { name: "Network",  icon: "󰖩", desc: "Full Wi-Fi & network setup",    col: "#78FF78", cmd: ["foot", "-e", "nmtui"] },
        { name: "Lock",     icon: "󰌾", desc: "Lock screen with password",     col: "#F472B6", cmd: ["swaylock"] }
    ]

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
    Process {
        id: launcherProc
    }

    function runCmd(argv) {
        launcherProc.command = argv;
        launcherProc.startDetached();
    }

    function openAppsHub() {
        root.settingsOpen = false;
        root.launcherOpen = !root.launcherOpen;
        root.hoveredTitle = "APPS";
        root.hoveredDesc = "Pinch or click a circle to launch";
        root.hoveredColor = root.colCyan;
    }

    function openQuickSettings() {
        root.launcherOpen = false;
        root.settingsOpen = !root.settingsOpen;
        if (root.settingsOpen) {
            refreshNetwork();
            droidcamFile.reload();
        }
    }

    function launchFromHub(app) {
        root.launcherOpen = false;
        root.hoveredTitle = "APPS";
        root.hoveredDesc = "Pinch or click a circle to launch";
        root.hoveredColor = root.colCyan;
        root.runCmd(app.cmd);
    }

    // ---- Throttled Volume & Sensitivity Setters (smooth dragging, no process spam) ----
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
        if (clean.indexOf("http") === 0) {
            root.savedDroidcam = clean;
        }
        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "camera", clean]);
    }

    // ---- Poll /tmp/jarvis_status.json ----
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
                    if (root.jarvisCamera.indexOf("http") === 0) {
                        root.savedDroidcam = root.jarvisCamera;
                    }
                }
            } catch (err) {}
        }
    }

    // ---- Saved DroidCam URL persistence ----
    FileView {
        id: droidcamFile
        path: Quickshell.env("HOME") + "/.config/jarvis/last_droidcam.txt"
        onLoaded: {
            const url = droidcamFile.text().trim();
            if (url.indexOf("http") === 0) root.savedDroidcam = url;
        }
    }

    // ---- Trigger Files: Super+Space (Apps Hub) & Super+S (Quick Settings) ----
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
        interval: 140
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

    // ---- System Telemetry & Focused Window Poller ----
    Process {
        id: sysProc
        command: [
            "sh", "-c",
            "cpu=$(awk '/^cpu /{u=$2+$4; t=$2+$4+$5; printf \"%d\", (t>0 ? u*100/t : 0)}' /proc/stat); " +
            "ram=$(free | awk '/Mem:/{printf \"%d\", $3*100/$2}'); " +
            "vol=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || echo 'Volume: 0.50'); " +
            "ws=$(swaymsg -t get_workspaces 2>/dev/null | jq -c '[.[] | {num:.num, focused:.focused}]' 2>/dev/null || echo '[]'); " +
            "win=$(swaymsg -t get_tree 2>/dev/null | jq -r '.. | select(.focused? == true) | (.app_id // .window_properties.class // .name // \"\")' 2>/dev/null | head -n1 | tr '|' ' '); " +
            "printf '%s|%s|%s|%s|%s' \"$cpu\" \"$ram\" \"$vol\" \"$ws\" \"$win\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = this.text.trim().split("|");
                if (parts.length >= 4) {
                    root.activeWin = (parts.length >= 5 && parts[4]) ? parts[4].slice(0, 18) : "";
                    const c = parseInt(parts[0], 10);
                    const r = parseInt(parts[1], 10);
                    if (!isNaN(c)) root.cpuPct = Math.max(0, Math.min(100, c));
                    if (!isNaN(r)) root.ramPct = Math.max(0, Math.min(100, r));
                    if (!volApplyTimer.running) {
                        const vtxt = parts[2];
                        root.volMuted = vtxt.indexOf("MUTED") !== -1;
                        const m = vtxt.match(/([0-9]+\.[0-9]+)/);
                        if (m) root.volPct = Math.min(100, Math.round(parseFloat(m[1]) * 100));
                    }
                    try {
                        const arr = JSON.parse(parts[3]);
                        const map = {};
                        for (let i = 0; i < arr.length; i++) map[arr[i].num] = arr[i].focused;
                        const out = [];
                        for (let n = 1; n <= 5; n++) {
                            out.push({ num: n, focused: Boolean(map[n]), exists: (n in map) });
                        }
                        root.workspaces = out;
                    } catch (err) {}
                }
            }
        }
    }

    Timer {
        interval: 650
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!sysProc.running) sysProc.running = true;
        }
    }

    // ---- Network / Wi-Fi Poller (nmcli: works on both real Wi-Fi & VirtualBox NAT) ----
    Process {
        id: netProc
        command: [
            "sh", "-c",
            "radio=$(nmcli radio wifi 2>/dev/null || echo disabled); " +
            "act=$(nmcli -t -f TYPE,NAME,DEVICE connection show --active 2>/dev/null | grep -v '^loopback' | head -n1); " +
            "ip=$(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n1); " +
            "nets=$(nmcli -t -f IN-USE,SSID,SIGNAL device wifi list 2>/dev/null | awk -F: 'NF>=3 && $2!=\"\" && !seen[$2]++ {print $1 \"~\" $2 \"~\" $3}' | head -n 5 | paste -sd ';' -); " +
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
                        if (t.indexOf("wireless") !== -1 || t.indexOf("wifi") !== -1) {
                            root.netKind = "Wi-Fi";
                            root.netName = nm;
                        } else {
                            root.netKind = "Wired";
                            root.netName = nm;
                        }
                    }
                    const list = [];
                    const rawNets = (parts.length >= 4) ? parts[3].trim() : "";
                    if (rawNets.length > 0) {
                        const rows = rawNets.split(";");
                        for (let i = 0; i < rows.length; i++) {
                            const f = rows[i].split("~");
                            if (f.length >= 3 && f[1].length > 0) {
                                list.push({ active: (f[0] === "*"), ssid: f[1], signal: parseInt(f[2], 10) || 0 });
                            }
                        }
                    }
                    root.wifiList = list;
                }
            }
        }
    }

    function refreshNetwork() {
        root.wifiScanning = true;
        if (!netProc.running) netProc.running = true;
    }

    Timer {
        interval: 4000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!netProc.running) netProc.running = true;
        }
    }

    // ========================================================================
    // 1) ANIMATED ARC REACTOR DESKTOP LAYER (WlrLayer.Bottom)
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
                    running: !root.launcherOpen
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
                    for (let x = 0; x < w; x += step) {
                        ctx.moveTo(x, 0); ctx.lineTo(x, h);
                    }
                    for (let y = 0; y < h; y += step) {
                        ctx.moveTo(0, y); ctx.lineTo(w, y);
                    }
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
                    font.family: root.monoFont
                    font.pixelSize: 22
                    font.bold: true
                    font.letterSpacing: 3
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.friendlyHandLabel + (root.jarvisCamOk && root.jarvisState === "AWAKE" ? ("  ·  " + root.jarvisFps.toFixed(0) + " FPS") : "")
                    color: root.jarvisCamOk ? root.colAmber : root.colRed
                    font.family: root.monoFont
                    font.pixelSize: 11
                    font.bold: true
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Super+Space = Radial Apps   ·   Super+S = Quick Settings"
                    color: root.colSub
                    font.family: root.monoFont
                    font.pixelSize: 10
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
                                color: root.colText
                                font.family: root.monoFont
                                font.pixelSize: 11
                                font.bold: true
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton) {
                                    root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"]);
                                } else {
                                    root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "toggle"]);
                                }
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
                                    font.family: root.monoFont
                                    font.pixelSize: 11
                                    font.bold: true
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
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
                            Text {
                                text: root.clockTime
                                color: root.colCyan
                                font.family: root.monoFont
                                font.pixelSize: 12
                                font.bold: true
                            }
                            Text {
                                text: "·"
                                color: root.colAmber
                                font.family: root.monoFont
                                font.pixelSize: 12
                                font.bold: true
                            }
                            Text {
                                text: root.clockDate
                                color: root.colText
                                font.family: root.monoFont
                                font.pixelSize: 11
                                font.bold: true
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // --- Quick Settings Pill (Wi-Fi + Sound + Speed + Cam) ---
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
                            spacing: 8
                            Text {
                                text: root.netKind === "Offline" ? "󰤭" : (root.netKind === "Wi-Fi" ? "󰖩" : "󰈀")
                                color: root.settingsOpen ? "#04101B" : (root.netKind === "Offline" ? root.colRed : root.colCyan)
                                font.family: root.monoFont
                                font.pixelSize: 12
                            }
                            Text {
                                text: root.volMuted ? "󰖁" : ("󰕾 " + root.volPct + "%")
                                color: root.settingsOpen ? "#04101B" : (root.volMuted ? root.colRed : root.colText)
                                font.family: root.monoFont
                                font.pixelSize: 10
                                font.bold: true
                            }
                            Text {
                                text: "󰒓"
                                color: root.settingsOpen ? "#04101B" : root.colAmber
                                font.family: root.monoFont
                                font.pixelSize: 12
                            }
                        }

                        MouseArea {
                            id: qsTopMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.openQuickSettings()
                        }
                    }

                    // --- Friendly Active Window Controls ---
                    Row {
                        spacing: 5
                        visible: root.activeWin.length > 0

                        Rectangle {
                            width: 28; height: 26; radius: 13
                            color: floatMa.containsMouse ? "#3500DCFF" : "#1400DCFF"
                            border.color: "#4500DCFF"; border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: "⧉"
                                color: root.colCyan
                                font.family: root.monoFont; font.pixelSize: 12; font.bold: true
                            }
                            MouseArea {
                                id: floatMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.runCmd(["swaymsg", "floating", "toggle"])
                            }
                        }

                        Rectangle {
                            width: 28; height: 26; radius: 13
                            color: fullMa.containsMouse ? "#3500DCFF" : "#1400DCFF"
                            border.color: "#4500DCFF"; border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: "▢"
                                color: root.colCyan
                                font.family: root.monoFont; font.pixelSize: 12; font.bold: true
                            }
                            MouseArea {
                                id: fullMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.runCmd(["swaymsg", "fullscreen", "toggle"])
                            }
                        }

                        Rectangle {
                            width: 68; height: 26; radius: 13
                            color: closeMa.containsMouse ? "#DDFF3C3C" : "#45FF3C3C"
                            border.color: root.colRed; border.width: 1.2
                            Text {
                                anchors.centerIn: parent
                                text: "✕ Close"
                                color: closeMa.containsMouse ? "#FFFFFF" : "#FFB4B4"
                                font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                            }
                            MouseArea {
                                id: closeMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.runCmd(["swaymsg", "kill"])
                            }
                        }
                    }

                    // --- Lock Button ---
                    Rectangle {
                        Layout.preferredHeight: 26
                        Layout.preferredWidth: 32
                        radius: 13
                        color: "#18FFBE00"
                        border.color: "#80FFBE00"
                        Text {
                            anchors.centerIn: parent
                            text: "󰌾"
                            color: root.colAmber
                            font.family: root.monoFont
                            font.pixelSize: 12
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.runCmd(["swaylock"])
                        }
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

                    // --- Circular APPS Hub Trigger ---
                    Rectangle {
                        width: 92; height: 38; radius: 19
                        color: root.launcherOpen ? root.colCyan : (appsMa.containsMouse ? "#4500DCFF" : "#2400DCFF")
                        border.color: root.colCyan
                        border.width: 1.5
                        Text {
                            anchors.centerIn: parent
                            text: root.launcherOpen ? "✕ CLOSE" : "◉ APPS"
                            color: root.launcherOpen ? "#04101B" : "#FFFFFF"
                            font.family: root.monoFont
                            font.pixelSize: 11
                            font.bold: true
                        }
                        MouseArea {
                            id: appsMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.openAppsHub()
                        }
                    }

                    Repeater {
                        model: [
                            { label: "󰈹 Web",    col: "#FF8A3D", cmd: ["firefox"] },
                            { label: "󰉋 Files",  col: "#00DCFF", cmd: ["dolphin"] },
                            { label: "󰎚 Notes",  col: "#5CE1FF", cmd: ["kate"] },
                            { label: "󰕰 Tabs",   col: "#FFBE00", cmd: ["swaymsg", "layout", "toggle", "tabbed", "split"] },
                            { label: "✕ Win",    col: "#FF5252", cmd: ["swaymsg", "kill"] }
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
                                font.family: root.monoFont
                                font.pixelSize: 10
                                font.bold: true
                            }

                            MouseArea {
                                id: dockMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.runCmd(modelData.cmd)
                            }
                        }
                    }

                    // --- Quick Settings Trigger ---
                    Rectangle {
                        width: 92; height: 38; radius: 19
                        color: root.settingsOpen ? root.colAmber : (qsDockMa.containsMouse ? "#40FFBE00" : "#1EFFBE00")
                        border.color: root.colAmber
                        border.width: 1.4
                        Text {
                            anchors.centerIn: parent
                            text: root.settingsOpen ? "✕ DONE" : "󰒓 QUICK"
                            color: root.settingsOpen ? "#04101B" : root.colAmber
                            font.family: root.monoFont
                            font.pixelSize: 11
                            font.bold: true
                        }
                        MouseArea {
                            id: qsDockMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.openQuickSettings()
                        }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 4) SMARTWATCH-STYLE CIRCULAR RADIAL APP HUB (WlrLayer.Overlay)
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
                Keys.onEscapePressed: root.launcherOpen = false

                Rectangle {
                    anchors.fill: parent
                    color: "#CC030912"
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.launcherOpen = false
                    }
                }

                Item {
                    id: radialField
                    width: 640
                    height: 640
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -10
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
                            ctx.beginPath(); ctx.arc(cx, cy, 136, 0, Math.PI * 2); ctx.stroke();
                            ctx.strokeStyle = "rgba(0, 220, 255, 0.14)";
                            ctx.beginPath(); ctx.arc(cx, cy, 246, 0, Math.PI * 2); ctx.stroke();
                            ctx.strokeStyle = "rgba(255, 190, 0, 0.20)";
                            ctx.setLineDash([6, 10]);
                            ctx.beginPath(); ctx.arc(cx, cy, 294, 0, Math.PI * 2); ctx.stroke();
                        }
                    }

                    Rectangle {
                        id: centerHub
                        width: 118; height: 118; radius: 59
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
                                font.family: root.monoFont; font.pixelSize: 12; font.bold: true
                            }
                        }

                        MouseArea {
                            id: centerMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: root.launcherOpen = false
                        }
                    }

                    Repeater {
                        model: root.innerApps
                        Rectangle {
                            required property var modelData
                            required property int index
                            readonly property real ang: (index / root.innerApps.length) * Math.PI * 2 - Math.PI / 2
                            readonly property real ringR: 136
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
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.icon; color: modelData.col; font.family: root.monoFont; font.pixelSize: 26 }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.name; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                            }
                            MouseArea {
                                id: innerMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onEntered: { root.hoveredTitle = modelData.name.toUpperCase(); root.hoveredDesc = modelData.desc; root.hoveredColor = modelData.col; }
                                onExited: { root.hoveredTitle = "APPS"; root.hoveredDesc = "Pinch or click a circle to launch"; root.hoveredColor = root.colCyan; }
                                onClicked: root.launchFromHub(modelData)
                            }
                        }
                    }

                    Repeater {
                        model: root.outerApps
                        Rectangle {
                            required property var modelData
                            required property int index
                            readonly property real ang: ((index + 0.5) / root.outerApps.length) * Math.PI * 2 - Math.PI / 2
                            readonly property real ringR: 246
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
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.icon; color: modelData.col; font.family: root.monoFont; font.pixelSize: 20 }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.name; color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                            }
                            MouseArea {
                                id: outerMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onEntered: { root.hoveredTitle = modelData.name.toUpperCase(); root.hoveredDesc = modelData.desc; root.hoveredColor = modelData.col; }
                                onExited: { root.hoveredTitle = "APPS"; root.hoveredDesc = "Pinch or click a circle to launch"; root.hoveredColor = root.colCyan; }
                                onClicked: root.launchFromHub(modelData)
                            }
                        }
                    }
                }

                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 28
                    spacing: 10

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: descText.implicitWidth + 34
                        height: 32; radius: 16
                        color: "#E8071626"
                        border.color: root.hoveredColor
                        border.width: 1.2
                        Text {
                            id: descText; anchors.centerIn: parent
                            text: root.hoveredTitle + "  —  " + root.hoveredDesc
                            color: root.colText; font.family: root.monoFont; font.pixelSize: 11; font.bold: true
                        }
                    }

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 10
                        Repeater {
                            model: [
                                { label: "󰌾 Lock",    col: "#FFBE00", cmd: ["swaylock"] },
                                { label: "󰍃 Log Out", col: "#00DCFF", cmd: ["swaymsg", "exit"] },
                                { label: "󰜉 Restart", col: "#FF8A3D", cmd: ["systemctl", "reboot"] },
                                { label: "󰐥 Power",   col: "#FF3C3C", cmd: ["systemctl", "poweroff"] }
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
                                    onClicked: { root.launcherOpen = false; root.runCmd(modelData.cmd); }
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
    //    Circular watchOS toggles + Sound Slider + Hand Speed + Camera + Wi-Fi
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
                Keys.onEscapePressed: root.settingsOpen = false

                // Backdrop click outside closes Quick Settings
                Rectangle {
                    anchors.fill: parent
                    color: "#77020810"
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.settingsOpen = false
                    }
                }

                // Floating Smartwatch Quick Settings Card (Top-Right)
                Rectangle {
                    id: qsCard
                    width: 400
                    height: qsCol.implicitHeight + 36
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: 60
                    anchors.rightMargin: 16
                    radius: 26
                    color: "#F0050F1D"
                    border.color: root.colCyan
                    border.width: 1.5

                    // Prevent clicks inside card from closing overlay
                    MouseArea { anchors.fill: parent }

                    Column {
                        id: qsCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 18
                        spacing: 14

                        // ---- Header Row ----
                        RowLayout {
                            width: parent.width
                            Text {
                                text: "◉ QUICK SETTINGS"
                                color: root.colCyan
                                font.family: root.monoFont
                                font.pixelSize: 13
                                font.bold: true
                                font.letterSpacing: 1.5
                            }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                width: 30; height: 30; radius: 15
                                color: qsCloseMa.containsMouse ? "#CCFF3C3C" : "#35FF3C3C"
                                border.color: root.colRed; border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: "✕"
                                    color: "#FFFFFF"
                                    font.family: root.monoFont; font.pixelSize: 12; font.bold: true
                                }
                                MouseArea {
                                    id: qsCloseMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.settingsOpen = false
                                }
                            }
                        }

                        // ---- 4 Smartwatch Circular Quick-Toggle Bubbles ----
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 18

                            // 1) Hands Wake/Sleep
                            Column {
                                spacing: 5
                                Rectangle {
                                    width: 68; height: 68; radius: 34
                                    scale: t1Ma.containsMouse ? 1.10 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                    color: root.jarvisState === "AWAKE" ? "#3578FF78" : "#181C2E40"
                                    border.color: root.jarvisState === "AWAKE" ? root.colGreen : "#4400DCFF"
                                    border.width: 2
                                    Text {
                                        anchors.centerIn: parent
                                        text: "󰍽"
                                        color: root.jarvisState === "AWAKE" ? root.colGreen : root.colSub
                                        font.family: root.monoFont; font.pixelSize: 24
                                    }
                                    MouseArea {
                                        id: t1Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "toggle"])
                                    }
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: root.jarvisState === "AWAKE" ? "Hands On" : "Asleep"
                                    color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true
                                }
                            }

                            // 2) Wi-Fi Radio Toggle
                            Column {
                                spacing: 5
                                Rectangle {
                                    width: 68; height: 68; radius: 34
                                    scale: t2Ma.containsMouse ? 1.10 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                    color: root.wifiEnabled ? "#3000DCFF" : "#181C2E40"
                                    border.color: root.wifiEnabled ? root.colCyan : "#4400DCFF"
                                    border.width: 2
                                    Text {
                                        anchors.centerIn: parent
                                        text: root.wifiEnabled ? "󰖩" : "󰖪"
                                        color: root.wifiEnabled ? root.colCyan : root.colSub
                                        font.family: root.monoFont; font.pixelSize: 24
                                    }
                                    MouseArea {
                                        id: t2Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.runCmd(["nmcli", "radio", "wifi", root.wifiEnabled ? "off" : "on"]);
                                            netRefreshDelay.restart();
                                        }
                                    }
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: root.wifiEnabled ? "Wi-Fi On" : "Wi-Fi Off"
                                    color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true
                                }
                            }

                            // 3) Camera Preview HUD
                            Column {
                                spacing: 5
                                Rectangle {
                                    width: 68; height: 68; radius: 34
                                    scale: t3Ma.containsMouse ? 1.10 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                    color: "#26FFBE00"
                                    border.color: root.colAmber
                                    border.width: 2
                                    Text {
                                        anchors.centerIn: parent
                                        text: "󰄀"
                                        color: root.colAmber
                                        font.family: root.monoFont; font.pixelSize: 24
                                    }
                                    MouseArea {
                                        id: t3Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"])
                                    }
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "Cam View"
                                    color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true
                                }
                            }

                            // 4) Emergency Stop
                            Column {
                                spacing: 5
                                Rectangle {
                                    width: 68; height: 68; radius: 34
                                    scale: t4Ma.containsMouse ? 1.10 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                    color: "#32FF3C3C"
                                    border.color: root.colRed
                                    border.width: 2
                                    Text {
                                        anchors.centerIn: parent
                                        text: "󰚦"
                                        color: root.colRed
                                        font.family: root.monoFont; font.pixelSize: 24
                                    }
                                    MouseArea {
                                        id: t4Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "stop"])
                                    }
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: "E-Stop"
                                    color: "#FFB4B4"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true
                                }
                            }
                        }

                        Timer {
                            id: netRefreshDelay
                            interval: 700
                            repeat: false
                            onTriggered: root.refreshNetwork()
                        }

                        // ---- SECTION 1: SOUND SLIDER ----
                        Rectangle {
                            width: parent.width
                            height: 76
                            radius: 16
                            color: "#1400DCFF"
                            border.color: "#3500DCFF"
                            border.width: 1

                            Column {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                RowLayout {
                                    width: parent.width
                                    Text {
                                        text: root.volMuted ? "󰖁 SOUND (MUTED)" : "󰕾 SOUND VOLUME"
                                        color: root.volMuted ? root.colRed : root.colCyan
                                        font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: root.volPct + "%"
                                        color: "#FFFFFF"
                                        font.family: root.monoFont; font.pixelSize: 11; font.bold: true
                                    }
                                }

                                RowLayout {
                                    width: parent.width
                                    spacing: 10

                                    // Mute Circle
                                    Rectangle {
                                        Layout.preferredWidth: 32; Layout.preferredHeight: 32; radius: 16
                                        color: root.volMuted ? "#45FF3C3C" : "#2200DCFF"
                                        border.color: root.volMuted ? root.colRed : root.colCyan
                                        Text {
                                            anchors.centerIn: parent
                                            text: root.volMuted ? "󰖁" : "󰕾"
                                            color: root.volMuted ? root.colRed : root.colCyan
                                            font.family: root.monoFont; font.pixelSize: 14
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.runCmd(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
                                        }
                                    }

                                    // Big Pinch-Friendly Volume Slider Track
                                    Rectangle {
                                        id: volTrack
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 28
                                        radius: 14
                                        color: "#091829"
                                        border.color: "#4500DCFF"
                                        border.width: 1

                                        Rectangle {
                                            width: Math.max(28, parent.width * (root.volPct / 100.0))
                                            height: parent.height
                                            radius: 14
                                            color: root.volMuted ? "#55FF3C3C" : "#AA00DCFF"
                                        }

                                        // Circular Handle Knob
                                        Rectangle {
                                            width: 24; height: 24; radius: 12
                                            y: 2
                                            x: Math.max(2, Math.min(parent.width - 26, parent.width * (root.volPct / 100.0) - 12))
                                            color: "#FFFFFF"
                                            border.color: root.colCyan; border.width: 2
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            function updateFromX(mx) {
                                                const ratio = Math.max(0.0, Math.min(1.0, mx / width));
                                                root.setVolumePct(Math.round(ratio * 100));
                                            }
                                            onPressed: (mouse) => updateFromX(mouse.x)
                                            onPositionChanged: (mouse) => { if (pressed) updateFromX(mouse.x); }
                                        }
                                    }
                                }
                            }
                        }

                        // ---- SECTION 2: HAND SENSITIVITY SLIDER ----
                        Rectangle {
                            width: parent.width
                            height: 76
                            radius: 16
                            color: "#14FFBE00"
                            border.color: "#40FFBE00"
                            border.width: 1

                            Column {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                RowLayout {
                                    width: parent.width
                                    Text {
                                        text: "󰓅 HAND CURSOR SPEED"
                                        color: root.colAmber
                                        font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: root.jarvisSens.toFixed(2) + "x"
                                        color: "#FFFFFF"
                                        font.family: root.monoFont; font.pixelSize: 11; font.bold: true
                                    }
                                }

                                RowLayout {
                                    width: parent.width
                                    spacing: 8

                                    // Slower Circle
                                    Rectangle {
                                        Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                                        color: "#22FFBE00"; border.color: root.colAmber
                                        Text { anchors.centerIn: parent; text: "−"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 15; font.bold: true }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.setSensitivity(root.jarvisSens - 0.15)
                                        }
                                    }

                                    // Sensitivity Track (0.4x -> 2.4x)
                                    Rectangle {
                                        id: sensTrack
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 28
                                        radius: 14
                                        color: "#091829"
                                        border.color: "#55FFBE00"
                                        border.width: 1

                                        readonly property real norm: Math.max(0.0, Math.min(1.0, (root.jarvisSens - 0.4) / 2.0))

                                        Rectangle {
                                            width: Math.max(28, parent.width * parent.norm)
                                            height: parent.height
                                            radius: 14
                                            color: "#AAFFBE00"
                                        }

                                        Rectangle {
                                            width: 24; height: 24; radius: 12
                                            y: 2
                                            x: Math.max(2, Math.min(parent.width - 26, parent.width * parent.norm - 12))
                                            color: "#FFFFFF"
                                            border.color: root.colAmber; border.width: 2
                                        }

                                        MouseArea {
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            function updateFromX(mx) {
                                                const r = Math.max(0.0, Math.min(1.0, mx / width));
                                                root.setSensitivity(0.4 + r * 2.0);
                                            }
                                            onPressed: (mouse) => updateFromX(mouse.x)
                                            onPositionChanged: (mouse) => { if (pressed) updateFromX(mouse.x); }
                                        }
                                    }

                                    // Faster Circle
                                    Rectangle {
                                        Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                                        color: "#2278FF78"; border.color: root.colGreen
                                        Text { anchors.centerIn: parent; text: "+"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 15; font.bold: true }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.setSensitivity(root.jarvisSens + 0.15)
                                        }
                                    }
                                }
                            }
                        }

                        // ---- SECTION 3: CAMERA SWITCHER + DROIDCAM URL ----
                        Rectangle {
                            width: parent.width
                            height: 118
                            radius: 16
                            color: "#1400DCFF"
                            border.color: "#3500DCFF"
                            border.width: 1

                            Column {
                                anchors.fill: parent
                                anchors.margins: 10
                                spacing: 8

                                RowLayout {
                                    width: parent.width
                                    Text {
                                        text: "󰄀 CAMERA SOURCE"
                                        color: root.colCyan
                                        font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: root.jarvisCamOk ? ("ONLINE · " + root.jarvisFps.toFixed(0) + " FPS") : "OFFLINE"
                                        color: root.jarvisCamOk ? root.colGreen : root.colRed
                                        font.family: root.monoFont; font.pixelSize: 9; font.bold: true
                                    }
                                }

                                Row {
                                    spacing: 8
                                    anchors.horizontalCenter: parent.horizontalCenter

                                    Repeater {
                                        model: [
                                            { label: "Cam 0",    src: "0" },
                                            { label: "Cam 1",    src: "1" },
                                            { label: "DroidCam", src: "droidcam" }
                                        ]
                                        Rectangle {
                                            required property var modelData
                                            readonly property bool isCurrent: (modelData.src === "droidcam")
                                                ? (root.jarvisCamera.indexOf("http") === 0)
                                                : (root.jarvisCamera === modelData.src)
                                            width: 108; height: 30; radius: 15
                                            color: isCurrent ? root.colCyan : (camBtnMa.containsMouse ? "#3000DCFF" : "#0A1B2E")
                                            border.color: isCurrent ? root.colCyan : "#4500DCFF"
                                            border.width: 1.2

                                            Text {
                                                anchors.centerIn: parent
                                                text: modelData.label
                                                color: isCurrent ? "#04101B" : root.colText
                                                font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                                            }
                                            MouseArea {
                                                id: camBtnMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (modelData.src === "droidcam") {
                                                        root.switchCamera(droidInput.text.trim() || root.savedDroidcam);
                                                    } else {
                                                        root.switchCamera(modelData.src);
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }

                                // Editable DroidCam Stream URL + Connect Button
                                RowLayout {
                                    width: parent.width
                                    spacing: 6

                                    Rectangle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 30
                                        radius: 15
                                        color: "#06111E"
                                        border.color: droidInput.activeFocus ? root.colCyan : "#4000DCFF"
                                        border.width: 1

                                        TextInput {
                                            id: droidInput
                                            anchors.fill: parent
                                            anchors.leftMargin: 10
                                            anchors.rightMargin: 10
                                            verticalAlignment: TextInput.AlignVCenter
                                            clip: true
                                            text: root.savedDroidcam
                                            color: root.colText
                                            selectionColor: root.colCyan
                                            selectedTextColor: "#04101B"
                                            font.family: root.monoFont
                                            font.pixelSize: 9
                                            onAccepted: root.switchCamera(text)
                                        }
                                    }

                                    Rectangle {
                                        Layout.preferredWidth: 54; Layout.preferredHeight: 30; radius: 15
                                        color: "#2878FF78"; border.color: root.colGreen
                                        Text { anchors.centerIn: parent; text: "GO"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: root.switchCamera(droidInput.text)
                                        }
                                    }
                                }
                            }
                        }

                        // ---- SECTION 4: WI-FI & NETWORK ----
                        Rectangle {
                            width: parent.width
                            height: netCol.implicitHeight + 20
                            radius: 16
                            color: "#1400DCFF"
                            border.color: "#3500DCFF"
                            border.width: 1

                            Column {
                                id: netCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 10
                                spacing: 8

                                RowLayout {
                                    width: parent.width
                                    Text {
                                        text: (root.netKind === "Wi-Fi" ? "󰖩 " : "󰈀 ") + root.netKind.toUpperCase()
                                        color: root.netKind === "Offline" ? root.colRed : root.colCyan
                                        font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                                    }
                                    Item { Layout.fillWidth: true }
                                    Rectangle {
                                        Layout.preferredWidth: 58; Layout.preferredHeight: 22; radius: 11
                                        color: "#1C00DCFF"; border.color: "#4500DCFF"
                                        Text {
                                            anchors.centerIn: parent
                                            text: root.wifiScanning ? "..." : "Scan"
                                            color: root.colCyan; font.family: root.monoFont; font.pixelSize: 9; font.bold: true
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                root.runCmd(["nmcli", "device", "wifi", "rescan"]);
                                                netRefreshDelay.restart();
                                            }
                                        }
                                    }
                                    Rectangle {
                                        Layout.preferredWidth: 74; Layout.preferredHeight: 22; radius: 11
                                        color: "#1CFFBE00"; border.color: "#55FFBE00"
                                        Text {
                                            anchors.centerIn: parent
                                            text: "Wi-Fi UI"
                                            color: root.colAmber; font.family: root.monoFont; font.pixelSize: 9; font.bold: true
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                root.settingsOpen = false;
                                                root.runCmd(["foot", "-e", "nmtui"]);
                                            }
                                        }
                                    }
                                }

                                // Current Connection Summary
                                Text {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: root.netName + (root.netIp.length > 0 ? ("  ·  " + root.netIp) : "")
                                    color: root.colText
                                    font.family: root.monoFont; font.pixelSize: 10
                                }

                                // Available Wi-Fi Networks (auto-shown on laptops/bare metal with Wi-Fi)
                                Column {
                                    width: parent.width
                                    spacing: 4
                                    visible: root.wifiList.length > 0

                                    Repeater {
                                        model: root.wifiList
                                        Rectangle {
                                            required property var modelData
                                            width: parent.width; height: 28; radius: 14
                                            color: modelData.active ? "#2E00DCFF" : (wifiMa.containsMouse ? "#2000DCFF" : "#081626")
                                            border.color: modelData.active ? root.colCyan : "#3000DCFF"

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 10
                                                anchors.rightMargin: 10
                                                Text {
                                                    text: (modelData.active ? "● " : "○ ") + modelData.ssid
                                                    color: modelData.active ? "#FFFFFF" : root.colText
                                                    font.family: root.monoFont; font.pixelSize: 10; font.bold: modelData.active
                                                    elide: Text.ElideRight
                                                    Layout.fillWidth: true
                                                }
                                                Text {
                                                    text: modelData.signal + "%"
                                                    color: root.colSub
                                                    font.family: root.monoFont; font.pixelSize: 9
                                                }
                                            }
                                            MouseArea {
                                                id: wifiMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    root.runCmd(["nmcli", "device", "wifi", "connect", modelData.ssid]);
                                                    netRefreshDelay.restart();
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
                        color: root.accentColor
                        font.family: root.monoFont
                        font.pixelSize: 11
                        font.bold: true
                    }
                    Text {
                        visible: root.jarvisMsg.length > 0 && root.jarvisState !== "STOPPED"
                        text: root.jarvisMsg
                        color: root.colText
                        font.family: root.monoFont
                        font.pixelSize: 11
                    }
                }
            }
        }
    }
}
JARVIS_QML_EOF

echo "[3/4] Adding Super+S shortcut for Quick Settings to Sway config..."
if [[ -f "$HOME/.config/sway/config" ]]; then
  if ! grep -q "jarvis-settings" "$HOME/.config/sway/config"; then
    sed -i '/^bindsym \$mod+space exec/a bindsym $mod+s exec '"$HOME"'/.local/bin/jarvis-settings' "$HOME/.config/sway/config"
  fi
fi

echo "[4/4] Restarting jarvisd & reloading Sway/Quickshell live..."
systemctl --user restart jarvisd.service || true
if [[ -n "${SWAYSOCK:-}" ]]; then
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v3.1 QUICK SETTINGS INSTALLED!"
echo "  Open Quick Settings anytime by:"
echo "    * Clicking [⚙ QUICK] on the right of the Bottom Dock"
echo "    * Clicking the [Wi-Fi / Vol / ⚙] pill in the Top Bar"
echo "    * Pressing Super + S"
echo "=============================================================="
