#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v2.1 - Clickable [✕] Close Controls, Tabbed Layout & Foot Fix
#
# Runs in ~2 seconds with NO reboot required:
#   1. Adds clickable [⧉] Float, [▢] Full, and bright red [✕] Close buttons to
#      the Quickshell Top Bar + big [✕ WIN] & [LAYOUT] buttons to the bottom dock.
#   2. Switches Sway to tabbed layout + sleek dark-cyan titlebars so opening lots
#      of apps never crushes them into skinny vertical strips, binds middle-click
#      on titlebars and Alt+F4 to close, and floats the camera preview neatly.
#   3. Fixes foot.ini ([colors] -> [colors-dark]) to remove the red terminal error.
# ==============================================================================
set -euo pipefail

JARVIS_DATA="$HOME/.local/share/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"
mkdir -p "$QS_DIR"

echo "[1/4] Updating Quickshell Spatial HUD with clickable [✕] Close / Full / Float controls..."
cat <<'JARVIS_QML_EOF' > "$QS_DIR/shell.qml"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// ============================================================================
//  J.A.R.V.I.S  O S  //  QUICKSHELL SPATIAL HUD (v2.1 + WINDOW CONTROLS)
//  - Animated Background Arc Reactor & Tactical Grid (WlrLayer.Bottom)
//  - Holographic Top Telemetry Bar + Clickable [⧉] Float [▢] Full [✕] Close
//  - Gesture-Friendly Floating Spatial Dock + [✕ WIN] & [LAYOUT] Toggle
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
    property string activeWin: ""
    property var workspaces: [
        { num: 1, focused: true, exists: true },
        { num: 2, focused: false, exists: false },
        { num: 3, focused: false, exists: false },
        { num: 4, focused: false, exists: false },
        { num: 5, focused: false, exists: false }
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
        interval: 600
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!sysProc.running) sysProc.running = true;
        }
    }

    // ========================================================================
    // 1) ANIMATED DESKTOP BACKGROUND HUD LAYER (WlrLayer.Bottom)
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
                    interval: 50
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

                    const grad = ctx.createRadialGradient(cx, cy, 40, cx, cy, Math.max(w, h) * 0.65);
                    grad.addColorStop(0.0, "#0D2438");
                    grad.addColorStop(0.55, "#06111E");
                    grad.addColorStop(1.0, "#030810");
                    ctx.fillStyle = grad;
                    ctx.fillRect(0, 0, w, h);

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
                    ctx.strokeStyle = ringCol;
                    ctx.lineWidth = 3.5;
                    ctx.beginPath(); ctx.arc(0, 0, R * 1.10, 0.2, 1.5); ctx.stroke();
                    ctx.beginPath(); ctx.arc(0, 0, R * 1.10, 3.3, 4.6); ctx.stroke();
                    ctx.strokeStyle = amberCol;
                    ctx.lineWidth = 2.5;
                    ctx.beginPath(); ctx.arc(0, 0, R * 1.10, 1.9, 2.9); ctx.stroke();
                    ctx.restore();

                    ctx.save();
                    ctx.translate(cx, cy);
                    ctx.rotate(-phase * 1.1);
                    ctx.strokeStyle = active ? "rgba(120, 255, 120, 0.65)" : "rgba(0, 220, 255, 0.45)";
                    ctx.lineWidth = 2;
                    ctx.beginPath(); ctx.arc(0, 0, R * 0.74, 0, Math.PI * 1.35); ctx.stroke();
                    ctx.strokeStyle = amberCol;
                    ctx.beginPath(); ctx.arc(0, 0, R * 0.62, Math.PI * 0.2, Math.PI * 0.95); ctx.stroke();
                    ctx.restore();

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
    // 2) FLOATING TOP TELEMETRY BAR + CLICKABLE WINDOW CONTROLS (WlrLayer.Top)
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
                    spacing: 8

                    // --- JARVIS Core Status Pill ---
                    Rectangle {
                        Layout.preferredHeight: 28
                        Layout.preferredWidth: coreRow.implicitWidth + 20
                        radius: 7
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
                                width: 26; height: 26; radius: 6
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
                        Layout.preferredWidth: clockRow.implicitWidth + 22
                        radius: 7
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
                        Layout.preferredWidth: 68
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
                        Layout.preferredWidth: 68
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
                        Layout.preferredWidth: 72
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

                    // --- Active Window Controls: [⧉] Float | [▢] Full | [✕] Close ---
                    Row {
                        spacing: 4
                        visible: root.activeWin.length > 0

                        Rectangle {
                            width: 28; height: 26; radius: 6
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
                            width: 28; height: 26; radius: 6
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
                            width: 34; height: 26; radius: 6
                            color: closeMa.containsMouse ? "#CCFF3C3C" : "#40FF3C3C"
                            border.color: root.colRed; border.width: 1.2
                            Text {
                                anchors.centerIn: parent
                                text: "✕"
                                color: closeMa.containsMouse ? "#FFFFFF" : "#FF9A9A"
                                font.family: root.monoFont; font.pixelSize: 12; font.bold: true
                            }
                            MouseArea {
                                id: closeMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onClicked: root.runCmd(["swaymsg", "kill"])
                            }
                        }
                    }

                    // --- Lock Screen Trigger ---
                    Rectangle {
                        Layout.preferredHeight: 26
                        Layout.preferredWidth: 48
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
    // 3) GESTURE-FRIENDLY FLOATING SPATIAL DOCK
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { bottom: true }
            margins { bottom: 10 }
            implicitWidth: 720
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
                            { label: "APPS",    col: "#00DCFF", cmd: ["sh", "-c", "pkill -x wofi || wofi --show drun --prompt 'JARVIS LAUNCH //'"] },
                            { label: "TERM",    col: "#00DCFF", cmd: ["foot"] },
                            { label: "WEB",     col: "#00DCFF", cmd: ["firefox"] },
                            { label: "FILES",   col: "#00DCFF", cmd: ["dolphin"] },
                            { label: "CAM HUD", col: "#FFBE00", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"] },
                            { label: "LAYOUT",  col: "#FFBE00", cmd: ["swaymsg", "layout", "toggle", "tabbed", "split"] },
                            { label: "WAKE",    col: "#78FF78", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvisctl", "toggle"] },
                            { label: "✕ WIN",   col: "#FF3C3C", cmd: ["swaymsg", "kill"] },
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
    // 4) LIVE GESTURE CALLOUT PILL (WlrLayer.Overlay)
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

echo "[2/4] Fixing foot terminal [colors-dark] section (removes red startup error)..."
if [[ -f "$HOME/.config/foot/foot.ini" ]]; then
  sed -i 's/^\[colors\]$/[colors-dark]/' "$HOME/.config/foot/foot.ini"
fi

echo "[3/4] Updating Sway config (tabbed layout, titlebars, Alt+F4, middle-click close, floating Cam HUD)..."
cat <<EOF > "$HOME/.config/sway/config"
# ==================== JARVIS OS v2.1 // SWAY + QUICKSHELL ====================
set \$mod Mod4
set \$term foot
set \$menu sh -c "pkill -x wofi || wofi --show drun --prompt 'JARVIS LAUNCH //'"

# Tabbed layout keeps every app full-width with clickable tabs (toggle split with Super+W or dock LAYOUT)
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

# Keep camera preview floating neatly instead of hijacking full screen
for_window [title="JARVIS OS PREVIEW"] floating enable, resize set 460 360

# Middle-click any window titlebar or border to close it instantly
bindsym --border button2 kill

# Core App & OS Keybinds (Super+Q and Alt+F4 both close active window)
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

# Auto-start JARVIS OS v2.1 Shell
exec_always sh -c "pkill -x waybar 2>/dev/null || true; pkill -x quickshell 2>/dev/null || true; sleep 0.2; quickshell -c jarvis > /tmp/jarvis-quickshell.log 2>&1 &"
exec_always sh -c "pkill -x mako 2>/dev/null || true; mako"
exec_always sh -c "pkill -f VBoxClient 2>/dev/null || true; VBoxClient --clipboard --session-type wayland || VBoxClient --wayland"
exec systemctl --user import-environment WAYLAND_DISPLAY SWAYSOCK DISPLAY XDG_CURRENT_DESKTOP QT_QPA_PLATFORMTHEME
exec systemctl --user restart jarvisd.service
EOF

echo "[4/4] Reloading Sway & Quickshell live..."
if [[ -n "${SWAYSOCK:-}" ]]; then
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v2.1 PATCH APPLIED!"
echo "  * Top Bar now has [⧉] Float, [▢] Full, and red [✕] Close"
echo "  * Bottom Dock now has [✕ WIN] Close & [LAYOUT] Toggle"
echo "  * New workspaces use clean full-width tabs (no skinny strips)"
echo "  * Middle-click any titlebar OR press Alt+F4 / Super+Q to close"
echo "  * Fixed foot terminal [colors-dark] error"
echo "=============================================================="
