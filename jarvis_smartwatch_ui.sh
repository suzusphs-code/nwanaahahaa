#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v3 - SMARTWATCH RADIAL APP HUB & USER-FRIENDLY GUI OVERHAUL
#
# Replaces the developer-junk Wofi list with a modern circular smartwatch-style
# app launcher built natively into Quickshell:
#   1. Installs real everyday apps (vlc, gwenview, pavucontrol, btop) so every
#      circular bubble opens a clean, recognizable app.
#   2. Creates ~/.local/bin/jarvis-apps so Super+Space, the dock button, AND
#      the THREE+swipe-up hand gesture all open the smartwatch radial app hub.
#   3. Deploys the v3 Quickshell HUD (circular honeycomb apps, watchOS-style
#      hover zoom, plain-English hand status, big clickable Close button).
#   4. Forces dark-cyan theme on Dolphin/Kate/KCalc via ~/.config/kdeglobals.
#   5. Updates Sway + jarvisd_linux.py launcher hook and reloads live!
# ==============================================================================
set -euo pipefail

JARVIS_HOME="$HOME/.jarvis-os"
JARVIS_DATA="$HOME/.local/share/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"
BIN_DIR="$HOME/.local/bin"

echo ""
echo "=============================================================="
echo "   J.A.R.V.I.S  O S  v3  //  SMARTWATCH RADIAL APP HUB        "
echo "=============================================================="
echo ""

echo "[1/5] Installing everyday user apps (VLC, Gwenview Photos, Sound Mixer, btop)..."
sudo pacman -S --noconfirm --needed vlc gwenview pavucontrol btop

echo "[2/5] Installing jarvis-apps radial hub toggle trigger..."
mkdir -p "$BIN_DIR" "$QS_DIR" "$JARVIS_DATA"
cat <<'EOF' > "$BIN_DIR/jarvis-apps"
#!/usr/bin/env bash
date +%s%N > /tmp/jarvis_apps_toggle
EOF
chmod +x "$BIN_DIR/jarvis-apps"
date +%s%N > /tmp/jarvis_apps_toggle

# Point jarvisd_linux.py's launcher() action to jarvis-apps instead of wofi
if [[ -f "$JARVIS_HOME/jarvisd_linux.py" ]]; then
  "$JARVIS_HOME/venv/bin/python" - <<'PYEOF'
import os
p = os.path.expanduser("~/.jarvis-os/jarvisd_linux.py")
src = open(p, "r", encoding="utf-8").read()
old = """    def launcher(self):
        if shutil.which("wofi"):
            self._run(["pkill", "-x", "wofi"])
            time.sleep(0.05)
            self._run(["wofi", "--show", "drun", "--prompt", "JARVIS LAUNCH //"])
            return True, "App launcher\""""
new = """    def launcher(self):
        hub = os.path.expanduser("~/.local/bin/jarvis-apps")
        if os.path.isfile(hub):
            self._run([hub])
            return True, "Radial App Hub"
        if shutil.which("wofi"):
            self._run(["pkill", "-x", "wofi"])
            time.sleep(0.05)
            self._run(["wofi", "--show", "drun", "--prompt", "JARVIS LAUNCH //"])
            return True, "App launcher\""""
if old in src:
    open(p, "w", encoding="utf-8").write(src.replace(old, new, 1))
    print("      Wired THREE+swipe-up hand gesture -> Smartwatch Radial App Hub.")
else:
    print("      (jarvisd launcher already wired)")
PYEOF
fi

