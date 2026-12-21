#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v8.2 // CUSTOMIZABLE DESKTOP ORBS + HARDENED BROWSER STACK
#
#   1. Upgrades `jarvis-desktop-apps` & Quickshell desktop cluster so orbs are
#      NO LONGER fixed:
#        - Toggle Edit Mode (Control Center -> "Customize Desktop Orbs" or
#          right-click any orb / empty cluster space -> "Customize Layout")
#        - Drag & swap orbs in Honeycomb mode, OR switch to Free Move and
#          drag orbs anywhere — persisted in `~/.config/jarvis/desktop_apps.json`
#        - Right-click any orb to Launch, Move Left/Right, Rename, Cycle Accent
#          Color, Unpin, Add Apps (Super+Space), or Reset Default Icons
#        - Backward-compatible with existing `desktop_apps.json` files!
#   2. Adds a real, hardened ad-blocking browser stack (no risky custom engine!):
#        - Installs `librewolf` from Arch's official `extra` repository
#          (telemetry stripped, uBlock Origin preinstalled, MV2 supported)
#        - Writes Brave's official managed debloat policy to
#          `/etc/brave/policies/managed/jarvis-debloat.json` (disables Rewards,
#          Wallet, VPN, Leo AI chat, News, Playlist, Talk, Wayback Machine)
#        - Installs `~/.local/bin/jarvis-browser` ("JARVIS Web" smart Wayland
#          launcher: Brave Origin/Brave if installed -> LibreWolf -> Firefox)
#        - Installs optional 1-click `~/.local/bin/jarvis-install-brave` helper
#        - Pins `JARVIS Web` orb to your desktop cleanly alongside existing apps
# ==============================================================================
set -euo pipefail

JARVIS_CFG="$HOME/.config/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"
BIN_DIR="$HOME/.local/bin"
APPS_DIR="$HOME/.local/share/applications"

echo ""
echo "=============================================================="
echo "  J.A.R.V.I.S  O S  v8.2  //  CUSTOM ORBS & HARDENED BROWSER  "
echo "=============================================================="
echo ""

mkdir -p "$JARVIS_CFG" "$QS_DIR" "$BIN_DIR" "$APPS_DIR"

echo "[1/5] Installing LibreWolf from Arch official extra repo (uBlock Origin built in)..."
sudo pacman -S --noconfirm --needed librewolf

echo "[2/5] Writing Brave enterprise debloat policy & JARVIS Web launcher..."
sudo mkdir -p /etc/brave/policies/managed
cat <<'BRAVE_POL_EOF' | sudo tee /etc/brave/policies/managed/jarvis-debloat.json >/dev/null
{
  "BraveRewardsDisabled": true,
  "BraveWalletDisabled": true,
  "BraveVPNDisabled": true,
  "BraveAIChatEnabled": false,
  "BraveNewsDisabled": true,
  "BravePlaylistEnabled": false,
  "BraveTalkDisabled": true,
  "BraveWaybackMachineEnabled": false
}
BRAVE_POL_EOF

cat <<'JB_EOF' > "$BIN_DIR/jarvis-browser"
#!/usr/bin/env bash
# JARVIS OS v8.2 - Hardened Privacy Browser Launcher
# Prefers Brave Origin / Brave (built-in Rust adblock Shields + debloat policy)
# if installed; otherwise uses LibreWolf (Arch extra, uBlock Origin preinstalled)
# or Firefox as fallback. Passes native Wayland flags automatically.
set -euo pipefail

export MOZ_ENABLE_WAYLAND=1
export GTK_THEME=adw-gtk3-dark

if command -v brave-origin >/dev/null 2>&1; then
  exec brave-origin --ozone-platform-hint=auto --enable-features=WaylandWindowDecorations "$@"
elif command -v brave >/dev/null 2>&1; then
  exec brave --ozone-platform-hint=auto --enable-features=WaylandWindowDecorations "$@"
elif command -v librewolf >/dev/null 2>&1; then
  exec librewolf "$@"
else
  exec firefox "$@"
fi
JB_EOF
chmod +x "$BIN_DIR/jarvis-browser"

cat <<'JIB_EOF' > "$BIN_DIR/jarvis-install-brave"
#!/usr/bin/env bash
# Optional helper: installs Brave Origin (minimalist Brave, no Rewards/Wallet/AI)
# or standard Brave from Brave's official AUR packages via yay/paru.
# Our enterprise debloat policy at /etc/brave/policies/managed/jarvis-debloat.json
# applies automatically on first launch.
set -euo pipefail

PKG="${1:-brave-origin-bin}"
if [[ "$PKG" != "brave-origin-bin" && "$PKG" != "brave-bin" ]]; then
  echo "Usage: jarvis-install-brave [brave-origin-bin|brave-bin]"
  exit 1
fi

if command -v yay >/dev/null 2>&1; then
  yay -S --needed "$PKG"
elif command -v paru >/dev/null 2>&1; then
  paru -S --needed "$PKG"
else
  echo "Install an AUR helper (yay or paru) first, or keep using LibreWolf (Arch extra)."
  exit 1
