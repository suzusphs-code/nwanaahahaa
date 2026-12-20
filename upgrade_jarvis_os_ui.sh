#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v2 - FULL VISUAL & SYSTEM OVERHAUL (Quickshell + Plymouth + Theme)
#
# Replaces the basic Waybar desktop with a full custom Stark/JARVIS OS look:
#   1. Installs Quickshell (QtQuick/Wayland), Papirus-Dark icons, qt6ct, swaylock, plymouth
#   2. Deploys custom animated Quickshell Spatial HUD (~/.config/quickshell/jarvis/shell.qml):
#        - Rotating Arc Reactor animated desktop background HUD (WlrLayer.Bottom)
#        - Holographic floating Top Telemetry Bar (Core status, Workspaces, Clock, CPU/RAM/Vol)
#        - Gesture-friendly Floating Bottom Spatial Dock (large pinch targets)
#        - Live Gesture Callout Pill (WlrLayer.Overlay)
#   3. Upgrades jarvisd_linux.py with structured telemetry + pinch progress (if jarvisd_linux_v2.py present)
#   4. Applies full JARVIS Dark-Cyan theme to GTK3, GTK4, Qt6, Swaylock, Wofi, Foot, Mako
#   5. Generates & installs a custom JARVIS OS Plymouth Boot Splash (systemd-boot/dracut or GRUB)
#   6. Updates Sway config & reloads your live session immediately!
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
JARVIS_HOME="$HOME/.jarvis-os"
JARVIS_DATA="$HOME/.local/share/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"

echo ""
echo "=============================================================="
echo "   J.A.R.V.I.S  O S  v2  //  FULL VISUAL & SHELL OVERHAUL    "
echo "=============================================================="
echo ""

echo "[1/6] Installing Quickshell, Papirus Dark icons, Swaylock, Qt6ct, and Plymouth..."
sudo pacman -S --noconfirm --needed \
  quickshell qt6-declarative qt6-svg \
  papirus-icon-theme qt6ct swaylock plymouth jq

echo "[2/6] Upgrading jarvisd_linux.py telemetry (if jarvisd_linux_v2.py is beside this script)..."
if [[ -f "$SCRIPT_DIR/jarvisd_linux_v2.py" ]]; then
  cp "$SCRIPT_DIR/jarvisd_linux_v2.py" "$JARVIS_HOME/jarvisd_linux.py"
  chmod +x "$JARVIS_HOME/jarvisd_linux.py"
  echo "      Updated $JARVIS_HOME/jarvisd_linux.py with structured HUD telemetry + pinch meter."
else
  echo "      (jarvisd_linux_v2.py not found in $SCRIPT_DIR — keeping existing daemon)"
fi

echo "[3/6] Installing custom Quickshell Spatial HUD -> $QS_DIR/shell.qml..."
mkdir -p "$QS_DIR" "$HOME/.config/swaylock" "$HOME/.config/gtk-3.0" "$HOME/.config/gtk-4.0" \
         "$HOME/.config/qt6ct/colors" "$JARVIS_DATA"

