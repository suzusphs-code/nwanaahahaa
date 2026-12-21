#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v8.3 // WINDOWS-STYLE UNIVERSAL RIGHT-CLICK & FREE-DRAG DESKTOP
#
#   1. Full-Screen Free-Drag Desktop Icons (NO Edit Mode toggle needed!):
#        - Left-click any desktop icon to launch immediately
#        - Left-click & drag ANY desktop icon to ANY spot on the ENTIRE screen
#          (left, center, right, top, bottom — clamped safely between top bar
#          and bottom dock) with responsive normalized (nx, ny) persistence
#        - Instant local drop positioning (zero bounce-back!) + optional Snap
#          to Grid + 1-click Arrange (Windows Left Grid / Spatial Honeycomb)
#   2. Universal Windows-Style Right-Click Menu EVERYWHERE on the OS Shell:
#        - Empty Desktop / Wallpaper / Widgets -> Refresh, Arrange Grid/Honeycomb,
#          Align to Grid, Snap toggle, Show/Hide Icons, New Folder on ~/Desktop,
#          Open Terminal Here, Open Files, Pin Apps, Display & Personalize, Reset
#        - Any Desktop Icon -> Open, Rename..., 1-Click 5-Color Accent Swatch,
#          Unpin, Arrange, Pin More Apps
#        - Any Running Window Pill on Dock -> Focus/Restore, Minimize to Dock,
#          Toggle Floating, Toggle Fullscreen, Close Window (no accidental kills!)
#        - Bottom Dock & Top Bar Clock -> Show Desktop, Task Manager, Terminal,
#          Control Center & Display, Refresh, Lock Screen
#   3. Safely upgrades v7.0, v7.4, v8.0, v8.1, or v8.2 live (no reboot needed!)
# ==============================================================================
set -euo pipefail

JARVIS_CFG="$HOME/.config/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"
BIN_DIR="$HOME/.local/bin"

echo ""
echo "=============================================================="
echo "  J.A.R.V.I.S  O S  v8.3  //  WINDOWS RIGHT-CLICK & FREE DRAG "
echo "=============================================================="
echo ""

mkdir -p "$JARVIS_CFG" "$QS_DIR" "$BIN_DIR" "$HOME/Desktop"

echo "[1/3] Installing jarvis-desktop-apps v3 (Full-Screen Normalized Coords + New Folder)..."
cat <<'DA_V3_EOF' > "$BIN_DIR/jarvis-desktop-apps"
#!/usr/bin/env python3
"""
JARVIS OS v8.3 - Windows-Style Free-Drag Desktop Orbs Manager
Stores pinned desktop icons, normalized full-screen coordinates (nx, ny in 0..1),
and grid-snap preference in ~/.config/jarvis/desktop_apps.json.

Commands:
  list
  toggle <json_app>
  add <json_app>
  remove <app_id>
  rename <app_id> <new_name>
  color <app_id> [hex_or_cycle]
  set-norm-pos <app_id> <nx> <ny>
  arrange <honeycomb|grid>
  align-grid
  snap <toggle|on|off>
  new-folder <name>
  reset
"""
import json
import os
import re
import shutil
import subprocess
import sys

CFG_DIR = os.path.expanduser("~/.config/jarvis")
CFG_FILE = os.path.join(CFG_DIR, "desktop_apps.json")
DESKTOP_DIR = os.path.expanduser("~/Desktop")

PALETTE = ["#38E8FF", "#34D399", "#F5B942", "#A78BFA", "#F43F5E"]

DEFAULT_APPS = [
    {"id": "jarvis-browser",   "name": "JARVIS Web", "icon": "\U000f0239", "iconName": "librewolf",           "desc": "Hardened ad-blocking browser",     "col": "#38E8FF", "cmd": ["sh", "-c", "command -v $HOME/.local/bin/jarvis-browser >/dev/null && exec $HOME/.local/bin/jarvis-browser || exec firefox"]},
    {"id": "dolphin",          "name": "Files",      "icon": "\U000f024b", "iconName": "system-file-manager", "desc": "Browse folders & downloads",       "col": "#38E8FF", "cmd": ["dolphin"]},
    {"id": "plasma-discover",  "name": "Store",      "icon": "\U000f03d6", "iconName": "plasmadiscover",      "desc": "Install apps easily (App Store)",  "col": "#34D399", "cmd": ["plasma-discover"]},
    {"id": "kate",             "name": "Notes",      "icon": "\U000f039a", "iconName": "kate",                "desc": "Write & edit text files",          "col": "#38E8FF", "cmd": ["kate"]},
    {"id": "gwenview",         "name": "Photos",     "icon": "\U000f02e9", "iconName": "gwenview",            "desc": "View pictures & screenshots",      "col": "#A78BFA", "cmd": ["gwenview"]},
    {"id": "pavucontrol",      "name": "Sound",      "icon": "\U000f057e", "iconName": "audio-volume-high",   "desc": "Audio & microphone mixer",         "col": "#F5B942", "cmd": ["pavucontrol"]},
    {"id": "vlc",              "name": "Media",      "icon": "\U000f057c", "iconName": "vlc",                 "desc": "Play videos & music",              "col": "#F5B942", "cmd": ["vlc"]},
    {"id": "foot",             "name": "Terminal",   "icon": "\U000f018d", "iconName": "utilities-terminal",  "desc": "Open command terminal",            "col": "#38E8FF", "cmd": ["foot"]},
    {"id": "jarvis-vault",     "name": "Vault",      "icon": "\U000f033e", "iconName": "lock",                "desc": "Encrypted AES-256 ~/Vault",        "col": "#34D399", "cmd": ["sh", "-c", "$HOME/.local/bin/jarvis-vault"]},
    {"id": "jarvis-settings",  "name": "Settings",   "icon": "\U000f0493", "iconName": "preferences-system",  "desc": "Control Center & customization",   "col": "#38E8FF", "cmd": ["sh", "-c", "$HOME/.local/bin/jarvis-settings"]},
    {"id": "jarvis-guide",     "name": "Gestures",   "icon": "\U000f037d", "iconName": "help-about",          "desc": "Spatial Gesture Guide & Calibrate","col": "#A78BFA", "cmd": ["sh", "-c", "$HOME/.local/bin/jarvis-guide"]},
    {"id": "jarvis-crop",      "name": "Crop",       "icon": "\U000f0a6d", "iconName": "spectacle",           "desc": "Region crop & annotate screenshot","col": "#34D399", "cmd": ["sh", "-c", "$HOME/.local/bin/jarvis-screenshot region"]},
]