fi

echo ""
echo "Installed $PKG! JARVIS Web (~/.local/bin/jarvis-browser) will now launch it"
echo "automatically with /etc/brave/policies/managed/jarvis-debloat.json applied."
echo "Verify inside Brave by opening: brave://policy"
JIB_EOF
chmod +x "$BIN_DIR/jarvis-install-brave"

cat <<EOF > "$APPS_DIR/jarvis-browser.desktop"
[Desktop Entry]
Name=JARVIS Web
Comment=Hardened Ad-Blocking Browser (Brave Origin / LibreWolf)
Exec=$BIN_DIR/jarvis-browser %u
Icon=librewolf
Type=Application
Categories=Network;WebBrowser;
MimeType=text/html;text/xml;application/xhtml+xml;x-scheme-handler/http;x-scheme-handler/https;
EOF
update-desktop-database "$APPS_DIR" 2>/dev/null || true

echo "[3/5] Upgrading jarvis-desktop-apps (v2: drag, swap, free-move, rename, color, unpin)..."
cat <<'DA_EOF' > "$BIN_DIR/jarvis-desktop-apps"
#!/usr/bin/env python3
"""
JARVIS OS v8.2 - Customizable Desktop App Orbs Manager
Stores pinned apps and layout preferences cleanly in ~/.config/jarvis/desktop_apps.json.
Supports backward-compatible migration from older list-only JSON files.

Commands:
  list
  toggle <json_app>
  add <json_app>
  remove <app_id>
  move <app_id> <left|right>
  swap <id_a> <id_b>
  rename <app_id> <new_name>
  color <app_id> [hex_or_cycle]
  set-pos <app_id> <x_float> <y_float>
  layout <honeycomb|free|toggle>
  ensure-browser
  reset
"""
import json
import os
import sys

CFG_DIR = os.path.expanduser("~/.config/jarvis")
CFG_FILE = os.path.join(CFG_DIR, "desktop_apps.json")

PALETTE = ["#38E8FF", "#34D399", "#F5B942", "#A78BFA", "#F43F5E"]