echo "[3/5] Deploying JARVIS OS v3 Quickshell Smartwatch HUD -> $QS_DIR/shell.qml..."
cat <<'JARVIS_QML_EOF' > "$QS_DIR/shell.qml"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// ============================================================================
//  J.A.R.V.I.S  O S  v3.0  //  SMARTWATCH RADIAL APP HUB + USER-FRIENDLY HUD
//  - Animated Arc Reactor Desktop Layer (WlrLayer.Bottom)
//  - Friendly Top Bar (Hand Control status, Desktops, Clock, Window Controls)
//  - Clean Floating Bottom Dock (Big easy-to-pinch everyday buttons)
//  - Smartwatch-Style Circular Radial App Hub (Inner + Outer Honeycomb Rings)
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

    // ---- Smartwatch Radial App Hub State ----
    property bool launcherOpen: false
    property string lastToggleToken: ""
    property string hoveredTitle: "APPS"
    property string hoveredDesc: "Pinch or click a circle to launch"
    property color hoveredColor: colCyan

    // ---- System State ----
    property int cpuPct: 0
    property int ramPct: 0
    property int volPct: 50
    property bool volMuted: false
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

    // ---- Everyday Tools & OS Controls: Outer Ring (10 Secondary, Honeycomb Offset) ----
    readonly property var outerApps: [
        { name: "YouTube",  icon: "󰗃", desc: "Watch videos in browser",       col: "#FF5252", cmd: ["firefox", "https://www.youtube.com"] },
        { name: "Media",    icon: "󰕼", desc: "Play music & videos (VLC)",     col: "#FF9F43", cmd: ["vlc"] },
        { name: "Terminal", icon: "󰆍", desc: "Open command terminal",         col: "#00DCFF", cmd: ["foot"] },
        { name: "Monitor",  icon: "󰍛", desc: "Live CPU & memory monitor",     col: "#38BDF8", cmd: ["foot", "-e", "btop"] },
        { name: "Capture",  icon: "󰹑", desc: "Save screenshot to Pictures",   col: "#78FF78", cmd: ["sh", "-c", "mkdir -p ~/Pictures && f=~/Pictures/jarvis_$(date +%Y%m%d_%H%M%S).png && grim \"$f\" && notify-send 'JARVIS OS' \"Screenshot saved: $(basename $f)\""] },
        { name: "Cam HUD",  icon: "󰄀", desc: "Toggle hand-tracking camera",   col: "#FFBE00", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"] },
        { name: "Layout",   icon: "󰕰", desc: "Switch Tabs / Split windows",   col: "#00DCFF", cmd: ["swaymsg", "layout", "toggle", "tabbed", "split"] },
        { name: "Faster",   icon: "󰓅", desc: "Increase hand cursor speed",    col: "#78FF78", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvisctl", "faster"] },
        { name: "Slower",   icon: "󰾆", desc: "Make hand cursor calmer",       col: "#FFBE00", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvisctl", "slower"] },
        { name: "Lock",     icon: "󰌾", desc: "Lock screen with password",     col: "#F472B6", cmd: ["swaylock"] }
    ]

    // ---- Palette ----
    readonly property color colBg: "#DF050D17"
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

    function launchFromHub(app) {
        root.launcherOpen = false;
        root.hoveredTitle = "APPS";
        root.hoveredDesc = "Pinch or click a circle to launch";
        root.hoveredColor = root.colCyan;
        root.runCmd(app.cmd);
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
            } catch (err) {}
        }
    }

    // ---- Poll /tmp/jarvis_apps_toggle (triggered by Super+Space or gesture!) ----
    FileView {
        id: toggleFile
        path: "/tmp/jarvis_apps_toggle"
        onLoaded: {
            const tok = toggleFile.text().trim();
            if (!tok) return;
            if (root.lastToggleToken === "") {
                root.lastToggleToken = tok;
            } else if (tok !== root.lastToggleToken) {
                root.lastToggleToken = tok;
                root.launcherOpen = !root.launcherOpen;
                root.hoveredTitle = "APPS";
                root.hoveredDesc = "Pinch or click a circle to launch";
                root.hoveredColor = root.colCyan;
            }
        }
    }

    Timer {
        interval: 140
        running: true
        repeat: true
        onTriggered: {
            jarvisStatusFile.reload();
            toggleFile.reload();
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
                    const vtxt = parts[2];
                    root.volMuted = vtxt.indexOf("MUTED") !== -1;
                    const m = vtxt.match(/([0-9]+\.[0-9]+)/);
                    if (m) root.volPct = Math.round(parseFloat(m[1]) * 100);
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
                    text: "Click APPS below or press Super+Space to open the radial hub"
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

                    // --- Volume Chip ---
                    Rectangle {
                        Layout.preferredHeight: 26
                        Layout.preferredWidth: 72
                        radius: 13
                        color: root.volMuted ? "#2A3C1010" : "#1400DCFF"
                        border.color: root.volMuted ? root.colRed : "#3500DCFF"
                        Text {
                            anchors.centerIn: parent
                            text: root.volMuted ? "Muted" : ("󰕾 " + root.volPct + "%")
                            color: root.volMuted ? root.colRed : root.colText
                            font.family: root.monoFont
                            font.pixelSize: 10
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.runCmd(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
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
            implicitWidth: 620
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
                    spacing: 10

                    // --- Centerpiece Circular APPS Hub Trigger ---
                    Rectangle {
                        width: 96; height: 38; radius: 19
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
                            onClicked: {
                                root.launcherOpen = !root.launcherOpen;
                                root.hoveredTitle = "APPS";
                                root.hoveredDesc = "Pinch or click a circle to launch";
                                root.hoveredColor = root.colCyan;
                            }
                        }
                    }

                    Repeater {
                        model: [
                            { label: "󰈹 Web",    col: "#FF8A3D", cmd: ["firefox"] },
                            { label: "󰉋 Files",  col: "#00DCFF", cmd: ["dolphin"] },
                            { label: "󰎚 Notes",  col: "#5CE1FF", cmd: ["kate"] },
                            { label: "󰕰 Tabs",   col: "#FFBE00", cmd: ["swaymsg", "layout", "toggle", "tabbed", "split"] },
                            { label: "󰄀 Cam",    col: "#78FF78", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"] },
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
                }
            }
        }
    }

    // ========================================================================
    // 4) SMARTWATCH-STYLE CIRCULAR RADIAL APP HUB (WlrLayer.Overlay)
    //    Concentric honeycomb rings with watchOS-style hover zoom!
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

                // Dim translucent glass backdrop — clicking anywhere outside closes the hub
                Rectangle {
                    anchors.fill: parent
                    color: "#CC030912"
                    MouseArea {
                        anchors.fill: parent
                        onClicked: root.launcherOpen = false
                    }
                }

                // Centered Circular Radial Constellation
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

                    // Subtle glowing orbital guide rings behind the circular app bubbles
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

                    // --- CENTER CORE: Shows hovered app name/info, click to close ---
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
                                font.family: root.monoFont
                                font.pixelSize: 22
                                font.bold: true
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: centerMa.containsMouse ? "CLOSE" : root.hoveredTitle
                                color: "#FFFFFF"
                                font.family: root.monoFont
                                font.pixelSize: 12
                                font.bold: true
                            }
                        }

                        MouseArea {
                            id: centerMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.launcherOpen = false
                        }
                    }

                    // --- INNER RING: 6 Primary Everyday Apps (Big 90px Circles) ---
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
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.icon
                                    color: modelData.col
                                    font.family: root.monoFont
                                    font.pixelSize: 26
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.name
                                    color: "#FFFFFF"
                                    font.family: root.monoFont
                                    font.pixelSize: 10
                                    font.bold: true
                                }
                            }

                            MouseArea {
                                id: innerMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: {
                                    root.hoveredTitle = modelData.name.toUpperCase();
                                    root.hoveredDesc = modelData.desc;
                                    root.hoveredColor = modelData.col;
                                }
                                onExited: {
                                    root.hoveredTitle = "APPS";
                                    root.hoveredDesc = "Pinch or click a circle to launch";
                                    root.hoveredColor = root.colCyan;
                                }
                                onClicked: root.launchFromHub(modelData)
                            }
                        }
                    }

                    // --- OUTER RING: 10 Everyday Tools (76px Circles, Honeycomb Staggered) ---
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
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.icon
                                    color: modelData.col
                                    font.family: root.monoFont
                                    font.pixelSize: 20
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.name
                                    color: root.colText
                                    font.family: root.monoFont
                                    font.pixelSize: 9
                                    font.bold: true
                                }
                            }

                            MouseArea {
                                id: outerMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: {
                                    root.hoveredTitle = modelData.name.toUpperCase();
                                    root.hoveredDesc = modelData.desc;
                                    root.hoveredColor = modelData.col;
                                }
                                onExited: {
                                    root.hoveredTitle = "APPS";
                                    root.hoveredDesc = "Pinch or click a circle to launch";
                                    root.hoveredColor = root.colCyan;
                                }
                                onClicked: root.launchFromHub(modelData)
                            }
                        }
                    }
                }

                // Bottom Description Pill + Safe Power Controls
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
                            id: descText
                            anchors.centerIn: parent
                            text: root.hoveredTitle + "  —  " + root.hoveredDesc
                            color: root.colText
                            font.family: root.monoFont
                            font.pixelSize: 11
                            font.bold: true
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
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: modelData.col
                                    font.family: root.monoFont
                                    font.pixelSize: 10
                                    font.bold: true
                                }
                                MouseArea {
                                    id: pwrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.launcherOpen = false;
                                        root.runCmd(modelData.cmd);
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
    // 5) LIVE GESTURE CALLOUT PILL (Hidden while Radial Hub is open)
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
            visible: !root.launcherOpen && (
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

echo "[4/5] Applying dark-cyan theme to KDE/Qt apps (Dolphin, Kate, KCalc) & fixing foot..."
if [[ -f "$HOME/.config/foot/foot.ini" ]]; then
  sed -i 's/^\[colors\]$/[colors-dark]/' "$HOME/.config/foot/foot.ini"
fi

cat <<'EOF' > "$HOME/.config/kdeglobals"
[General]
ColorScheme=JarvisDark
Name=JarvisDark

[Icons]
Theme=Papirus-Dark

[Colors:Window]
BackgroundAlternate=8,21,36
BackgroundNormal=6,16,28
ForegroundActive=0,220,255
ForegroundInactive=121,175,194
ForegroundLink=0,220,255
ForegroundNormal=223,249,255

[Colors:View]
BackgroundAlternate=7,18,31
BackgroundNormal=5,13,23
ForegroundActive=0,220,255
ForegroundInactive=110,160,180
ForegroundLink=0,220,255
ForegroundNormal=230,251,255

[Colors:Button]
BackgroundNormal=11,29,48
ForegroundNormal=223,249,255

[Colors:Selection]
BackgroundNormal=0,220,255
ForegroundNormal=4,16,27

[Colors:Header]
BackgroundNormal=8,22,38
ForegroundNormal=0,220,255
EOF

echo "[5/5] Updating Sway config (Super+Space -> Radial Hub, tabbed layout, floating Cam HUD)..."
cat <<EOF > "$HOME/.config/sway/config"
# ==================== JARVIS OS v3 // SWAY + SMARTWATCH HUD ====================
set \$mod Mod4
set \$term foot
set \$menu $HOME/.local/bin/jarvis-apps

# Tabbed layout keeps apps full-width with clean dark-cyan tabs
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

# Keep camera preview floating neatly instead of filling the screen
for_window [title="JARVIS OS PREVIEW"] floating enable, resize set 460 360

# Middle-click any titlebar/border to close instantly
bindsym --border button2 kill

# Core App & OS Keybinds
bindsym \$mod+Return exec \$term
bindsym \$mod+space exec \$menu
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

# Auto-start JARVIS OS v3 Shell
exec_always sh -c "pkill -x waybar 2>/dev/null || true; pkill -x wofi 2>/dev/null || true; pkill -x quickshell 2>/dev/null || true; sleep 0.2; quickshell -c jarvis > /tmp/jarvis-quickshell.log 2>&1 &"
exec_always sh -c "pkill -x mako 2>/dev/null || true; mako"
exec_always sh -c "pkill -f VBoxClient 2>/dev/null || true; VBoxClient --clipboard --session-type wayland || VBoxClient --wayland"
exec systemctl --user import-environment WAYLAND_DISPLAY SWAYSOCK DISPLAY XDG_CURRENT_DESKTOP QT_QPA_PLATFORMTHEME
exec systemctl --user restart jarvisd.service
EOF

systemctl --user restart jarvisd.service || true
if [[ -n "${SWAYSOCK:-}" ]]; then
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v3 SMARTWATCH RADIAL HUB INSTALLED!"
echo "  * Click [◉ APPS] in the bottom dock, press Super+Space, or"
echo "    do THREE + swipe up to open the circular smartwatch hub."
echo "  * Hover any circle to zoom it and see its plain description."
echo "  * Reopen Dolphin/Kate/KCalc to see the new dark-cyan theme!"
echo "=============================================================="
