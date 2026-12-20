#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v4.1 // PHASE 2 EVERYDAY USABILITY UPGRADE
#
# Builds on Phase 1 (v4.0) to make JARVIS OS feel natural for daily users:
#   1. Visual Running-Apps Dock with Minimize ([─]) & Scratchpad Restore (↓)
#   2. PipeWire Audio Output Device Picker right inside Quick Settings
#   3. Display Brightness Slider (brightnessctl) + Night Light Toggle (wlsunset)
#   4. Clipboard History Manager (cliphist) + native Quickshell Drawer (Super+V)
#   5. Screenshot Region Crop & Annotate (grim + slurp + swappy; Print / Super+Shift+S)
#   6. Beginner-Friendly GUI App Store (KDE Discover + Flatpak + Flathub) with
#      automatic XDG_DATA_DIRS wiring so newly installed Flatpaks appear in the
#      Smartwatch Radial App Hub immediately!
# ==============================================================================
set -euo pipefail

JARVIS_DATA="$HOME/.local/share/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"
BIN_DIR="$HOME/.local/bin"

echo ""
echo "=============================================================="
echo "   J.A.R.V.I.S  O S  v4.1  //  PHASE 2 USABILITY UPGRADE      "
echo "=============================================================="
echo ""

echo "[1/6] Installing Phase 2 packages (Discover App Store, Flatpak, Cliphist, Wlsunset, Swappy, Slurp)..."
sudo pacman -S --noconfirm --needed \
  discover flatpak \
  cliphist wl-clipboard \
  wlsunset brightnessctl \
  grim slurp swappy \
  jq

echo "[2/6] Enabling Flathub for 1-click beginner-friendly App Store installs..."
flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true

echo "[3/6] Updating session launcher so Flatpak apps appear automatically in Radial Hub..."
cat <<'EOF' | sudo tee /usr/local/bin/jarvis-os-session >/dev/null
#!/usr/bin/env bash
export XDG_CURRENT_DESKTOP=sway
export XDG_SESSION_TYPE=wayland
export MOZ_ENABLE_WAYLAND=1
export QT_QPA_PLATFORM=wayland
export QT_QPA_PLATFORMTHEME=qt6ct
export GTK_THEME=Adwaita:dark
export XDG_DATA_DIRS="$HOME/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"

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

echo "[4/6] Installing Phase 2 helper bridges (windows, audio, display, cliphist, crop screenshot)..."
mkdir -p "$BIN_DIR" "$QS_DIR" "$JARVIS_DATA" "$HOME/Pictures/Screenshots"

cat <<'EOF' > "$BIN_DIR/jarvis-clip"
#!/usr/bin/env bash
date +%s%N > /tmp/jarvis_clip_toggle
EOF
chmod +x "$BIN_DIR/jarvis-clip"
date +%s%N > /tmp/jarvis_clip_toggle
[[ -f /tmp/jarvis_apps_toggle ]] || date +%s%N > /tmp/jarvis_apps_toggle
[[ -f /tmp/jarvis_settings_toggle ]] || date +%s%N > /tmp/jarvis_settings_toggle

cat <<'WIN_EOF' > "$BIN_DIR/jarvis-windows"
#!/usr/bin/env python3
"""Lists open & minimized (scratchpad) Sway windows and handles focus/minimize/restore."""
import json
import subprocess
import sys


def sway_tree():
    try:
        out = subprocess.check_output(["swaymsg", "-t", "get_tree"], stderr=subprocess.DEVNULL, timeout=1.5)
        return json.loads(out.decode("utf-8", "ignore"))
    except Exception:
        return {}


def collect_windows(node, ws_name="", out=None):
    if out is None:
        out = []
    ntype = node.get("type")
    if ntype == "workspace":
        ws_name = str(node.get("name") or "")
    pid = node.get("pid")
    if pid is not None and ntype in ("con", "floating_con"):
        app = str(node.get("app_id") or (node.get("window_properties") or {}).get("class") or "").strip()
        title = str(node.get("name") or app or "Window").strip()
        short = app.split(".")[-1] if app else title
        friendly_map = {
            "firefox": "Browser",
            "dolphin": "Files",
            "kate": "Notes",
            "kcalc": "Calc",
            "gwenview": "Photos",
            "pavucontrol": "Sound",
            "discover": "Store",
            "plasma-discover": "Store",
            "foot": "Terminal",
            "vlc": "VLC",
            "swappy": "Crop Edit",
        }
        low = short.lower()
        label = friendly_map.get(low, short[:11].capitalize() if short else title[:11])
        if title == "JARVIS OS PREVIEW":
            label = "Cam HUD"
        out.append({
            "id": int(node.get("id", 0)),
            "app": app.lower(),
            "label": label,
            "title": title[:32],
            "focused": bool(node.get("focused", False)),
            "minimized": (ws_name == "__i3_scratch"),
            "ws": ws_name,
        })
    for child in node.get("nodes", []):
        collect_windows(child, ws_name, out)
    for child in node.get("floating_nodes", []):
        collect_windows(child, ws_name, out)
    return out