DEFAULT_APPS = [
    {"id": "jarvis-browser",   "name": "JARVIS Web", "icon": "\U000f0239", "iconName": "librewolf",           "desc": "Hardened ad-blocking browser",     "col": "#38E8FF", "cmd": ["sh", "-c", "$HOME/.local/bin/jarvis-browser"]},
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


def default_state():
    return {"layout": "honeycomb", "apps": [dict(a) for a in DEFAULT_APPS]}


def load_state():
    if not os.path.isfile(CFG_FILE):
        return default_state()
    try:
        raw = json.load(open(CFG_FILE, "r", encoding="utf-8"))
        if isinstance(raw, list):
            apps = [a for a in raw if isinstance(a, dict) and a.get("id")]
            return {"layout": "honeycomb", "apps": apps if apps else [dict(a) for a in DEFAULT_APPS]}
        if isinstance(raw, dict):
            layout = raw.get("layout", "honeycomb")
            if layout not in ("honeycomb", "free"):
                layout = "honeycomb"
            apps = raw.get("apps")
            if isinstance(apps, list):
                clean = [a for a in apps if isinstance(a, dict) and a.get("id")]
                return {"layout": layout, "apps": clean}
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


def ensure_seed_slots(apps):
    for i, a in enumerate(apps):
        if "fx" not in a or "fy" not in a:
            c = i % 4
            r = (i // 4) % 3
            st = 0.44 if (c % 2 == 1) else 0.0
            a["fx"] = round(c * 116.0, 1)
            a["fy"] = round((r + st) * 108.0, 1)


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

    if op == "layout":
        val = args[1].lower() if len(args) > 1 else "toggle"
        if val == "free":
            state["layout"] = "free"
            ensure_seed_slots(apps)
        elif val == "honeycomb":
            state["layout"] = "honeycomb"
        else:
            state["layout"] = "free" if state["layout"] == "honeycomb" else "honeycomb"
            if state["layout"] == "free":
                ensure_seed_slots(apps)
        save_state(state)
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
            new_app = {
                "id": aid,
                "name": str(obj.get("name") or "App").strip()[:14],
                "icon": str(obj.get("icon") or "\u25c9"),
                "iconName": str(obj.get("iconName") or ""),
                "desc": str(obj.get("desc") or "")[:64],
                "col": str(obj.get("col") or "#38E8FF"),
                "cmd": obj.get("cmd") if isinstance(obj.get("cmd"), list) else [str(obj.get("cmd") or aid)],
            }
            apps.append(new_app)
            if state["layout"] == "free":
                ensure_seed_slots(apps)
        save_state(state)
        print(json.dumps(state))
        return

    if op == "remove" and len(args) >= 2:
        idx = find_idx(apps, args[1])
        if idx != -1:
            apps.pop(idx)
            save_state(state)
        print(json.dumps(state))
        return

    if op == "move" and len(args) >= 3:
        idx = find_idx(apps, args[1])
        direction = args[2].lower()
        if idx != -1:
            if direction in ("left", "up", "prev") and idx > 0:
                apps[idx - 1], apps[idx] = apps[idx], apps[idx - 1]
                save_state(state)
            elif direction in ("right", "down", "next") and idx < len(apps) - 1:
                apps[idx + 1], apps[idx] = apps[idx], apps[idx + 1]
                save_state(state)
        print(json.dumps(state))
        return

    if op == "swap" and len(args) >= 3:
        ia = find_idx(apps, args[1])
        ib = find_idx(apps, args[2])
        if ia != -1 and ib != -1 and ia != ib:
            apps[ia], apps[ib] = apps[ib], apps[ia]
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

    if op == "set-pos" and len(args) >= 4:
        idx = find_idx(apps, args[1])
        if idx != -1:
            try:
                fx = round(max(0.0, min(900.0, float(args[2]))), 1)
                fy = round(max(0.0, min(700.0, float(args[3]))), 1)
                apps[idx]["fx"] = fx
                apps[idx]["fy"] = fy
                state["layout"] = "free"
                ensure_seed_slots(apps)
                save_state(state)
            except ValueError:
                pass
        print(json.dumps(state))
        return

    if op == "ensure-browser":
        if find_idx(apps, "jarvis-browser") == -1 and find_idx(apps, "librewolf") == -1:
            entry = dict(DEFAULT_APPS[0])
            ff_idx = find_idx(apps, "firefox")
            if ff_idx != -1:
                apps.insert(ff_idx, entry)
            else:
                apps.insert(0, entry)
            save_state(state)
        print(json.dumps(state))
        return

    print(json.dumps(state))


if __name__ == "__main__":
    main()
DA_EOF
chmod +x "$BIN_DIR/jarvis-desktop-apps"
"$BIN_DIR/jarvis-desktop-apps" ensure-browser >/dev/null

echo "[4/5] Patching Quickshell HUD with Drag/Swap/Edit Desktop Orbs & Right-Click Menu..."
if [[ -f "$QS_DIR/shell.qml" ]]; then
  cp "$QS_DIR/shell.qml" "$QS_DIR/shell.qml.bak-pre-v82"
  python3 - <<'QML_V82_EOF'
import os, re

qml_path = os.path.expanduser('~/.config/quickshell/jarvis/shell.qml')
src = open(qml_path, 'r', encoding='utf-8').read()

v82_props = '    // ---- v8.2 Customizable Desktop Orbs State ----\n    property string desktopLayout: "honeycomb"\n    property bool desktopEditMode: false\n    property bool orbMenuOpen: false\n    property var orbMenuApp: ({})\n    property real orbMenuX: 120\n    property real orbMenuY: 120\n    property bool renameOpen: false\n    property string renameAppId: ""\n    property string renameText: ""\n    property int dragHoverSlot: -1'
if 'property bool desktopEditMode' not in src:
    anchor = '    property string desktopHoverDesc: ""'
    assert anchor in src, 'Missing desktopHoverDesc anchor'
    src = src.replace(anchor, anchor + '\n' + v82_props, 1)

v82_funcs = '    function openOrbMenu(app, gx, gy) {\n        root.orbMenuApp = app || {};\n        root.orbMenuX = Math.max(16, Math.min((Quickshell.screens.length > 0 ? Quickshell.screens[0].width : 1280) - 246, gx));\n        root.orbMenuY = Math.max(54, Math.min((Quickshell.screens.length > 0 ? Quickshell.screens[0].height : 720) - 310, gy));\n        root.orbMenuOpen = true;\n    }\n\n    function openRenameOrb(app) {\n        root.orbMenuOpen = false;\n        root.renameAppId = String(app.id || "");\n        root.renameText = String(app.name || "");\n        root.renameOpen = true;\n    }\n\n    function desktopOrbAction(args) {\n        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-desktop-apps"].concat(args));\n        deskRefreshDelay.restart();\n    }'
if 'function openOrbMenu(' not in src:
    src = src.replace('        root.confirmTitle = "";', '        root.orbMenuOpen = false;\n        root.renameOpen = false;\n        root.confirmTitle = "";', 1)
    src = src.replace('    function togglePinDesktop(app) {', v82_funcs + '\n\n    function togglePinDesktop(app) {', 1)

if 'root.desktopLayout = String(d.layout)' not in src:
    src = src.replace(
        'if (Array.isArray(d.apps)) root.desktopApps = d.apps;',
        'if (Array.isArray(d.apps)) root.desktopApps = d.apps; if (d.layout) root.desktopLayout = String(d.layout);',
        1,
    )

v82_hc = '                // ============================================================\n                // RIGHT ZONE: CUSTOMIZABLE SPATIAL APP ORB CLUSTER\n                // (Drag/Swap · Free Position · Right-Click Edit · Pin/Unpin)\n                // ============================================================\n                Column {\n                    visible: root.showDesktopApps\n                    Layout.alignment: Qt.AlignVCenter | Qt.AlignRight\n                    spacing: 12\n\n                    // Sleek Edit-Mode Toolbar (only visible while customizing layout!)\n                    Rectangle {\n                        visible: root.desktopEditMode\n                        anchors.horizontalCenter: parent.horizontalCenter\n                        height: 34; width: editBarRow.implicitWidth + 20; radius: 17\n                        color: "#EE0B111C"; border.color: "#8838E8FF"; border.width: 1.2\n                        Row {\n                            id: editBarRow; anchors.centerIn: parent; spacing: 6\n                            Text {\n                                anchors.verticalCenter: parent.verticalCenter\n                                text: root.desktopLayout === "free" ? "Drag anywhere" : "Drag to swap"\n                                color: root.colCyan; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold\n                            }\n                            Rectangle { width: 1; height: 14; anchors.verticalCenter: parent.verticalCenter; color: "#28FFFFFF" }\n                            Rectangle {\n                                height: 24; width: layTxt.implicitWidth + 14; radius: 12; color: "#1AFFFFFF"\n                                Text { id: layTxt; anchors.centerIn: parent; text: root.desktopLayout === "free" ? "Snap Grid" : "Free Move"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Medium }\n                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.desktopOrbAction(["layout", "toggle"]) }\n                            }\n                            Rectangle {\n                                height: 24; width: 60; radius: 12; color: "#1F34D399"\n                                Text { anchors.centerIn: parent; text: "+ Add"; color: root.colGreen; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.DemiBold }\n                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopEditMode = false; root.openAppsHub(); } }\n                            }\n                            Rectangle {\n                                height: 24; width: 52; radius: 12; color: "#1FF5B942"\n                                Text { anchors.centerIn: parent; text: "Reset"; color: root.colGold; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Medium }\n                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.desktopOrbAction(["reset"]) }\n                            }\n                            Rectangle {\n                                height: 24; width: 52; radius: 12; color: root.colCyan\n                                Text { anchors.centerIn: parent; text: "Done"; color: "#040A12"; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Bold }\n                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopEditMode = false; root.dragHoverSlot = -1; } }\n                            }\n                        }\n                    }\n\n                    Item {\n                        id: honeycombBox\n                        readonly property real orbSz: Math.max(66, Math.min(80, Math.round(Math.min(desktopWin.width, desktopWin.height) * 0.095)))\n                        readonly property real colGap: orbSz * 1.48\n                        readonly property real rowGap: orbSz * 1.42\n                        width: colGap * 3 + orbSz\n                        height: rowGap * 2.4 + orbSz + 26\n\n                        // 12 staggered watchOS honeycomb positions (4 cols x 3 rows, alternating vertical offset)\n                        readonly property var slots: [\n                            { c: 0, r: 0, st: 0.0 }, { c: 1, r: 0, st: 0.44 }, { c: 2, r: 0, st: 0.0 }, { c: 3, r: 0, st: 0.44 },\n                            { c: 0, r: 1, st: 0.0 }, { c: 1, r: 1, st: 0.44 }, { c: 2, r: 1, st: 0.0 }, { c: 3, r: 1, st: 0.44 },\n                            { c: 0, r: 2, st: 0.0 }, { c: 1, r: 2, st: 0.44 }, { c: 2, r: 2, st: 0.0 }, { c: 3, r: 2, st: 0.44 }\n                        ]\n\n                        // Right-click empty cluster space to open quick desktop customize toggle\n                        MouseArea {\n                            anchors.fill: parent\n                            acceptedButtons: Qt.RightButton\n                            z: 1\n                            onClicked: (m) => {\n                                const gp = mapToItem(desktopWin.contentItem, m.x, m.y);\n                                root.openOrbMenu({}, gp.x, gp.y);\n                            }\n                        }\n\n                        // Drop-slot guide rings while dragging in honeycomb Edit Mode\n                        Repeater {\n                            model: (root.desktopEditMode && root.desktopLayout !== "free") ? honeycombBox.slots.length : 0\n                            Rectangle {\n                                required property int index\n                                readonly property var sl: honeycombBox.slots[index]\n                                width: honeycombBox.orbSz; height: honeycombBox.orbSz; radius: width / 2\n                                x: sl.c * honeycombBox.colGap\n                                y: (sl.r + sl.st) * honeycombBox.rowGap\n                                color: root.dragHoverSlot === index ? "#2838E8FF" : "#0AFFFFFF"\n                                border.color: root.dragHoverSlot === index ? "#CC38E8FF" : "#33FFFFFF"\n                                border.width: root.dragHoverSlot === index ? 1.8 : 1.0\n                                z: 2\n                            }\n                        }\n\n                        Repeater {\n                            model: root.desktopApps\n\n                            Item {\n                                id: orbItem\n                                required property var modelData\n                                required property int index\n                                visible: root.desktopLayout === "free" || index < honeycombBox.slots.length\n                                readonly property var sl: index < honeycombBox.slots.length ? honeycombBox.slots[index] : honeycombBox.slots[0]\n                                readonly property real sz: honeycombBox.orbSz\n                                readonly property string resolvedIcon: root.holoIconFor(modelData.id, modelData.name, modelData.iconName)\n                                readonly property bool hov: orbMa.containsMouse\n                                readonly property color accentCol: (modelData.col && String(modelData.col).length > 0) ? String(modelData.col) : root.colCyan\n                                readonly property real baseX: (root.desktopLayout === "free" && modelData.fx !== undefined) ? Number(modelData.fx) : (sl.c * honeycombBox.colGap - 8)\n                                readonly property real baseY: (root.desktopLayout === "free" && modelData.fy !== undefined) ? Number(modelData.fy) : ((sl.r + sl.st) * honeycombBox.rowGap)\n                                property bool isDragging: false\n                                property real dragStartX: 0\n                                property real dragStartY: 0\n                                property real pressSceneX: 0\n                                property real pressSceneY: 0\n\n                                width: sz + 16\n                                height: sz + 26\n                                x: baseX\n                                y: baseY\n                                z: isDragging ? 90 : (hov ? 25 : 10)\n\n                                Behavior on x { enabled: !orbItem.isDragging; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }\n                                Behavior on y { enabled: !orbItem.isDragging; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }\n\n                                // Soft Ambient Halo Glow on Hover / Edit Mode\n                                Rectangle {\n                                    width: sz + 14; height: sz + 14; radius: width / 2\n                                    anchors.horizontalCenter: parent.horizontalCenter\n                                    y: -7\n                                    color: orbItem.isDragging ? "#3338E8FF" : (hov ? Qt.rgba(orbItem.accentCol.r, orbItem.accentCol.g, orbItem.accentCol.b, 0.16) : "transparent")\n                                    Behavior on color { ColorAnimation { duration: 150 } }\n                                }\n\n                                // Pure Flat Matte-Glass Spatial Circle\n                                Rectangle {\n                                    id: orbCircle\n                                    width: sz; height: sz; radius: sz / 2\n                                    anchors.horizontalCenter: parent.horizontalCenter\n                                    y: 0\n                                    scale: orbItem.isDragging ? 1.15 : (hov ? 1.11 : 1.0)\n                                    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }\n\n                                    color: hov ? root.colOrbHover : root.colOrb\n                                    border.color: (root.desktopEditMode || hov) ? orbItem.accentCol : "#22FFFFFF"\n                                    border.width: orbItem.isDragging ? 2.0 : ((root.desktopEditMode || hov) ? 1.4 : 1.0)\n\n                                    Image {\n                                        visible: resolvedIcon.length > 0\n                                        anchors.centerIn: parent\n                                        source: resolvedIcon\n                                        width: Math.round(sz * (root.useHoloIcons ? 0.54 : 0.46))\n                                        height: Math.round(sz * (root.useHoloIcons ? 0.54 : 0.46))\n                                        sourceSize.width: 48; sourceSize.height: 48\n                                        fillMode: Image.PreserveAspectFit\n                                    }\n\n                                    Text {\n                                        visible: resolvedIcon.length === 0\n                                        anchors.centerIn: parent\n                                        text: modelData.icon || "\\u25c9"\n                                        color: hov ? "#FFFFFF" : orbItem.accentCol\n                                        font.family: root.monoFont; font.pixelSize: Math.round(sz * 0.36)\n                                    }\n\n                                    // Clean Running Light Bar at bottom rim\n                                    Rectangle {\n                                        visible: root.isAppRunning(modelData.id)\n                                        width: 14; height: 2.5; radius: 1.25\n                                        anchors.bottom: parent.bottom; anchors.bottomMargin: 6\n                                        anchors.horizontalCenter: parent.horizontalCenter\n                                        color: orbItem.accentCol\n                                    }\n\n                                    // Tiny remove badge while in Edit Mode\n                                    Rectangle {\n                                        visible: root.desktopEditMode && !orbItem.isDragging\n                                        width: 20; height: 20; radius: 10\n                                        anchors.top: parent.top; anchors.right: parent.right\n                                        anchors.topMargin: -2; anchors.rightMargin: -2\n                                        color: "#E6F43F5E"; border.color: "#0A101B"; border.width: 1.5\n                                        Text { anchors.centerIn: parent; text: "\\u2715"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }\n                                        MouseArea {\n                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor\n                                            onClicked: root.desktopOrbAction(["remove", String(modelData.id)])\n                                        }\n                                    }\n                                }\n\n                                // VisionOS-style Crisp Label Underneath the Orb\n                                Text {\n                                    anchors.horizontalCenter: parent.horizontalCenter\n                                    anchors.top: orbCircle.bottom\n                                    anchors.topMargin: 7\n                                    text: modelData.name || "App"\n                                    color: hov ? "#FFFFFF" : "#CBDCEF"\n                                    font.family: root.uiFont\n                                    font.pixelSize: 11\n                                    font.weight: hov ? Font.DemiBold : Font.Medium\n                                }\n\n                                MouseArea {\n                                    id: orbMa\n                                    anchors.fill: parent\n                                    hoverEnabled: true\n                                    acceptedButtons: Qt.LeftButton | Qt.RightButton\n                                    cursorShape: root.desktopEditMode ? (orbItem.isDragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : Qt.PointingHandCursor\n\n                                    onEntered: {\n                                        root.desktopHoverTitle = String(modelData.name || "");\n                                        root.desktopHoverDesc = root.desktopEditMode\n                                            ? "Drag to move  \\u00b7  Right-click to edit"\n                                            : (String(modelData.desc || "") + "  \\u00b7  Right-click to customize");\n                                    }\n                                    onExited: {\n                                        if (!orbItem.isDragging) {\n                                            root.desktopHoverTitle = "";\n                                            root.desktopHoverDesc = "";\n                                        }\n                                    }\n                                    onPressed: (m) => {\n                                        if (m.button === Qt.LeftButton && root.desktopEditMode) {\n                                            const gp = mapToItem(honeycombBox, m.x, m.y);\n                                            orbItem.isDragging = true;\n                                            orbItem.dragStartX = orbItem.x;\n                                            orbItem.dragStartY = orbItem.y;\n                                            orbItem.pressSceneX = gp.x;\n                                            orbItem.pressSceneY = gp.y;\n                                        }\n                                    }\n                                    onPositionChanged: (m) => {\n                                        if (orbItem.isDragging) {\n                                            const gp = mapToItem(honeycombBox, m.x, m.y);\n                                            const nx = Math.max(-20, Math.min(honeycombBox.width - orbItem.width + 20, orbItem.dragStartX + (gp.x - orbItem.pressSceneX)));\n                                            const ny = Math.max(-10, Math.min(honeycombBox.height - orbItem.height + 30, orbItem.dragStartY + (gp.y - orbItem.pressSceneY)));\n                                            orbItem.x = nx;\n                                            orbItem.y = ny;\n                                            if (root.desktopLayout !== "free") {\n                                                let bestIdx = -1;\n                                                let bestD = 999999;\n                                                const cx = nx + orbItem.width / 2;\n                                                const cy = ny + orbItem.sz / 2;\n                                                for (let k = 0; k < Math.min(root.desktopApps.length, honeycombBox.slots.length); k++) {\n                                                    const sk = honeycombBox.slots[k];\n                                                    const sx = sk.c * honeycombBox.colGap + orbItem.sz / 2;\n                                                    const sy = (sk.r + sk.st) * honeycombBox.rowGap + orbItem.sz / 2;\n                                                    const d = Math.hypot(cx - sx, cy - sy);\n                                                    if (d < bestD) { bestD = d; bestIdx = k; }\n                                                }\n                                                root.dragHoverSlot = bestIdx;\n                                            }\n                                        }\n                                    }\n                                    onReleased: (m) => {\n                                        if (orbItem.isDragging) {\n                                            orbItem.isDragging = false;\n                                            if (root.desktopLayout === "free") {\n                                                root.desktopOrbAction(["set-pos", String(modelData.id), String(Math.round(orbItem.x)), String(Math.round(orbItem.y))]);\n                                            } else {\n                                                const targetSlot = root.dragHoverSlot;\n                                                root.dragHoverSlot = -1;\n                                                if (targetSlot >= 0 && targetSlot < root.desktopApps.length && targetSlot !== orbItem.index) {\n                                                    const other = root.desktopApps[targetSlot];\n                                                    if (other && other.id) {\n                                                        root.desktopOrbAction(["swap", String(modelData.id), String(other.id)]);\n                                                        return;\n                                                    }\n                                                }\n                                                orbItem.x = orbItem.baseX;\n                                                orbItem.y = orbItem.baseY;\n                                            }\n                                        }\n                                    }\n                                    onClicked: (m) => {\n                                        if (m.button === Qt.RightButton) {\n                                            const gp = mapToItem(desktopWin.contentItem, m.x, m.y);\n                                            root.openOrbMenu(modelData, gp.x, gp.y);\n                                        } else if (!root.desktopEditMode && modelData.cmd) {\n                                            root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "launch"]);\n                                            root.runCmd(modelData.cmd);\n                                        }\n                                    }\n                                }\n                            }\n                        }\n                    }'
if 'id: editBarRow' not in src:
    pat_hc = re.compile(
        r'                // =+\n                // RIGHT ZONE: SMARTWATCH HONEYCOMB SPATIAL APP CLUSTER.*?                    // Clean Subtle Hover Caption Pill Beneath the Cluster',
        re.S,
    )
    assert pat_hc.search(src), 'Missing RIGHT ZONE honeycomb anchor'
    src = pat_hc.sub(lambda _: v82_hc + '\n\n                    // Clean Subtle Hover Caption Pill Beneath the Cluster', src, count=1)

v82_btn = '                                Rectangle {\n                                    width: parent.width; height: 30; radius: 15; color: root.desktopEditMode ? "#2638E8FF" : "#12FFFFFF"; border.color: root.desktopEditMode ? root.colCyan : root.colRimSoft\n                                    Text { anchors.centerIn: parent; text: root.desktopEditMode ? "\\u2713 Done Customizing Desktop Orbs" : "Customize Desktop Orbs (Drag / Edit)"; color: root.desktopEditMode ? root.colCyan : root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }\n                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopEditMode = !root.desktopEditMode; if (root.desktopEditMode) root.settingsOpen = false; } }\n                                }'
if 'Customize Desktop Orbs' not in src:
    anchor_cc = '                            // ---- PRIVACY FORTRESS CARD ----'
    if anchor_cc in src:
        src = src.replace(anchor_cc, v82_btn + '\n\n' + anchor_cc, 1)

v82_modal = '    // ========================================================================\n    // 8D) DESKTOP ORB CUSTOMIZER CONTEXT MENU & RENAME MODAL (v8.2)\n    // ========================================================================\n    Variants {\n        model: Quickshell.screens\n\n        PanelWindow {\n            id: orbMenuWin\n            required property var modelData\n            readonly property bool isPrimary: (Quickshell.screens.length === 0 || modelData === Quickshell.screens[0])\n            screen: modelData\n            anchors { top: true; bottom: true; left: true; right: true }\n            visible: (root.orbMenuOpen || root.renameOpen) && orbMenuWin.isPrimary\n            WlrLayershell.layer: WlrLayer.Overlay\n            WlrLayershell.keyboardFocus: root.renameOpen && orbMenuWin.isPrimary ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None\n            exclusionMode: ExclusionMode.Ignore\n            color: "transparent"\n\n            Item {\n                anchors.fill: parent\n                MouseArea { anchors.fill: parent; onClicked: { root.orbMenuOpen = false; root.renameOpen = false; } }\n\n                // Right-click Context Menu Card\n                Rectangle {\n                    visible: root.orbMenuOpen\n                    x: root.orbMenuX; y: root.orbMenuY\n                    width: 230; height: omCol.implicitHeight + 20; radius: 18\n                    color: "#F20B111C"; border.color: "#38FFFFFF"; border.width: 1\n\n                    Column {\n                        id: omCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10; spacing: 4\n                        readonly property bool hasApp: Boolean(root.orbMenuApp && root.orbMenuApp.id)\n\n                        Text {\n                            visible: omCol.hasApp\n                            width: parent.width; leftPadding: 8; bottomPadding: 2; elide: Text.ElideRight\n                            text: String(root.orbMenuApp.name || "")\n                            color: root.colCyan; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Bold\n                        }\n\n                        Rectangle {\n                            visible: omCol.hasApp; width: parent.width; height: 28; radius: 10\n                            color: omLaunchMa.containsMouse ? "#20FFFFFF" : "transparent"\n                            Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: "Launch App"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 11 }\n                            MouseArea { id: omLaunchMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { const c = root.orbMenuApp.cmd; root.orbMenuOpen = false; if (c) root.runCmd(c); } }\n                        }\n\n                        RowLayout {\n                            visible: omCol.hasApp; width: parent.width; spacing: 4\n                            Rectangle {\n                                Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 10\n                                color: omLMa.containsMouse ? "#20FFFFFF" : "#0DFFFFFF"\n                                Text { anchors.centerIn: parent; text: "\\u2190 Move"; color: root.colText; font.family: root.uiFont; font.pixelSize: 10 }\n                                MouseArea { id: omLMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopOrbAction(["move", String(root.orbMenuApp.id), "left"]); root.orbMenuOpen = false; } }\n                            }\n                            Rectangle {\n                                Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 10\n                                color: omRMa.containsMouse ? "#20FFFFFF" : "#0DFFFFFF"\n                                Text { anchors.centerIn: parent; text: "Move \\u2192"; color: root.colText; font.family: root.uiFont; font.pixelSize: 10 }\n                                MouseArea { id: omRMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopOrbAction(["move", String(root.orbMenuApp.id), "right"]); root.orbMenuOpen = false; } }\n                            }\n                        }\n\n                        Rectangle {\n                            visible: omCol.hasApp; width: parent.width; height: 28; radius: 10\n                            color: omRenMa.containsMouse ? "#20FFFFFF" : "transparent"\n                            Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: "Rename Label..."; color: root.colText; font.family: root.uiFont; font.pixelSize: 11 }\n                            MouseArea { id: omRenMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openRenameOrb(root.orbMenuApp) }\n                        }\n\n                        Rectangle {\n                            visible: omCol.hasApp; width: parent.width; height: 28; radius: 10\n                            color: omColMa.containsMouse ? "#20FFFFFF" : "transparent"\n                            Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: "Cycle Accent Color"; color: root.colText; font.family: root.uiFont; font.pixelSize: 11 }\n                            MouseArea { id: omColMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopOrbAction(["color", String(root.orbMenuApp.id), "cycle"]); root.orbMenuOpen = false; } }\n                        }\n\n                        Rectangle {\n                            visible: omCol.hasApp; width: parent.width; height: 28; radius: 10\n                            color: omRemMa.containsMouse ? "#33F43F5E" : "transparent"\n                            Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: "Unpin from Desktop"; color: "#FDA4AF"; font.family: root.uiFont; font.pixelSize: 11 }\n                            MouseArea { id: omRemMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopOrbAction(["remove", String(root.orbMenuApp.id)]); root.orbMenuOpen = false; } }\n                        }\n\n                        Rectangle { visible: omCol.hasApp; width: parent.width; height: 1; color: "#1AFFFFFF" }\n\n                        Rectangle {\n                            width: parent.width; height: 28; radius: 10\n                            color: omEdMa.containsMouse ? "#2638E8FF" : "transparent"\n                            Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: root.desktopEditMode ? "Finish Editing" : "Customize Layout (Drag)"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }\n                            MouseArea { id: omEdMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopEditMode = !root.desktopEditMode; root.orbMenuOpen = false; } }\n                        }\n\n                        Rectangle {\n                            width: parent.width; height: 28; radius: 10\n                            color: omLayMa.containsMouse ? "#20FFFFFF" : "transparent"\n                            Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: root.desktopLayout === "free" ? "Switch to Honeycomb" : "Switch to Free Move"; color: root.colText; font.family: root.uiFont; font.pixelSize: 11 }\n                            MouseArea { id: omLayMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopOrbAction(["layout", "toggle"]); root.orbMenuOpen = false; } }\n                        }\n\n                        Rectangle {\n                            width: parent.width; height: 28; radius: 10\n                            color: omAddMa.containsMouse ? "#20FFFFFF" : "transparent"\n                            Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: "+ Add / Pin Apps..."; color: root.colGreen; font.family: root.uiFont; font.pixelSize: 11 }\n                            MouseArea { id: omAddMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.orbMenuOpen = false; root.openAppsHub(); } }\n                        }\n\n                        Rectangle {\n                            width: parent.width; height: 28; radius: 10\n                            color: omResMa.containsMouse ? "#20F5B942" : "transparent"\n                            Text { anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 10; text: "Reset Default Icons"; color: root.colGold; font.family: root.uiFont; font.pixelSize: 11 }\n                            MouseArea { id: omResMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopOrbAction(["reset"]); root.orbMenuOpen = false; } }\n                        }\n                    }\n                }\n\n                // Inline Rename Modal\n                Rectangle {\n                    visible: root.renameOpen\n                    anchors.centerIn: parent\n                    width: 340; height: 146; radius: 22\n                    color: "#F50B111C"; border.color: "#5538E8FF"; border.width: 1.2\n                    Column {\n                        anchors.fill: parent; anchors.margins: 18; spacing: 12\n                        Text { text: "Rename Desktop Icon"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 13; font.weight: Font.DemiBold }\n                        Rectangle {\n                            width: parent.width; height: 38; radius: 14; color: "#14FFFFFF"; border.color: root.colCyan\n                            TextInput {\n                                id: renameInput; anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; verticalAlignment: TextInput.AlignVCenter\n                                focus: root.renameOpen; text: root.renameText; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 12; maximumLength: 14\n                                onAccepted: { root.desktopOrbAction(["rename", root.renameAppId, text]); root.renameOpen = false; }\n                            }\n                        }\n                        RowLayout {\n                            width: parent.width; spacing: 8\n                            Item { Layout.fillWidth: true }\n                            Rectangle {\n                                Layout.preferredWidth: 80; Layout.preferredHeight: 32; radius: 16; color: "#14FFFFFF"\n                                Text { anchors.centerIn: parent; text: "Cancel"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11 }\n                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.renameOpen = false }\n                            }\n                            Rectangle {\n                                Layout.preferredWidth: 80; Layout.preferredHeight: 32; radius: 16; color: root.colCyan\n                                Text { anchors.centerIn: parent; text: "Save"; color: "#040A12"; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Bold }\n                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.desktopOrbAction(["rename", root.renameAppId, renameInput.text]); root.renameOpen = false; } }\n                            }\n                        }\n                    }\n                }\n            }\n        }\n    }'
if '8D) DESKTOP ORB CUSTOMIZER' not in src:
    idx_last = src.rfind('}')
    assert idx_last != -1
    src = src[:idx_last] + '\n' + v82_modal + '\n}\n'

with open(qml_path, 'w', encoding='utf-8') as f:
    f.write(src)
print('      Patched shell.qml cleanly for v8.2 (Customizable Drag/Swap/Free Desktop Orbs + Context Menu).')
QML_V82_EOF
fi

echo "[5/5] Reloading Sway & Quickshell live..."
if [[ -n "${SWAYSOCK:-}" ]]; then
  pkill -x quickshell 2>/dev/null || true
  sleep 0.25
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v8.2 // CUSTOM ORBS & HARDENED BROWSER COMPLETE!"
echo "  * Right-click ANY desktop orb (or click Control Center ->"
echo "    'Customize Desktop Orbs') to drag, swap, free-move,"
echo "    rename, change accent colors, unpin, or reset!"
echo "  * 'JARVIS Web' orb now launches LibreWolf (uBlock Origin"
echo "    preinstalled, Arch extra) — or run 'jarvis-install-brave'"
echo "    to upgrade to Brave Origin with pre-applied debloat policy!"
echo "=============================================================="