def honeycomb_norm(idx):
    c = idx % 4
    r = (idx // 4) % 4
    st = 0.44 if (c % 2 == 1) else 0.0
    nx = 0.63 + c * 0.105
    ny = 0.14 + (r + st) * 0.225
    return round(max(0.0, min(1.0, nx)), 4), round(max(0.0, min(1.0, ny)), 4)


def windows_grid_norm(idx):
    rows = 5
    col = idx // rows
    row = idx % rows
    nx = 0.02 + col * 0.095
    ny = 0.03 + row * 0.195
    return round(max(0.0, min(1.0, nx)), 4), round(max(0.0, min(1.0, ny)), 4)


def seed_missing_norm(apps, style="honeycomb"):
    fn = windows_grid_norm if style == "grid" else honeycomb_norm
    for i, a in enumerate(apps):
        if "nx" not in a or "ny" not in a:
            nx, ny = fn(i)
            a["nx"] = nx
            a["ny"] = ny


def default_state():
    apps = [dict(a) for a in DEFAULT_APPS]
    seed_missing_norm(apps, "honeycomb")
    return {"layout": "free", "snapGrid": False, "apps": apps}


def load_state():
    if not os.path.isfile(CFG_FILE):
        return default_state()
    try:
        raw = json.load(open(CFG_FILE, "r", encoding="utf-8"))
        if isinstance(raw, list):
            apps = [a for a in raw if isinstance(a, dict) and a.get("id")]
            if not apps:
                apps = [dict(a) for a in DEFAULT_APPS]
            seed_missing_norm(apps, "honeycomb")
            return {"layout": "free", "snapGrid": False, "apps": apps}
        if isinstance(raw, dict):
            apps = raw.get("apps")
            clean = [a for a in apps if isinstance(a, dict) and a.get("id")] if isinstance(apps, list) else []
            seed_missing_norm(clean, "honeycomb")
            return {
                "layout": str(raw.get("layout") or "free"),
                "snapGrid": bool(raw.get("snapGrid", False)),
                "apps": clean,
            }
    except Exception:
        pass
    return default_state()


def save_state(state):
    os.makedirs(CFG_DIR, exist_ok=True)
    tmp = CFG_FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(state, f, indent=2)
    os.replace(tmp, CFG_FILE)


def norm_id(val):
    return str(val or "").strip().lower()


def find_idx(apps, app_id):
    target = norm_id(app_id)
    for i, a in enumerate(apps):
        if norm_id(a.get("id")) == target:
            return i
    return -1


def find_free_spot(apps):
    occupied = [(float(a.get("nx", 0)), float(a.get("ny", 0))) for a in apps]
    for i in range(40):
        cand = honeycomb_norm(i) if i < 12 else windows_grid_norm(i - 12)
        if all(abs(cand[0] - ox) > 0.06 or abs(cand[1] - oy) > 0.11 for ox, oy in occupied):
            return cand
    return (0.5, 0.5)


def notify(title, body):
    if shutil.which("notify-send"):
        subprocess.Popen(["notify-send", "-t", "2000", "-a", "JARVIS Desktop", title, body],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    args = sys.argv[1:]
    op = args[0].lower() if args else "list"
    state = load_state()
    apps = state["apps"]

    if op == "list":
        if not os.path.isfile(CFG_FILE):
            save_state(state)
        print(json.dumps(state))
        return

    if op == "reset":
        state = default_state()
        save_state(state)
        print(json.dumps(state))
        return

    if op == "snap":
        val = args[1].lower() if len(args) > 1 else "toggle"
        if val in ("on", "true", "1"):
            state["snapGrid"] = True
        elif val in ("off", "false", "0"):
            state["snapGrid"] = False
        else:
            state["snapGrid"] = not state["snapGrid"]
        save_state(state)
        print(json.dumps(state))
        return

    if op == "arrange":
        style = args[1].lower() if len(args) > 1 else "honeycomb"
        fn = windows_grid_norm if style in ("grid", "windows", "left") else honeycomb_norm
        for i, a in enumerate(apps):
            nx, ny = fn(i)
            a["nx"] = nx
            a["ny"] = ny
        state["layout"] = "free"
        save_state(state)
        print(json.dumps(state))
        return

    if op == "align-grid":
        for a in apps:
            nx = float(a.get("nx", 0.5))
            ny = float(a.get("ny", 0.5))
            a["nx"] = round(max(0.0, min(1.0, round(nx / 0.085) * 0.085)), 4)
            a["ny"] = round(max(0.0, min(1.0, round(ny / 0.165) * 0.165)), 4)
        save_state(state)
        print(json.dumps(state))
        return

    if op == "set-norm-pos" and len(args) >= 4:
        idx = find_idx(apps, args[1])
        if idx != -1:
            try:
                nx = round(max(0.0, min(1.0, float(args[2]))), 4)
                ny = round(max(0.0, min(1.0, float(args[3]))), 4)
                apps[idx]["nx"] = nx
                apps[idx]["ny"] = ny
                state["layout"] = "free"
                save_state(state)
            except ValueError:
                pass
        print(json.dumps(state))
        return

    if op in ("toggle", "add") and len(args) >= 2:
        try:
            obj = json.loads(args[1])
        except Exception:
            print(json.dumps(state))
            return
        aid = norm_id(obj.get("id") or obj.get("name"))
        if not aid:
            print(json.dumps(state))
            return
        idx = find_idx(apps, aid)
        if idx != -1:
            if op == "toggle":
                apps.pop(idx)
        else:
            nx, ny = find_free_spot(apps)
            apps.append({
                "id": aid,
                "name": str(obj.get("name") or "App").strip()[:14],
                "icon": str(obj.get("icon") or "\u25c9"),
                "iconName": str(obj.get("iconName") or ""),
                "desc": str(obj.get("desc") or "")[:64],
                "col": str(obj.get("col") or "#38E8FF"),
                "cmd": obj.get("cmd") if isinstance(obj.get("cmd"), list) else [str(obj.get("cmd") or aid)],
                "nx": nx,
                "ny": ny,
            })
        save_state(state)
        print(json.dumps(state))
        return

    if op == "new-folder":
        raw_name = " ".join(args[1:]).strip() if len(args) > 1 else "New Folder"
        safe_name = re.sub(r"[/\\:*?\"<>|]", "_", raw_name).strip()[:32] or "New Folder"
        os.makedirs(DESKTOP_DIR, exist_ok=True)
        folder_path = os.path.join(DESKTOP_DIR, safe_name)
        suffix = 2
        while os.path.exists(folder_path):
            folder_path = os.path.join(DESKTOP_DIR, f"{safe_name} ({suffix})")
            suffix += 1
        os.makedirs(folder_path, exist_ok=True)
        base_label = os.path.basename(folder_path)
        fid = "folder-" + re.sub(r"[^a-z0-9]+", "-", base_label.lower()).strip("-")
        nx, ny = find_free_spot(apps)
        apps.append({
            "id": fid,
            "name": base_label[:14],
            "icon": "\U000f024b",
            "iconName": "folder",
            "desc": folder_path,
            "col": "#38E8FF",
            "cmd": ["dolphin", folder_path],
            "nx": nx,
            "ny": ny,
        })
        save_state(state)
        notify("Folder Created", folder_path)
        print(json.dumps(state))
        return

    if op == "remove" and len(args) >= 2:
        idx = find_idx(apps, args[1])
        if idx != -1:
            apps.pop(idx)
            save_state(state)
        print(json.dumps(state))
        return

    if op == "rename" and len(args) >= 3:
        idx = find_idx(apps, args[1])
        new_name = " ".join(args[2:]).strip()[:14]
        if idx != -1 and new_name:
            apps[idx]["name"] = new_name
            save_state(state)
        print(json.dumps(state))
        return

    if op == "color" and len(args) >= 2:
        idx = find_idx(apps, args[1])
        if idx != -1:
            arg = args[2].strip() if len(args) >= 3 else "cycle"
            if arg.startswith("#") and len(arg) in (4, 7):
                apps[idx]["col"] = arg.upper()
            else:
                cur = str(apps[idx].get("col") or "#38E8FF").upper()
                ci = PALETTE.index(cur) if cur in PALETTE else -1
                apps[idx]["col"] = PALETTE[(ci + 1) % len(PALETTE)]
            save_state(state)
        print(json.dumps(state))
        return

    print(json.dumps(state))


if __name__ == "__main__":
    main()
DA_V3_EOF
chmod +x "$BIN_DIR/jarvis-desktop-apps"
"$BIN_DIR/jarvis-desktop-apps" list >/dev/null

echo "[2/3] Patching Quickshell HUD (Universal Right-Click + Full-Desktop Free-Drag)..."
if [[ -f "$QS_DIR/shell.qml" ]]; then
  cp "$QS_DIR/shell.qml" "$QS_DIR/shell.qml.bak-pre-v83"
  python3 - <<'QML_V83_EOF'
import os, re

qml_path = os.path.expanduser('~/.config/quickshell/jarvis/shell.qml')
src = open(qml_path, 'r', encoding='utf-8').read()

src = src.replace(
    '        PanelWindow {\n            id: desktopWin\n            required property var modelData\n            required property int index',
    '        PanelWindow {\n            id: desktopWin\n            required property var modelData\n            readonly property bool isPrimary: (Quickshell.screens.length === 0 || modelData === Quickshell.screens[0])',
)
src = src.replace('desktopWin.index === 0', 'desktopWin.isPrimary')
if 'id: desktopWin\n            required property var modelData\n            screen: modelData' in src:
    src = src.replace(
        '        PanelWindow {\n            id: desktopWin\n            required property var modelData\n            screen: modelData',
        '        PanelWindow {\n            id: desktopWin\n            required property var modelData\n            readonly property bool isPrimary: (Quickshell.screens.length === 0 || modelData === Quickshell.screens[0])\n            screen: modelData',
        1,
    )
src = src.replace(
    '        PanelWindow {\n            required property var modelData\n            required property int index\n            screen: modelData\n            anchors { top: true; bottom: true; left: true; right: true }\n            visible: root.oobeOpen && index === 0\n            WlrLayershell.layer: WlrLayer.Overlay\n            WlrLayershell.keyboardFocus: (root.oobeOpen && index === 0) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None',
    '        PanelWindow {\n            id: oobeWin\n            required property var modelData\n            readonly property bool isPrimary: (Quickshell.screens.length === 0 || modelData === Quickshell.screens[0])\n            screen: modelData\n            anchors { top: true; bottom: true; left: true; right: true }\n            visible: root.oobeOpen && oobeWin.isPrimary\n            WlrLayershell.layer: WlrLayer.Overlay\n            WlrLayershell.keyboardFocus: (root.oobeOpen && oobeWin.isPrimary) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None',
)
src = src.replace('focus: root.oobeOpen && index === 0', 'focus: root.oobeOpen && oobeWin.isPrimary')

src = re.sub(r'\n    // ---- v8\.2 Customizable Desktop Orbs State ----.*?property int dragHoverSlot: -1', '', src, flags=re.S)
src = re.sub(r'    function openOrbMenu\(app, gx, gy\).*?function desktopOrbAction\(args\) \{.*?\}\n\n', '', src, flags=re.S)
src = re.sub(r'\n    // =+\n    // 8D\) DESKTOP ORB CUSTOMIZER.*?(?=\n\}\s*$)', '', src, flags=re.S)
src = re.sub(r'                                Rectangle \{\n                                    width: parent\.width; height: 30; radius: 15; color: root\.desktopEditMode.*?\}\n\n', '', src, flags=re.S)
src = src.replace('        root.orbMenuOpen = false;\n        root.renameOpen = false;\n', '')

v83_props = '    // ---- v8.3 Windows-Style Universal Right-Click & Full-Desktop Drag State ----\n    property bool desktopSnapGrid: false\n    property bool ctxMenuOpen: false\n    property string ctxMenuMode: "desktop"   // "desktop" | "orb" | "window" | "dock"\n    property var ctxMenuData: ({})\n    property real ctxMenuX: 140\n    property real ctxMenuY: 140\n    property bool renameOpen: false\n    property string renameAppId: ""\n    property string renameText: ""\n    property bool newFolderOpen: false\n    property string newFolderText: "New Folder"'
if 'property bool ctxMenuOpen' not in src:
    anchor = '    property string desktopHoverDesc: ""'
    assert anchor in src, 'Missing desktopHoverDesc anchor'
    src = src.replace(anchor, anchor + '\n' + v83_props, 1)

v83_funcs = '    function openContextMenu(mode, dataObj, gx, gy) {\n        const sw = (Quickshell.screens.length > 0 && Quickshell.screens[0].width > 0) ? Quickshell.screens[0].width : 1280;\n        const sh = (Quickshell.screens.length > 0 && Quickshell.screens[0].height > 0) ? Quickshell.screens[0].height : 720;\n        const estH = mode === "desktop" ? 390 : (mode === "orb" ? 260 : (mode === "window" ? 215 : 250));\n        root.ctxMenuMode = String(mode || "desktop");\n        root.ctxMenuData = dataObj || {};\n        root.ctxMenuX = Math.max(12, Math.min(sw - 252, Math.round(gx)));\n        root.ctxMenuY = Math.max(52, Math.min(sh - estH - 16, Math.round(gy)));\n        root.renameOpen = false;\n        root.newFolderOpen = false;\n        root.ctxMenuOpen = true;\n    }\n\n    function openRenameModal(app) {\n        root.ctxMenuOpen = false;\n        root.newFolderOpen = false;\n        root.renameAppId = String((app && app.id) || "");\n        root.renameText = String((app && app.name) || "");\n        root.renameOpen = true;\n    }\n\n    function openNewFolderModal() {\n        root.ctxMenuOpen = false;\n        root.renameOpen = false;\n        root.newFolderText = "New Folder";\n        root.newFolderOpen = true;\n    }\n\n    function desktopOrbAction(args) {\n        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-desktop-apps"].concat(args));\n        deskRefreshDelay.restart();\n    }\n\n    function refreshDesktopAll() {\n        root.refreshDesktopApps();\n        root.refreshSpyWatchdog();\n        root.runCmd(["swaymsg", "-t", "get_tree"]);\n        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "click"]);\n    }'
if 'function openContextMenu(' not in src:
    src = src.replace('        root.confirmTitle = "";', '        root.ctxMenuOpen = false;\n        root.renameOpen = false;\n        root.newFolderOpen = false;\n        root.confirmTitle = "";', 1)
    src = src.replace('    function togglePinDesktop(app) {', v83_funcs + '\n\n    function togglePinDesktop(app) {', 1)

src = src.replace('if (d.layout) root.desktopLayout = String(d.layout);', '')
if 'root.desktopSnapGrid' not in src:
    src = src.replace(
        'if (Array.isArray(d.apps)) root.desktopApps = d.apps;',
        'if (Array.isArray(d.apps)) root.desktopApps = d.apps; if (d.snapGrid !== undefined) root.desktopSnapGrid = Boolean(d.snapGrid);',
        1,
    )

v83_bg = '            // --- Universal Desktop Right-Click Surface (Works EVERYWHERE on wallpaper!) ---\n            MouseArea {\n                id: desktopBgMa\n                anchors.fill: parent\n                z: 1\n                acceptedButtons: Qt.LeftButton | Qt.RightButton\n                onClicked: (m) => {\n                    if (m.button === Qt.RightButton) {\n                        root.openContextMenu("desktop", {}, m.x, m.y);\n                    } else {\n                        root.ctxMenuOpen = false;\n                        root.renameOpen = false;\n                        root.newFolderOpen = false;\n                    }\n                }\n            }'
if 'id: desktopBgMa' not in src:
    wp_pat = re.compile(r'(source: "file://" \+ root\.wallpaperPath\n\s*fillMode: Image\.PreserveAspectCrop\n\s*asynchronous: true\n\s*smooth: true\n\s*\})', re.S)
    assert wp_pat.search(src), 'Missing wallpaper Image anchor'
    src = wp_pat.sub(lambda m: m.group(1) + '\n\n' + v83_bg, src, count=1)

v83_canvas = '            // --- Full-Desktop Free-Drag App Orbs Canvas (Drag ANY icon ANYWHERE!) ---\n            Item {\n                id: desktopCanvas\n                visible: root.showDesktopApps && desktopWin.isPrimary\n                anchors.fill: parent\n                z: 18\n\n                readonly property real orbSz: Math.max(64, Math.min(78, Math.round(Math.min(desktopWin.width, desktopWin.height) * 0.092)))\n                readonly property real padL: 16\n                readonly property real padR: 16\n                readonly property real padT: 56\n                readonly property real padB: 68\n\n                Repeater {\n                    model: root.desktopApps\n\n                    Item {\n                        id: orbItem\n                        required property var modelData\n                        required property int index\n\n                        readonly property real sz: desktopCanvas.orbSz\n                        readonly property string resolvedIcon: root.holoIconFor(modelData.id, modelData.name, modelData.iconName)\n                        readonly property bool hov: orbMa.containsMouse\n                        readonly property color accentCol: (modelData.col && String(modelData.col).length > 0) ? String(modelData.col) : root.colCyan\n\n                        // Fallback honeycomb normalized slot if JSON has no nx/ny yet\n                        readonly property real defNx: Math.min(1.0, 0.63 + (index % 4) * 0.105)\n                        readonly property real defNy: Math.min(1.0, 0.14 + (Math.floor(index / 4) % 4 + ((index % 4) % 2 === 1 ? 0.44 : 0.0)) * 0.225)\n\n                        property bool hasLocalPos: false\n                        property real localNx: 0.5\n                        property real localNy: 0.5\n                        readonly property real effNx: hasLocalPos ? localNx : (modelData.nx !== undefined ? Number(modelData.nx) : defNx)\n                        readonly property real effNy: hasLocalPos ? localNy : (modelData.ny !== undefined ? Number(modelData.ny) : defNy)\n\n                        readonly property real usableW: Math.max(1, desktopCanvas.width - desktopCanvas.padL - desktopCanvas.padR - width)\n                        readonly property real usableH: Math.max(1, desktopCanvas.height - desktopCanvas.padT - desktopCanvas.padB - height)\n                        readonly property real restX: Math.round(desktopCanvas.padL + Math.max(0.0, Math.min(1.0, effNx)) * usableW)\n                        readonly property real restY: Math.round(desktopCanvas.padT + Math.max(0.0, Math.min(1.0, effNy)) * usableH)\n\n                        property bool pointerDown: false\n                        property bool didDrag: false\n                        property real pressCanvasX: 0\n                        property real pressCanvasY: 0\n                        property real dragStartX: 0\n                        property real dragStartY: 0\n                        property real dragX: 0\n                        property real dragY: 0\n\n                        onModelDataChanged: { hasLocalPos = false; }\n\n                        width: sz + 18\n                        height: sz + 28\n                        // Declarative binding NEVER breaks because dragX/dragY are separate!\n                        x: didDrag ? dragX : restX\n                        y: didDrag ? dragY : restY\n                        z: didDrag ? 95 : (hov ? 30 : 10)\n\n                        Behavior on x { enabled: !orbItem.didDrag; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }\n                        Behavior on y { enabled: !orbItem.didDrag; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }\n\n                        // Soft Ambient Halo Glow on Hover / Drag\n                        Rectangle {\n                            width: sz + 14; height: sz + 14; radius: width / 2\n                            anchors.horizontalCenter: parent.horizontalCenter\n                            y: -7\n                            color: orbItem.didDrag\n                                ? Qt.rgba(orbItem.accentCol.r, orbItem.accentCol.g, orbItem.accentCol.b, 0.28)\n                                : (hov ? Qt.rgba(orbItem.accentCol.r, orbItem.accentCol.g, orbItem.accentCol.b, 0.16) : "transparent")\n                            Behavior on color { ColorAnimation { duration: 140 } }\n                        }\n\n                        // Flat Matte-Glass Spatial Circle\n                        Rectangle {\n                            id: orbCircle\n                            width: sz; height: sz; radius: sz / 2\n                            anchors.horizontalCenter: parent.horizontalCenter\n                            y: 0\n                            scale: orbItem.didDrag ? 1.14 : (hov ? 1.09 : 1.0)\n                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }\n\n                            color: hov ? root.colOrbHover : root.colOrb\n                            border.color: (orbItem.didDrag || hov) ? orbItem.accentCol : "#24FFFFFF"\n                            border.width: orbItem.didDrag ? 1.8 : (hov ? 1.4 : 1.0)\n\n                            Image {\n                                visible: resolvedIcon.length > 0\n                                anchors.centerIn: parent\n                                source: resolvedIcon\n                                width: Math.round(sz * (root.useHoloIcons ? 0.54 : 0.46))\n                                height: Math.round(sz * (root.useHoloIcons ? 0.54 : 0.46))\n                                sourceSize.width: 48; sourceSize.height: 48\n                                fillMode: Image.PreserveAspectFit\n                            }\n\n                            Text {\n                                visible: resolvedIcon.length === 0\n                                anchors.centerIn: parent\n                                text: modelData.icon || "\\u25c9"\n                                color: hov ? "#FFFFFF" : orbItem.accentCol\n                                font.family: root.monoFont; font.pixelSize: Math.round(sz * 0.36)\n                            }\n\n                            // Running Indicator Bar\n                            Rectangle {\n                                visible: root.isAppRunning(modelData.id)\n                                width: 14; height: 2.5; radius: 1.25\n                                anchors.bottom: parent.bottom; anchors.bottomMargin: 6\n                                anchors.horizontalCenter: parent.horizontalCenter\n                                color: orbItem.accentCol\n                            }\n                        }\n\n                        // Crisp Label Underneath\n                        Text {\n                            anchors.horizontalCenter: parent.horizontalCenter\n                            anchors.top: orbCircle.bottom\n                            anchors.topMargin: 7\n                            width: parent.width + 12\n                            horizontalAlignment: Text.AlignHCenter\n                            elide: Text.ElideRight\n                            text: modelData.name || "App"\n                            color: hov ? "#FFFFFF" : "#CBDCEF"\n                            font.family: root.uiFont\n                            font.pixelSize: 11\n                            font.weight: hov ? Font.DemiBold : Font.Medium\n                        }\n\n                        MouseArea {\n                            id: orbMa\n                            anchors.fill: parent\n                            hoverEnabled: true\n                            acceptedButtons: Qt.LeftButton | Qt.RightButton\n                            cursorShape: orbItem.didDrag ? Qt.ClosedHandCursor : Qt.PointingHandCursor\n\n                            onEntered: {\n                                root.desktopHoverTitle = String(modelData.name || "");\n                                root.desktopHoverDesc = String(modelData.desc || "") + "  \\u00b7  Drag anywhere  \\u00b7  Right-click for menu";\n                            }\n                            onExited: {\n                                if (!orbItem.didDrag) {\n                                    root.desktopHoverTitle = "";\n                                    root.desktopHoverDesc = "";\n                                }\n                            }\n                            onPressed: (m) => {\n                                if (m.button === Qt.LeftButton) {\n                                    const gp = mapToItem(desktopCanvas, m.x, m.y);\n                                    orbItem.pressCanvasX = gp.x;\n                                    orbItem.pressCanvasY = gp.y;\n                                    orbItem.dragStartX = orbItem.x;\n                                    orbItem.dragStartY = orbItem.y;\n                                    orbItem.pointerDown = true;\n                                    orbItem.didDrag = false;\n                                } else if (m.button === Qt.RightButton) {\n                                    const gp = mapToItem(desktopCanvas, m.x, m.y);\n                                    root.openContextMenu("orb", modelData, gp.x, gp.y);\n                                }\n                            }\n                            onPositionChanged: (m) => {\n                                if (orbItem.pointerDown) {\n                                    const gp = mapToItem(desktopCanvas, m.x, m.y);\n                                    const dx = gp.x - orbItem.pressCanvasX;\n                                    const dy = gp.y - orbItem.pressCanvasY;\n                                    if (!orbItem.didDrag && Math.hypot(dx, dy) >= 8) {\n                                        orbItem.didDrag = true;\n                                        root.ctxMenuOpen = false;\n                                    }\n                                    if (orbItem.didDrag) {\n                                        const minX = desktopCanvas.padL;\n                                        const maxX = Math.max(minX, desktopCanvas.width - desktopCanvas.padR - orbItem.width);\n                                        const minY = desktopCanvas.padT;\n                                        const maxY = Math.max(minY, desktopCanvas.height - desktopCanvas.padB - orbItem.height);\n                                        let nxPx = Math.max(minX, Math.min(maxX, orbItem.dragStartX + dx));\n                                        let nyPx = Math.max(minY, Math.min(maxY, orbItem.dragStartY + dy));\n                                        if (root.desktopSnapGrid) {\n                                            nxPx = Math.round(nxPx / 28) * 28;\n                                            nyPx = Math.round(nyPx / 28) * 28;\n                                            nxPx = Math.max(minX, Math.min(maxX, nxPx));\n                                            nyPx = Math.max(minY, Math.min(maxY, nyPx));\n                                        }\n                                        orbItem.dragX = nxPx;\n                                        orbItem.dragY = nyPx;\n                                    }\n                                }\n                            }\n                            onReleased: (m) => {\n                                if (m.button === Qt.LeftButton && orbItem.pointerDown) {\n                                    const wasDrag = orbItem.didDrag;\n                                    orbItem.pointerDown = false;\n                                    if (wasDrag) {\n                                        const normX = Math.max(0.0, Math.min(1.0, (orbItem.dragX - desktopCanvas.padL) / orbItem.usableW));\n                                        const normY = Math.max(0.0, Math.min(1.0, (orbItem.dragY - desktopCanvas.padT) / orbItem.usableH));\n                                        orbItem.localNx = normX;\n                                        orbItem.localNy = normY;\n                                        orbItem.hasLocalPos = true;\n                                        orbItem.didDrag = false;\n                                        root.desktopOrbAction(["set-norm-pos", String(modelData.id), normX.toFixed(4), normY.toFixed(4)]);\n                                    } else {\n                                        orbItem.didDrag = false;\n                                        if (root.ctxMenuOpen) {\n                                            root.ctxMenuOpen = false;\n                                        } else if (modelData.cmd) {\n                                            root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "launch"]);\n                                            root.runCmd(modelData.cmd);\n                                        }\n                                    }\n                                }\n                            }\n                        }\n                    }\n                }\n\n                // Floating Hover Caption Pill just above the bottom dock\n                Rectangle {\n                    anchors.horizontalCenter: parent.horizontalCenter\n                    anchors.bottom: parent.bottom\n                    anchors.bottomMargin: 74\n                    width: Math.max(220, Math.min(parent.width - 60, hoverCaptionTxt2.implicitWidth + 28))\n                    height: 28; radius: 14\n                    opacity: (root.desktopHoverTitle.length > 0 && !root.ctxMenuOpen) ? 1.0 : 0.0\n                    Behavior on opacity { NumberAnimation { duration: 140 } }\n                    color: root.colSurface\n                    border.color: root.colRim\n\n                    Text {\n                        id: hoverCaptionTxt2\n                        anchors.centerIn: parent\n                        text: root.desktopHoverTitle + (root.desktopHoverDesc.length > 0 ? ("  \\u00b7  " + root.desktopHoverDesc) : "")\n                        color: root.colText\n                        font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium\n                    }\n                }\n            }'
if 'id: desktopCanvas' not in src:
    pat_rz = re.compile(
        r'\n                // =+\n                // RIGHT ZONE: (?:SMARTWATCH HONEYCOMB SPATIAL APP CLUSTER|CUSTOMIZABLE SPATIAL APP ORB CLUSTER).*?                    \}\n                \}\n            \}\n        \}\n    \}',
        re.S,
    )
    assert pat_rz.search(src), 'Missing RIGHT ZONE closing block anchor'
    src = pat_rz.sub(lambda _: '\n            }\n\n' + v83_canvas + '\n        }\n    }', src, count=1)

src = src.replace(
    '    // 2) FLOATING SEPARATED TOP-BAR GLASS ISLANDS (visionOS / HyperOS Style)\n    // ========================================================================\n    Variants {\n        model: Quickshell.screens\n\n        PanelWindow {\n            required property var modelData',
    '    // 2) FLOATING SEPARATED TOP-BAR GLASS ISLANDS (visionOS / HyperOS Style)\n    // ========================================================================\n    Variants {\n        model: Quickshell.screens\n\n        PanelWindow {\n            id: topWin\n            required property var modelData',
    1,
)
if 'id: topClockCtxMa' not in src:
    old_clk = '                        Text { text: root.clockDateShort; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium }\n                    }'
    new_clk = old_clk + '\n                    MouseArea { id: topClockCtxMa; anchors.fill: parent; acceptedButtons: Qt.RightButton; onClicked: (m) => { const gp = mapToItem(topWin.contentItem, m.x, m.y); root.openContextMenu("dock", {}, gp.x, 52); } }'
    if old_clk in src:
        src = src.replace(old_clk, new_clk, 1)

src = src.replace(
    '    // 3) GUARANTEED-VISIBLE FLOATING BOTTOM SPATIAL DOCK (FIXED NaN WIDTH BUG!)\n    // ========================================================================\n    Variants {\n        model: Quickshell.screens\n\n        PanelWindow {\n            required property var modelData',
    '    // 3) GUARANTEED-VISIBLE FLOATING BOTTOM SPATIAL DOCK (FIXED NaN WIDTH BUG!)\n    // ========================================================================\n    Variants {\n        model: Quickshell.screens\n\n        PanelWindow {\n            id: dockWin\n            required property var modelData',
    1,
)
if 'id: dockBgCtxMa' not in src:
    old_dock_row = '                border.color: root.colRim\n                border.width: 1\n\n                Row {\n                    id: dockRow;'
    new_dock_row = '                border.color: root.colRim\n                border.width: 1\n\n                MouseArea {\n                    id: dockBgCtxMa; anchors.fill: parent; acceptedButtons: Qt.RightButton\n                    onClicked: (m) => {\n                        const sx = Math.round(((dockWin.screen ? dockWin.screen.width : 1280) - dockWin.width) / 2 + m.x);\n                        const sy = (dockWin.screen ? dockWin.screen.height : 720) - 290;\n                        root.openContextMenu("dock", {}, sx, sy);\n                    }\n                }\n\n                Row {\n                    id: dockRow;'
    if old_dock_row in src:
        src = src.replace(old_dock_row, new_dock_row, 1)
src = src.replace(
    'if (mouse.button === Qt.RightButton) root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-windows", "kill", String(modelData.id)]);',
    'if (mouse.button === Qt.RightButton) { const gp = mapToItem(dockWin.contentItem, mouse.x, mouse.y); const sx = Math.round(((dockWin.screen ? dockWin.screen.width : 1280) - dockWin.width) / 2 + gp.x); const sy = (dockWin.screen ? dockWin.screen.height : 720) - 270; root.openContextMenu("window", modelData, sx, sy); }',
)
src = src.replace(
    '{ label: "󰈹  Browser", cmd: ["firefox"] },',
    '{ label: "󰈹  Browser", cmd: ["sh", "-c", "command -v $HOME/.local/bin/jarvis-browser >/dev/null && exec $HOME/.local/bin/jarvis-browser || exec firefox"] },',
)

v83_ctx = '    // ========================================================================\n    // 8D) UNIVERSAL WINDOWS-STYLE CONTEXT MENU & INLINE MODALS (v8.3)\n    //     Handles right-click on: Desktop · App Icons · Dock Windows · Dock/Bar\n    // ========================================================================\n    Variants {\n        model: Quickshell.screens\n\n        PanelWindow {\n            id: ctxMenuWin\n            required property var modelData\n            readonly property bool isPrimary: (Quickshell.screens.length === 0 || modelData === Quickshell.screens[0])\n            screen: modelData\n            anchors { top: true; bottom: true; left: true; right: true }\n            visible: (root.ctxMenuOpen || root.renameOpen || root.newFolderOpen) && ctxMenuWin.isPrimary\n            WlrLayershell.layer: WlrLayer.Overlay\n            WlrLayershell.keyboardFocus: ((root.renameOpen || root.newFolderOpen) && ctxMenuWin.isPrimary) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None\n            exclusionMode: ExclusionMode.Ignore\n            color: "transparent"\n\n            Item {\n                anchors.fill: parent\n                focus: (root.renameOpen || root.newFolderOpen) && ctxMenuWin.isPrimary\n                Keys.onEscapePressed: { root.ctxMenuOpen = false; root.renameOpen = false; root.newFolderOpen = false; }\n\n                // Click outside dismisses menu; right-click outside while desktop menu is open moves menu straight there!\n                MouseArea {\n                    anchors.fill: parent\n                    acceptedButtons: Qt.LeftButton | Qt.RightButton\n                    onClicked: (m) => {\n                        if (m.button === Qt.RightButton && root.ctxMenuOpen) {\n                            root.openContextMenu("desktop", {}, m.x, m.y);\n                        } else {\n                            root.ctxMenuOpen = false;\n                            root.renameOpen = false;\n                            root.newFolderOpen = false;\n                        }\n                    }\n                }\n\n                // ---- SPATIAL LUXURY CONTEXT MENU CARD ----\n                Rectangle {\n                    visible: root.ctxMenuOpen\n                    x: root.ctxMenuX\n                    y: root.ctxMenuY\n                    width: 242\n                    height: ctxCol.implicitHeight + 18\n                    radius: 16\n                    color: "#F50B111C"\n                    border.color: "#36FFFFFF"\n                    border.width: 1\n\n                    Column {\n                        id: ctxCol\n                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top\n                        anchors.margins: 9\n                        spacing: 3\n\n                        // ====================================================\n                        // MODE A: EMPTY DESKTOP RIGHT-CLICK (Windows style!)\n                        // ====================================================\n                        Column {\n                            visible: root.ctxMenuMode === "desktop"\n                            width: parent.width; spacing: 3\n\n                            Repeater {\n                                model: [\n                                    { act: "refresh",    txt: "Refresh Desktop",               col: "#FFFFFF" },\n                                    { act: "grid",       txt: "Arrange: Windows Left Grid",    col: "#E2EEFA" },\n                                    { act: "honeycomb",  txt: "Arrange: Spatial Honeycomb",    col: "#E2EEFA" },\n                                    { act: "align",      txt: "Align Icons to Grid Now",       col: "#E2EEFA" },\n                                    { act: "snap",       txt: (root.desktopSnapGrid ? "\\u2713  " : "     ") + "Snap to Grid on Drag", col: root.desktopSnapGrid ? "#38E8FF" : "#E2EEFA" },\n                                    { act: "showicons",  txt: (root.showDesktopApps ? "\\u2713  " : "     ") + "Show Desktop Icons",   col: root.showDesktopApps ? "#38E8FF" : "#E2EEFA" },\n                                    { act: "sep1",       txt: "", col: "" },\n                                    { act: "newfolder",  txt: "New Folder on Desktop...",      col: "#34D399" },\n                                    { act: "terminal",   txt: "Open Terminal Here",            col: "#FFFFFF" },\n                                    { act: "files",      txt: "Open Files (Dolphin)",          col: "#E2EEFA" },\n                                    { act: "pinapps",    txt: "+ Pin App to Desktop...",       col: "#38E8FF" },\n                                    { act: "sep2",       txt: "", col: "" },\n                                    { act: "display",    txt: "Display Settings",              col: "#E2EEFA" },\n                                    { act: "settings",   txt: "Personalize / Control Center",  col: "#E2EEFA" },\n                                    { act: "reset",      txt: "Reset Default Icons",           col: "#F5B942" }\n                                ]\n                                Item {\n                                    required property var modelData\n                                    width: parent.width\n                                    height: modelData.txt === "" ? 7 : 28\n\n                                    Rectangle {\n                                        visible: modelData.txt === ""\n                                        anchors.verticalCenter: parent.verticalCenter\n                                        width: parent.width; height: 1; color: "#1AFFFFFF"\n                                    }\n\n                                    Rectangle {\n                                        visible: modelData.txt !== ""\n                                        anchors.fill: parent; radius: 9\n                                        color: dItemMa.containsMouse ? "#2238E8FF" : "transparent"\n                                        Text {\n                                            anchors.verticalCenter: parent.verticalCenter\n                                            anchors.left: parent.left; anchors.leftMargin: 10\n                                            text: modelData.txt; color: modelData.col\n                                            font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium\n                                        }\n                                        MouseArea {\n                                            id: dItemMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor\n                                            onClicked: {\n                                                const a = modelData.act;\n                                                root.ctxMenuOpen = false;\n                                                if (a === "refresh") root.refreshDesktopAll();\n                                                else if (a === "grid") root.desktopOrbAction(["arrange", "grid"]);\n                                                else if (a === "honeycomb") root.desktopOrbAction(["arrange", "honeycomb"]);\n                                                else if (a === "align") root.desktopOrbAction(["align-grid"]);\n                                                else if (a === "snap") root.desktopOrbAction(["snap", "toggle"]);\n                                                else if (a === "showicons") {\n                                                    root.showDesktopApps = !root.showDesktopApps;\n                                                    if (typeof root.saveUiPref === "function") root.saveUiPref("showDesktopApps", root.showDesktopApps);\n                                                }\n                                                else if (a === "newfolder") root.openNewFolderModal();\n                                                else if (a === "terminal") root.runCmd(["foot"]);\n                                                else if (a === "files") root.runCmd(["dolphin"]);\n                                                else if (a === "pinapps") root.openAppsHub();\n                                                else if (a === "display" || a === "settings") root.openQuickSettings();\n                                                else if (a === "reset") root.desktopOrbAction(["reset"]);\n                                            }\n                                        }\n                                    }\n                                }\n                            }\n                        }\n\n                        // ====================================================\n                        // MODE B: DESKTOP APP ICON RIGHT-CLICK\n                        // ====================================================\n                        Column {\n                            visible: root.ctxMenuMode === "orb"\n                            width: parent.width; spacing: 3\n\n                            Text {\n                                width: parent.width; leftPadding: 10; bottomPadding: 2; elide: Text.ElideRight\n                                text: String((root.ctxMenuData && root.ctxMenuData.name) || "App")\n                                color: root.colCyan; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Bold\n                            }\n\n                            Rectangle {\n                                width: parent.width; height: 28; radius: 9\n                                color: oOpenMa.containsMouse ? "#2238E8FF" : "transparent"\n                                Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: "Open"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }\n                                MouseArea { id: oOpenMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { const c = root.ctxMenuData.cmd; root.ctxMenuOpen = false; if (c) root.runCmd(c); } }\n                            }\n\n                            Rectangle {\n                                width: parent.width; height: 28; radius: 9\n                                color: oRenMa.containsMouse ? "#2238E8FF" : "transparent"\n                                Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: "Rename..."; color: "#E2EEFA"; font.family: root.uiFont; font.pixelSize: 11 }\n                                MouseArea { id: oRenMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openRenameModal(root.ctxMenuData) }\n                            }\n\n                            // 1-Click Accent Color Swatch Row\n                            RowLayout {\n                                width: parent.width; height: 30; spacing: 6\n                                Text { leftPadding: 10; text: "Accent:"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10 }\n                                Item { Layout.fillWidth: true }\n                                Repeater {\n                                    model: ["#38E8FF", "#34D399", "#F5B942", "#A78BFA", "#F43F5E"]\n                                    Rectangle {\n                                        required property var modelData\n                                        width: 18; height: 18; radius: 9; color: modelData\n                                        border.color: "#FFFFFF"; border.width: String(root.ctxMenuData.col || "").toUpperCase() === modelData ? 2 : 0\n                                        MouseArea {\n                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor\n                                            onClicked: { root.desktopOrbAction(["color", String(root.ctxMenuData.id), modelData]); root.ctxMenuOpen = false; }\n                                        }\n                                    }\n                                }\n                                Item { width: 6; height: 1 }\n                            }\n\n                            Rectangle { width: parent.width; height: 1; color: "#1AFFFFFF" }\n\n                            Rectangle {\n                                width: parent.width; height: 28; radius: 9\n                                color: oUnpMa.containsMouse ? "#33F43F5E" : "transparent"\n                                Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: "Unpin from Desktop"; color: "#FDA4AF"; font.family: root.uiFont; font.pixelSize: 11 }\n                                MouseArea { id: oUnpMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopOrbAction(["remove", String(root.ctxMenuData.id)]); root.ctxMenuOpen = false; } }\n                            }\n\n                            Rectangle { width: parent.width; height: 1; color: "#1AFFFFFF" }\n\n                            Rectangle {\n                                width: parent.width; height: 28; radius: 9\n                                color: oGridMa.containsMouse ? "#2238E8FF" : "transparent"\n                                Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: "Arrange: Windows Left Grid"; color: "#E2EEFA"; font.family: root.uiFont; font.pixelSize: 11 }\n                                MouseArea { id: oGridMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopOrbAction(["arrange", "grid"]); root.ctxMenuOpen = false; } }\n                            }\n\n                            Rectangle {\n                                width: parent.width; height: 28; radius: 9\n                                color: oHcMa.containsMouse ? "#2238E8FF" : "transparent"\n                                Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: "Arrange: Spatial Honeycomb"; color: "#E2EEFA"; font.family: root.uiFont; font.pixelSize: 11 }\n                                MouseArea { id: oHcMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopOrbAction(["arrange", "honeycomb"]); root.ctxMenuOpen = false; } }\n                            }\n\n                            Rectangle {\n                                width: parent.width; height: 28; radius: 9\n                                color: oPinMa.containsMouse ? "#2238E8FF" : "transparent"\n                                Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: "+ Pin More Apps..."; color: root.colGreen; font.family: root.uiFont; font.pixelSize: 11 }\n                                MouseArea { id: oPinMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.ctxMenuOpen = false; root.openAppsHub(); } }\n                            }\n                        }\n\n                        // ====================================================\n                        // MODE C: TASKBAR WINDOW PILL RIGHT-CLICK\n                        // ====================================================\n                        Column {\n                            visible: root.ctxMenuMode === "window"\n                            width: parent.width; spacing: 3\n\n                            Text {\n                                width: parent.width; leftPadding: 10; bottomPadding: 2; elide: Text.ElideRight\n                                text: String((root.ctxMenuData && (root.ctxMenuData.title || root.ctxMenuData.label)) || "Window")\n                                color: root.colCyan; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Bold\n                            }\n\n                            Repeater {\n                                model: [\n                                    { act: "focus",      txt: "Focus / Restore Window",  col: "#FFFFFF" },\n                                    { act: "minimize",   txt: "Minimize to Dock",        col: "#E2EEFA" },\n                                    { act: "float",      txt: "Toggle Floating",         col: "#E2EEFA" },\n                                    { act: "fullscreen", txt: "Toggle Fullscreen",       col: "#E2EEFA" },\n                                    { act: "sep",        txt: "", col: "" },\n                                    { act: "close",      txt: "Close Window",            col: "#FDA4AF" }\n                                ]\n                                Item {\n                                    required property var modelData\n                                    width: parent.width; height: modelData.txt === "" ? 7 : 28\n                                    Rectangle { visible: modelData.txt === ""; anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 1; color: "#1AFFFFFF" }\n                                    Rectangle {\n                                        visible: modelData.txt !== ""; anchors.fill: parent; radius: 9\n                                        color: wItemMa.containsMouse ? (modelData.act === "close" ? "#33F43F5E" : "#2238E8FF") : "transparent"\n                                        Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: modelData.txt; color: modelData.col; font.family: root.uiFont; font.pixelSize: 11 }\n                                        MouseArea {\n                                            id: wItemMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor\n                                            onClicked: {\n                                                const wid = String((root.ctxMenuData && root.ctxMenuData.id) || "");\n                                                const a = modelData.act;\n                                                root.ctxMenuOpen = false;\n                                                if (!wid) return;\n                                                if (a === "focus") root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-windows", "click", wid]);\n                                                else if (a === "minimize") root.runCmd(["swaymsg", "[con_id=" + wid + "] move scratchpad"]);\n                                                else if (a === "float") root.runCmd(["swaymsg", "[con_id=" + wid + "] floating toggle"]);\n                                                else if (a === "fullscreen") root.runCmd(["swaymsg", "[con_id=" + wid + "] fullscreen toggle"]);\n                                                else if (a === "close") root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-windows", "kill", wid]);\n                                            }\n                                        }\n                                    }\n                                }\n                            }\n                        }\n\n                        // ====================================================\n                        // MODE D: TASKBAR / TOP-BAR RIGHT-CLICK\n                        // ====================================================\n                        Column {\n                            visible: root.ctxMenuMode === "dock"\n                            width: parent.width; spacing: 3\n\n                            Repeater {\n                                model: [\n                                    { act: "showdesk", txt: "Show Desktop",            col: "#FFFFFF" },\n                                    { act: "taskmgr",  txt: "Task Manager (System)",   col: "#E2EEFA" },\n                                    { act: "terminal", txt: "Open Terminal",           col: "#E2EEFA" },\n                                    { act: "settings", txt: "Control Center & Display",col: "#38E8FF" },\n                                    { act: "sep",      txt: "", col: "" },\n                                    { act: "refresh",  txt: "Refresh Desktop",         col: "#E2EEFA" },\n                                    { act: "lock",     txt: "Lock Screen",             col: "#F5B942" }\n                                ]\n                                Item {\n                                    required property var modelData\n                                    width: parent.width; height: modelData.txt === "" ? 7 : 28\n                                    Rectangle { visible: modelData.txt === ""; anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 1; color: "#1AFFFFFF" }\n                                    Rectangle {\n                                        visible: modelData.txt !== ""; anchors.fill: parent; radius: 9\n                                        color: kItemMa.containsMouse ? "#2238E8FF" : "transparent"\n                                        Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: modelData.txt; color: modelData.col; font.family: root.uiFont; font.pixelSize: 11 }\n                                        MouseArea {\n                                            id: kItemMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor\n                                            onClicked: {\n                                                const a = modelData.act;\n                                                root.ctxMenuOpen = false;\n                                                if (a === "showdesk") { root.closeAllOverlays(); root.runCmd(["swaymsg", "[workspace=__focused__] move scratchpad"]); }\n                                                else if (a === "taskmgr") root.runCmd(["foot", "-e", "sh", "-c", "command -v btop >/dev/null && exec btop || exec top"]);\n                                                else if (a === "terminal") root.runCmd(["foot"]);\n                                                else if (a === "settings") root.openQuickSettings();\n                                                else if (a === "refresh") root.refreshDesktopAll();\n                                                else if (a === "lock") root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-lock"]);\n                                            }\n                                        }\n                                    }\n                                }\n                            }\n                        }\n                    }\n                }\n\n                // ---- INLINE RENAME MODAL ----\n                Rectangle {\n                    visible: root.renameOpen\n                    anchors.centerIn: parent\n                    width: 340; height: 148; radius: 22\n                    color: "#F50B111C"; border.color: "#5538E8FF"; border.width: 1.2\n                    Column {\n                        anchors.fill: parent; anchors.margins: 18; spacing: 12\n                        Text { text: "Rename Desktop Icon"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 13; font.weight: Font.DemiBold }\n                        Rectangle {\n                            width: parent.width; height: 38; radius: 14; color: "#14FFFFFF"; border.color: root.colCyan\n                            TextInput {\n                                id: renameInput; anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; verticalAlignment: TextInput.AlignVCenter\n                                focus: root.renameOpen; text: root.renameText; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 12; maximumLength: 14\n                                onAccepted: { root.desktopOrbAction(["rename", root.renameAppId, text]); root.renameOpen = false; }\n                            }\n                        }\n                        RowLayout {\n                            width: parent.width; spacing: 8\n                            Item { Layout.fillWidth: true }\n                            Rectangle {\n                                Layout.preferredWidth: 80; Layout.preferredHeight: 32; radius: 16; color: "#14FFFFFF"\n                                Text { anchors.centerIn: parent; text: "Cancel"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11 }\n                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.renameOpen = false }\n                            }\n                            Rectangle {\n                                Layout.preferredWidth: 80; Layout.preferredHeight: 32; radius: 16; color: root.colCyan\n                                Text { anchors.centerIn: parent; text: "Save"; color: "#040A12"; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Bold }\n                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopOrbAction(["rename", root.renameAppId, renameInput.text]); root.renameOpen = false; } }\n                            }\n                        }\n                    }\n                }\n\n                // ---- INLINE NEW FOLDER MODAL ----\n                Rectangle {\n                    visible: root.newFolderOpen\n                    anchors.centerIn: parent\n                    width: 340; height: 148; radius: 22\n                    color: "#F50B111C"; border.color: "#5534D399"; border.width: 1.2\n                    Column {\n                        anchors.fill: parent; anchors.margins: 18; spacing: 12\n                        Text { text: "New Folder on ~/Desktop"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 13; font.weight: Font.DemiBold }\n                        Rectangle {\n                            width: parent.width; height: 38; radius: 14; color: "#14FFFFFF"; border.color: root.colGreen\n                            TextInput {\n                                id: newFolderInput; anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; verticalAlignment: TextInput.AlignVCenter\n                                focus: root.newFolderOpen; text: root.newFolderText; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 12; maximumLength: 28\n                                onAccepted: { root.desktopOrbAction(["new-folder", text]); root.newFolderOpen = false; }\n                            }\n                        }\n                        RowLayout {\n                            width: parent.width; spacing: 8\n                            Item { Layout.fillWidth: true }\n                            Rectangle {\n                                Layout.preferredWidth: 80; Layout.preferredHeight: 32; radius: 16; color: "#14FFFFFF"\n                                Text { anchors.centerIn: parent; text: "Cancel"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11 }\n                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.newFolderOpen = false }\n                            }\n                            Rectangle {\n                                Layout.preferredWidth: 88; Layout.preferredHeight: 32; radius: 16; color: root.colGreen\n                                Text { anchors.centerIn: parent; text: "Create"; color: "#040A12"; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Bold }\n                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopOrbAction(["new-folder", newFolderInput.text]); root.newFolderOpen = false; } }\n                            }\n                        }\n                    }\n                }\n            }\n        }\n    }'
if '8D) UNIVERSAL WINDOWS-STYLE CONTEXT MENU' not in src:
    idx_last = src.rfind('}')
    assert idx_last != -1
    src = src[:idx_last] + '\n' + v83_ctx + '\n}\n'

with open(qml_path, 'w', encoding='utf-8') as f:
    f.write(src)
print('      Patched shell.qml cleanly for v8.3 (Universal Right-Click + Full-Desktop Free-Drag Icons).')
QML_V83_EOF
fi

echo "[3/3] Reloading Sway & Quickshell live..."
if [[ -n "${SWAYSOCK:-}" ]]; then
  pkill -x quickshell 2>/dev/null || true
  sleep 0.25
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v8.3 // UNIVERSAL RIGHT-CLICK & FREE DRAG ACTIVE!"
echo "  * Drag ANY desktop icon directly to ANY place on the screen!"
echo "  * Right-click ANYWHERE on wallpaper, any icon, any running"
echo "    dock window, the dock bar, or the top clock for menus!"
echo "=============================================================="