def sway_cmd(cmd):
    subprocess.run(["swaymsg", cmd], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    op = sys.argv[1] if len(sys.argv) > 1 else "list"
    if op == "list":
        wins = collect_windows(sway_tree())
        wins.sort(key=lambda w: (w["minimized"], w["id"]))
        print(json.dumps(wins[:8]))
    elif op == "click" and len(sys.argv) > 2:
        wid = int(sys.argv[2])
        wins = {w["id"]: w for w in collect_windows(sway_tree())}
        w = wins.get(wid)
        if not w:
            return
        if w["minimized"]:
            sway_cmd(f'[con_id="{wid}"] scratchpad show')
            if w["title"] != "JARVIS OS PREVIEW":
                sway_cmd(f'[con_id="{wid}"] floating disable')
            sway_cmd(f'[con_id="{wid}"] focus')
        elif w["focused"]:
            sway_cmd(f'[con_id="{wid}"] move scratchpad')
        else:
            sway_cmd(f'[con_id="{wid}"] focus')
    elif op == "minimize":
        sway_cmd("move scratchpad")
    elif op == "kill" and len(sys.argv) > 2:
        wid = int(sys.argv[2])
        sway_cmd(f'[con_id="{wid}"] kill')


if __name__ == "__main__":
    main()
WIN_EOF
chmod +x "$BIN_DIR/jarvis-windows"

cat <<'AUD_EOF' > "$BIN_DIR/jarvis-audio-helper"
#!/usr/bin/env python3
"""Lists PipeWire audio output sinks via wpctl and switches the default output."""
import json
import re
import shutil
import subprocess
import sys


def list_sinks():
    if not shutil.which("wpctl"):
        return []
    try:
        out = subprocess.check_output(["wpctl", "status"], stderr=subprocess.DEVNULL, text=True, timeout=2.0)
    except Exception:
        return []
    in_audio = False
    in_sinks = False
    sinks = []
    for raw in out.splitlines():
        line = raw.rstrip()
        if line.startswith("Audio"):
            in_audio = True
            in_sinks = False
            continue
        if in_audio and re.match(r"^[A-Z]", line):
            break
        if in_audio and "Sinks:" in line:
            in_sinks = True
            continue
        if in_sinks:
            if not line.strip() or any(k in line for k in ("Sources:", "Filters:", "Streams:", "Endpoints:")):
                in_sinks = False
                continue
            m = re.search(r"(\*)?\s*(\d+)\.\s+(.+?)(?:\s+\[vol:.*)?$", line)
            if m:
                active = bool(m.group(1))
                sid = m.group(2)
                name = m.group(3).strip()
                name = name.replace("Analog Stereo", "(Analog)").replace("Digital Stereo", "(Digital)")
                sinks.append({"id": sid, "name": name[:34], "active": active})
    return sinks


def main():
    op = sys.argv[1] if len(sys.argv) > 1 else "list"
    if op == "list":
        print(json.dumps({"sinks": list_sinks()}))
    elif op == "set" and len(sys.argv) > 2:
        sid = str(sys.argv[2]).strip()
        if sid.isdigit():
            subprocess.run(["wpctl", "set-default", sid], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            sinks = {s["id"]: s["name"] for s in list_sinks()}
            nm = sinks.get(sid, f"Output #{sid}")
            if shutil.which("notify-send"):
                subprocess.Popen(["notify-send", "-t", "1800", "-a", "JARVIS OS", "Audio Output", nm],
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    main()
AUD_EOF
chmod +x "$BIN_DIR/jarvis-audio-helper"

cat <<'DSP_EOF' > "$BIN_DIR/jarvis-display-helper"
#!/usr/bin/env python3
"""Display brightness (brightnessctl) and Night Light (wlsunset) helper for JARVIS OS."""
import json
import shutil
import subprocess
import sys


def get_status():
    has_bl = False
    bri_pct = 100
    if shutil.which("brightnessctl"):
        try:
            out = subprocess.check_output(["brightnessctl", "-m", "-c", "backlight"], stderr=subprocess.DEVNULL, text=True, timeout=1.5).strip()
            if out:
                first = out.splitlines()[0].split(",")
                if len(first) >= 4:
                    pct_str = first[3].replace("%", "").strip()
                    if pct_str.isdigit():
                        has_bl = True
                        bri_pct = max(5, min(100, int(pct_str)))
        except Exception:
            pass
    night = (subprocess.run(["pgrep", "-x", "wlsunset"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0)
    return {"has_backlight": has_bl, "brightness": bri_pct, "night_light": night}


def set_night(enable):
    subprocess.run(["pkill", "-x", "wlsunset"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if enable and shutil.which("wlsunset"):
        subprocess.Popen(["wlsunset", "-T", "4001", "-t", "4000"],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        if shutil.which("notify-send"):
            subprocess.Popen(["notify-send", "-t", "1800", "-a", "JARVIS OS", "Night Light", "Warm eye-comfort tint enabled"])
    elif not enable and shutil.which("notify-send"):
        subprocess.Popen(["notify-send", "-t", "1800", "-a", "JARVIS OS", "Night Light", "Standard daylight color restored"])


def main():
    op = sys.argv[1] if len(sys.argv) > 1 else "status"
    if op == "status":
        print(json.dumps(get_status()))
    elif op == "brightness" and len(sys.argv) > 2:
        try:
            pct = max(5, min(100, int(float(sys.argv[2]))))
            if shutil.which("brightnessctl"):
                subprocess.run(["brightnessctl", "-c", "backlight", "set", f"{pct}%"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except Exception:
            pass
    elif op == "night":
        mode = sys.argv[2] if len(sys.argv) > 2 else "toggle"
        cur = get_status()["night_light"]
        if mode == "on":
            set_night(True)
        elif mode == "off":
            set_night(False)
        else:
            set_night(not cur)


if __name__ == "__main__":
    main()
DSP_EOF
chmod +x "$BIN_DIR/jarvis-display-helper"

cat <<'CLP_EOF' > "$BIN_DIR/jarvis-clip-helper"
#!/usr/bin/env python3
"""Clipboard history JSON bridge powered by cliphist + wl-copy."""
import json
import shutil
import subprocess
import sys


def raw_lines():
    if not shutil.which("cliphist"):
        return []
    try:
        out = subprocess.check_output(["cliphist", "list"], stderr=subprocess.DEVNULL, text=True, timeout=2.0)
        return [ln for ln in out.splitlines() if "\t" in ln]
    except Exception:
        return []


def main():
    op = sys.argv[1] if len(sys.argv) > 1 else "list"
    if op == "list":
        items = []
        for ln in raw_lines()[:20]:
            cid, preview = ln.split("\t", 1)
            is_img = preview.startswith("[[ binary data")
            clean = "Screenshot / Image" if is_img else " ".join(preview.split())[:72]
            items.append({"id": cid.strip(), "preview": clean, "is_image": is_img})
        print(json.dumps({"items": items}))
    elif op == "copy" and len(sys.argv) > 2:
        cid = str(sys.argv[2]).strip()
        for ln in raw_lines():
            if ln.split("\t", 1)[0].strip() == cid:
                dec = subprocess.run(["cliphist", "decode"], input=ln.encode("utf-8"), capture_output=True)
                if dec.returncode == 0:
                    subprocess.run(["wl-copy"], input=dec.stdout)
                    if shutil.which("notify-send"):
                        subprocess.Popen(["notify-send", "-t", "1400", "-a", "JARVIS OS", "Clipboard", "Restored item — press Ctrl+V to paste"])
                break
    elif op == "delete" and len(sys.argv) > 2:
        cid = str(sys.argv[2]).strip()
        for ln in raw_lines():
            if ln.split("\t", 1)[0].strip() == cid:
                subprocess.run(["cliphist", "delete"], input=ln.encode("utf-8"))
                break
    elif op == "wipe":
        if shutil.which("cliphist"):
            subprocess.run(["cliphist", "wipe"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            if shutil.which("notify-send"):
                subprocess.Popen(["notify-send", "-t", "1400", "-a", "JARVIS OS", "Clipboard", "History cleared"])


if __name__ == "__main__":
    main()
CLP_EOF
chmod +x "$BIN_DIR/jarvis-clip-helper"

cat <<'SCR_EOF' > "$BIN_DIR/jarvis-screenshot"
#!/usr/bin/env bash
# JARVIS OS Screenshot Tool: region crop (with annotation) or full screen
set -euo pipefail
MODE="${1:-region}"
OUT_DIR="$HOME/Pictures/Screenshots"
mkdir -p "$OUT_DIR"
STAMP="$(date +%Y%m%d_%H%M%S)"

if [[ "$MODE" == "full" ]]; then
  FILE="$OUT_DIR/jarvis_${STAMP}.png"
  grim "$FILE"
  wl-copy < "$FILE" 2>/dev/null || true
  notify-send -t 2200 -a "JARVIS OS" "Screenshot Saved" "$(basename "$FILE") (copied to clipboard)"
else
  sleep 0.18
  GEOM="$(slurp -b '#050d1788' -c '#00dcffff' -s '#00dcff18' -w 2 2>/dev/null || true)"
  [[ -n "$GEOM" ]] || exit 0
  FILE="$OUT_DIR/jarvis_crop_${STAMP}.png"
  grim -g "$GEOM" "$FILE"
  wl-copy < "$FILE" 2>/dev/null || true
  notify-send -t 2200 -a "JARVIS OS" "Region Captured" "Copied & saved — opening editor"
  if command -v swappy >/dev/null 2>&1; then
    swappy -f "$FILE" -o "$FILE" >/dev/null 2>&1 &
  fi
fi
SCR_EOF
chmod +x "$BIN_DIR/jarvis-screenshot"

echo "[5/6] Deploying JARVIS OS v4.1 Quickshell HUD -> $QS_DIR/shell.qml..."
cat <<'JARVIS_QML_EOF' > "$QS_DIR/shell.qml"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// ============================================================================
//  J.A.R.V.I.S  O S  v4.1  //  PHASE 2 EVERYDAY USABILITY SHELL
//  - CPU-Saving Arc Reactor Desktop Layer (auto-pauses when windows/panels open)
//  - Friendly Top Bar (Hand Status, Workspaces, Clock, Battery, Clipboard, Crop,
//    Quick Settings, Minimize / Float / Full / Close, Lock)
//  - Visual Running-Apps Dock with Minimize & Scratchpad Restore (right-click close)
//  - Dynamic Auto-Discovering Smartwatch Radial App Hub + Live Search + App Store
//  - Complete Quick Settings (Audio Output Picker, Brightness + Night Light,
//    Wi-Fi + Inline Password, Bluetooth, Hand Speed, Camera Switcher)
//  - Native Quickshell Clipboard History Drawer (Super+V)
// ============================================================================
ShellRoot {
    id: root

    // ---- Shared JARVIS Telemetry State ----
    property string jarvisState: "BOOTING"
    property string jarvisMode: "NO HAND"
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
    property bool clipOpen: false
    property string lastAppsToken: ""
    property string lastSettingsToken: ""
    property string lastClipToken: ""
    property string hoveredTitle: "APPS"
    property string hoveredDesc: "Pinch a circle or type to search installed apps"
    property color hoveredColor: colCyan

    // ---- Safe Power Confirmation Modal ----
    property string confirmTitle: ""
    property string confirmBody: ""
    property var confirmCmd: []
    property color confirmCol: colRed

    // ---- Radial App Hub Search & Paging ----
    property string appSearch: ""
    property int outerPage: 0

    // ---- System, Windows, Battery, Audio Sinks, Display & Clipboard State ----
    property int volPct: 50
    property bool volMuted: false
    property var audioSinks: []
    property bool hasBacklight: false
    property int brightnessPct: 100
    property bool nightLightOn: false
    property var clipItems: []
    property bool hasBattery: false
    property int batPct: 100
    property string batStatus: ""
    property bool hasVisibleWindows: false
    property string activeWin: ""
    property var runningIds: []
    property var openWindows: []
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

    // ---- Pinned Inner Ring (6 Everyday Favorites — now with App Store!) ----
    readonly property var pinnedInnerApps: [
        { id: "firefox",         name: "Browser", icon: "󰈹", iconName: "firefox",                   desc: "Surf the web with Firefox",         col: "#FF8A3D", cmd: ["firefox"] },
        { id: "dolphin",         name: "Files",   icon: "󰉋", iconName: "system-file-manager",       desc: "Browse folders & downloads",        col: "#00DCFF", cmd: ["dolphin"] },
        { id: "plasma-discover", name: "Store",   icon: "󰏖", iconName: "plasmadiscover",            desc: "Install apps easily (App Store)",   col: "#78FF78", cmd: ["plasma-discover"] },
        { id: "kate",            name: "Notes",   icon: "󰎚", iconName: "kate",                      desc: "Write & edit text files",           col: "#5CE1FF", cmd: ["kate"] },
        { id: "gwenview",        name: "Photos",  icon: "󰋩", iconName: "gwenview",                  desc: "View pictures & screenshots",       col: "#C084FC", cmd: ["gwenview"] },
        { id: "pavucontrol",     name: "Sound",   icon: "󰕾", iconName: "multimedia-volume-control", desc: "Audio & microphone mixer",          col: "#FFBE00", cmd: ["pavucontrol"] }
    ]

    readonly property var junkKeywords: [
        "lstopo", "qdbus", "designer", "assistant", "linguist", "foot-server",
        "avahi", "bssh", "bvnc", "qv4l2", "qvidcap", "qt6ct", "qt5ct", "cmake",
        "uuctl", "icon browser", "hardware locality", "kuserfeedback",
        "drkonqi", "kwallet", "polkit", "xdg", "welcome", "eos-", "reflector",
        "calamares", "gparted", "xterm", "uxterm", "discover notifier", "appstream"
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

    // ---- Auto-Discovered Desktop Entries (includes newly installed Flatpaks!) ----
    readonly property var discoveredApps: {
        const vals = (DesktopEntries && DesktopEntries.applications && DesktopEntries.applications.values)
            ? DesktopEntries.applications.values : [];
        const q = root.appSearch.trim().toLowerCase();
        const pinnedIds = {
            "firefox": 1, "org.kde.dolphin": 1, "dolphin": 1,
            "org.kde.discover": 1, "plasma-discover": 1, "discover": 1,
            "org.kde.kate": 1, "kate": 1, "org.kde.gwenview": 1, "gwenview": 1,
            "org.pulseaudio.pavucontrol": 1, "pavucontrol": 1
        };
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

            if (q.length === 0) {
                if (pinnedIds[idLow] || pinnedIds[nmLow]) continue;
                let junk = false;
                for (let j = 0; j < root.junkKeywords.length; j++) {
                    const jk = root.junkKeywords[j];
                    if (nmLow.indexOf(jk) !== -1 || idLow.indexOf(jk) !== -1) { junk = true; break; }
                }
                if (junk) continue;
            } else {
                const descLow = String(e.comment || e.genericName || "").toLowerCase();
                if (nmLow.indexOf(q) === -1 && idLow.indexOf(q) === -1 && descLow.indexOf(q) === -1) continue;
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

    readonly property var activeInnerApps: {
        const q = root.appSearch.trim().toLowerCase();
        if (q.length === 0) return root.pinnedInnerApps;
        return root.discoveredApps.slice(0, 6);
    }

    readonly property var allOuterItems: {
        const q = root.appSearch.trim().toLowerCase();
        if (q.length > 0) return root.discoveredApps.slice(6, 16);
        const extras = [
            { id: "crop",     name: "Crop Shot", fullName: "Crop Screenshot", icon: "󰩭", iconName: "", desc: "Select screen region & annotate", col: "#78FF78", entry: null, cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-screenshot", "region"] },
            { id: "clip",     name: "Clipboard", fullName: "Clipboard",       icon: "󰅌", iconName: "", desc: "Open recent copied items",       col: "#5CE1FF", entry: null, cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-clip"] },
            { id: "youtube",  name: "YouTube",   fullName: "YouTube",         icon: "󰗃", iconName: "", desc: "Watch videos in browser",        col: "#FF5252", entry: null, cmd: ["firefox", "https://www.youtube.com"] },
            { id: "settings", name: "Settings",  fullName: "Quick Settings",  icon: "󰒓", iconName: "", desc: "Open Quick Settings panel",      col: "#00DCFF", entry: null, cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-settings"] }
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
        root.clipOpen = false;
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
        root.clipOpen = false;
        root.confirmTitle = "";
        root.wifiPromptSsid = "";
        root.wifiStatusMsg = "";
        root.settingsOpen = !root.settingsOpen;
        if (root.settingsOpen) {
            refreshNetwork();
            refreshBluetooth();
            refreshAudioSinks();
            refreshDisplay();
            droidcamFile.reload();
        }
    }

    function openClipboardDrawer() {
        root.launcherOpen = false;
        root.settingsOpen = false;
        root.confirmTitle = "";
        root.clipOpen = !root.clipOpen;
        if (root.clipOpen) refreshClipboard();
    }

    function triggerRegionCrop() {
        root.launcherOpen = false;
        root.settingsOpen = false;
        root.clipOpen = false;
        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-screenshot", "region"]);
    }

    function launchItem(app) {
        root.launcherOpen = false;
        root.appSearch = "";
        root.hoveredTitle = "APPS";
        root.hoveredDesc = "Pinch a circle or type to search installed apps";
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

    // ---- Throttled Volume, Brightness & Sensitivity Sliders ----
    property int pendingVol: -1
    property int pendingBri: -1
    property real pendingSens: -1.0

    Timer {
        id: volApplyTimer; interval: 60; repeat: false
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
        id: briApplyTimer; interval: 65; repeat: false
        onTriggered: {
            if (root.pendingBri >= 5) {
                const b = Math.max(5, Math.min(100, root.pendingBri));
                root.brightnessPct = b;
                root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-display-helper", "brightness", String(b)]);
                root.pendingBri = -1;
            }
        }
    }
    function setBrightnessPct(pct) {
        root.brightnessPct = Math.max(5, Math.min(100, Math.round(pct)));
        root.pendingBri = root.brightnessPct;
        briApplyTimer.restart();
    }

    Timer {
        id: sensApplyTimer; interval: 80; repeat: false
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

    // ---- FileView Pollers (JARVIS Status, DroidCam URL, Toggle Signals) ----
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
            else if (tok !== root.lastAppsToken) { root.lastAppsToken = tok; root.openAppsHub(); }
        }
    }

    FileView {
        id: settingsToggleFile
        path: "/tmp/jarvis_settings_toggle"
        onLoaded: {
            const tok = settingsToggleFile.text().trim();
            if (!tok) return;
            if (root.lastSettingsToken === "") root.lastSettingsToken = tok;
            else if (tok !== root.lastSettingsToken) { root.lastSettingsToken = tok; root.openQuickSettings(); }
        }
    }

    FileView {
        id: clipToggleFile
        path: "/tmp/jarvis_clip_toggle"
        onLoaded: {
            const tok = clipToggleFile.text().trim();
            if (!tok) return;
            if (root.lastClipToken === "") root.lastClipToken = tok;
            else if (tok !== root.lastClipToken) { root.lastClipToken = tok; root.openClipboardDrawer(); }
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
            clipToggleFile.reload();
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

    // ---- System, Battery, Workspaces & Running/Minimized Windows Poller ----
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
            "wins=$(\"$HOME/.local/bin/jarvis-windows\" list 2>/dev/null || echo '[]'); " +
            "bat_cap=''; bat_st=''; for b in /sys/class/power_supply/BAT*; do if [ -r \"$b/capacity\" ]; then bat_cap=$(cat \"$b/capacity\"); bat_st=$(cat \"$b/status\" 2>/dev/null); break; fi; done; " +
            "printf '%s|%s|%s|%s|%s|%s|%s|%s' \"$vol\" \"$ws\" \"$win\" \"$vis\" \"$rids\" \"$bat_cap\" \"$bat_st\" \"$wins\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = this.text.trim().split("|");
                if (parts.length >= 8) {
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

                    try {
                        const wlist = JSON.parse(parts.slice(7).join("|"));
                        if (Array.isArray(wlist)) root.openWindows = wlist;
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
        onTriggered: { if (!sysProc.running) sysProc.running = true; }
    }

    // ---- Audio Output Sinks Poller ----
    Process {
        id: audioProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-audio-helper", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    if (Array.isArray(d.sinks)) root.audioSinks = d.sinks;
                } catch (err) {}
            }
        }
    }
    function refreshAudioSinks() { if (!audioProc.running) audioProc.running = true; }

    // ---- Display Brightness & Night Light Poller ----
    Process {
        id: dispProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-display-helper", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    root.hasBacklight = Boolean(d.has_backlight);
                    if (!briApplyTimer.running && d.brightness !== undefined) {
                        root.brightnessPct = Math.max(5, Math.min(100, parseInt(d.brightness, 10) || 100));
                    }
                    root.nightLightOn = Boolean(d.night_light);
                } catch (err) {}
            }
        }
    }
    function refreshDisplay() { if (!dispProc.running) dispProc.running = true; }

    // ---- Clipboard History Poller ----
    Process {
        id: clipProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-clip-helper", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    if (Array.isArray(d.items)) root.clipItems = d.items;
                } catch (err) {}
            }
        }
    }
    function refreshClipboard() { if (!clipProc.running) clipProc.running = true; }

    // ---- Network / Wi-Fi Poller ----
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

    Process {
        id: wifiConnectProc
        stdout: StdioCollector {
            onStreamFinished: {
                const out = this.text.trim();
                root.wifiStatusMsg = out || "Connected";
                if (out.toLowerCase().indexOf("connected") !== -1) root.wifiPromptSsid = "";
                netRefreshDelay.restart();
            }
        }
    }
    function connectWifi(ssid, password) {
        root.wifiStatusMsg = "Connecting to " + ssid + "...";
        wifiConnectProc.command = [Quickshell.env("HOME") + "/.local/bin/jarvis-wifi-connect", ssid, password || ""];
        wifiConnectProc.running = true;
    }
    function refreshNetwork() { root.wifiScanning = true; if (!netProc.running) netProc.running = true; }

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
    function refreshBluetooth() { if (!btProc.running) btProc.running = true; }

    Timer {
        interval: 4500
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!netProc.running) netProc.running = true;
            if (root.settingsOpen) {
                refreshBluetooth();
                refreshAudioSinks();
                refreshDisplay();
            }
        }
    }

    // ========================================================================
    // 1) CPU-SAVING ANIMATED ARC REACTOR DESKTOP LAYER (WlrLayer.Bottom)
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
                    running: !root.hasVisibleWindows && !root.launcherOpen && !root.settingsOpen && !root.clipOpen
                    repeat: true
                    onTriggered: {
                        hudCanvas.phase = (hudCanvas.phase + 0.022) % (Math.PI * 2);
                        hudCanvas.requestPaint();
                    }
                }

                onPaint: {
                    const ctx = getContext("2d");
                    const w = width, h = height;
                    const cx = w * 0.5, cy = h * 0.49;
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
                    ctx.strokeStyle = ringCol; ctx.lineWidth = 3;
                    ctx.beginPath(); ctx.arc(0, 0, R * 1.10, 0.2, 1.5); ctx.stroke();
                    ctx.beginPath(); ctx.arc(0, 0, R * 1.10, 3.3, 4.6); ctx.stroke();
                    ctx.strokeStyle = amberCol; ctx.lineWidth = 2;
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
                    color: root.colCyan; font.family: root.monoFont; font.pixelSize: 22; font.bold: true; font.letterSpacing: 3
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.friendlyHandLabel + (root.jarvisCamOk && root.jarvisState === "AWAKE" ? ("  ·  " + root.jarvisFps.toFixed(0) + " FPS") : "")
                    color: root.jarvisCamOk ? root.colAmber : root.colRed
                    font.family: root.monoFont; font.pixelSize: 11; font.bold: true
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Super+Space Apps  ·  Super+S Settings  ·  Super+V Clipboard  ·  Super+Shift+S Crop"
                    color: root.colSub; font.family: root.monoFont; font.pixelSize: 10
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
                    spacing: 7

                    // --- Hand Control Pill ---
                    Rectangle {
                        Layout.preferredHeight: 28
                        Layout.preferredWidth: coreRow.implicitWidth + 20
                        radius: 14
                        color: root.jarvisState === "AWAKE" ? "#2600DCFF" : "#181C2836"
                        border.color: root.accentColor; border.width: 1

                        Row {
                            id: coreRow; anchors.centerIn: parent; spacing: 7
                            Rectangle {
                                width: 9; height: 9; radius: 5; anchors.verticalCenter: parent.verticalCenter
                                color: root.accentColor
                                SequentialAnimation on opacity {
                                    loops: Animation.Infinite; running: root.jarvisState === "AWAKE"
                                    NumberAnimation { to: 0.35; duration: 750 }
                                    NumberAnimation { to: 1.0; duration: 750 }
                                }
                            }
                            Text { text: root.friendlyHandLabel; color: root.colText; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                        }

                        MouseArea {
                            anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton) root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"]);
                                else root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "toggle"]);
                            }
                        }
                    }

                    // --- Round Workspaces ---
                    Row {
                        spacing: 4
                        Repeater {
                            model: root.workspaces
                            Rectangle {
                                required property var modelData
                                width: 25; height: 25; radius: 13
                                color: modelData.focused ? root.colCyan : (modelData.exists ? "#2200DCFF" : "transparent")
                                border.color: modelData.focused ? root.colCyan : "#3800DCFF"; border.width: 1
                                Text {
                                    anchors.centerIn: parent; text: String(modelData.num)
                                    color: modelData.focused ? "#04101B" : (modelData.exists ? root.colText : "#537C8E")
                                    font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "workspace", "number", String(modelData.num)]) }
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // --- Center Clock ---
                    Rectangle {
                        Layout.preferredHeight: 28; Layout.preferredWidth: clockRow.implicitWidth + 22; radius: 14
                        color: "#1400DCFF"; border.color: "#3800DCFF"; border.width: 1
                        Row {
                            id: clockRow; anchors.centerIn: parent; spacing: 8
                            Text { text: root.clockTime; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                            Text { text: "·"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                            Text { text: root.clockDate; color: root.colText; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // --- Region Screenshot Crop Button ---
                    Rectangle {
                        Layout.preferredHeight: 28; Layout.preferredWidth: 32; radius: 14
                        color: cropTopMa.containsMouse ? "#3578FF78" : "#1678FF78"
                        border.color: "#5578FF78"; border.width: 1
                        Text { anchors.centerIn: parent; text: "󰩭"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 13 }
                        MouseArea { id: cropTopMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.triggerRegionCrop() }
                    }

                    // --- Clipboard History Button ---
                    Rectangle {
                        Layout.preferredHeight: 28; Layout.preferredWidth: 32; radius: 14
                        color: root.clipOpen ? root.colCyan : (clipTopMa.containsMouse ? "#3000DCFF" : "#1600DCFF")
                        border.color: root.clipOpen ? root.colCyan : "#5000DCFF"; border.width: 1
                        Text { anchors.centerIn: parent; text: "󰅌"; color: root.clipOpen ? "#04101B" : root.colCyan; font.family: root.monoFont; font.pixelSize: 13 }
                        MouseArea { id: clipTopMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openClipboardDrawer() }
                    }

                    // --- Laptop Battery Pill ---
                    Rectangle {
                        visible: root.hasBattery
                        Layout.preferredHeight: 28; Layout.preferredWidth: batRow.implicitWidth + 16; radius: 14
                        color: root.batPct <= 20 && root.batStatus !== "Charging" ? "#35FF3C3C" : "#1600DCFF"
                        border.color: root.batPct <= 20 && root.batStatus !== "Charging" ? root.colRed : (root.batStatus === "Charging" ? root.colGreen : "#4500DCFF")
                        Row {
                            id: batRow; anchors.centerIn: parent; spacing: 4
                            Text {
                                text: root.batStatus === "Charging" ? "󰂄" : (root.batPct <= 20 ? "󰁻" : "󰁹")
                                color: root.batStatus === "Charging" ? root.colGreen : (root.batPct <= 20 ? root.colRed : root.colCyan)
                                font.family: root.monoFont; font.pixelSize: 12
                            }
                            Text { text: root.batPct + "%"; color: root.colText; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                        }
                    }

                    // --- Quick Settings Pill ---
                    Rectangle {
                        Layout.preferredHeight: 28; Layout.preferredWidth: qsRow.implicitWidth + 18; radius: 14
                        color: root.settingsOpen ? root.colCyan : (qsTopMa.containsMouse ? "#3000DCFF" : "#1600DCFF")
                        border.color: root.settingsOpen ? root.colCyan : "#5500DCFF"; border.width: 1

                        Row {
                            id: qsRow; anchors.centerIn: parent; spacing: 7
                            Text {
                                text: root.netKind === "Offline" ? "󰤭" : (root.netKind === "Wi-Fi" ? "󰖩" : "󰈀")
                                color: root.settingsOpen ? "#04101B" : (root.netKind === "Offline" ? root.colRed : root.colCyan)
                                font.family: root.monoFont; font.pixelSize: 12
                            }
                            Text {
                                visible: root.nightLightOn
                                text: "󰖔"
                                color: root.settingsOpen ? "#04101B" : root.colAmber
                                font.family: root.monoFont; font.pixelSize: 12
                            }
                            Text {
                                text: root.volMuted ? "󰖁" : ("󰕾 " + root.volPct + "%")
                                color: root.settingsOpen ? "#04101B" : (root.volMuted ? root.colRed : root.colText)
                                font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                            }
                            Text { text: "󰒓"; color: root.settingsOpen ? "#04101B" : root.colAmber; font.family: root.monoFont; font.pixelSize: 12 }
                        }
                        MouseArea { id: qsTopMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openQuickSettings() }
                    }

                    // --- Active Window Controls: [─] Minimize | [⧉] Float | [▢] Full | [✕ Close] ---
                    Row {
                        spacing: 4
                        visible: root.activeWin.length > 0

                        Rectangle {
                            width: 26; height: 26; radius: 13
                            color: minMa.containsMouse ? "#38FFBE00" : "#18FFBE00"
                            border.color: "#66FFBE00"; border.width: 1
                            Text { anchors.centerIn: parent; text: "─"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                            MouseArea { id: minMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-windows", "minimize"]) }
                        }

                        Rectangle {
                            width: 26; height: 26; radius: 13
                            color: floatMa.containsMouse ? "#3500DCFF" : "#1400DCFF"
                            border.color: "#4500DCFF"; border.width: 1
                            Text { anchors.centerIn: parent; text: "⧉"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                            MouseArea { id: floatMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "floating", "toggle"]) }
                        }

                        Rectangle {
                            width: 26; height: 26; radius: 13
                            color: fullMa.containsMouse ? "#3500DCFF" : "#1400DCFF"
                            border.color: "#4500DCFF"; border.width: 1
                            Text { anchors.centerIn: parent; text: "▢"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                            MouseArea { id: fullMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "fullscreen", "toggle"]) }
                        }

                        Rectangle {
                            width: 64; height: 26; radius: 13
                            color: closeMa.containsMouse ? "#DDFF3C3C" : "#45FF3C3C"
                            border.color: root.colRed; border.width: 1.2
                            Text { anchors.centerIn: parent; text: "✕ Close"; color: closeMa.containsMouse ? "#FFFFFF" : "#FFB4B4"; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                            MouseArea { id: closeMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "kill"]) }
                        }
                    }

                    // --- Lock Button ---
                    Rectangle {
                        Layout.preferredHeight: 26; Layout.preferredWidth: 30; radius: 13
                        color: "#18FFBE00"; border.color: "#80FFBE00"
                        Text { anchors.centerIn: parent; text: "󰌾"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaylock"]) }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 3) VISUAL RUNNING-APPS DOCK WITH MINIMIZE / RESTORE (WlrLayer.Top)
    //    - Shows open & minimized (amber ↓) windows as clickable taskbar pills
    //    - Left-click: Focus / Minimize / Restore  |  Right-click: Close window
    //    - When desktop is empty, shows 5 everyday quick-launch shortcuts
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { bottom: true }
            margins { bottom: 10 }
            implicitWidth: Math.min(modelData.width - 40, Math.max(660, dockRow.implicitWidth + 32))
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
                    id: dockRow
                    anchors.centerIn: parent
                    spacing: 8

                    // --- Radial APPS Hub Anchor ---
                    Rectangle {
                        width: 90; height: 38; radius: 19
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

                    // --- Divider ---
                    Rectangle { width: 1; height: 24; anchors.verticalCenter: parent.verticalCenter; color: "#3500DCFF" }

                    // --- Quick-Launch Shortcuts (shown when no windows are open yet) ---
                    Row {
                        visible: root.openWindows.length === 0
                        spacing: 8
                        Repeater {
                            model: [
                                { label: "󰈹 Web",   col: "#FF8A3D", cmd: ["firefox"] },
                                { label: "󰉋 Files", col: "#00DCFF", cmd: ["dolphin"] },
                                { label: "󰏖 Store", col: "#78FF78", cmd: ["plasma-discover"] },
                                { label: "󰎚 Notes", col: "#5CE1FF", cmd: ["kate"] },
                                { label: "󰩭 Crop",  col: "#FFBE00", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-screenshot", "region"] }
                            ]
                            Rectangle {
                                required property var modelData
                                width: 82; height: 36; radius: 18
                                color: qlMa.containsMouse ? "#3200DCFF" : "#1200DCFF"
                                border.color: qlMa.containsMouse ? modelData.col : "#3500DCFF"; border.width: 1
                                Text { anchors.centerIn: parent; text: modelData.label; color: modelData.col; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                MouseArea { id: qlMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(modelData.cmd) }
                            }
                        }
                    }

                    // --- Live Running & Minimized Windows Taskbar ---
                    Row {
                        visible: root.openWindows.length > 0
                        spacing: 7
                        Repeater {
                            model: root.openWindows
                            Rectangle {
                                required property var modelData
                                width: Math.min(126, Math.max(82, winLbl.implicitWidth + 24))
                                height: 36; radius: 18
                                color: modelData.minimized
                                    ? (winMa.containsMouse ? "#38FFBE00" : "#1A221A0A")
                                    : (modelData.focused ? "#3800DCFF" : (winMa.containsMouse ? "#2800DCFF" : "#1200DCFF"))
                                border.color: modelData.minimized ? root.colAmber : (modelData.focused ? root.colCyan : "#3800DCFF")
                                border.width: modelData.focused ? 1.6 : 1

                                Text {
                                    id: winLbl
                                    anchors.centerIn: parent
                                    width: parent.width - 14
                                    horizontalAlignment: Text.AlignHCenter
                                    elide: Text.ElideRight
                                    text: (modelData.minimized ? "↓ " : "") + modelData.label
                                    color: modelData.minimized ? root.colAmber : (modelData.focused ? "#FFFFFF" : root.colText)
                                    font.family: root.monoFont; font.pixelSize: 10; font.bold: modelData.focused || modelData.minimized
                                }

                                // Active / Minimized Dot Indicator
                                Rectangle {
                                    width: modelData.focused ? 16 : 6
                                    height: 3; radius: 1.5
                                    anchors.bottom: parent.bottom; anchors.bottomMargin: 3
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    color: modelData.minimized ? root.colAmber : (modelData.focused ? root.colGreen : root.colCyan)
                                }

                                MouseArea {
                                    id: winMa; anchors.fill: parent; hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: (mouse) => {
                                        if (mouse.button === Qt.RightButton) {
                                            root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-windows", "kill", String(modelData.id)]);
                                        } else {
                                            root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-windows", "click", String(modelData.id)]);
                                        }
                                    }
                                }
                            }
                        }

                        // Compact Layout Toggle beside open windows
                        Rectangle {
                            width: 36; height: 36; radius: 18
                            color: tabMa.containsMouse ? "#32FFBE00" : "#14FFBE00"
                            border.color: "#50FFBE00"; border.width: 1
                            Text { anchors.centerIn: parent; text: "󰕰"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 14 }
                            MouseArea { id: tabMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "layout", "toggle", "tabbed", "split"]) }
                        }
                    }

                    // --- Divider ---
                    Rectangle { width: 1; height: 24; anchors.verticalCenter: parent.verticalCenter; color: "#3500DCFF" }

                    // --- Quick Settings Anchor ---
                    Rectangle {
                        width: 90; height: 38; radius: 19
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

                Rectangle {
                    anchors.fill: parent; color: "#CF030912"
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            if (root.confirmTitle.length > 0) root.confirmTitle = "";
                            else root.launcherOpen = false;
                        }
                    }
                }

                // ---- Top Search Bar + Page Switcher ----
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top; anchors.topMargin: 24
                    spacing: 10; z: 30

                    Rectangle {
                        width: 340; height: 38; radius: 19
                        color: "#EE071626"; border.color: searchInput.activeFocus ? root.colCyan : "#5500DCFF"; border.width: 1.4

                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 10; spacing: 8
                            Text { text: "󰍉"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 15 }
                            TextInput {
                                id: searchInput; Layout.fillWidth: true
                                text: root.appSearch; color: "#FFFFFF"
                                selectionColor: root.colCyan; selectedTextColor: "#04101B"
                                font.family: root.monoFont; font.pixelSize: 12; clip: true
                                onTextChanged: { root.appSearch = text; root.outerPage = 0; }
                                onAccepted: { if (root.activeInnerApps.length > 0) root.launchItem(root.activeInnerApps[0]); }
                                Text {
                                    visible: searchInput.text.length === 0
                                    text: "Search all installed apps..."
                                    color: "#5E8CA0"; font.family: root.monoFont; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                            Rectangle {
                                visible: root.appSearch.length > 0
                                Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 11; color: "#35FF3C3C"
                                Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.appSearch = ""; searchInput.text = ""; } }
                            }
                        }
                    }

                    Row {
                        visible: root.appSearch.length === 0 && root.outerPageCount > 1
                        spacing: 6; anchors.verticalCenter: parent.verticalCenter
                        Rectangle {
                            width: 34; height: 34; radius: 17; color: "#EE071626"; border.color: "#5500DCFF"
                            Text { anchors.centerIn: parent; text: "◀"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.outerPage = (root.outerPage - 1 + root.outerPageCount) % root.outerPageCount }
                        }
                        Rectangle {
                            width: 66; height: 34; radius: 17; color: "#EE071626"; border.color: "#4500DCFF"
                            Text { anchors.centerIn: parent; text: (root.outerPage + 1) + " / " + root.outerPageCount; color: root.colText; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                        }
                        Rectangle {
                            width: 34; height: 34; radius: 17; color: "#EE071626"; border.color: "#5500DCFF"
                            Text { anchors.centerIn: parent; text: "▶"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.outerPage = (root.outerPage + 1) % root.outerPageCount }
                        }
                    }
                }

                // ---- Centered Smartwatch Radial Constellation ----
                Item {
                    id: radialField
                    width: 630; height: 630
                    anchors.centerIn: parent; anchors.verticalCenterOffset: 2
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
                            ctx.strokeStyle = "rgba(0, 220, 255, 0.22)"; ctx.lineWidth = 1.5;
                            ctx.beginPath(); ctx.arc(cx, cy, 134, 0, Math.PI * 2); ctx.stroke();
                            ctx.strokeStyle = "rgba(0, 220, 255, 0.14)";
                            ctx.beginPath(); ctx.arc(cx, cy, 242, 0, Math.PI * 2); ctx.stroke();
                            ctx.strokeStyle = "rgba(255, 190, 0, 0.20)"; ctx.setLineDash([6, 10]);
                            ctx.beginPath(); ctx.arc(cx, cy, 290, 0, Math.PI * 2); ctx.stroke();
                        }
                    }

                    Rectangle {
                        id: centerHub; width: 116; height: 116; radius: 58; anchors.centerIn: parent
                        color: centerMa.containsMouse ? "#EE1A2B3D" : "#EE071626"
                        border.color: centerMa.containsMouse ? root.colRed : root.hoveredColor; border.width: 2.5
                        scale: centerMa.containsMouse ? 1.07 : 1.0
                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }
                        Column {
                            anchors.centerIn: parent; spacing: 4
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: centerMa.containsMouse ? "✕" : "◉"; color: centerMa.containsMouse ? root.colRed : root.hoveredColor; font.family: root.monoFont; font.pixelSize: 22; font.bold: true }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: centerMa.containsMouse ? "CLOSE" : root.hoveredTitle; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                        }
                        MouseArea { id: centerMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.launcherOpen = false }
                    }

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
                            border.color: innerMa.containsMouse ? modelData.col : "#6600DCFF"; border.width: innerMa.containsMouse ? 2.5 : 1.5

                            Column {
                                anchors.centerIn: parent; spacing: 3
                                Image { visible: resolvedIcon.length > 0; source: resolvedIcon; width: 30; height: 30; sourceSize.width: 32; sourceSize.height: 32; fillMode: Image.PreserveAspectFit; anchors.horizontalCenter: parent.horizontalCenter }
                                Text { visible: resolvedIcon.length === 0; anchors.horizontalCenter: parent.horizontalCenter; text: modelData.icon; color: modelData.col; font.family: root.monoFont; font.pixelSize: 26 }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.name; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                            }
                            Rectangle { visible: root.isAppRunning(modelData.id); width: 8; height: 8; radius: 4; anchors.bottom: parent.bottom; anchors.bottomMargin: 6; anchors.horizontalCenter: parent.horizontalCenter; color: root.colGreen }
                            MouseArea {
                                id: innerMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onEntered: { root.hoveredTitle = String(modelData.fullName || modelData.name).toUpperCase().slice(0, 12); root.hoveredDesc = modelData.desc; root.hoveredColor = modelData.col; }
                                onExited: { root.hoveredTitle = "APPS"; root.hoveredDesc = "Pinch a circle or type to search installed apps"; root.hoveredColor = root.colCyan; }
                                onClicked: root.launchItem(modelData)
                            }
                        }
                    }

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
                            border.color: outerMa.containsMouse ? modelData.col : "#4400DCFF"; border.width: outerMa.containsMouse ? 2.5 : 1.2

                            Column {
                                anchors.centerIn: parent; spacing: 2
                                Image { visible: resolvedIcon.length > 0; source: resolvedIcon; width: 24; height: 24; sourceSize.width: 28; sourceSize.height: 28; fillMode: Image.PreserveAspectFit; anchors.horizontalCenter: parent.horizontalCenter }
                                Text { visible: resolvedIcon.length === 0; anchors.horizontalCenter: parent.horizontalCenter; text: modelData.icon; color: modelData.col; font.family: root.monoFont; font.pixelSize: 20; font.bold: true }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.name; color: root.colText; font.family: root.monoFont; font.pixelSize: 8; font.bold: true }
                            }
                            Rectangle { visible: root.isAppRunning(modelData.id); width: 7; height: 7; radius: 3.5; anchors.bottom: parent.bottom; anchors.bottomMargin: 5; anchors.horizontalCenter: parent.horizontalCenter; color: root.colGreen }
                            MouseArea {
                                id: outerMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onEntered: { root.hoveredTitle = String(modelData.fullName || modelData.name).toUpperCase().slice(0, 12); root.hoveredDesc = modelData.desc; root.hoveredColor = modelData.col; }
                                onExited: { root.hoveredTitle = "APPS"; root.hoveredDesc = "Pinch a circle or type to search installed apps"; root.hoveredColor = root.colCyan; }
                                onClicked: root.launchItem(modelData)
                            }
                        }
                    }
                }

                // ---- Bottom Description + Safe Power Bar ----
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 24; spacing: 10
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(540, descText.implicitWidth + 34); height: 32; radius: 16
                        color: "#E8071626"; border.color: root.hoveredColor; border.width: 1.2
                        Text {
                            id: descText; anchors.centerIn: parent; width: parent.width - 24; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                            text: root.hoveredTitle + "  —  " + root.hoveredDesc
                            color: root.colText; font.family: root.monoFont; font.pixelSize: 11; font.bold: true
                        }
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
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
                                border.color: pwrMa.containsMouse ? modelData.col : "#4000DCFF"; border.width: 1
                                Text { anchors.centerIn: parent; text: modelData.label; color: modelData.col; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                MouseArea {
                                    id: pwrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (modelData.ask) root.askConfirm(modelData.title, modelData.body, modelData.col, modelData.cmd);
                                        else { root.launcherOpen = false; root.runCmd(modelData.cmd); }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- Safe Power Confirmation Modal ----
                Rectangle {
                    visible: root.confirmTitle.length > 0; anchors.fill: parent; color: "#B802070E"; z: 60
                    MouseArea { anchors.fill: parent; onClicked: root.confirmTitle = "" }
                    Rectangle {
                        width: 380; height: 176; radius: 24; anchors.centerIn: parent
                        color: "#F5061221"; border.color: root.confirmCol; border.width: 2
                        MouseArea { anchors.fill: parent }
                        Column {
                            anchors.fill: parent; anchors.margins: 22; spacing: 12
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.confirmTitle; color: root.confirmCol; font.family: root.monoFont; font.pixelSize: 16; font.bold: true }
                            Text { width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter; text: root.confirmBody; color: root.colText; font.family: root.monoFont; font.pixelSize: 11 }
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter; spacing: 14
                                Rectangle {
                                    width: 128; height: 38; radius: 19
                                    color: cancelMa.containsMouse ? "#3000DCFF" : "#1400DCFF"; border.color: "#5500DCFF"; border.width: 1.2
                                    Text { anchors.centerIn: parent; text: "Cancel"; color: root.colText; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                    MouseArea { id: cancelMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.confirmTitle = "" }
                                }
                                Rectangle {
                                    width: 128; height: 38; radius: 19
                                    color: okMa.containsMouse ? root.confirmCol : "#44FF3C3C"; border.color: root.confirmCol; border.width: 1.5
                                    Text { anchors.centerIn: parent; text: "Yes, Continue"; color: okMa.containsMouse ? "#04101B" : "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                    MouseArea {
                                        id: okMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: { const c = root.confirmCmd; root.confirmTitle = ""; root.launcherOpen = false; root.runCmd(c); }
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
    //    6 Circular Toggles + Sound & Output Picker + Brightness & Night Light
    //    + Hand Speed + Camera Switcher + Wi-Fi Inline Password + Bluetooth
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

                Rectangle { anchors.fill: parent; color: "#77020810"; MouseArea { anchors.fill: parent; onClicked: root.settingsOpen = false } }

                Rectangle {
                    id: qsCard
                    width: 424
                    height: Math.min(parent.height - 82, qsCol.implicitHeight + 36)
                    anchors.top: parent.top; anchors.right: parent.right
                    anchors.topMargin: 58; anchors.rightMargin: 16
                    radius: 26; color: "#F2050F1D"; border.color: root.colCyan; border.width: 1.5; clip: true
                    MouseArea { anchors.fill: parent }

                    Flickable {
                        anchors.fill: parent; anchors.margins: 18
                        contentHeight: qsCol.implicitHeight; contentWidth: width
                        boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: qsCol
                            width: parent.width
                            spacing: 12

                            // ---- Header ----
                            RowLayout {
                                width: parent.width
                                Text { text: "◉ QUICK SETTINGS"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 13; font.bold: true; font.letterSpacing: 1.4 }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    width: 30; height: 30; radius: 15
                                    color: qsCloseMa.containsMouse ? "#CCFF3C3C" : "#35FF3C3C"; border.color: root.colRed
                                    Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                                    MouseArea { id: qsCloseMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.settingsOpen = false }
                                }
                            }

                            // ---- 6 Smartwatch Circular Quick-Toggle Bubbles (2x3 Clean Grid) ----
                            Grid {
                                columns: 3
                                rowSpacing: 10
                                columnSpacing: 26
                                anchors.horizontalCenter: parent.horizontalCenter

                                // 1) Hands
                                Column {
                                    spacing: 4
                                    Rectangle {
                                        width: 66; height: 66; radius: 33
                                        scale: t1Ma.containsMouse ? 1.10 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.jarvisState === "AWAKE" ? "#3578FF78" : "#181C2E40"
                                        border.color: root.jarvisState === "AWAKE" ? root.colGreen : "#4400DCFF"; border.width: 2
                                        Text { anchors.centerIn: parent; text: "󰍽"; color: root.jarvisState === "AWAKE" ? root.colGreen : root.colSub; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: t1Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "toggle"]) }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.jarvisState === "AWAKE" ? "Hands On" : "Asleep"; color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                }

                                // 2) Wi-Fi
                                Column {
                                    spacing: 4
                                    Rectangle {
                                        width: 66; height: 66; radius: 33
                                        scale: t2Ma.containsMouse ? 1.10 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.wifiEnabled ? "#3000DCFF" : "#181C2E40"
                                        border.color: root.wifiEnabled ? root.colCyan : "#4400DCFF"; border.width: 2
                                        Text { anchors.centerIn: parent; text: root.wifiEnabled ? "󰖩" : "󰖪"; color: root.wifiEnabled ? root.colCyan : root.colSub; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: t2Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd(["nmcli", "radio", "wifi", root.wifiEnabled ? "off" : "on"]); netRefreshDelay.restart(); } }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.wifiEnabled ? "Wi-Fi On" : "Wi-Fi Off"; color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                }

                                // 3) Bluetooth
                                Column {
                                    spacing: 4
                                    Rectangle {
                                        width: 66; height: 66; radius: 33
                                        scale: tBtMa.containsMouse ? 1.10 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.btPowered ? "#325CE1FF" : "#181C2E40"
                                        border.color: root.btPowered ? "#5CE1FF" : "#4400DCFF"; border.width: 2
                                        Text { anchors.centerIn: parent; text: root.btPowered ? "󰂯" : "󰂲"; color: root.btPowered ? "#5CE1FF" : root.colSub; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: tBtMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-bt-helper", root.btPowered ? "off" : "on"]); btRefreshDelay.restart(); } }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.btPowered ? "BT On" : "BT Off"; color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                }

                                // 4) Night Light
                                Column {
                                    spacing: 4
                                    Rectangle {
                                        width: 66; height: 66; radius: 33
                                        scale: tNlMa.containsMouse ? 1.10 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.nightLightOn ? "#38FFBE00" : "#181C2E40"
                                        border.color: root.nightLightOn ? root.colAmber : "#4400DCFF"; border.width: 2
                                        Text { anchors.centerIn: parent; text: "󰖔"; color: root.nightLightOn ? root.colAmber : root.colSub; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea {
                                            id: tNlMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                root.nightLightOn = !root.nightLightOn;
                                                root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-display-helper", "night", root.nightLightOn ? "on" : "off"]);
                                                dispRefreshDelay.restart();
                                            }
                                        }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.nightLightOn ? "Night On" : "Night Off"; color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                }

                                // 5) Region Crop Screenshot
                                Column {
                                    spacing: 4
                                    Rectangle {
                                        width: 66; height: 66; radius: 33
                                        scale: tCropMa.containsMouse ? 1.10 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: "#2278FF78"; border.color: root.colGreen; border.width: 2
                                        Text { anchors.centerIn: parent; text: "󰩭"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: tCropMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.triggerRegionCrop() }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Crop Shot"; color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                }

                                // 6) Emergency Stop
                                Column {
                                    spacing: 4
                                    Rectangle {
                                        width: 66; height: 66; radius: 33
                                        scale: t4Ma.containsMouse ? 1.10 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: "#32FF3C3C"; border.color: root.colRed; border.width: 2
                                        Text { anchors.centerIn: parent; text: "󰚦"; color: root.colRed; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: t4Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "stop"]) }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: "E-Stop"; color: "#FFB4B4"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                }
                            }

                            Timer { id: netRefreshDelay;   interval: 800; repeat: false; onTriggered: root.refreshNetwork() }
                            Timer { id: btRefreshDelay;    interval: 800; repeat: false; onTriggered: root.refreshBluetooth() }
                            Timer { id: audioRefreshDelay; interval: 450; repeat: false; onTriggered: root.refreshAudioSinks() }
                            Timer { id: dispRefreshDelay;  interval: 450; repeat: false; onTriggered: root.refreshDisplay() }

                            // ---- SOUND VOLUME + AUDIO OUTPUT DEVICE PICKER ----
                            Rectangle {
                                width: parent.width; height: sndCol.implicitHeight + 20; radius: 16
                                color: "#1400DCFF"; border.color: "#3500DCFF"; border.width: 1

                                Column {
                                    id: sndCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10; spacing: 8
                                    RowLayout {
                                        width: parent.width
                                        Text { text: root.volMuted ? "󰖁 SOUND (MUTED)" : "󰕾 SOUND & OUTPUT"; color: root.volMuted ? root.colRed : root.colCyan; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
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
                                    // PipeWire Output Device Picker
                                    Column {
                                        width: parent.width; spacing: 4
                                        visible: root.audioSinks.length > 0
                                        Repeater {
                                            model: root.audioSinks
                                            Rectangle {
                                                required property var modelData
                                                width: parent.width; height: 26; radius: 13
                                                color: modelData.active ? "#2C00DCFF" : (skMa.containsMouse ? "#1E00DCFF" : "#081626")
                                                border.color: modelData.active ? root.colCyan : "#2E00DCFF"
                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                                    Text {
                                                        text: (modelData.active ? "● " : "○ ") + modelData.name
                                                        color: modelData.active ? "#FFFFFF" : root.colText
                                                        font.family: root.monoFont; font.pixelSize: 9; font.bold: modelData.active
                                                        elide: Text.ElideRight; Layout.fillWidth: true
                                                    }
                                                    Text { visible: modelData.active; text: "Active"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 8; font.bold: true }
                                                }
                                                MouseArea {
                                                    id: skMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-audio-helper", "set", String(modelData.id)]);
                                                        audioRefreshDelay.restart();
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ---- DISPLAY BRIGHTNESS & NIGHT LIGHT CARD ----
                            Rectangle {
                                width: parent.width; height: dispCol.implicitHeight + 20; radius: 16
                                color: "#145CE1FF"; border.color: "#355CE1FF"; border.width: 1

                                Column {
                                    id: dispCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10; spacing: 7
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "󰃟 DISPLAY & NIGHT LIGHT"; color: "#5CE1FF"; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            text: root.hasBacklight ? (root.brightnessPct + "%") : (root.nightLightOn ? "Warm 4000K" : "Daylight")
                                            color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                                        }
                                    }
                                    RowLayout {
                                        visible: root.hasBacklight
                                        width: parent.width; spacing: 10
                                        Text { text: "󰃞"; color: root.colSub; font.family: root.monoFont; font.pixelSize: 14 }
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 26; radius: 13
                                            color: "#091829"; border.color: "#455CE1FF"; border.width: 1
                                            Rectangle { width: Math.max(26, parent.width * (root.brightnessPct / 100.0)); height: parent.height; radius: 13; color: "#AA5CE1FF" }
                                            Rectangle { width: 22; height: 22; radius: 11; y: 2; x: Math.max(2, Math.min(parent.width - 24, parent.width * (root.brightnessPct / 100.0) - 11)); color: "#FFFFFF"; border.color: "#5CE1FF"; border.width: 2 }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                function setX(mx) { root.setBrightnessPct(5 + Math.round(Math.max(0, Math.min(1, mx / width)) * 95)); }
                                                onPressed: (m) => setX(m.x)
                                                onPositionChanged: (m) => { if (pressed) setX(m.x); }
                                            }
                                        }
                                        Text { text: "󰃠"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 14 }
                                    }
                                    Text {
                                        visible: !root.hasBacklight
                                        width: parent.width; wrapMode: Text.WordWrap
                                        text: "Hardware backlight slider auto-activates on laptops. Use Night Light circle above for eye comfort."
                                        color: root.colSub; font.family: root.monoFont; font.pixelSize: 9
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
                                            Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14; color: "#22FFBE00"; border.color: root.colAmber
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
                                            Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14; color: "#2278FF78"; border.color: root.colGreen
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
                                        Rectangle {
                                            Layout.preferredWidth: 68; Layout.preferredHeight: 20; radius: 10
                                            color: "#22FFBE00"; border.color: "#55FFBE00"
                                            Text { anchors.centerIn: parent; text: "Preview"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 8; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"]) }
                                        }
                                        Text { text: root.jarvisCamOk ? (" " + root.jarvisFps.toFixed(0) + " FPS") : " OFF"; color: root.jarvisCamOk ? root.colGreen : root.colRed; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                    }
                                    Row {
                                        spacing: 8; anchors.horizontalCenter: parent.horizontalCenter
                                        Repeater {
                                            model: [ { label: "Cam 0", src: "0" }, { label: "Cam 1", src: "1" }, { label: "DroidCam", src: "droidcam" } ]
                                            Rectangle {
                                                required property var modelData
                                                readonly property bool isCur: (modelData.src === "droidcam") ? (root.jarvisCamera.indexOf("http") === 0) : (root.jarvisCamera === modelData.src)
                                                width: 114; height: 28; radius: 14
                                                color: isCur ? root.colCyan : (cbMa.containsMouse ? "#3000DCFF" : "#0A1B2E")
                                                border.color: isCur ? root.colCyan : "#4500DCFF"; border.width: 1.2
                                                Text { anchors.centerIn: parent; text: modelData.label; color: isCur ? "#04101B" : root.colText; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                                MouseArea { id: cbMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.switchCamera(modelData.src === "droidcam" ? (droidInput.text.trim() || root.savedDroidcam) : modelData.src) }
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
                                            Layout.preferredWidth: 50; Layout.preferredHeight: 28; radius: 14; color: "#2878FF78"; border.color: root.colGreen
                                            Text { anchors.centerIn: parent; text: "GO"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.switchCamera(droidInput.text) }
                                        }
                                    }
                                }
                            }

                            // ---- WI-FI & INLINE PASSWORD UI ----
                            Rectangle {
                                width: parent.width; height: netCol.implicitHeight + 20; radius: 16
                                color: "#1400DCFF"; border.color: "#3500DCFF"; border.width: 1
                                Column {
                                    id: netCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10; spacing: 7
                                    RowLayout {
                                        width: parent.width
                                        Text { text: (root.netKind === "Wi-Fi" ? "󰖩 " : "󰈀 ") + root.netKind.toUpperCase(); color: root.netKind === "Offline" ? root.colRed : root.colCyan; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            Layout.preferredWidth: 56; Layout.preferredHeight: 22; radius: 11; color: "#1C00DCFF"; border.color: "#4500DCFF"
                                            Text { anchors.centerIn: parent; text: root.wifiScanning ? "..." : "Scan"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd(["nmcli", "device", "wifi", "rescan"]); netRefreshDelay.restart(); } }
                                        }
                                    }
                                    Text { width: parent.width; elide: Text.ElideRight; text: root.netName + (root.netIp.length > 0 ? ("  ·  " + root.netIp) : ""); color: root.colText; font.family: root.monoFont; font.pixelSize: 10 }
                                    Text { visible: root.wifiStatusMsg.length > 0; width: parent.width; elide: Text.ElideRight; text: root.wifiStatusMsg; color: root.wifiStatusMsg.toLowerCase().indexOf("fail") !== -1 ? root.colRed : root.colGreen; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }

                                    Rectangle {
                                        visible: root.wifiPromptSsid.length > 0; width: parent.width; height: 76; radius: 12
                                        color: "#E8071626"; border.color: root.colAmber; border.width: 1.2
                                        Column {
                                            anchors.fill: parent; anchors.margins: 8; spacing: 6
                                            Text { text: "Password for " + root.wifiPromptSsid; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            RowLayout {
                                                width: parent.width; spacing: 5
                                                Rectangle {
                                                    Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 14; color: "#050D17"; border.color: wifiPassInput.activeFocus ? root.colCyan : "#4500DCFF"
                                                    TextInput {
                                                        id: wifiPassInput; anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; verticalAlignment: TextInput.AlignVCenter; clip: true
                                                        echoMode: root.wifiShowPass ? TextInput.Normal : TextInput.Password
                                                        color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 10
                                                        onAccepted: root.connectWifi(root.wifiPromptSsid, wifiPassInput.text)
                                                    }
                                                }
                                                Rectangle {
                                                    Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14; color: "#2200DCFF"; border.color: "#4500DCFF"
                                                    Text { anchors.centerIn: parent; text: root.wifiShowPass ? "󰈉" : "󰈈"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 12 }
                                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.wifiShowPass = !root.wifiShowPass }
                                                }
                                                Rectangle {
                                                    Layout.preferredWidth: 56; Layout.preferredHeight: 28; radius: 14; color: "#3278FF78"; border.color: root.colGreen
                                                    Text { anchors.centerIn: parent; text: "Join"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.connectWifi(root.wifiPromptSsid, wifiPassInput.text) }
                                                }
                                                Rectangle {
                                                    Layout.preferredWidth: 26; Layout.preferredHeight: 28; radius: 13; color: "#32FF3C3C"; border.color: root.colRed
                                                    Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.wifiPromptSsid = "" }
                                                }
                                            }
                                        }
                                    }

                                    Column {
                                        width: parent.width; spacing: 4; visible: root.wifiList.length > 0
                                        Repeater {
                                            model: root.wifiList
                                            Rectangle {
                                                required property var modelData
                                                width: parent.width; height: 28; radius: 14
                                                color: modelData.active ? "#2E00DCFF" : (wfMa.containsMouse ? "#2000DCFF" : "#081626")
                                                border.color: modelData.active ? root.colCyan : "#3000DCFF"
                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                                    Text { text: (modelData.active ? "● " : "○ ") + modelData.ssid; color: modelData.active ? "#FFFFFF" : root.colText; font.family: root.monoFont; font.pixelSize: 10; font.bold: modelData.active; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { visible: modelData.secured && !modelData.saved; text: "󰌾"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 10 }
                                                    Text { text: modelData.signal + "%"; color: root.colSub; font.family: root.monoFont; font.pixelSize: 9 }
                                                }
                                                MouseArea {
                                                    id: wfMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        if (modelData.active) return;
                                                        if (modelData.secured && !modelData.saved) { root.wifiPromptSsid = modelData.ssid; wifiPassInput.text = ""; wifiPassInput.forceActiveFocus(); }
                                                        else root.connectWifi(modelData.ssid, "");
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ---- BLUETOOTH DEVICES CARD ----
                            Rectangle {
                                width: parent.width; height: btCol.implicitHeight + 20; radius: 16
                                color: "#145CE1FF"; border.color: "#355CE1FF"; border.width: 1
                                Column {
                                    id: btCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10; spacing: 7
                                    RowLayout {
                                        width: parent.width
                                        Text { text: root.btPowered ? "󰂯 BLUETOOTH" : "󰂲 BLUETOOTH (OFF)"; color: root.btPowered ? "#5CE1FF" : root.colSub; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            visible: root.btAvailable && root.btPowered
                                            Layout.preferredWidth: 56; Layout.preferredHeight: 22; radius: 11; color: "#1C5CE1FF"; border.color: "#455CE1FF"
                                            Text { anchors.centerIn: parent; text: root.btScanning ? "..." : "Scan"; color: "#5CE1FF"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.btScanning = true; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-bt-helper", "scan"]); btScanDone.restart(); } }
                                        }
                                    }
                                    Timer { id: btScanDone; interval: 4500; repeat: false; onTriggered: root.refreshBluetooth() }
                                    Text {
                                        visible: !root.btAvailable || !root.btPowered || root.btDevices.length === 0
                                        text: !root.btAvailable ? "No Bluetooth adapter detected" : (!root.btPowered ? "Tap Bluetooth circle above to turn on" : "No paired devices yet — click Scan")
                                        width: parent.width; wrapMode: Text.WordWrap; color: root.colSub; font.family: root.monoFont; font.pixelSize: 9
                                    }
                                    Column {
                                        width: parent.width; spacing: 4; visible: root.btAvailable && root.btPowered && root.btDevices.length > 0
                                        Repeater {
                                            model: root.btDevices
                                            Rectangle {
                                                required property var modelData
                                                width: parent.width; height: 28; radius: 14
                                                color: modelData.connected ? "#2E78FF78" : (btdMa.containsMouse ? "#205CE1FF" : "#081626")
                                                border.color: modelData.connected ? root.colGreen : "#305CE1FF"
                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                                    Text { text: (modelData.connected ? "● " : "○ ") + modelData.name; color: modelData.connected ? "#FFFFFF" : root.colText; font.family: root.monoFont; font.pixelSize: 10; font.bold: modelData.connected; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { text: modelData.connected ? "Connected" : "Connect"; color: modelData.connected ? root.colGreen : "#5CE1FF"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                                }
                                                MouseArea { id: btdMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-bt-helper", modelData.connected ? "disconnect" : "connect", modelData.mac]); btRefreshDelay.restart(); } }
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
    // 6) CLIPBOARD HISTORY DRAWER (WlrLayer.Overlay — Super+V or Top Bar 󰅌)
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            visible: root.clipOpen
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.clipOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            Item {
                anchors.fill: parent
                focus: root.clipOpen
                Keys.onEscapePressed: root.clipOpen = false

                Rectangle { anchors.fill: parent; color: "#77020810"; MouseArea { anchors.fill: parent; onClicked: root.clipOpen = false } }

                Rectangle {
                    width: 400
                    height: Math.min(parent.height - 96, Math.max(180, clipCol.implicitHeight + 36))
                    anchors.top: parent.top; anchors.right: parent.right
                    anchors.topMargin: 58; anchors.rightMargin: 16
                    radius: 26; color: "#F2050F1D"; border.color: root.colCyan; border.width: 1.5; clip: true
                    MouseArea { anchors.fill: parent }

                    Flickable {
                        anchors.fill: parent; anchors.margins: 18
                        contentHeight: clipCol.implicitHeight; contentWidth: width
                        boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: clipCol
                            width: parent.width
                            spacing: 10

                            RowLayout {
                                width: parent.width
                                Text { text: "󰅌 CLIPBOARD HISTORY"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 12; font.bold: true; font.letterSpacing: 1.2 }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    visible: root.clipItems.length > 0
                                    Layout.preferredWidth: 74; Layout.preferredHeight: 26; radius: 13
                                    color: "#28FF3C3C"; border.color: "#77FF3C3C"
                                    Text { anchors.centerIn: parent; text: "Clear All"; color: "#FFB4B4"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-clip-helper", "wipe"]);
                                            root.clipItems = [];
                                        }
                                    }
                                }
                                Rectangle {
                                    Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14
                                    color: "#35FF3C3C"; border.color: root.colRed
                                    Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.clipOpen = false }
                                }
                            }

                            Text {
                                visible: root.clipItems.length === 0
                                width: parent.width; wrapMode: Text.WordWrap
                                text: "No copied items yet. Copy any text or screenshot and it will appear here for 1-click reuse."
                                color: root.colSub; font.family: root.monoFont; font.pixelSize: 10
                            }

                            Repeater {
                                model: root.clipItems
                                Rectangle {
                                    required property var modelData
                                    width: parent.width; height: 36; radius: 14
                                    color: clMa.containsMouse ? "#2800DCFF" : "#1200DCFF"
                                    border.color: clMa.containsMouse ? root.colCyan : "#3500DCFF"

                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 8
                                        Text {
                                            text: modelData.is_image ? "󰋩" : "󰆏"
                                            color: modelData.is_image ? "#C084FC" : root.colCyan
                                            font.family: root.monoFont; font.pixelSize: 13
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            text: modelData.preview
                                            color: root.colText; font.family: root.monoFont; font.pixelSize: 10
                                        }
                                        Rectangle {
                                            Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 11
                                            color: delClMa.containsMouse ? "#AAFF3C3C" : "#25FF3C3C"
                                            Text { anchors.centerIn: parent; text: "✕"; color: "#FFB4B4"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            MouseArea {
                                                id: delClMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-clip-helper", "delete", String(modelData.id)]);
                                                    clipDelRefresh.restart();
                                                }
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: clMa; anchors.fill: parent; anchors.rightMargin: 34; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-clip-helper", "copy", String(modelData.id)]);
                                            root.clipOpen = false;
                                        }
                                    }
                                }
                            }
                            Timer { id: clipDelRefresh; interval: 220; repeat: false; onTriggered: root.refreshClipboard() }
                        }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 7) LIVE GESTURE CALLOUT PILL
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
            visible: !root.launcherOpen && !root.settingsOpen && !root.clipOpen && (
                  root.jarvisState === "STOPPED"
                  || (root.jarvisState === "AWAKE" && (root.jarvisMode === "PINCH" || root.jarvisMode === "SCROLL" || root.jarvisMode === "PAUSED" || root.jarvisMsg.length > 0))
            )
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            Rectangle {
                anchors.fill: parent; radius: 17; color: "#E8071525"
                border.color: root.accentColor; border.width: 1.5
                Row {
                    anchors.centerIn: parent; spacing: 10
                    Text { text: root.jarvisState === "STOPPED" ? "EMERGENCY STOP ACTIVE" : root.friendlyHandLabel; color: root.accentColor; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                    Text { visible: root.jarvisMsg.length > 0 && root.jarvisState !== "STOPPED"; text: root.jarvisMsg; color: root.colText; font.family: root.monoFont; font.pixelSize: 11 }
                }
            }
        }
    }
}
JARVIS_QML_EOF

echo "[6/6] Updating Sway config (cliphist watchers, Super+V, Super+M, Print/Super+Shift+S crop)..."
cat <<EOF > "$HOME/.config/sway/config"
# ==================== JARVIS OS v4.1 // EVERYDAY USABILITY SWAY ====================
set \$mod Mod4
set \$term foot
set \$menu $HOME/.local/bin/jarvis-apps
set \$settings $HOME/.local/bin/jarvis-settings
set \$clip $HOME/.local/bin/jarvis-clip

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

for_window [title="JARVIS OS PREVIEW"] floating enable, resize set 460 360
for_window [app_id="org.kde.polkit-kde-authentication-agent-1"] floating enable
for_window [app_id="swappy"] floating enable

# Middle-click any titlebar/border to close instantly
bindsym --border button2 kill

# Core Everyday Keybinds
bindsym \$mod+Return exec \$term
bindsym \$mod+space exec \$menu
bindsym \$mod+s exec \$settings
bindsym \$mod+v exec \$clip
bindsym \$mod+m move scratchpad
bindsym \$mod+q kill
bindsym Mod1+F4 kill
bindsym \$mod+f fullscreen toggle
bindsym \$mod+w layout toggle tabbed split
bindsym \$mod+l exec swaylock
bindsym \$mod+Shift+space floating toggle
bindsym \$mod+Shift+r reload
bindsym \$mod+Shift+e exec swaynag -t warning -m 'Exit JARVIS OS session?' -B 'Yes, exit' 'swaymsg exit'

# Screenshots (Region Crop + Annotate on Print / Super+Shift+S, Fullscreen on Super+Print)
bindsym Print exec $HOME/.local/bin/jarvis-screenshot region
bindsym \$mod+Shift+s exec $HOME/.local/bin/jarvis-screenshot region
bindsym \$mod+Print exec $HOME/.local/bin/jarvis-screenshot full

# Hardware Media & Brightness Keys (laptops)
bindsym XF86AudioRaiseVolume exec wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+
bindsym XF86AudioLowerVolume exec wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-
bindsym XF86AudioMute exec wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle
bindsym XF86MonBrightnessUp exec brightnessctl -c backlight set +5%
bindsym XF86MonBrightnessDown exec brightnessctl -c backlight set 5%-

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
exec dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP=sway SWAYSOCK DISPLAY QT_QPA_PLATFORMTHEME XDG_DATA_DIRS
exec systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP SWAYSOCK DISPLAY QT_QPA_PLATFORMTHEME XDG_DATA_DIRS
exec sh -c "systemctl --user restart xdg-desktop-portal-wlr xdg-desktop-portal-gtk xdg-desktop-portal 2>/dev/null || true"
exec sh -c "pgrep -f polkit-kde-authentication-agent-1 >/dev/null || /usr/lib/polkit-kde-authentication-agent-1 &"
exec sh -c "pgrep -x udiskie >/dev/null || udiskie --automount --notify &"
exec sh -c "pkill -f 'wl-paste.*cliphist' 2>/dev/null || true; wl-paste --type text --watch cliphist store & wl-paste --type image --watch cliphist store &"
exec sh -c "pkill -x swayidle 2>/dev/null || true; swayidle -w timeout 600 'swaylock -f' timeout 900 'swaymsg \"output * power off\"' resume 'swaymsg \"output * power on\"' before-sleep 'swaylock -f' &"

# --- JARVIS OS v4.1 Shell & Gesture Daemon ---
exec_always sh -c "pkill -x waybar 2>/dev/null || true; pkill -x wofi 2>/dev/null || true; pkill -x quickshell 2>/dev/null || true; sleep 0.2; XDG_DATA_DIRS=\"\$HOME/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:\${XDG_DATA_DIRS:-/usr/local/share:/usr/share}\" quickshell -c jarvis > /tmp/jarvis-quickshell.log 2>&1 &"
exec_always sh -c "pkill -x mako 2>/dev/null || true; mako"
exec_always sh -c "pkill -f VBoxClient 2>/dev/null || true; (VBoxClient --clipboard --session-type wayland || VBoxClient --wayland) 2>/dev/null || true"
exec systemctl --user restart jarvisd.service
EOF

# Start cliphist watchers & reload Sway live if inside Sway
if [[ -n "${SWAYSOCK:-}" ]]; then
  pkill -f 'wl-paste.*cliphist' 2>/dev/null || true
  (wl-paste --type text --watch cliphist store >/dev/null 2>&1 &)
  (wl-paste --type image --watch cliphist store >/dev/null 2>&1 &)
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v4.1 PHASE 2 COMPLETE!"
echo "  * Running-Apps Dock: open apps appear in the bottom dock;"
echo "    click [─] (or Super+M) to minimize, click amber [↓] to restore."
echo "  * Quick Settings (Super+S): Audio Output picker, Brightness"
echo "    slider, Night Light (wlsunset), Crop Shot, Wi-Fi & Bluetooth."
echo "  * Clipboard History: press Super+V or click [󰅌] in Top Bar."
echo "  * Region Crop & Annotate: press Super+Shift+S / Print or [󰩭]."
echo "  * GUI App Store: open [Store] in the Radial Hub (Discover + Flathub)."
echo "=============================================================="