cat <<'JARVIS_QML_EOF' > "$QS_DIR/shell.qml"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// ============================================================================
//  J.A.R.V.I.S  O S  //  QUICKSHELL SPATIAL HUD (v2.0)
//  - Animated Background Arc Reactor & Tactical Grid (WlrLayer.Bottom)
//  - Holographic Top Telemetry Bar (Core Status, Workspaces, Clock, Gauges)
//  - Gesture-Friendly Floating Spatial Dock (Large Pinch Targets)
//  - Live Non-Blocking Gesture Callout Pill (WlrLayer.Overlay)
// ============================================================================
ShellRoot {
    id: root

    // ---- Shared JARVIS OS Telemetry State ----
    property string jarvisState: "BOOTING"     // AWAKE | ASLEEP | STOPPED | BOOTING
    property string jarvisMode: "NO HAND"      // CURSOR | PINCH | SCROLL | PAUSED | NO HAND
    property string jarvisProfile: "default"
    property real jarvisFps: 0.0
    property bool jarvisCamOk: false
    property string jarvisMsg: ""
    property real jarvisPinch: 0.0

    property int cpuPct: 0
    property int ramPct: 0
    property int volPct: 50
    property bool volMuted: false
    property string clockTime: "--:--:--"
    property string clockDate: "--- -- ---"
    property var workspaces: [
        { num: 1, focused: true },
        { num: 2, focused: false },
        { num: 3, focused: false },
        { num: 4, focused: false },
        { num: 5, focused: false }
    ]

    // ---- Palette ----
    readonly property color colBg: "#DC050D17"
    readonly property color colBgSolid: "#050D17"
    readonly property color colCyan: "#00DCFF"
    readonly property color colCyanDim: "#4000DCFF"
    readonly property color colAmber: "#FFBE00"
    readonly property color colGreen: "#78FF78"
    readonly property color colRed: "#FF3C3C"
    readonly property color colText: "#DFF9FF"
    readonly property color colSub: "#79AFC2"
    readonly property string monoFont: "JetBrainsMono Nerd Font"

    readonly property color accentColor: {
        if (!jarvisCamOk || jarvisState === "STOPPED") return colRed;
        if (jarvisState !== "AWAKE") return "#4A6E7D";
        if (jarvisMode === "PINCH") return colGreen;
        if (jarvisMode === "SCROLL") return colAmber;
        if (jarvisMode === "PAUSED") return colRed;
        return colCyan;
    }

    // ---- Detached Command Runner ----
    Process {
        id: launcherProc
    }

    function runCmd(argv) {
        launcherProc.command = argv;
        launcherProc.startDetached();
    }

    // ---- Poll /tmp/jarvis_status.json (atomic-replace safe) ----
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

    Timer {
        interval: 150
        running: true
        repeat: true
        onTriggered: jarvisStatusFile.reload()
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
            const days = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"];
            const mons = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"];
            root.clockTime = pad(now.getHours()) + ":" + pad(now.getMinutes()) + ":" + pad(now.getSeconds());
            root.clockDate = days[now.getDay()] + " " + pad(now.getDate()) + " " + mons[now.getMonth()];
        }
    }

    // ---- System Telemetry Poller (CPU, RAM, PipeWire Vol, Sway Workspaces) ----
    Process {
        id: sysProc
        command: [
            "sh", "-c",
            "cpu=$(awk '/^cpu /{u=$2+$4; t=$2+$4+$5; printf \"%d\", (t>0 ? u*100/t : 0)}' /proc/stat); " +
            "ram=$(free | awk '/Mem:/{printf \"%d\", $3*100/$2}'); " +
            "vol=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || echo 'Volume: 0.50'); " +
            "ws=$(swaymsg -t get_workspaces 2>/dev/null | jq -c '[.[] | {num:.num, focused:.focused}]' 2>/dev/null || echo '[]'); " +
            "printf '%s|%s|%s|%s' \"$cpu\" \"$ram\" \"$vol\" \"$ws\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = this.text.trim().split("|");
                if (parts.length >= 4) {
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
        interval: 1200
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!sysProc.running) sysProc.running = true;
        }
    }

    // ========================================================================
    // 1) ANIMATED DESKTOP BACKGROUND HUD LAYER (Bottom layer: never steals clicks)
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
                    interval: 50   // 20 FPS lightweight vector HUD animation (VM-friendly)
                    running: true
                    repeat: true
                    onTriggered: {
                        hudCanvas.phase = (hudCanvas.phase + 0.025) % (Math.PI * 2);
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

                    // Deep space-navy radial backdrop
                    const grad = ctx.createRadialGradient(cx, cy, 40, cx, cy, Math.max(w, h) * 0.65);
                    grad.addColorStop(0.0, "#0D2438");
                    grad.addColorStop(0.55, "#06111E");
                    grad.addColorStop(1.0, "#030810");
                    ctx.fillStyle = grad;
                    ctx.fillRect(0, 0, w, h);

                    // Subtle tactical grid
                    ctx.strokeStyle = "rgba(0, 220, 255, 0.055)";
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

                    const R = Math.min(w, h) * 0.27;
                    const active = (root.jarvisState === "AWAKE" && root.jarvisCamOk);
                    const ringCol = active ? "rgba(0, 220, 255, 0.85)" : "rgba(0, 220, 255, 0.35)";
                    const amberCol = "rgba(255, 190, 0, 0.78)";

                    // Outer dashed rotating ring
                    ctx.save();
                    ctx.translate(cx, cy);
                    ctx.rotate(phase * 0.6);
                    ctx.strokeStyle = "rgba(0, 220, 255, 0.25)";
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
                    // Three glowing outer arc segments
                    ctx.strokeStyle = ringCol;
                    ctx.lineWidth = 3.5;
                    ctx.beginPath(); ctx.arc(0, 0, R * 1.10, 0.2, 1.5); ctx.stroke();
                    ctx.beginPath(); ctx.arc(0, 0, R * 1.10, 3.3, 4.6); ctx.stroke();
                    ctx.strokeStyle = amberCol;
                    ctx.lineWidth = 2.5;
                    ctx.beginPath(); ctx.arc(0, 0, R * 1.10, 1.9, 2.9); ctx.stroke();
                    ctx.restore();

                    // Counter-rotating inner telemetry ring
                    ctx.save();
                    ctx.translate(cx, cy);
                    ctx.rotate(-phase * 1.1);
                    ctx.strokeStyle = active ? "rgba(120, 255, 120, 0.65)" : "rgba(0, 220, 255, 0.45)";
                    ctx.lineWidth = 2;
                    ctx.beginPath(); ctx.arc(0, 0, R * 0.74, 0, Math.PI * 1.35); ctx.stroke();
                    ctx.strokeStyle = amberCol;
                    ctx.beginPath(); ctx.arc(0, 0, R * 0.62, Math.PI * 0.2, Math.PI * 0.95); ctx.stroke();
                    ctx.restore();

                    // Core ring + pinch progress arc
                    ctx.strokeStyle = "rgba(0, 220, 255, 0.30)";
                    ctx.lineWidth = 1.5;
                    ctx.beginPath(); ctx.arc(cx, cy, R * 0.84, 0, Math.PI * 2); ctx.stroke();
                    if (root.jarvisPinch > 0.05) {
                        ctx.strokeStyle = "rgba(120, 255, 120, 0.90)";
                        ctx.lineWidth = 4;
                        ctx.beginPath();
                        ctx.arc(cx, cy, R * 0.84, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * root.jarvisPinch);
                        ctx.stroke();
                    }

                    // Corner HUD brackets
                    ctx.strokeStyle = "rgba(0, 220, 255, 0.45)";
                    ctx.lineWidth = 2;
                    const m = 26, L = 34;
                    const corners = [
                        [m, m + 44, 1, 1], [w - m, m + 44, -1, 1],
                        [m, h - m, 1, -1], [w - m, h - m, -1, -1]
                    ];
                    for (let i = 0; i < corners.length; i++) {
                        const [x, y, dx, dy] = corners[i];
                        ctx.beginPath();
                        ctx.moveTo(x + dx * L, y); ctx.lineTo(x, y); ctx.lineTo(x, y + dy * L);
                        ctx.stroke();
                    }
                }
            }

            // Center Arc Title & Live Telemetry Readout
            Column {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -8
                spacing: 6

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "J . A . R . V . I . S   O S"
                    color: root.colCyan
                    font.family: root.monoFont
                    font.pixelSize: 22
                    font.bold: true
                    font.letterSpacing: 3
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.jarvisCamOk
                        ? ("SPATIAL KERNEL // " + root.jarvisState + " · " + root.jarvisFps.toFixed(1) + " FPS")
                        : "SPATIAL KERNEL // AWAITING CAMERA FEED"
                    color: root.jarvisCamOk ? root.colAmber : root.colRed
                    font.family: root.monoFont
                    font.pixelSize: 11
                    font.bold: true
                    font.letterSpacing: 1.5
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "PROFILE: " + root.jarvisProfile.toUpperCase() + "   |   MODE: " + root.jarvisMode
                    color: root.colSub
                    font.family: root.monoFont
                    font.pixelSize: 10
                }
            }
        }
    }

    // ========================================================================
    // 2) FLOATING TOP TELEMETRY BAR (WlrLayer.Top)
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
                radius: 10
                color: root.colBg
                border.color: root.accentColor
                border.width: 1

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 10

                    // --- JARVIS Core Status Pill (Left-click: wake/sleep, Right-click: preview) ---
                    Rectangle {
                        Layout.preferredHeight: 28
                        Layout.preferredWidth: coreRow.implicitWidth + 22
                        radius: 7
                        color: root.jarvisState === "AWAKE" ? "#2600DCFF" : "#181C2836"
                        border.color: root.accentColor
                        border.width: 1

                        Row {
                            id: coreRow
                            anchors.centerIn: parent
                            spacing: 8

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
                                text: !root.jarvisCamOk
                                    ? "JARVIS // NO CAM"
                                    : (root.jarvisState === "AWAKE"
                                        ? ("JARVIS // " + root.jarvisMode + " · " + root.jarvisProfile.toUpperCase())
                                        : ("JARVIS // " + root.jarvisState))
                                color: root.colText
                                font.family: root.monoFont
                                font.pixelSize: 11
                                font.bold: true
                            }
                            Text {
                                visible: root.jarvisCamOk && root.jarvisState === "AWAKE"
                                text: root.jarvisFps.toFixed(0) + " FPS"
                                color: root.colAmber
                                font.family: root.monoFont
                                font.pixelSize: 10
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

                    // --- Sway Workspace Matrix ---
                    Row {
                        spacing: 4
                        Repeater {
                            model: root.workspaces
                            Rectangle {
                                required property var modelData
                                width: 28; height: 26; radius: 6
                                color: modelData.focused ? root.colCyan : (modelData.exists ? "#1F00DCFF" : "transparent")
                                border.color: modelData.focused ? root.colCyan : "#3000DCFF"
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: "0" + modelData.num
                                    color: modelData.focused ? "#04101B" : (modelData.exists ? root.colText : "#4C7485")
                                    font.family: root.monoFont
                                    font.pixelSize: 10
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

                    // --- Center Stark Chronometer ---
                    Rectangle {
                        Layout.preferredHeight: 28
                        Layout.preferredWidth: clockRow.implicitWidth + 24
                        radius: 7
                        color: "#1400DCFF"
                        border.color: "#3800DCFF"
                        border.width: 1

                        Row {
                            id: clockRow
                            anchors.centerIn: parent
                            spacing: 10
                            Text {
                                text: root.clockTime
                                color: root.colCyan
                                font.family: root.monoFont
                                font.pixelSize: 13
                                font.bold: true
                            }
                            Text {
                                text: "//"
                                color: root.colAmber
                                font.family: root.monoFont
                                font.pixelSize: 11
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

                    // --- System Telemetry Chips ---
                    Rectangle {
                        Layout.preferredHeight: 26
                        Layout.preferredWidth: 74
                        radius: 6
                        color: "#1400DCFF"
                        border.color: "#3500DCFF"
                        Text {
                            anchors.centerIn: parent
                            text: "CPU " + root.cpuPct + "%"
                            color: root.cpuPct > 80 ? root.colRed : root.colText
                            font.family: root.monoFont
                            font.pixelSize: 10
                            font.bold: true
                        }
                    }

                    Rectangle {
                        Layout.preferredHeight: 26
                        Layout.preferredWidth: 74
                        radius: 6
                        color: "#1400DCFF"
                        border.color: "#3500DCFF"
                        Text {
                            anchors.centerIn: parent
                            text: "RAM " + root.ramPct + "%"
                            color: root.ramPct > 85 ? root.colRed : root.colText
                            font.family: root.monoFont
                            font.pixelSize: 10
                            font.bold: true
                        }
                    }

                    Rectangle {
                        Layout.preferredHeight: 26
                        Layout.preferredWidth: 78
                        radius: 6
                        color: root.volMuted ? "#2A3C1010" : "#1400DCFF"
                        border.color: root.volMuted ? root.colRed : "#3500DCFF"
                        Text {
                            anchors.centerIn: parent
                            text: root.volMuted ? "MUTED" : ("VOL " + root.volPct + "%")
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

                    // --- Lock Screen Trigger ---
                    Rectangle {
                        Layout.preferredHeight: 26
                        Layout.preferredWidth: 52
                        radius: 6
                        color: "#18FFBE00"
                        border.color: "#80FFBE00"
                        Text {
                            anchors.centerIn: parent
                            text: "LOCK"
                            color: root.colAmber
                            font.family: root.monoFont
                            font.pixelSize: 10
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
    // 3) GESTURE-FRIENDLY FLOATING SPATIAL DOCK (Small centered bottom surface)
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { bottom: true }
            margins { bottom: 10 }
            implicitWidth: 640
            implicitHeight: 48
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: "transparent"

            Rectangle {
                anchors.fill: parent
                radius: 12
                color: root.colBg
                border.color: "#5500DCFF"
                border.width: 1

                Row {
                    anchors.centerIn: parent
                    spacing: 8

                    Repeater {
                        model: [
                            { label: "APPS",    col: "#00DCFF", cmd: ["wofi", "--show", "drun", "--prompt", "JARVIS LAUNCH //"] },
                            { label: "TERM",    col: "#00DCFF", cmd: ["foot"] },
                            { label: "WEB",     col: "#00DCFF", cmd: ["firefox"] },
                            { label: "FILES",   col: "#00DCFF", cmd: ["dolphin"] },
                            { label: "CAM HUD", col: "#FFBE00", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"] },
                            { label: "PROFILE", col: "#FFBE00", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvisctl", "profile"] },
                            { label: "WAKE",    col: "#78FF78", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvisctl", "toggle"] },
                            { label: "E-STOP",  col: "#FF3C3C", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvisctl", "stop"] }
                        ]

                        Rectangle {
                            required property var modelData
                            width: 70; height: 32; radius: 7
                            color: dockMouse.containsMouse ? "#3600DCFF" : "#1200DCFF"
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
    // 4) LIVE GESTURE CALLOUT PILL (Small non-blocking overlay above dock)
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { bottom: true }
            margins { bottom: 68 }
            implicitWidth: 340
            implicitHeight: 34
            visible: root.jarvisState === "STOPPED"
                  || (root.jarvisState === "AWAKE" && (root.jarvisMode === "PINCH" || root.jarvisMode === "SCROLL" || root.jarvisMode === "PAUSED" || root.jarvisMsg.length > 0))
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
                        text: root.jarvisState === "STOPPED" ? "EMERGENCY STOP ACTIVE" : ("[" + root.jarvisMode + "]")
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

echo "[4/6] Applying system-wide JARVIS Dark-Cyan theme (GTK3/GTK4/Qt6/Swaylock)..."

# --- GTK3 & GTK4 Dark Stark Cyan Theme ---
cat <<'EOF' > "$HOME/.config/gtk-3.0/settings.ini"
[Settings]
gtk-application-prefer-dark-theme=1
gtk-icon-theme-name=Papirus-Dark
gtk-font-name=JetBrainsMono Nerd Font 10
gtk-cursor-theme-name=Adwaita
gtk-cursor-theme-size=24
EOF
cp "$HOME/.config/gtk-3.0/settings.ini" "$HOME/.config/gtk-4.0/settings.ini"

cat <<'EOF' > "$HOME/.config/gtk-3.0/gtk.css"
@define-color theme_bg_color #06101c;
@define-color theme_fg_color #dff9ff;
@define-color theme_base_color #081524;
@define-color theme_text_color #e6fbff;
@define-color theme_selected_bg_color #00dcff;
@define-color theme_selected_fg_color #04101b;
@define-color accent_bg_color #00dcff;
@define-color accent_color #00dcff;
@define-color window_bg_color #06101c;
@define-color window_fg_color #dff9ff;
@define-color headerbar_bg_color #081626;
@define-color headerbar_fg_color #00dcff;
@define-color view_bg_color #050d17;
@define-color view_fg_color #dff9ff;
@define-color card_bg_color #09192b;
@define-color popover_bg_color #071423;
EOF
cp "$HOME/.config/gtk-3.0/gtk.css" "$HOME/.config/gtk-4.0/gtk.css"

# --- Qt6ct Stark Cyan Color Scheme (Dolphin & Qt apps) ---
cat <<'EOF' > "$HOME/.config/qt6ct/colors/jarvis.conf"
[ColorScheme]
active_colors=#ffdff9ff, #ff081626, #ff0d243b, #ff0a1c2e, #ff040a12, #ff091a2c, #ffdff9ff, #ffffffff, #ffdff9ff, #ff050d17, #ff06101c, #ff02060b, #ff00dcff, #ff04101b, #ff00dcff, #ffffbe00, #ff081524, #ff000000, #ff071423, #ffdff9ff, #80dff9ff, #ff00dcff
disabled_colors=#ff5f8596, #ff081626, #ff0d243b, #ff0a1c2e, #ff040a12, #ff091a2c, #ff5f8596, #ffffffff, #ff5f8596, #ff050d17, #ff06101c, #ff02060b, #ff163c4f, #ff5f8596, #ff0098b3, #ffb38500, #ff081524, #ff000000, #ff071423, #ffdff9ff, #805f8596, #ff163c4f
inactive_colors=#ffdff9ff, #ff081626, #ff0d243b, #ff0a1c2e, #ff040a12, #ff091a2c, #ffdff9ff, #ffffffff, #ffdff9ff, #ff050d17, #ff06101c, #ff02060b, #ff0099b8, #ff04101b, #ff00dcff, #ffffbe00, #ff081524, #ff000000, #ff071423, #ffdff9ff, #80dff9ff, #ff0099b8
EOF

cat <<EOF > "$HOME/.config/qt6ct/qt6ct.conf"
[Appearance]
color_scheme_path=$HOME/.config/qt6ct/colors/jarvis.conf
custom_palette=true
icon_theme=Papirus-Dark
style=Fusion

[Fonts]
fixed="JetBrainsMono Nerd Font,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
general="JetBrainsMono Nerd Font,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
EOF

# --- Custom JARVIS Stark HUD Lock Screen (swaylock) ---
cat <<EOF > "$HOME/.config/swaylock/config"
image=$JARVIS_DATA/wallpaper.png
scaling=fill
font=JetBrainsMono Nerd Font
indicator-radius=120
indicator-thickness=8
ring-color=00dcff
ring-ver-color=ffbe00
ring-wrong-color=ff3c3c
ring-clear-color=78ff78
key-hl-color=78ff78
bs-hl-color=ff3c3c
inside-color=050d17dd
inside-ver-color=081a2eee
inside-wrong-color=2a0808ee
inside-clear-color=072215ee
line-color=00dcff44
separator-color=00000000
text-color=dff9ff
text-ver-color=ffbe00
text-wrong-color=ff7a7a
text-clear-color=78ff78
show-failed-attempts
EOF

echo "[5/6] Updating JARVIS OS Sway session to launch Quickshell HUD + Qt6/GTK themes..."
cat <<'EOF' | sudo tee /usr/local/bin/jarvis-os-session >/dev/null
#!/usr/bin/env bash
export XDG_CURRENT_DESKTOP=sway
export XDG_SESSION_TYPE=wayland
export WLR_RENDERER=pixman
export WLR_RENDERER_ALLOW_SOFTWARE=1
export WLR_NO_HARDWARE_CURSORS=1
export WLR_DRM_NO_ATOMIC=1
export LIBGL_ALWAYS_SOFTWARE=1
export MOZ_ENABLE_WAYLAND=1
export QT_QPA_PLATFORM=wayland
export QT_QPA_PLATFORMTHEME=qt6ct
export GTK_THEME=Adwaita:dark
exec sway -d > /tmp/jarvis-sway.log 2>&1
EOF
sudo chmod +x /usr/local/bin/jarvis-os-session

cat <<EOF > "$HOME/.config/sway/config"
# ==================== JARVIS OS v2 // SWAY + QUICKSHELL ====================
set \$mod Mod4
set \$term foot
set \$menu wofi --show drun --prompt "JARVIS LAUNCH //"

default_border pixel 2
default_floating_border pixel 2
gaps inner 10
gaps outer 8
smart_gaps off

# class                 border    bg        text      indicator child_border
client.focused          #00dcff   #081421   #e6fbff   #ffbe00   #00dcff
client.focused_inactive #15364a   #060d16   #7fa8b8   #15364a   #15364a
client.unfocused        #0e2433   #050a12   #5a7d8c   #0e2433   #0e2433
client.urgent           #ff3c3c   #2a0a0a   #ffffff   #ff3c3c   #ff3c3c

output * bg $JARVIS_DATA/wallpaper.png fill

# Core App & OS Keybinds
bindsym \$mod+Return exec \$term
bindsym \$mod+space exec \$menu
bindsym \$mod+q kill
bindsym \$mod+f fullscreen toggle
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

# Auto-start JARVIS OS v2 Shell (Quickshell replaces Waybar!)
exec_always sh -c "pkill -x waybar 2>/dev/null || true; pkill -x quickshell 2>/dev/null || true; sleep 0.2; quickshell -c jarvis > /tmp/jarvis-quickshell.log 2>&1 &"
exec_always sh -c "pkill -x mako 2>/dev/null || true; mako"
exec_always sh -c "pkill -f VBoxClient 2>/dev/null || true; VBoxClient --clipboard --session-type wayland || VBoxClient --wayland"
exec systemctl --user import-environment WAYLAND_DISPLAY SWAYSOCK DISPLAY XDG_CURRENT_DESKTOP QT_QPA_PLATFORMTHEME
exec systemctl --user restart jarvisd.service
EOF

echo "[6/6] Building & installing custom JARVIS OS Plymouth Boot Splash..."
PLY_DIR="/usr/share/plymouth/themes/jarvis-os"
sudo mkdir -p "$PLY_DIR"

# Generate crisp transparent Arc Reactor boot logo + rotating ring sprites
"$JARVIS_HOME/venv/bin/python" - <<'PYEOF'
import math, os
import cv2
import numpy as np

out_dir = "/tmp/jarvis-plymouth-assets"
os.makedirs(out_dir, exist_ok=True)

# Main static emblem (420x420 RGBA)
S = 420
cx = cy = S // 2
logo = np.zeros((S, S, 4), dtype=np.uint8)
cyan = (255, 220, 0, 255)
dim = (170, 140, 20, 170)
amber = (0, 190, 255, 255)

cv2.circle(logo, (cx, cy), 145, dim, 2, cv2.LINE_AA)
cv2.circle(logo, (cx, cy), 120, cyan, 3, cv2.LINE_AA)
cv2.circle(logo, (cx, cy), 72, amber, 2, cv2.LINE_AA)
for deg in range(0, 360, 15):
    rad = math.radians(deg)
    r1 = 124 if deg % 45 == 0 else 131
    r2 = 143
    cv2.line(logo, (int(cx + r1 * math.cos(rad)), int(cy + r1 * math.sin(rad))),
             (int(cx + r2 * math.cos(rad)), int(cy + r2 * math.sin(rad))),
             cyan if deg % 45 == 0 else dim, 3 if deg % 45 == 0 else 1, cv2.LINE_AA)

cv2.putText(logo, "JARVIS OS", (cx - 88, cy + 7), cv2.FONT_HERSHEY_SIMPLEX, 0.92, cyan, 2, cv2.LINE_AA)
cv2.putText(logo, "INITIALIZING SPATIAL KERNEL", (cx - 108, cy + 178), cv2.FONT_HERSHEY_SIMPLEX, 0.42, amber, 1, cv2.LINE_AA)
cv2.imwrite(os.path.join(out_dir, "logo.png"), logo)

# Spinning outer arc ring (420x420 RGBA)
ring = np.zeros((S, S, 4), dtype=np.uint8)
cv2.ellipse(ring, (cx, cy), (162, 162), 0, 15, 115, cyan, 4, cv2.LINE_AA)
cv2.ellipse(ring, (cx, cy), (162, 162), 0, 165, 245, amber, 3, cv2.LINE_AA)
cv2.ellipse(ring, (cx, cy), (162, 162), 0, 280, 345, cyan, 4, cv2.LINE_AA)
cv2.imwrite(os.path.join(out_dir, "ring.png"), ring)
print("      Generated Plymouth Arc Reactor sprites.")
PYEOF

sudo cp /tmp/jarvis-plymouth-assets/logo.png "$PLY_DIR/logo.png"
sudo cp /tmp/jarvis-plymouth-assets/ring.png "$PLY_DIR/ring.png"

cat <<'EOF' | sudo tee "$PLY_DIR/jarvis-os.plymouth" >/dev/null
[Plymouth Theme]
Name=JARVIS OS
Description=JARVIS OS Animated Arc Reactor Boot Splash
ModuleName=script

[script]
ImageDir=/usr/share/plymouth/themes/jarvis-os
ScriptFile=/usr/share/plymouth/themes/jarvis-os/jarvis-os.script
EOF

cat <<'EOF' | sudo tee "$PLY_DIR/jarvis-os.script" >/dev/null
Window.SetBackgroundTopColor(0.015, 0.04, 0.075);
Window.SetBackgroundBottomColor(0.008, 0.02, 0.04);

logo_img = Image("logo.png");
ring_img = Image("ring.png");

cx = Window.GetWidth() / 2;
cy = Window.GetHeight() / 2;

logo_sprite = Sprite(logo_img);
logo_sprite.SetPosition(cx - logo_img.GetWidth() / 2, cy - logo_img.GetHeight() / 2, 10);

ring_sprite = Sprite(ring_img);
ring_sprite.SetPosition(cx - ring_img.GetWidth() / 2, cy - ring_img.GetHeight() / 2, 20);

angle = 0;
fun refresh_callback() {
    angle += 0.055;
    rot = ring_img.Rotate(angle);
    ring_sprite.SetImage(rot);
    ring_sprite.SetPosition(cx - rot.GetWidth() / 2, cy - rot.GetHeight() / 2, 20);
}
Plymouth.SetRefreshFunction(refresh_callback);
EOF

# Configure Plymouth + Dracut (EndeavourOS default) + kernel cmdline
sudo plymouth-set-default-theme jarvis-os || true
sudo mkdir -p /etc/dracut.conf.d
cat <<'EOF' | sudo tee /etc/dracut.conf.d/jarvis-plymouth.conf >/dev/null
add_dracutmodules+=" plymouth "
EOF

if [[ -f /etc/kernel/cmdline ]]; then
  if ! grep -q "splash" /etc/kernel/cmdline; then
    sudo sed -i 's/$/ quiet splash loglevel=3/' /etc/kernel/cmdline
  fi
  if command -v reinstall-kernels >/dev/null 2>&1; then
    echo "      Rebuilding systemd-boot kernels with JARVIS Plymouth splash..."
    sudo reinstall-kernels
  fi
elif [[ -f /etc/default/grub ]]; then
  if ! grep -q "splash" /etc/default/grub; then
    sudo sed -i 's/GRUB_CMDLINE_LINUX_DEFAULT="/GRUB_CMDLINE_LINUX_DEFAULT="quiet splash /' /etc/default/grub
  fi
  if command -v grub-mkconfig >/dev/null 2>&1; then
    sudo grub-mkconfig -o /boot/grub/grub.cfg
  fi
fi

# Restart daemon & reload Sway live if inside Sway
systemctl --user restart jarvisd.service || true
if [[ -n "${SWAYSOCK:-}" ]]; then
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v2 OVERHAUL COMPLETE!"
echo "  * Your animated Quickshell HUD + Bottom Spatial Dock should"
echo "    appear right now (check /tmp/jarvis-quickshell.log if not)."
echo "  * Press Super+L to test the custom Stark HUD lock screen."
echo "  * Reboot anytime to see the animated JARVIS OS boot splash!"
echo "=============================================================="
