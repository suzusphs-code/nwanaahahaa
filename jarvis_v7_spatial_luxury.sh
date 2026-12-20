#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v7.0 // "SPATIAL LUXURY" (visionOS / HyperOS Redesign)
#
# Complete aesthetic redesign — replaces the screensaver center logo & glossy
# buttons with a clean, modern spatial OS while keeping 100% of Phases 1-5B:
#   1. Renders a 1920x1080 abstract 3D silk-aurora dark-glass wallpaper
#      (zero watermark logo, zero banding) & updates Login/Lock wallpaper
#   2. Ensures all 21 crisp glowing ice-cyan holographic SVG icons are present
#   3. Deploys Quickshell v7.0 "Spatial Luxury" HUD:
#        - Floating separated top-bar glass islands (zero pills-inside-pills)
#        - Left Desktop Widgets: Hero Clock + Live CPU/RAM/VOL Ring Gauges +
#          Privacy Fortress & Encrypted ~/Vault Quick Tile
#        - Right Desktop Smartwatch Honeycomb: Pure matte-glass orbs with
#          visionOS labels below & soft rim glow (zero plastic Vista gloss!)
#        - Fixes the missing Bottom Dock (NaN width bug) & fixes Sound icon
#   4. Polishes Sway chrome, Mako notifications, Foot terminal, ReGreet CSS,
#      and preserves `pkill -x VBoxClient` so clipboard sync survives reloads
# ==============================================================================
set -euo pipefail

JARVIS_HOME="$HOME/.jarvis-os"
JARVIS_DATA="$HOME/.local/share/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"
ICON_DIR="$JARVIS_DATA/holo-icons"

echo ""
echo "=============================================================="
echo "   J.A.R.V.I.S  O S  v7.0  //  SPATIAL LUXURY REDESIGN        "
echo "=============================================================="
echo ""

mkdir -p "$JARVIS_DATA" "$QS_DIR" "$ICON_DIR"

echo "[1/5] Ensuring Inter font & Qt6-SVG support..."
sudo pacman -S --noconfirm --needed inter-font qt6-svg fontconfig >/dev/null
fc-cache -f >/dev/null 2>&1 || true

echo "[2/5] Rendering abstract 3D silk-aurora dark-glass wallpaper (1920x1080)..."
PY_BIN="$JARVIS_HOME/venv/bin/python"
[[ -x "$PY_BIN" ]] || PY_BIN="python3"

"$PY_BIN" - <<'WALL_V7_EOF'
import math, os
import cv2
import numpy as np

W, H = 1920, 1080
yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
u = xx / float(W)
v = yy / float(H)

# Deep obsidian-indigo studio base (#050811)
img = np.zeros((H, W, 3), dtype=np.float32)
img[:, :, 0] = 15.0 + 7.0 * (1.0 - v)
img[:, :, 1] = 8.0  + 4.0 * (1.0 - v)
img[:, :, 2] = 5.0  + 2.5 * (1.0 - v)

def add_pool(cx, cy, sx, sy, bgr, strength):
    g = np.exp(-(((u - cx) / sx) ** 2 + ((v - cy) / sy) ** 2))
    for c in range(3):
        img[:, :, c] += g * bgr[c] * strength

# Moody atmospheric light pools (visionOS / HyperOS depth)
add_pool(0.16, 0.20, 0.40, 0.46, (140.0, 52.0, 74.0), 0.24)   # deep twilight violet
add_pool(0.76, 0.32, 0.45, 0.45, (205.0, 122.0, 22.0), 0.28)  # sapphire ocean glow
add_pool(0.50, 0.72, 0.46, 0.38, (185.0, 150.0, 26.0), 0.16)  # glacial cyan mist
add_pool(0.88, 0.86, 0.34, 0.36, (110.0, 44.0, 68.0), 0.16)   # dark plum depth

def add_silk_ribbon(y_curve, width_up, width_dn, crest_bgr, body_bgr, crest_amp, body_amp, x_fade_center=0.5, x_fade_w=0.65):
    dy = v - y_curve
    dy_neg = np.maximum(-dy, 0.0)
    dy_pos = np.maximum(dy, 0.0)
    up_mask = np.where(dy < 0.0, np.exp(-((dy_neg / width_up) ** 2)), 0.0)
    dn_mask = np.where(dy >= 0.0, np.exp(-((dy_pos / width_dn) ** 1.55)), 0.0)
    crest = np.exp(-((dy / (width_up * 0.46)) ** 2))
    env_x = np.exp(-((np.abs(u - x_fade_center) / x_fade_w) ** 2.4))
    body = (up_mask * 0.42 + dn_mask) * env_x
    highlight = crest * env_x
    for c in range(3):
        img[:, :, c] += body * body_bgr[c] * body_amp + highlight * crest_bgr[c] * crest_amp

# Layered translucent 3D silk aurora ribbons
c1 = 0.56 - 0.16 * np.sin(u * math.pi * 1.15 - 0.3) - 0.06 * np.cos(u * math.pi * 2.1)
add_silk_ribbon(c1, 0.032, 0.21, (225.0, 165.0, 90.0), (150.0, 68.0, 58.0), 0.16, 0.28, 0.45, 0.72)

c2 = 0.45 + 0.15 * np.sin(u * math.pi * 1.25 + 0.55) + 0.04 * np.sin(u * math.pi * 2.6)
add_silk_ribbon(c2, 0.020, 0.16, (255.0, 232.0, 118.0), (218.0, 145.0, 28.0), 0.32, 0.33, 0.58, 0.66)

c3 = 0.63 - 0.22 * u + 0.09 * np.sin(u * math.pi * 1.8 - 0.4)
add_silk_ribbon(c3, 0.015, 0.12, (255.0, 248.0, 215.0), (235.0, 198.0, 58.0), 0.28, 0.22, 0.62, 0.58)

c4 = 0.78 + 0.08 * np.cos(u * math.pi * 1.4 + 0.8)
add_silk_ribbon(c4, 0.019, 0.15, (210.0, 148.0, 128.0), (125.0, 48.0, 82.0), 0.15, 0.24, 0.36, 0.68)

# Gentle vignette so floating islands & typography pop cleanly
rx = (u - 0.5) * 2.0
ry = (v - 0.5) * 2.0
r2 = rx * rx + ry * ry
vig = np.clip(1.0 - (r2 ** 1.35) * 0.28, 0.50, 1.0)[:, :, None]
img *= vig

# Ultra-fine anti-banding film grain
rng = np.random.default_rng(2026)
noise = rng.normal(0.0, 1.25, size=(H, W, 1)).astype(np.float32)
final = np.clip(img + noise, 0, 255).astype(np.uint8)

out_dir = os.path.expanduser("~/.local/share/jarvis")
os.makedirs(out_dir, exist_ok=True)
out_path = os.path.join(out_dir, "wallpaper_v7.png")
cv2.imwrite(out_path, final)
cv2.imwrite(os.path.join(out_dir, "wallpaper.png"), final)
print(f"      Rendered 1920x1080 Spatial Luxury silk wallpaper (mean={final.mean():.1f})")
WALL_V7_EOF

if [[ -d /usr/share/jarvis-os ]]; then
  sudo cp "$JARVIS_DATA/wallpaper_v7.png" /usr/share/jarvis-os/wallpaper.png
  sudo chmod 644 /usr/share/jarvis-os/wallpaper.png
fi

echo "[3/5] Ensuring all 21 glowing ice-cyan holographic SVG icons exist..."
python3 - <<'HOLO_CHECK_EOF'
import math, os

out_dir = os.path.expanduser("~/.local/share/jarvis/holo-icons")
os.makedirs(out_dir, exist_ok=True)

def write_holo_svg(name, strokes, fills=None):
    fills = fills or []
    fill_block = ""
    if fills:
        fill_block = '  <g fill="#38E8FF" fill-opacity="0.10" stroke="none">\n    ' + "\n    ".join(fills) + '\n  </g>\n'
    s_inner = "\n    ".join(strokes)
    svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" width="48" height="48">\n'
        f'{fill_block}'
        '  <g fill="none" stroke="#38E8FF" stroke-opacity="0.14" stroke-width="5.6" stroke-linecap="round" stroke-linejoin="round">\n'
        f'    {s_inner}\n'
        '  </g>\n'
        '  <g fill="none" stroke="#38E8FF" stroke-opacity="0.38" stroke-width="2.9" stroke-linecap="round" stroke-linejoin="round">\n'
        f'    {s_inner}\n'
        '  </g>\n'
        '  <g fill="none" stroke="#EFFCFF" stroke-opacity="0.96" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round">\n'
        f'    {s_inner}\n'
        '  </g>\n'
        '</svg>\n'
    )
    with open(os.path.join(out_dir, f"{name}.svg"), "w", encoding="utf-8") as f:
        f.write(svg)

write_holo_svg("browser", ['<circle cx="24" cy="24" r="14"/>', '<ellipse cx="24" cy="24" rx="6.5" ry="14"/>', '<line x1="10" y1="24" x2="38" y2="24"/>', '<path d="M13 17 Q24 20.5 35 17"/>', '<path d="M13 31 Q24 27.5 35 31"/>'], ['<circle cx="24" cy="24" r="14"/>'])
write_holo_svg("files", ['<path d="M9.5 15 C9.5 13.2 10.8 12 12.5 12 H19.5 L22.5 15.5 H35.5 C37.2 15.5 38.5 16.8 38.5 18.5 V33.5 C38.5 35.2 37.2 36.5 35.5 36.5 H12.5 C10.8 36.5 9.5 35.2 9.5 33.5 Z"/>', '<line x1="14.5" y1="22.5" x2="33.5" y2="22.5"/>'], ['<path d="M9.5 15 C9.5 13.2 10.8 12 12.5 12 H19.5 L22.5 15.5 H35.5 C37.2 15.5 38.5 16.8 38.5 18.5 V33.5 C38.5 35.2 37.2 36.5 35.5 36.5 H12.5 C10.8 36.5 9.5 35.2 9.5 33.5 Z"/>'])
write_holo_svg("store", ['<polygon points="24,10 36,17 36,31 24,38 12,31 12,17"/>', '<polyline points="12,17 24,24 36,17"/>', '<line x1="24" y1="24" x2="24" y2="38"/>'], ['<polygon points="24,10 36,17 36,31 24,38 12,31 12,17"/>'])
write_holo_svg("notes", ['<path d="M14 10 H28 L35 17 V36.5 C35 37.6 34.1 38.5 33 38.5 H14 C12.9 38.5 12 37.6 12 36.5 V12 C12 10.9 12.9 10 14 10 Z"/>', '<polyline points="28,10 28,17 35,17"/>', '<line x1="16.5" y1="22.5" x2="30.5" y2="22.5"/>', '<line x1="16.5" y1="27.5" x2="30.5" y2="27.5"/>', '<line x1="16.5" y1="32.5" x2="24.5" y2="32.5"/>'], ['<path d="M14 10 H28 L35 17 V36.5 C35 37.6 34.1 38.5 33 38.5 H14 C12.9 38.5 12 37.6 12 36.5 V12 C12 10.9 12.9 10 14 10 Z"/>'])
write_holo_svg("photos", ['<rect x="10" y="12" width="28" height="24" rx="4"/>', '<polyline points="11.5,32 19,23 25,29 29.5,24.5 36.5,32"/>', '<circle cx="30" cy="18.5" r="2.2"/>'], ['<rect x="10" y="12" width="28" height="24" rx="4"/>'])
write_holo_svg("media", ['<circle cx="24" cy="24" r="14"/>', '<polygon points="20,17.5 32,24 20,30.5"/>'], ['<polygon points="20,17.5 32,24 20,30.5"/>'])
write_holo_svg("youtube", ['<rect x="9" y="13" width="30" height="22" rx="5.5"/>', '<polygon points="21,18.8 30.5,24 21,29.2"/>'], ['<rect x="9" y="13" width="30" height="22" rx="5.5"/>'])
write_holo_svg("vault", ['<path d="M24 9.5 L36 14 V23.5 C36 31.2 30.8 36.4 24 38.8 C17.2 36.4 12 31.2 12 23.5 V14 Z"/>', '<rect x="19" y="23" width="10" height="7.5" rx="1.6"/>', '<path d="M21 23 V20 A3 3 0 0 1 27 20 V23"/>'], ['<path d="M24 9.5 L36 14 V23.5 C36 31.2 30.8 36.4 24 38.8 C17.2 36.4 12 31.2 12 23.5 V14 Z"/>'])
write_holo_svg("sound", ['<polygon points="10.5,20 16,20 23,14 23,34 16,28 10.5,28"/>', '<path d="M28 19.2 A6.8 6.8 0 0 1 28 28.8"/>', '<path d="M32 15.2 A12 12 0 0 1 32 32.8"/>'], ['<polygon points="10.5,20 16,20 23,14 23,34 16,28 10.5,28"/>'])
write_holo_svg("terminal", ['<rect x="9.5" y="12" width="29" height="24" rx="4"/>', '<polyline points="15.5,19 21.5,24 15.5,29"/>', '<line x1="24" y1="29" x2="32.5" y2="29"/>'], ['<rect x="9.5" y="12" width="29" height="24" rx="4"/>'])
gear_s = ['<circle cx="24" cy="24" r="10"/>', '<circle cx="24" cy="24" r="4"/>']
for deg in range(0, 360, 45):
    rad = math.radians(deg)
    gear_s.append(f'<line x1="{24+10.2*math.cos(rad):.1f}" y1="{24+10.2*math.sin(rad):.1f}" x2="{24+14.5*math.cos(rad):.1f}" y2="{24+14.5*math.sin(rad):.1f}"/>')
write_holo_svg("settings", gear_s, ['<circle cx="24" cy="24" r="10"/>'])
write_holo_svg("crop", ['<polyline points="16,10 16,32 38,32"/>', '<polyline points="10,16 32,16 32,38"/>', '<line x1="32" y1="16" x2="38" y2="10"/>'], ['<rect x="16" y="16" width="16" height="16"/>'])
write_holo_svg("calc", ['<rect x="12" y="9.5" width="24" height="29" rx="4"/>', '<rect x="16" y="13.5" width="16" height="5" rx="1.4"/>', '<circle cx="18" cy="24.5" r="1.3"/>', '<circle cx="24" cy="24.5" r="1.3"/>', '<circle cx="30" cy="24.5" r="1.3"/>', '<circle cx="18" cy="31.5" r="1.3"/>', '<circle cx="24" cy="31.5" r="1.3"/>', '<circle cx="30" cy="31.5" r="1.3"/>'], ['<rect x="12" y="9.5" width="24" height="29" rx="4"/>'])
write_holo_svg("clipboard", ['<path d="M18 12.5 H14 C12.6 12.5 11.5 13.6 11.5 15 V35.5 C11.5 36.9 12.6 38 14 38 H34 C35.4 38 36.5 36.9 36.5 35.5 V15 C36.5 13.6 35.4 12.5 34 12.5 H30"/>', '<rect x="18" y="9.5" width="12" height="5" rx="2"/>', '<line x1="17" y1="22.5" x2="31" y2="22.5"/>', '<line x1="17" y1="28.5" x2="27" y2="28.5"/>'], ['<rect x="11.5" y="12.5" width="25" height="25.5" rx="2.5"/>'])
write_holo_svg("guide", ['<line x1="16.5" y1="25" x2="16.5" y2="16.5"/>', '<line x1="21.5" y1="24" x2="21.5" y2="12.5"/>', '<line x1="26.5" y1="24" x2="26.5" y2="13.5"/>', '<line x1="31.5" y1="26" x2="31.5" y2="17"/>', '<path d="M12.5 27.5 L16.5 24.5 V31 C16.5 35.2 19.8 38 24 38 C28.5 38 31.5 34.8 31.5 30.2 V25"/>'], ['<circle cx="24" cy="29" r="7.5"/>'])
write_holo_svg("code", ['<polyline points="18,16 10,24 18,32"/>', '<polyline points="30,16 38,24 30,32"/>', '<line x1="26.5" y1="13" x2="21.5" y2="35"/>'])
write_holo_svg("chat", ['<path d="M11 14.5 C11 12.6 12.6 11 14.5 11 H33.5 C35.4 11 37 12.6 37 14.5 V27.5 C37 29.4 35.4 31 33.5 31 H21.5 L14 37 V31 H14.5 C12.6 31 11 29.4 11 27.5 Z"/>', '<circle cx="19" cy="21" r="1.4"/>', '<circle cx="24" cy="21" r="1.4"/>', '<circle cx="29" cy="21" r="1.4"/>'], ['<rect x="11" y="11" width="26" height="20" rx="3.5"/>'])
write_holo_svg("game", ['<path d="M14.5 17 H33.5 C36.8 17 39 19.8 38.6 23.5 L37 32 C36.6 34 34.5 35 32.6 33.8 L28 30 H20 L15.4 33.8 C13.5 35 11.4 34 11 32 L9.4 23.5 C9 19.8 11.2 17 14.5 17 Z"/>', '<line x1="15" y1="23.5" x2="19.5" y2="23.5"/>', '<line x1="17.25" y1="21.25" x2="17.25" y2="25.75"/>', '<circle cx="30" cy="22.3" r="1.3"/>', '<circle cx="33" cy="25.3" r="1.3"/>'], ['<path d="M14.5 17 H33.5 C36.8 17 39 19.8 38.6 23.5 L37 32 C36.6 34 34.5 35 32.6 33.8 L28 30 H20 L15.4 33.8 C13.5 35 11.4 34 11 32 L9.4 23.5 C9 19.8 11.2 17 14.5 17 Z"/>'])
write_holo_svg("monitor", ['<rect x="9.5" y="12" width="29" height="24" rx="4"/>', '<polyline points="12.5,24 18,24 21,16.5 25,31.5 28.5,24 35.5,24"/>'], ['<rect x="9.5" y="12" width="29" height="24" rx="4"/>'])
write_holo_svg("doc", ['<path d="M11.5 13.5 H21.5 C23 13.5 24 14.6 24 16 V35 C24 33.8 22.8 33 21.3 33 H11.5 Z"/>', '<path d="M36.5 13.5 H26.5 C25 13.5 24 14.6 24 16 V35 C24 33.8 25.2 33 26.7 33 H36.5 Z"/>'], ['<rect x="11.5" y="13.5" width="25" height="20" rx="2"/>'])
write_holo_svg("default", ['<polygon points="24,10 36,17 36,31 24,38 12,31 12,17"/>', '<polygon points="24,17 30,24 24,31 18,24"/>'], ['<polygon points="24,17 30,24 24,31 18,24"/>'])
print("      Refreshed all 21 crisp holographic SVG icons.")
HOLO_CHECK_EOF

echo "[4/5] Deploying Quickshell v7.0 'Spatial Luxury' Shell -> $QS_DIR/shell.qml..."
if [[ -f "$QS_DIR/shell.qml" ]]; then
  cp "$QS_DIR/shell.qml" "$QS_DIR/shell.qml.bak-v6"
fi
cat <<'JARVIS_QML_V70_EOF' > "$QS_DIR/shell.qml"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// ============================================================================
//  J.A.R.V.I.S  O S  v7.0  //  SPATIAL LUXURY (visionOS / HyperOS Aesthetic)
//  - Abstract 3D Silk-Aurora Dark-Glass Wallpaper (Zero center logo watermark!)
//  - Floating Separated Top-Bar Glass Islands (Hand Status/Spaces · Clock · Utils)
//  - Left Spatial Desktop Widgets: Hero Clock + Live CPU/RAM/VOL Ring Gauges +
//    Privacy Fortress & Encrypted ~/Vault Quick Tile
//  - Right Spatial Desktop Smartwatch Honeycomb: Flat Matte-Glass Orbs with
//    VisionOS-style labels underneath & soft luminous hover rim (no Vista gloss!)
//  - Guaranteed-Visible Floating Bottom Spatial Dock (Running Apps + Minimize)
//  - Full Phase 1-5B Features Intact (AppArmor, USBGuard, Vault, Spy Watchdog,
//    Go Dark, Dynamic Searchable Radial Hub, Control Center, Clipboard, Guide)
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
    property bool cmdGesturesOn: true
    property bool isCalibrated: false
    property string savedDroidcam: "http://192.168.1.5:4747/mjpegfeed?640x480"

    // ---- Visual & Desktop Preferences ----
    property bool showDesktopApps: true
    property bool useHoloIcons: true
    property bool chimesEnabled: true
    property bool privacyDark: false
    readonly property string holoIconDir: Quickshell.env("HOME") + "/.local/share/jarvis/holo-icons"
    readonly property string wallpaperPath: Quickshell.env("HOME") + "/.local/share/jarvis/wallpaper_v7.png"
    readonly property string runtimeDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/jarvis"

    // ---- Security & Spy Watchdog State ----
    property bool spyAlert: false
    property string spyAlertText: ""
    property int spyKillPid: 0
    property string spyKillName: ""
    property var spyForeignCams: []
    property var spyMicApps: []
    property var spyRecentLog: []
    property bool secFirewall: false
    property bool secDotDns: false
    property bool secMacRand: false
    property bool secZeroKeylog: false
    property bool secAppArmor: false
    property bool secUsbGuard: false
    property bool secMicMuted: false

    readonly property int activeShieldCount:
        (secFirewall ? 1 : 0) + (secZeroKeylog ? 1 : 0) + (secAppArmor ? 1 : 0) +
        (secUsbGuard ? 1 : 0) + (secDotDns ? 1 : 0) + (secMacRand ? 1 : 0)

    // ---- USBGuard Live State ----
    property bool usbStrictLock: false
    property int usbBlockedCount: 0
    property var usbDevices: []

    // ---- Encrypted ~/Vault State ----
    property bool vaultOpen: false
    property string lastVaultToken: ""
    property bool vaultAvailable: false
    property bool vaultInitialized: false
    property bool vaultMounted: false
    property bool vaultShowPass: false
    property string vaultStatusMsg: ""
    property string pendingVaultPw: ""

    // ---- Desktop Smartwatch Honeycomb State ----
    property var desktopApps: []
    property string desktopHoverTitle: ""
    property string desktopHoverDesc: ""

    // ---- Overlays & Modal State ----
    property bool launcherOpen: false
    property bool settingsOpen: false
    property bool clipOpen: false
    property bool guideOpen: false
    property string lastAppsToken: ""
    property string lastSettingsToken: ""
    property string lastClipToken: ""
    property string lastGuideToken: ""
    property string hoveredTitle: "APPLICATIONS"
    property string hoveredDesc: "Click to launch  ·  Right-click to pin or unpin on desktop"

    // ---- Calibration & Practice Arena State ----
    property string calibMsg: "Hold your open hand comfortably in front of the camera, then click Auto-Calibrate."
    property bool t1Popped: false
    property bool t2Popped: false
    property bool t3Popped: false

    // ---- Safe Power Confirmation Modal ----
    property string confirmTitle: ""
    property string confirmBody: ""
    property var confirmCmd: []
    property color confirmCol: colRed

    // ---- Radial App Hub Search & Paging ----
    property string appSearch: ""
    property int outerPage: 0

    // ---- System, CPU/RAM/Vol Rings, Windows, Battery, Audio, Display & Clipboard ----
    property int cpuPct: 0
    property int ramPct: 0
    property int volPct: 50
    property bool volMuted: false
    property var audioSinks: []
    property var detectedCameras: [{ src: "0", label: "Webcam 0", full_name: "/dev/video0" }]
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
    property string clockDateShort: "--- -- ---"
    property string clockDateLong: "Loading..."
    property var workspaces: [
        { num: 1, focused: true, exists: true },
        { num: 2, focused: false, exists: false },
        { num: 3, focused: false, exists: false },
        { num: 4, focused: false, exists: false },
        { num: 5, focused: false, exists: false }
    ]

    // ---- Wi-Fi & Bluetooth State ----
    property bool wifiEnabled: true
    property string netKind: "Checking..."
    property string netName: ""
    property string netIp: ""
    property var wifiList: []
    property bool wifiScanning: false
    property string wifiPromptSsid: ""
    property bool wifiShowPass: false
    property string wifiStatusMsg: ""
    property bool btAvailable: false
    property bool btPowered: false
    property bool btScanning: false
    property var btDevices: []

    // ========================================================================
    //  SPATIAL LUXURY DESIGN TOKENS (Matte Obsidian Glass · Zero Plastic Gloss)
    // ========================================================================
    readonly property color colVoid: "#050811"
    readonly property color colSurface: "#D40B111C"       // Matte dark glass island
    readonly property color colSurfaceHover: "#E6131D2E"  // Elevated glass hover
    readonly property color colOrb: "#CC0D1523"           // Matte smartwatch orb
    readonly property color colOrbHover: "#EC142338"      // Hovered orb
    readonly property color colCardInner: "#0DFFFFFF"     // Subtle nested section
    readonly property color colRim: "#1EFFFFFF"           // Hairline spatial glass rim
    readonly property color colRimSoft: "#14FFFFFF"
    readonly property color colCyan: "#38E8FF"            // Signature glacial cyan
    readonly property color colAzure: "#0EA5E9"
    readonly property color colGold: "#F5B942"
    readonly property color colGreen: "#34D399"
    readonly property color colRed: "#F43F5E"
    readonly property color colPurple: "#A78BFA"
    readonly property color colText: "#F4F8FF"
    readonly property color colMuted: "#8CA3B8"
    readonly property color colDim: "#52697D"

    readonly property string uiFont: "Inter"
    readonly property string displayFont: "Orbitron"
    readonly property string monoFont: "JetBrainsMono Nerd Font"

    readonly property color statusDotColor: {
        if (privacyDark || jarvisState === "DARK") return colRed;
        if (jarvisState === "STOPPED") return colRed;
        if (!jarvisCamOk) return "#647B90";
        if (jarvisState !== "AWAKE") return colGold;
        if (jarvisMode === "PINCH") return colGreen;
        if (jarvisMode === "RPINCH") return colPurple;
        if (jarvisMode === "SCROLL") return colGold;
        if (jarvisMode === "PAUSED") return colRed;
        return colCyan;
    }

    readonly property string friendlyHandLabel: {
        if (privacyDark || jarvisState === "DARK") return "Go Dark";
        if (!jarvisCamOk) return "Standby";
        if (jarvisState === "STOPPED") return "E-Stop";
        if (jarvisState !== "AWAKE") return "Sleeping";
        if (jarvisMode === "PINCH") return "Clicking";
        if (jarvisMode === "RPINCH") return "Right-Click";
        if (jarvisMode === "SCROLL") return "Scrolling";
        if (jarvisMode === "PAUSED") return "Paused";
        return "Tracking";
    }

    // ---- Pinned Inner Ring for Radial Hub ----
    readonly property var pinnedInnerApps: [
        { id: "firefox",         name: "Browser", icon: "󰈹", iconName: "firefox",                   desc: "Surf the web with Firefox",         col: "#38E8FF", cmd: ["firefox"] },
        { id: "dolphin",         name: "Files",   icon: "󰉋", iconName: "system-file-manager",       desc: "Browse folders & downloads",        col: "#38E8FF", cmd: ["dolphin"] },
        { id: "plasma-discover", name: "Store",   icon: "󰏖", iconName: "plasmadiscover",            desc: "Install apps easily (App Store)",   col: "#34D399", cmd: ["plasma-discover"] },
        { id: "kate",            name: "Notes",   icon: "󰎚", iconName: "kate",                      desc: "Write & edit text files",           col: "#38E8FF", cmd: ["kate"] },
        { id: "gwenview",        name: "Photos",  icon: "󰋩", iconName: "gwenview",                  desc: "View pictures & screenshots",       col: "#A78BFA", cmd: ["gwenview"] },
        { id: "pavucontrol",     name: "Sound",   icon: "󰕾", iconName: "audio-volume-high",         desc: "Audio & microphone mixer",          col: "#F5B942", cmd: ["pavucontrol"] }
    ]

    readonly property var junkKeywords: [
        "lstopo", "qdbus", "designer", "assistant", "linguist", "foot-server",
        "avahi", "bssh", "bvnc", "qv4l2", "qvidcap", "qt6ct", "qt5ct", "cmake",
        "uuctl", "icon browser", "hardware locality", "kuserfeedback",
        "drkonqi", "kwallet", "polkit", "xdg", "welcome", "eos-", "reflector",
        "calamares", "gparted", "xterm", "uxterm", "discover notifier", "appstream"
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

    function isPinnedOnDesktop(appId) {
        const k = String(appId || "").toLowerCase();
        if (!k) return false;
        for (let i = 0; i < root.desktopApps.length; i++) {
            if (String(root.desktopApps[i].id || "").toLowerCase() === k) return true;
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

    // ---- Smart Holographic Icon Resolver (FIXED: sound checked BEFORE media!) ----
    function holoIconFor(appId, appName, iconName) {
        if (!root.useHoloIcons) return root.safeIconPath(iconName);
        const hay = (String(appId || "") + " " + String(appName || "") + " " + String(iconName || "")).toLowerCase();
        const rules = [
            ["youtube",   ["youtube", "freetube"]],
            ["sound",     ["pavucontrol", "sound", "audio", "volume", "mixer", "pulse", "pipewire"]],
            ["browser",   ["firefox", "browser", "chrome", "chromium", "brave", "zen", "vivaldi", "edge", "librewolf", "web"]],
            ["files",     ["dolphin", "file", "thunar", "nautilus", "pcmanfm", "nemo", "folder"]],
            ["store",     ["discover", "store", "pamac", "bauh", "flatpak", "software"]],
            ["vault",     ["vault", "keepass", "bitwarden", "1password", "encrypt"]],
            ["notes",     ["kate", "note", "kwrite", "gedit", "obsidian", "mousepad", "text-editor"]],
            ["photos",    ["gwenview", "photo", "image", "loupe", "gimp", "inkscape", "krita", "gallery"]],
            ["media",     ["vlc", "mpv", "spotify", "music", "rhythmbox", "video", "celluloid", "media"]],
            ["terminal",  ["foot", "terminal", "konsole", "kitty", "alacritty", "wezterm", "bash", "shell"]],
            ["settings",  ["setting", "control", "config", "preferences", "systemsettings"]],
            ["crop",      ["crop", "capture", "screenshot", "swappy", "grim", "spectacle", "flameshot"]],
            ["calc",      ["kcalc", "calc", "math"]],
            ["clipboard", ["clip", "paste"]],
            ["guide",     ["guide", "gesture", "help"]],
            ["code",      ["code", "codium", "nvim", "vim", "emacs", "studio", "jetbrains", "pycharm", "idea", "zed"]],
            ["chat",      ["discord", "vesktop", "telegram", "slack", "signal", "whatsapp", "element", "chat", "mail", "thunderbird"]],
            ["game",      ["steam", "lutris", "heroic", "roblox", "game", "retroarch", "minecraft", "prism"]],
            ["monitor",   ["btop", "htop", "monitor", "nvtop", "mission"]],
            ["doc",       ["okular", "libreoffice", "writer", "pdf", "evince", "document", "reader"]]
        ];
        for (let i = 0; i < rules.length; i++) {
            const keys = rules[i][1];
            for (let j = 0; j < keys.length; j++) {
                if (hay.indexOf(keys[j]) !== -1) {
                    return "file://" + root.holoIconDir + "/" + rules[i][0] + ".svg";
                }
            }
        }
        return "file://" + root.holoIconDir + "/default.svg";
    }

    // ---- Auto-Discovered Desktop Entries ----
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
            out.push({
                id: idLow,
                name: nm.length > 10 ? nm.slice(0, 9) + "…" : nm,
                fullName: nm,
                desc: String(e.comment || e.genericName || ("Launch " + nm)),
                iconName: String(e.icon || ""),
                icon: nm.charAt(0).toUpperCase(),
                col: "#38E8FF",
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
            { id: "crop",     name: "Capture",   fullName: "Region Capture",  icon: "󰩭", iconName: "", desc: "Select screen region & annotate",   col: "#34D399", entry: null, cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-screenshot", "region"] },
            { id: "clip",     name: "Clipboard", fullName: "Clipboard",       icon: "󰅌", iconName: "", desc: "Open recent copied items",          col: "#38E8FF", entry: null, cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-clip"] },
            { id: "vault",    name: "Vault",     fullName: "Encrypted Vault", icon: "󰌾", iconName: "", desc: "AES-256 encrypted ~/Vault folder",  col: "#34D399", entry: null, cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-vault"] },
            { id: "guide",    name: "Gestures",  fullName: "Gesture Guide",   icon: "󰋖", iconName: "", desc: "Visual hand guide & calibration",   col: "#F5B942", entry: null, cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-guide"] },
            { id: "youtube",  name: "YouTube",   fullName: "YouTube",         icon: "󰗃", iconName: "", desc: "Watch videos in browser",           col: "#F43F5E", entry: null, cmd: ["firefox", "https://www.youtube.com"] },
            { id: "settings", name: "Control",   fullName: "Control Center",  icon: "󰒓", iconName: "", desc: "Open Control Center & Privacy Hub", col: "#38E8FF", entry: null, cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-settings"] }
        ];
        return root.discoveredApps.concat(extras);
    }

    readonly property int outerPageCount: Math.max(1, Math.ceil(root.allOuterItems.length / 10))
    readonly property var activeOuterApps: {
        const p = Math.max(0, Math.min(root.outerPage, root.outerPageCount - 1));
        return root.allOuterItems.slice(p * 10, p * 10 + 10);
    }

    // ---- Detached Process Runner ----
    Process { id: launcherProc }
    function runCmd(argv) {
        launcherProc.command = argv;
        launcherProc.startDetached();
    }

    function closeAllOverlays() {
        root.launcherOpen = false;
        root.settingsOpen = false;
        root.clipOpen = false;
        root.guideOpen = false;
        root.vaultOpen = false;
        root.confirmTitle = "";
    }

    function openVaultModal() {
        const was = root.vaultOpen;
        closeAllOverlays();
        root.vaultStatusMsg = "";
        root.vaultOpen = !was;
        if (root.vaultOpen) {
            refreshVault();
            root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "click"]);
        }
    }

    function openAppsHub() {
        const was = root.launcherOpen;
        closeAllOverlays();
        root.launcherOpen = !was;
        if (root.launcherOpen) {
            root.appSearch = "";
            root.outerPage = 0;
            root.hoveredTitle = "APPLICATIONS";
            root.hoveredDesc = "Click to launch  ·  Right-click to pin or unpin on desktop";
        }
    }

    function openQuickSettings() {
        const was = root.settingsOpen;
        closeAllOverlays();
        root.wifiPromptSsid = "";
        root.wifiStatusMsg = "";
        root.settingsOpen = !was;
        if (root.settingsOpen) {
            refreshNetwork();
            refreshBluetooth();
            refreshAudioSinks();
            refreshDisplay();
            refreshCameras();
            refreshSoundState();
            refreshSpyWatchdog();
            refreshUsbGuard();
            refreshVault();
            droidcamFile.reload();
            root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "click"]);
        }
    }

    function openClipboardDrawer() {
        const was = root.clipOpen;
        closeAllOverlays();
        root.clipOpen = !was;
        if (root.clipOpen) refreshClipboard();
    }

    function openGestureGuide() {
        const was = root.guideOpen;
        closeAllOverlays();
        root.guideOpen = !was;
        if (root.guideOpen) {
            root.t1Popped = false; root.t2Popped = false; root.t3Popped = false;
            root.calibMsg = root.isCalibrated
                ? "Hand scale calibrated. Hold your hand naturally and click Auto-Calibrate anytime to re-tune."
                : "Hold your open hand comfortably in front of the camera, then click Auto-Calibrate.";
        }
    }

    function triggerRegionCrop() {
        closeAllOverlays();
        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-screenshot", "region"]);
    }

    function launchItem(app) {
        root.launcherOpen = false;
        root.appSearch = "";
        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "launch"]);
        root.hoveredTitle = "APPLICATIONS";
        root.hoveredDesc = "Click to launch  ·  Right-click to pin or unpin on desktop";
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

    function togglePinDesktop(app) {
        let cmdArr = app.cmd;
        if (!cmdArr && app.entry && app.entry.execString) {
            const cleaned = String(app.entry.execString).replace(/%[a-zA-Z]/g, "").trim();
            cmdArr = app.entry.runInTerminal ? ["foot", "-e", "sh", "-c", cleaned] : ["sh", "-c", cleaned];
        }
        if (!cmdArr) return;
        const payload = JSON.stringify({
            id: String(app.id || app.name).toLowerCase(),
            name: String(app.name || "App").slice(0, 10),
            icon: String(app.icon || "◉"),
            iconName: String(app.iconName || ""),
            desc: String(app.desc || ""),
            col: String(app.col || "#38E8FF"),
            cmd: cmdArr
        });
        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-desktop-apps", "toggle", payload]);
        deskRefreshDelay.restart();
    }

    function askConfirm(title, body, col, cmd) {
        root.confirmTitle = title;
        root.confirmBody = body;
        root.confirmCol = col;
        root.confirmCmd = cmd;
    }

    // ---- Throttled Sliders ----
    property int pendingVol: -1
    property int pendingBri: -1
    property real pendingSens: -1.0

    Timer {
        id: volApplyTimer; interval: 60; repeat: false
        onTriggered: {
            if (root.pendingVol >= 0) {
                const v = Math.max(0, Math.min(100, root.pendingVol));
                root.volPct = v; root.volMuted = (v === 0);
                root.runCmd(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", v + "%"]);
                root.pendingVol = -1;
            }
        }
    }
    function setVolumePct(pct) { root.volPct = Math.max(0, Math.min(100, Math.round(pct))); root.pendingVol = root.volPct; volApplyTimer.restart(); }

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
    function setBrightnessPct(pct) { root.brightnessPct = Math.max(5, Math.min(100, Math.round(pct))); root.pendingBri = root.brightnessPct; briApplyTimer.restart(); }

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
        root.jarvisSens = clamped; root.pendingSens = clamped; sensApplyTimer.restart();
    }

    function switchCamera(src) {
        const clean = String(src).trim();
        if (!clean) return;
        root.jarvisCamera = clean;
        if (clean.indexOf("http") === 0 || clean.indexOf(".") !== -1) root.savedDroidcam = clean;
        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "camera", clean]);
    }

    // ---- Calibration Runner ----
    Process {
        id: calibProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvisctl", "calibrate"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    root.calibMsg = d.ok ? ("Calibrated! Optimal palm scale saved (" + Number(d.owner_palm).toFixed(3) + "). Practice popping the 3 orbs below.") : (d.message || "Hold your hand in camera view first");
                    if (d.ok) root.isCalibrated = true;
                } catch (err) {
                    root.calibMsg = "Hold your hand in camera view (Tracking active) and try again.";
                }
            }
        }
    }

    // ---- FileView Pollers ----
    FileView {
        id: jarvisStatusFile
        path: root.runtimeDir + "/status.json"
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
                if (d.cmd_gestures !== undefined) root.cmdGesturesOn = Boolean(d.cmd_gestures);
                if (d.calibrated !== undefined) root.isCalibrated = Boolean(d.calibrated);
                if (d.privacy !== undefined) root.privacyDark = Boolean(d.privacy);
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
        onLoaded: { const url = droidcamFile.text().trim(); if (url.indexOf("http") === 0) root.savedDroidcam = url; }
    }
    FileView {
        id: appsToggleFile; path: root.runtimeDir + "/apps_toggle"
        onLoaded: { const tok = appsToggleFile.text().trim(); if (!tok) return; if (root.lastAppsToken === "") root.lastAppsToken = tok; else if (tok !== root.lastAppsToken) { root.lastAppsToken = tok; root.openAppsHub(); } }
    }
    FileView {
        id: settingsToggleFile; path: root.runtimeDir + "/settings_toggle"
        onLoaded: { const tok = settingsToggleFile.text().trim(); if (!tok) return; if (root.lastSettingsToken === "") root.lastSettingsToken = tok; else if (tok !== root.lastSettingsToken) { root.lastSettingsToken = tok; root.openQuickSettings(); } }
    }
    FileView {
        id: clipToggleFile; path: root.runtimeDir + "/clip_toggle"
        onLoaded: { const tok = clipToggleFile.text().trim(); if (!tok) return; if (root.lastClipToken === "") root.lastClipToken = tok; else if (tok !== root.lastClipToken) { root.lastClipToken = tok; root.openClipboardDrawer(); } }
    }
    FileView {
        id: guideToggleFile; path: root.runtimeDir + "/guide_toggle"
        onLoaded: { const tok = guideToggleFile.text().trim(); if (!tok) return; if (root.lastGuideToken === "") root.lastGuideToken = tok; else if (tok !== root.lastGuideToken) { root.lastGuideToken = tok; root.openGestureGuide(); } }
    }
    FileView {
        id: vaultToggleFile; path: root.runtimeDir + "/vault_toggle"
        onLoaded: { const tok = vaultToggleFile.text().trim(); if (!tok) return; if (root.lastVaultToken === "") root.lastVaultToken = tok; else if (tok !== root.lastVaultToken) { root.lastVaultToken = tok; root.openVaultModal(); } }
    }

    Timer {
        interval: 150; running: true; repeat: true
        onTriggered: {
            jarvisStatusFile.reload();
            appsToggleFile.reload();
            settingsToggleFile.reload();
            clipToggleFile.reload();
            guideToggleFile.reload();
            vaultToggleFile.reload();
        }
    }

    // ---- Background Helpers & Pollers ----
    Process { id: deskAppsProc; command: [Quickshell.env("HOME") + "/.local/bin/jarvis-desktop-apps", "list"]; stdout: StdioCollector { onStreamFinished: { try { const d = JSON.parse(this.text.trim()); if (Array.isArray(d.apps)) root.desktopApps = d.apps; } catch (err) {} } } }
    function refreshDesktopApps() { if (!deskAppsProc.running) deskAppsProc.running = true; }
    Timer { id: deskRefreshDelay; interval: 220; repeat: false; onTriggered: root.refreshDesktopApps() }

    Process { id: camListProc; command: [Quickshell.env("HOME") + "/.local/bin/jarvis-cameras-helper"]; stdout: StdioCollector { onStreamFinished: { try { const d = JSON.parse(this.text.trim()); if (Array.isArray(d.cameras) && d.cameras.length > 0) root.detectedCameras = d.cameras; } catch (err) {} } } }
    function refreshCameras() { if (!camListProc.running) camListProc.running = true; }

    Process { id: soundStateProc; command: [Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "status"]; stdout: StdioCollector { onStreamFinished: { try { const d = JSON.parse(this.text.trim()); if (d.enabled !== undefined) root.chimesEnabled = Boolean(d.enabled); } catch (err) {} } } }
    function refreshSoundState() { if (!soundStateProc.running) soundStateProc.running = true; }

    Process {
        id: spyProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-spy-watchdog", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    root.spyAlert = Boolean(d.alert);
                    root.spyAlertText = String(d.alert_text || "");
                    root.spyKillPid = parseInt(d.kill_pid, 10) || 0;
                    root.spyKillName = String(d.kill_name || "");
                    root.spyForeignCams = Array.isArray(d.foreign_cams) ? d.foreign_cams : [];
                    root.spyMicApps = Array.isArray(d.mic_apps) ? d.mic_apps : [];
                    root.spyRecentLog = Array.isArray(d.recent_log) ? d.recent_log : [];
                    if (d.posture) {
                        root.secFirewall = Boolean(d.posture.firewall);
                        root.secDotDns = Boolean(d.posture.dot_dns);
                        root.secMacRand = Boolean(d.posture.mac_rand);
                        root.secZeroKeylog = Boolean(d.posture.zero_keylog);
                        root.secAppArmor = Boolean(d.posture.apparmor);
                        root.secUsbGuard = Boolean(d.posture.usbguard);
                        root.secMicMuted = Boolean(d.posture.mic_muted);
                    }
                } catch (err) {}
            }
        }
    }
    function refreshSpyWatchdog() { if (!spyProc.running) spyProc.running = true; }

    Process {
        id: usbGuardProc; command: [Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    root.secUsbGuard = Boolean(d.active);
                    root.usbStrictLock = Boolean(d.strict_lock);
                    root.usbBlockedCount = parseInt(d.blocked_count, 10) || 0;
                    root.usbDevices = Array.isArray(d.devices) ? d.devices : [];
                } catch (err) {}
            }
        }
    }
    function refreshUsbGuard() { if (!usbGuardProc.running) usbGuardProc.running = true; }

    Process {
        id: vaultStatusProc; command: [Quickshell.env("HOME") + "/.local/bin/jarvis-vault-helper", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    root.vaultAvailable = Boolean(d.available);
                    root.vaultInitialized = Boolean(d.initialized);
                    root.vaultMounted = Boolean(d.mounted);
                } catch (err) {}
            }
        }
    }
    function refreshVault() { if (!vaultStatusProc.running) vaultStatusProc.running = true; }

    Process {
        id: vaultActionProc; stdinEnabled: true
        onStarted: { if (root.pendingVaultPw.length > 0) { vaultActionProc.write(root.pendingVaultPw + "\n"); root.pendingVaultPw = ""; } }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    root.vaultStatusMsg = String(d.message || "");
                    root.refreshVault();
                    if (d.ok && root.vaultStatusMsg.toLowerCase().indexOf("unlocked") !== -1) {
                        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "wake"]);
                        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-vault-helper", "open"]);
                        root.vaultOpen = false;
                    }
                } catch (err) { root.vaultStatusMsg = "Vault action failed"; }
            }
        }
    }
    function runVaultWithPass(op, pw) {
        if (vaultActionProc.running) return;
        root.vaultStatusMsg = (op === "init") ? "Encrypting new ~/Vault..." : "Unlocking ~/Vault...";
        root.pendingVaultPw = pw;
        vaultActionProc.command = [Quickshell.env("HOME") + "/.local/bin/jarvis-vault-helper", op];
        vaultActionProc.running = true;
    }
    function lockVaultNow() {
        if (vaultActionProc.running) return;
        root.pendingVaultPw = "";
        root.vaultStatusMsg = "Locking ~/Vault...";
        vaultActionProc.command = [Quickshell.env("HOME") + "/.local/bin/jarvis-vault-helper", "lock"];
        vaultActionProc.running = true;
    }

    Timer {
        interval: 2200; running: true; repeat: true; triggeredOnStart: true
        onTriggered: { root.refreshSpyWatchdog(); root.refreshUsbGuard(); root.refreshVault(); }
    }

    Timer {
        interval: 1000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: {
            const now = new Date();
            const pad = (n) => (n < 10 ? "0" + n : "" + n);
            const daysS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
            const daysL = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
            const monsS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
            const monsL = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
            root.clockTime = pad(now.getHours()) + ":" + pad(now.getMinutes());
            root.clockDateShort = daysS[now.getDay()] + ", " + pad(now.getDate()) + " " + monsS[now.getMonth()];
            root.clockDateLong = daysL[now.getDay()] + ", " + now.getDate() + " " + monsL[now.getMonth()];
        }
    }

    // ---- System Poller (Live CPU, RAM, Vol, Battery, Workspaces & Running Windows) ----
    Process {
        id: sysProc
        command: [
            "sh", "-c",
            "cpu=$(awk '/^cpu /{u=$2+$4; t=$2+$4+$5; printf \"%d\", (t>0 ? u*100/t : 0)}' /proc/stat 2>/dev/null || echo 0); " +
            "ram=$(free 2>/dev/null | awk '/Mem:/{printf \"%d\", $3*100/$2}' || echo 0); " +
            "vol=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || echo 'Volume: 0.50'); " +
            "ws=$(swaymsg -t get_workspaces 2>/dev/null | jq -c '[.[] | {num:.num, focused:.focused}]' 2>/dev/null || echo '[]'); " +
            "tree=$(swaymsg -t get_tree 2>/dev/null || echo '{}'); " +
            "win=$(printf '%s' \"$tree\" | jq -r '.. | select(.focused? == true) | (.app_id // .window_properties.class // .name // \"\")' 2>/dev/null | head -n1 | tr '|' ' '); " +
            "vis=$(printf '%s' \"$tree\" | jq -r '[.. | select(.type? == \"workspace\" and .focused? == true) | (.. | select((.type? == \"con\" or .type? == \"floating_con\") and .pid? != null))] | length' 2>/dev/null || echo 0); " +
            "rids=$(printf '%s' \"$tree\" | jq -c '[.. | select(.pid? != null) | (.app_id // .window_properties.class // \"\") | ascii_downcase | select(length > 0)] | unique' 2>/dev/null || echo '[]'); " +
            "wins=$(\"$HOME/.local/bin/jarvis-windows\" list 2>/dev/null || echo '[]'); " +
            "bat_cap=''; bat_st=''; for b in /sys/class/power_supply/BAT*; do if [ -r \"$b/capacity\" ]; then bat_cap=$(cat \"$b/capacity\"); bat_st=$(cat \"$b/status\" 2>/dev/null); break; fi; done; " +
            "printf '%s|%s|%s|%s|%s|%s|%s|%s|%s|%s' \"$cpu\" \"$ram\" \"$vol\" \"$ws\" \"$win\" \"$vis\" \"$rids\" \"$bat_cap\" \"$bat_st\" \"$wins\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = this.text.trim().split("|");
                if (parts.length >= 10) {
                    const c = parseInt(parts[0], 10);
                    const rm = parseInt(parts[1], 10);
                    if (!isNaN(c)) root.cpuPct = Math.max(0, Math.min(100, c));
                    if (!isNaN(rm)) root.ramPct = Math.max(0, Math.min(100, rm));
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
                        for (let n = 1; n <= 5; n++) out.push({ num: n, focused: Boolean(map[n]), exists: (n in map) });
                        root.workspaces = out;
                    } catch (err) {}
                    root.activeWin = parts[4] ? parts[4].slice(0, 18) : "";
                    root.hasVisibleWindows = (parseInt(parts[5], 10) || 0) > 0;
                    try { const r = JSON.parse(parts[6]); if (Array.isArray(r)) root.runningIds = r; } catch (err) {}
                    if (parts[7] && parts[7].length > 0) {
                        root.hasBattery = true;
                        root.batPct = Math.max(0, Math.min(100, parseInt(parts[7], 10) || 0));
                        root.batStatus = parts[8] || "";
                    } else root.hasBattery = false;
                    try { const wlist = JSON.parse(parts.slice(9).join("|")); if (Array.isArray(wlist)) root.openWindows = wlist; } catch (err) {}
                }
            }
        }
    }
    Timer { interval: 750; running: true; repeat: true; triggeredOnStart: true; onTriggered: { if (!sysProc.running) sysProc.running = true; } }

    Process { id: audioProc; command: [Quickshell.env("HOME") + "/.local/bin/jarvis-audio-helper", "list"]; stdout: StdioCollector { onStreamFinished: { try { const d = JSON.parse(this.text.trim()); if (Array.isArray(d.sinks)) root.audioSinks = d.sinks; } catch (err) {} } } }
    function refreshAudioSinks() { if (!audioProc.running) audioProc.running = true; }

    Process {
        id: dispProc; command: [Quickshell.env("HOME") + "/.local/bin/jarvis-display-helper", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    root.hasBacklight = Boolean(d.has_backlight);
                    if (!briApplyTimer.running && d.brightness !== undefined) root.brightnessPct = Math.max(5, Math.min(100, parseInt(d.brightness, 10) || 100));
                    root.nightLightOn = Boolean(d.night_light);
                } catch (err) {}
            }
        }
    }
    function refreshDisplay() { if (!dispProc.running) dispProc.running = true; }

    Process { id: clipProc; command: [Quickshell.env("HOME") + "/.local/bin/jarvis-clip-helper", "list"]; stdout: StdioCollector { onStreamFinished: { try { const d = JSON.parse(this.text.trim()); if (Array.isArray(d.items)) root.clipItems = d.items; } catch (err) {} } } }
    function refreshClipboard() { if (!clipProc.running) clipProc.running = true; }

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
                    if (!act) { root.netKind = "Offline"; root.netName = "Not connected"; }
                    else {
                        const a = act.split(":");
                        root.netKind = ((a[0] || "").indexOf("wireless") !== -1 || (a[0] || "").indexOf("wifi") !== -1) ? "Wi-Fi" : "Wired";
                        root.netName = a[1] || "Connected";
                    }
                    const list = [];
                    const rawNets = (parts.length >= 4) ? parts[3].trim() : "";
                    if (rawNets.length > 0) {
                        const rows = rawNets.split(";");
                        for (let i = 0; i < rows.length; i++) {
                            const f = rows[i].split("~");
                            if (f.length >= 5 && f[1].length > 0) {
                                const sec = f[3].trim();
                                list.push({ active: (f[0] === "*"), ssid: f[1], signal: parseInt(f[2], 10) || 0, secured: (sec.length > 0 && sec !== "--"), saved: (f[4] === "1") });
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

    Process {
        id: btProc; command: [Quickshell.env("HOME") + "/.local/bin/jarvis-bt-helper", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.btScanning = false;
                try { const d = JSON.parse(this.text.trim()); root.btAvailable = Boolean(d.available); root.btPowered = Boolean(d.powered); root.btDevices = Array.isArray(d.devices) ? d.devices : []; } catch (err) {}
            }
        }
    }
    function refreshBluetooth() { if (!btProc.running) btProc.running = true; }

    Timer {
        interval: 5000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: {
            if (!netProc.running) netProc.running = true;
            if (root.desktopApps.length === 0) root.refreshDesktopApps();
            if (root.settingsOpen) { refreshBluetooth(); refreshAudioSinks(); refreshDisplay(); }
        }
    }

    // ========================================================================
    // 1) SPATIAL LUXURY DESKTOP (AURORA SILK + LIVE WIDGETS + WATCH HONEYCOMB)
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: desktopWin
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            WlrLayershell.layer: WlrLayer.Bottom
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: root.colVoid

            // --- Rich 3D Silk-Aurora Dark-Glass Wallpaper (0% CPU!) ---
            Image {
                anchors.fill: parent
                source: "file://" + root.wallpaperPath
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
            }

            // --- Balanced Two-Zone Spatial Desktop Workspace ---
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Math.max(44, Math.round(parent.width * 0.055))
                anchors.rightMargin: Math.max(44, Math.round(parent.width * 0.055))
                anchors.topMargin: 82
                anchors.bottomMargin: 84
                spacing: 36

                // ============================================================
                // LEFT ZONE: HERO SPATIAL CLOCK + TELEMETRY RINGS + PRIVACY TILE
                // ============================================================
                Column {
                    Layout.alignment: Qt.AlignVCenter | Qt.AlignLeft
                    Layout.preferredWidth: Math.min(390, Math.max(310, Math.round(desktopWin.width * 0.29)))
                    spacing: 20

                    // --- Hero Minimalist Clock & Spatial Status (No boxy card — floats directly on aurora!) ---
                    Column {
                        width: parent.width
                        spacing: 4

                        Text {
                            text: root.clockTime
                            color: "#FFFFFF"
                            font.family: root.uiFont
                            font.pixelSize: Math.max(54, Math.min(72, Math.round(desktopWin.height * 0.088)))
                            font.weight: Font.Light
                            font.letterSpacing: -1.5
                        }

                        Text {
                            text: root.clockDateLong
                            color: "#C4D6E8"
                            font.family: root.uiFont
                            font.pixelSize: 15
                            font.weight: Font.Normal
                        }

                        Item { width: 1; height: 6 }

                        // Subtle Interactive Hand-Engine Status Pill
                        Rectangle {
                            width: handPillRow.implicitWidth + 24
                            height: 30; radius: 15
                            color: "#B80B111C"
                            border.color: root.jarvisState === "AWAKE" ? "#5538E8FF" : root.colRim
                            border.width: 1

                            Row {
                                id: handPillRow; anchors.centerIn: parent; spacing: 8
                                Rectangle {
                                    width: 7; height: 7; radius: 3.5; anchors.verticalCenter: parent.verticalCenter
                                    color: root.statusDotColor
                                }
                                Text {
                                    text: root.jarvisCamOk && root.jarvisState === "AWAKE"
                                        ? ("Spatial Hands  ·  " + root.jarvisFps.toFixed(0) + " FPS")
                                        : ("Spatial Hands  ·  " + root.friendlyHandLabel)
                                    color: root.colText; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium
                                }
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "toggle"])
                            }
                        }
                    }

                    // --- Live Smartwatch Telemetry Rings Widget (CPU · RAM · VOL) ---
                    Rectangle {
                        width: parent.width
                        height: 128
                        radius: 24
                        color: root.colSurface
                        border.color: root.colRim
                        border.width: 1

                        Row {
                            anchors.centerIn: parent
                            spacing: Math.max(18, Math.round((parent.width - 270) / 3))

                            Repeater {
                                model: [
                                    { label: "CPU", val: root.cpuPct, col: "#38E8FF", txt: root.cpuPct + "%" },
                                    { label: "RAM", val: root.ramPct, col: "#A78BFA", txt: root.ramPct + "%" },
                                    { label: "VOL", val: root.volMuted ? 0 : root.volPct, col: root.volMuted ? "#F43F5E" : "#34D399", txt: root.volMuted ? "Mute" : (root.volPct + "%") }
                                ]

                                Item {
                                    required property var modelData
                                    width: 82; height: 96

                                    Canvas {
                                        id: ringC
                                        width: 72; height: 72
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.top: parent.top
                                        property int currentVal: modelData.val
                                        property string ringCol: modelData.col
                                        onCurrentValChanged: requestPaint()
                                        onRingColChanged: requestPaint()
                                        Component.onCompleted: requestPaint()

                                        onPaint: {
                                            const ctx = getContext("2d");
                                            const cx = width / 2, cy = height / 2, r = 28;
                                            ctx.reset();
                                            ctx.lineCap = "round";
                                            // Subtle matte track
                                            ctx.strokeStyle = "rgba(255, 255, 255, 0.09)";
                                            ctx.lineWidth = 4.5;
                                            ctx.beginPath(); ctx.arc(cx, cy, r, 0, Math.PI * 2); ctx.stroke();
                                            // Active arc
                                            const pct = Math.max(0.02, Math.min(1.0, currentVal / 100.0));
                                            ctx.strokeStyle = ringCol;
                                            ctx.lineWidth = 4.5;
                                            ctx.beginPath();
                                            ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * pct);
                                            ctx.stroke();
                                        }
                                    }

                                    Text {
                                        anchors.centerIn: ringC
                                        text: modelData.txt
                                        color: "#FFFFFF"
                                        font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold
                                    }

                                    Text {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: parent.bottom
                                        text: modelData.label
                                        color: root.colMuted
                                        font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium; font.letterSpacing: 0.8
                                    }
                                }
                            }
                        }
                    }

                    // --- Spatial Privacy Fortress & Vault Quick Tile ---
                    Rectangle {
                        width: parent.width
                        height: 112
                        radius: 24
                        color: root.spyAlert ? "#D82A0B14" : root.colSurface
                        border.color: root.spyAlert ? "#88F43F5E" : root.colRim
                        border.width: 1

                        Column {
                            anchors.fill: parent
                            anchors.margins: 16
                            spacing: 12

                            RowLayout {
                                width: parent.width
                                Row {
                                    spacing: 8
                                    Rectangle {
                                        width: 8; height: 8; radius: 4; anchors.verticalCenter: parent.verticalCenter
                                        color: root.spyAlert ? root.colRed : (root.activeShieldCount >= 5 ? root.colGreen : root.colGold)
                                    }
                                    Text {
                                        text: root.spyAlert ? ("Spy Alert · " + root.spyAlertText) : ("Privacy Fortress  ·  " + root.activeShieldCount + "/6 Active")
                                        color: root.colText; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold
                                    }
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    text: "󰒓"
                                    color: root.colMuted; font.family: root.monoFont; font.pixelSize: 13
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openQuickSettings() }
                                }
                            }

                            RowLayout {
                                width: parent.width
                                spacing: 10

                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 38; radius: 19
                                    color: root.privacyDark ? "#CCF43F5E" : (dkTileMa.containsMouse ? "#28F43F5E" : "#12FFFFFF")
                                    border.color: root.privacyDark ? "#99FFFFFF" : "#1EFFFFFF"
                                    Text {
                                        anchors.centerIn: parent
                                        text: root.privacyDark ? "󰗹  Dark Mode On" : "󰗹  Go Dark"
                                        color: root.privacyDark ? "#FFFFFF" : "#E5EEF8"
                                        font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold
                                    }
                                    MouseArea { id: dkTileMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "privacy", "toggle"]) }
                                }

                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 38; radius: 19
                                    color: root.vaultMounted ? "#2634D399" : (vlTileMa.containsMouse ? "#2238E8FF" : "#12FFFFFF")
                                    border.color: root.vaultMounted ? "#6634D399" : "#1EFFFFFF"
                                    Text {
                                        anchors.centerIn: parent
                                        text: root.vaultMounted ? "󰌿  Vault Open" : "󰌾  ~/Vault"
                                        color: root.vaultMounted ? root.colGreen : "#E5EEF8"
                                        font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold
                                    }
                                    MouseArea { id: vlTileMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openVaultModal() }
                                }
                            }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                // ============================================================
                // RIGHT ZONE: SMARTWATCH HONEYCOMB SPATIAL APP CLUSTER
                // (Flat Matte-Glass Orbs · VisionOS Labels · Zero Plastic Gloss)
                // ============================================================
                Column {
                    visible: root.showDesktopApps
                    Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                    spacing: 18

                    Item {
                        id: honeycombBox
                        readonly property real orbSz: Math.max(66, Math.min(80, Math.round(Math.min(desktopWin.width, desktopWin.height) * 0.095)))
                        readonly property real colGap: orbSz * 1.48
                        readonly property real rowGap: orbSz * 1.42
                        width: colGap * 3 + orbSz
                        height: rowGap * 2.4 + orbSz + 26

                        // 12 staggered watchOS honeycomb positions (4 cols x 3 rows, alternating vertical offset)
                        readonly property var slots: [
                            { c: 0, r: 0, st: 0.0 }, { c: 1, r: 0, st: 0.44 }, { c: 2, r: 0, st: 0.0 }, { c: 3, r: 0, st: 0.44 },
                            { c: 0, r: 1, st: 0.0 }, { c: 1, r: 1, st: 0.44 }, { c: 2, r: 1, st: 0.0 }, { c: 3, r: 1, st: 0.44 },
                            { c: 0, r: 2, st: 0.0 }, { c: 1, r: 2, st: 0.44 }, { c: 2, r: 2, st: 0.0 }, { c: 3, r: 2, st: 0.44 }
                        ]

                        Repeater {
                            model: root.desktopApps

                            Item {
                                required property var modelData
                                required property int index
                                visible: index < honeycombBox.slots.length
                                readonly property var sl: index < honeycombBox.slots.length ? honeycombBox.slots[index] : honeycombBox.slots[0]
                                readonly property real sz: honeycombBox.orbSz
                                readonly property string resolvedIcon: root.holoIconFor(modelData.id, modelData.name, modelData.iconName)
                                readonly property bool hov: orbMa.containsMouse

                                width: sz + 16
                                height: sz + 26
                                x: sl.c * honeycombBox.colGap - 8
                                y: (sl.r + sl.st) * honeycombBox.rowGap
                                z: hov ? 25 : 10

                                // Soft Ambient Halo Glow on Hover
                                Rectangle {
                                    width: sz + 14; height: sz + 14; radius: width / 2
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: -7
                                    color: hov ? "#2238E8FF" : "transparent"
                                    Behavior on color { ColorAnimation { duration: 150 } }
                                }

                                // Pure Flat Matte-Glass Spatial Circle (NO Vista plastic crescent!)
                                Rectangle {
                                    id: orbCircle
                                    width: sz; height: sz; radius: sz / 2
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 0
                                    scale: hov ? 1.13 : 1.0
                                    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }

                                    color: hov ? root.colOrbHover : root.colOrb
                                    border.color: hov ? "#9938E8FF" : "#22FFFFFF"
                                    border.width: hov ? 1.5 : 1.0

                                    Image {
                                        visible: resolvedIcon.length > 0
                                        anchors.centerIn: parent
                                        source: resolvedIcon
                                        width: Math.round(sz * (root.useHoloIcons ? 0.54 : 0.46))
                                        height: Math.round(sz * (root.useHoloIcons ? 0.54 : 0.46))
                                        sourceSize.width: 48; sourceSize.height: 48
                                        fillMode: Image.PreserveAspectFit
                                    }

                                    Text {
                                        visible: resolvedIcon.length === 0
                                        anchors.centerIn: parent
                                        text: modelData.icon || "◉"
                                        color: hov ? "#FFFFFF" : root.colCyan
                                        font.family: root.monoFont; font.pixelSize: Math.round(sz * 0.36)
                                    }

                                    // Clean Running Light Bar at bottom rim
                                    Rectangle {
                                        visible: root.isAppRunning(modelData.id)
                                        width: 14; height: 2.5; radius: 1.25
                                        anchors.bottom: parent.bottom; anchors.bottomMargin: 6
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        color: root.colCyan
                                    }
                                }

                                // VisionOS-style Crisp Label Underneath the Orb
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.top: orbCircle.bottom
                                    anchors.topMargin: 7
                                    text: modelData.name || "App"
                                    color: hov ? "#FFFFFF" : "#CBDCEF"
                                    font.family: root.uiFont
                                    font.pixelSize: 11
                                    font.weight: hov ? Font.DemiBold : Font.Medium
                                }

                                MouseArea {
                                    id: orbMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onEntered: {
                                        root.desktopHoverTitle = String(modelData.name || "");
                                        root.desktopHoverDesc = String(modelData.desc || "");
                                    }
                                    onExited: {
                                        root.desktopHoverTitle = "";
                                        root.desktopHoverDesc = "";
                                    }
                                    onClicked: {
                                        if (modelData.cmd) {
                                            root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "launch"]);
                                            root.runCmd(modelData.cmd);
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Clean Subtle Hover Caption Pill Beneath the Cluster
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.max(240, hoverCaptionTxt.implicitWidth + 28)
                        height: 28; radius: 14
                        opacity: root.desktopHoverTitle.length > 0 ? 1.0 : 0.0
                        Behavior on opacity { NumberAnimation { duration: 150 } }
                        color: root.colSurface
                        border.color: root.colRim

                        Text {
                            id: hoverCaptionTxt
                            anchors.centerIn: parent
                            text: root.desktopHoverTitle + (root.desktopHoverDesc.length > 0 ? ("  ·  " + root.desktopHoverDesc) : "")
                            color: root.colText
                            font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium
                        }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 2) FLOATING SEPARATED TOP-BAR GLASS ISLANDS (visionOS / HyperOS Style)
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { top: true; left: true; right: true }
            margins { top: 10; left: 18; right: 18 }
            implicitHeight: 38
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: "transparent"

            RowLayout {
                anchors.fill: parent
                spacing: 12

                // ---- LEFT ISLAND: Hand Status + Workspace Switcher ----
                Rectangle {
                    Layout.preferredHeight: 36
                    Layout.preferredWidth: leftIslRow.implicitWidth + 18
                    radius: 18
                    color: root.colSurface
                    border.color: root.colRim; border.width: 1

                    Row {
                        id: leftIslRow; anchors.centerIn: parent; spacing: 8

                        // Hand status trigger
                        Rectangle {
                            height: 26; width: handTopRow.implicitWidth + 14; radius: 13
                            color: handTopMa.containsMouse ? "#18FFFFFF" : "transparent"
                            Row {
                                id: handTopRow; anchors.centerIn: parent; spacing: 7
                                Rectangle {
                                    width: 7; height: 7; radius: 3.5; anchors.verticalCenter: parent.verticalCenter
                                    color: root.statusDotColor
                                    SequentialAnimation on opacity {
                                        loops: Animation.Infinite; running: root.jarvisState === "AWAKE"
                                        NumberAnimation { to: 0.35; duration: 850 }
                                        NumberAnimation { to: 1.0; duration: 850 }
                                    }
                                }
                                Text { text: root.friendlyHandLabel; color: root.colText; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium }
                            }
                            MouseArea {
                                id: handTopMa; anchors.fill: parent; hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                                onClicked: (m) => {
                                    if (m.button === Qt.RightButton) root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"]);
                                    else root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "toggle"]);
                                }
                            }
                        }

                        Rectangle { width: 1; height: 14; anchors.verticalCenter: parent.verticalCenter; color: "#22FFFFFF" }

                        // Morphing Workspace Pills
                        Row {
                            spacing: 4; anchors.verticalCenter: parent.verticalCenter
                            Repeater {
                                model: root.workspaces
                                Rectangle {
                                    required property var modelData
                                    width: modelData.focused ? 28 : 22
                                    height: 22; radius: 11
                                    Behavior on width { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                                    color: modelData.focused ? root.colCyan : (modelData.exists ? "#1AFFFFFF" : "transparent")
                                    Text {
                                        anchors.centerIn: parent; text: String(modelData.num)
                                        color: modelData.focused ? "#040A12" : (modelData.exists ? root.colText : root.colDim)
                                        font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold
                                    }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "workspace", "number", String(modelData.num)]) }
                                }
                            }
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                // ---- CENTER ISLAND: Crisp Minimal Chronometer ----
                Rectangle {
                    Layout.preferredHeight: 36
                    Layout.preferredWidth: centerClockRow.implicitWidth + 28
                    radius: 18
                    color: root.colSurface
                    border.color: root.colRim; border.width: 1

                    Row {
                        id: centerClockRow; anchors.centerIn: parent; spacing: 8
                        Text { text: root.clockTime; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }
                        Text { text: "·"; color: root.colDim; font.family: root.uiFont; font.pixelSize: 12 }
                        Text { text: root.clockDateShort; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium }
                    }
                }

                Item { Layout.fillWidth: true }

                // ---- DYNAMIC ALERT ISLAND (Only visible on Spy Alert / Blocked USB / Unlocked Vault) ----
                Row {
                    spacing: 8
                    visible: root.spyAlert || root.usbBlockedCount > 0 || root.vaultMounted

                    Rectangle {
                        visible: root.spyAlert
                        height: 36; width: spyRow.implicitWidth + 20; radius: 18
                        color: "#E0F43F5E"
                        Row {
                            id: spyRow; anchors.centerIn: parent; spacing: 8
                            Text { text: "󰛐 " + root.spyAlertText; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }
                            Rectangle {
                                visible: root.spyKillPid > 0; width: 44; height: 22; radius: 11; color: "#44000000"
                                Text { anchors.centerIn: parent; text: "KILL"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Bold }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-spy-watchdog", "kill", String(root.spyKillPid)]); spyKillRefresh.restart(); }
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: root.usbBlockedCount > 0
                        height: 36; width: usbBlkTxt.implicitWidth + 20; radius: 18; color: "#E6F5B942"
                        Text { id: usbBlkTxt; anchors.centerIn: parent; text: "󰕓 " + root.usbBlockedCount + " USB Blocked"; color: "#050811"; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openQuickSettings() }
                    }

                    Rectangle {
                        visible: root.vaultMounted
                        height: 36; width: 82; radius: 18
                        color: root.colSurface; border.color: "#6634D399"
                        Text { anchors.centerIn: parent; text: "󰌿  Vault"; color: root.colGreen; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openVaultModal() }
                    }
                }
                Timer { id: spyKillRefresh; interval: 450; repeat: false; onTriggered: root.refreshSpyWatchdog() }

                // ---- RIGHT ISLAND: Clean Utilities + Control Center + Window Controls ----
                Rectangle {
                    Layout.preferredHeight: 36
                    Layout.preferredWidth: rightIslRow.implicitWidth + 16
                    radius: 18
                    color: root.colSurface
                    border.color: root.colRim; border.width: 1

                    Row {
                        id: rightIslRow; anchors.centerIn: parent; spacing: 4

                        // Go Dark Shield
                        Rectangle {
                            width: root.privacyDark ? 68 : 28; height: 26; radius: 13
                            color: root.privacyDark ? "#DDF43F5E" : (shMa.containsMouse ? "#18FFFFFF" : "transparent")
                            Text {
                                anchors.centerIn: parent
                                text: root.privacyDark ? "󰗹 Dark" : "󰒃"
                                color: root.privacyDark ? "#FFFFFF" : (shMa.containsMouse ? root.colCyan : "#B4C7DA")
                                font.family: root.privacyDark ? root.uiFont : root.monoFont; font.pixelSize: root.privacyDark ? 10 : 13; font.bold: root.privacyDark
                            }
                            MouseArea {
                                id: shMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                                onClicked: (m) => { if (m.button === Qt.RightButton) root.openQuickSettings(); else root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "privacy", "toggle"]); }
                            }
                        }

                        // Gesture Guide
                        Rectangle {
                            width: 28; height: 26; radius: 13
                            color: root.guideOpen ? "#2438E8FF" : (gMa.containsMouse ? "#18FFFFFF" : "transparent")
                            Text { anchors.centerIn: parent; text: "󰋖"; color: root.guideOpen || gMa.containsMouse ? root.colCyan : "#B4C7DA"; font.family: root.monoFont; font.pixelSize: 13 }
                            MouseArea { id: gMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openGestureGuide() }
                        }

                        // Region Crop
                        Rectangle {
                            width: 28; height: 26; radius: 13; color: crMa.containsMouse ? "#18FFFFFF" : "transparent"
                            Text { anchors.centerIn: parent; text: "󰩭"; color: crMa.containsMouse ? root.colCyan : "#B4C7DA"; font.family: root.monoFont; font.pixelSize: 13 }
                            MouseArea { id: crMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.triggerRegionCrop() }
                        }

                        // Clipboard
                        Rectangle {
                            width: 28; height: 26; radius: 13
                            color: root.clipOpen ? "#2438E8FF" : (clTopMa.containsMouse ? "#18FFFFFF" : "transparent")
                            Text { anchors.centerIn: parent; text: "󰅌"; color: root.clipOpen || clTopMa.containsMouse ? root.colCyan : "#B4C7DA"; font.family: root.monoFont; font.pixelSize: 13 }
                            MouseArea { id: clTopMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openClipboardDrawer() }
                        }

                        Rectangle { width: 1; height: 14; anchors.verticalCenter: parent.verticalCenter; color: "#20FFFFFF" }

                        // Battery (Laptops)
                        Row {
                            visible: root.hasBattery; spacing: 4; anchors.verticalCenter: parent.verticalCenter
                            Text { text: root.batStatus === "Charging" ? "󰂄" : "󰁹"; color: root.batStatus === "Charging" ? root.colGreen : (root.batPct <= 20 ? root.colRed : "#B4C7DA"); font.family: root.monoFont; font.pixelSize: 12 }
                            Text { text: root.batPct + "%"; color: root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                        }

                        // System Control Center Button
                        Rectangle {
                            height: 26; width: qsRow.implicitWidth + 16; radius: 13
                            color: root.settingsOpen ? "#2838E8FF" : (qsTopMa.containsMouse ? "#18FFFFFF" : "transparent")
                            Row {
                                id: qsRow; anchors.centerIn: parent; spacing: 7
                                Text { text: root.netKind === "Offline" ? "󰤭" : (root.netKind === "Wi-Fi" ? "󰖩" : "󰈀"); color: root.netKind === "Offline" ? root.colRed : "#C6D8EA"; font.family: root.monoFont; font.pixelSize: 12 }
                                Text { visible: root.nightLightOn; text: "󰖔"; color: root.colGold; font.family: root.monoFont; font.pixelSize: 11 }
                                Text { text: root.volMuted ? "󰖁" : ("󰕾 " + root.volPct + "%"); color: root.volMuted ? root.colRed : root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                Text { text: "󰒓"; color: root.settingsOpen ? root.colCyan : "#B4C7DA"; font.family: root.monoFont; font.pixelSize: 12 }
                            }
                            MouseArea { id: qsTopMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openQuickSettings() }
                        }

                        // Window Controls (Only shown when a window is open & focused)
                        Row {
                            visible: root.activeWin.length > 0; spacing: 2; anchors.verticalCenter: parent.verticalCenter
                            Rectangle { width: 1; height: 14; anchors.verticalCenter: parent.verticalCenter; color: "#20FFFFFF" }
                            Item { width: 2; height: 1 }
                            Rectangle {
                                width: 24; height: 24; radius: 12; color: minMa.containsMouse ? "#28F5B942" : "transparent"
                                Text { anchors.centerIn: parent; text: "─"; color: minMa.containsMouse ? root.colGold : "#B4C7DA"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                MouseArea { id: minMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-windows", "minimize"]) }
                            }
                            Rectangle {
                                width: 24; height: 24; radius: 12; color: flMa.containsMouse ? "#2538E8FF" : "transparent"
                                Text { anchors.centerIn: parent; text: "⧉"; color: flMa.containsMouse ? root.colCyan : "#B4C7DA"; font.family: root.monoFont; font.pixelSize: 11 }
                                MouseArea { id: flMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "floating", "toggle"]) }
                            }
                            Rectangle {
                                width: 24; height: 24; radius: 12; color: fuMa.containsMouse ? "#2538E8FF" : "transparent"
                                Text { anchors.centerIn: parent; text: "▢"; color: fuMa.containsMouse ? root.colCyan : "#B4C7DA"; font.family: root.monoFont; font.pixelSize: 11 }
                                MouseArea { id: fuMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "fullscreen", "toggle"]) }
                            }
                            Rectangle {
                                width: 24; height: 24; radius: 12; color: xMa.containsMouse ? "#E0F43F5E" : "#26F43F5E"
                                Text { anchors.centerIn: parent; text: "✕"; color: xMa.containsMouse ? "#FFFFFF" : "#FDA4AF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                MouseArea { id: xMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "kill"]) }
                            }
                        }

                        // Lock
                        Rectangle {
                            width: 26; height: 26; radius: 13; color: lkMa.containsMouse ? "#24F5B942" : "transparent"
                            Text { anchors.centerIn: parent; text: "󰌾"; color: lkMa.containsMouse ? root.colGold : "#B4C7DA"; font.family: root.monoFont; font.pixelSize: 12 }
                            MouseArea { id: lkMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-lock"]) }
                        }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 3) GUARANTEED-VISIBLE FLOATING BOTTOM SPATIAL DOCK (FIXED NaN WIDTH BUG!)
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { bottom: true }
            margins { bottom: 12 }
            // Safe finite width: never depends on potentially-undefined modelData.width!
            implicitWidth: Math.max(540, Math.min(980, Math.round(dockRow.implicitWidth) + 28))
            implicitHeight: 50
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: "transparent"

            Rectangle {
                anchors.fill: parent
                radius: 25
                color: "#DE0B111C"
                border.color: root.colRim
                border.width: 1

                Row {
                    id: dockRow; anchors.centerIn: parent; spacing: 8

                    // --- Radial Apps Launcher Pill ---
                    Rectangle {
                        width: 86; height: 34; radius: 17
                        color: root.launcherOpen ? root.colCyan : (appsMa.containsMouse ? "#3038E8FF" : "#1C38E8FF")
                        border.color: root.launcherOpen ? root.colCyan : "#4438E8FF"; border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: root.launcherOpen ? "Close" : "◉  Apps"
                            color: root.launcherOpen ? "#040A12" : "#FFFFFF"
                            font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold
                        }
                        MouseArea { id: appsMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openAppsHub() }
                    }

                    Rectangle { width: 1; height: 18; anchors.verticalCenter: parent.verticalCenter; color: "#20FFFFFF" }

                    // --- Quick Shortcuts (when desktop has no open windows) ---
                    Row {
                        visible: root.openWindows.length === 0; spacing: 6
                        Repeater {
                            model: [
                                { label: "󰈹  Browser", cmd: ["firefox"] },
                                { label: "󰉋  Files",   cmd: ["dolphin"] },
                                { label: "󰏖  Store",   cmd: ["plasma-discover"] },
                                { label: "󰎚  Notes",   cmd: ["kate"] }
                            ]
                            Rectangle {
                                required property var modelData
                                width: 86; height: 34; radius: 17
                                color: qlMa.containsMouse ? "#1EFFFFFF" : "#0BFFFFFF"
                                border.color: qlMa.containsMouse ? "#35FFFFFF" : "transparent"
                                Text {
                                    anchors.centerIn: parent; text: modelData.label
                                    color: qlMa.containsMouse ? "#FFFFFF" : "#C5D7E8"
                                    font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium
                                }
                                MouseArea {
                                    id: qlMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "launch"]); root.runCmd(modelData.cmd); }
                                }
                            }
                        }
                    }

                    // --- Running & Minimized Windows Taskbar ---
                    Row {
                        visible: root.openWindows.length > 0; spacing: 6
                        Repeater {
                            model: root.openWindows
                            Rectangle {
                                required property var modelData
                                width: Math.min(126, Math.max(82, winLbl.implicitWidth + 24)); height: 34; radius: 17
                                color: modelData.minimized
                                    ? (winMa.containsMouse ? "#28F5B942" : "#16F5B942")
                                    : (modelData.focused ? "#2638E8FF" : (winMa.containsMouse ? "#1AFFFFFF" : "#0DFFFFFF"))
                                border.color: modelData.minimized ? "#66F5B942" : (modelData.focused ? "#6638E8FF" : "transparent")
                                border.width: 1

                                Text {
                                    id: winLbl; anchors.centerIn: parent; width: parent.width - 14
                                    horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                                    text: (modelData.minimized ? "↓ " : "") + modelData.label
                                    color: modelData.minimized ? root.colGold : (modelData.focused ? "#FFFFFF" : "#B8CCE0")
                                    font.family: root.uiFont; font.pixelSize: 11; font.weight: modelData.focused ? Font.DemiBold : Font.Medium
                                }
                                Rectangle {
                                    width: modelData.focused ? 16 : 5; height: 2.5; radius: 1.25
                                    anchors.bottom: parent.bottom; anchors.bottomMargin: 3; anchors.horizontalCenter: parent.horizontalCenter
                                    color: modelData.minimized ? root.colGold : (modelData.focused ? root.colCyan : "#50FFFFFF")
                                }
                                MouseArea {
                                    id: winMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                                    onClicked: (mouse) => {
                                        if (mouse.button === Qt.RightButton) root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-windows", "kill", String(modelData.id)]);
                                        else root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-windows", "click", String(modelData.id)]);
                                    }
                                }
                            }
                        }
                        Rectangle {
                            width: 34; height: 34; radius: 17; color: tabMa.containsMouse ? "#1EFFFFFF" : "#0BFFFFFF"
                            Text { anchors.centerIn: parent; text: "󰕰"; color: tabMa.containsMouse ? root.colCyan : "#B4C7DA"; font.family: root.monoFont; font.pixelSize: 13 }
                            MouseArea { id: tabMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "layout", "toggle", "tabbed", "split"]) }
                        }
                    }

                    Rectangle { width: 1; height: 18; anchors.verticalCenter: parent.verticalCenter; color: "#20FFFFFF" }

                    // --- Control Center Trigger ---
                    Rectangle {
                        width: 92; height: 34; radius: 17
                        color: root.settingsOpen ? "#2C38E8FF" : (qsDockMa.containsMouse ? "#1CFFFFFF" : "#0EFFFFFF")
                        border.color: root.settingsOpen ? "#6638E8FF" : "transparent"; border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: root.settingsOpen ? "Done" : "󰒓  Control"
                            color: root.settingsOpen ? root.colCyan : root.colText
                            font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium
                        }
                        MouseArea { id: qsDockMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openQuickSettings() }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 4) SPATIAL LUXURY SMARTWATCH RADIAL APP HUB (WlrLayer.Overlay)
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
                id: hubRoot; anchors.fill: parent; focus: root.launcherOpen
                Keys.onEscapePressed: {
                    if (root.confirmTitle.length > 0) root.confirmTitle = "";
                    else if (root.appSearch.length > 0) root.appSearch = "";
                    else root.launcherOpen = false;
                }

                Rectangle {
                    anchors.fill: parent; color: "#D404070E"
                    MouseArea { anchors.fill: parent; onClicked: { if (root.confirmTitle.length > 0) root.confirmTitle = ""; else root.launcherOpen = false; } }
                }

                // ---- Top Search Bar + Pagination ----
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; anchors.top: parent.top; anchors.topMargin: 28; spacing: 10; z: 30

                    Rectangle {
                        width: 360; height: 42; radius: 21; color: "#EE0C1320"
                        border.color: searchInput.activeFocus ? root.colCyan : root.colRim; border.width: 1.2
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 12; spacing: 10
                            Text { text: "󰍉"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 15 }
                            TextInput {
                                id: searchInput; Layout.fillWidth: true; text: root.appSearch; color: "#FFFFFF"
                                selectionColor: root.colCyan; selectedTextColor: "#040A12"
                                font.family: root.uiFont; font.pixelSize: 13; clip: true
                                onTextChanged: { root.appSearch = text; root.outerPage = 0; }
                                onAccepted: { if (root.activeInnerApps.length > 0) root.launchItem(root.activeInnerApps[0]); }
                                Text { visible: searchInput.text.length === 0; text: "Search installed apps..."; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
                            }
                            Rectangle {
                                visible: root.appSearch.length > 0; Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 11; color: "#28FFFFFF"
                                Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.appSearch = ""; searchInput.text = ""; } }
                            }
                        }
                    }

                    Row {
                        visible: root.appSearch.length === 0 && root.outerPageCount > 1; spacing: 6; anchors.verticalCenter: parent.verticalCenter
                        Rectangle {
                            width: 38; height: 38; radius: 19; color: "#EE0C1320"; border.color: root.colRim
                            Text { anchors.centerIn: parent; text: "◀"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 11 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.outerPage = (root.outerPage - 1 + root.outerPageCount) % root.outerPageCount }
                        }
                        Rectangle {
                            width: 64; height: 38; radius: 19; color: "#EE0C1320"; border.color: root.colRim
                            Text { anchors.centerIn: parent; text: (root.outerPage + 1) + " / " + root.outerPageCount; color: root.colText; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium }
                        }
                        Rectangle {
                            width: 38; height: 38; radius: 19; color: "#EE0C1320"; border.color: root.colRim
                            Text { anchors.centerIn: parent; text: "▶"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 11 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.outerPage = (root.outerPage + 1) % root.outerPageCount }
                        }
                    }
                }

                // ---- Centered Flat Matte-Glass Radial Constellation ----
                Item {
                    id: radialField; width: 640; height: 640; anchors.centerIn: parent; anchors.verticalCenterOffset: 2
                    scale: root.launcherOpen ? 1.0 : 0.88; opacity: root.launcherOpen ? 1.0 : 0.0
                    Behavior on scale { NumberAnimation { duration: 170; easing.type: Easing.OutBack } }
                    Behavior on opacity { NumberAnimation { duration: 140 } }

                    Canvas {
                        anchors.fill: parent
                        onPaint: {
                            const ctx = getContext("2d"); const cx = width / 2, cy = height / 2; ctx.reset();
                            ctx.strokeStyle = "rgba(255, 255, 255, 0.08)"; ctx.lineWidth = 1;
                            ctx.beginPath(); ctx.arc(cx, cy, 136, 0, Math.PI * 2); ctx.stroke();
                            ctx.beginPath(); ctx.arc(cx, cy, 246, 0, Math.PI * 2); ctx.stroke();
                        }
                    }

                    // --- Center Hub ---
                    Rectangle {
                        id: centerHub; width: 116; height: 116; radius: 58; anchors.centerIn: parent
                        color: centerMa.containsMouse ? "#F01E293B" : "#F00C1320"
                        border.color: centerMa.containsMouse ? root.colRed : "#4438E8FF"; border.width: 1.5
                        scale: centerMa.containsMouse ? 1.06 : 1.0
                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }
                        Column {
                            anchors.centerIn: parent; spacing: 4
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: centerMa.containsMouse ? "✕" : "◉"; color: centerMa.containsMouse ? root.colRed : root.colCyan; font.family: root.monoFont; font.pixelSize: 20 }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: centerMa.containsMouse ? "Close" : root.hoveredTitle; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 0.6 }
                        }
                        MouseArea { id: centerMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.launcherOpen = false }
                    }

                    // --- Inner Ring (6 Matte Spatial Orbs) ---
                    Repeater {
                        model: root.activeInnerApps
                        Item {
                            required property var modelData; required property int index
                            readonly property int totalCount: Math.max(1, root.activeInnerApps.length)
                            readonly property real ang: (index / totalCount) * Math.PI * 2 - Math.PI / 2
                            readonly property real ringR: 136
                            readonly property string resolvedIcon: root.holoIconFor(modelData.id, modelData.fullName || modelData.name, modelData.iconName)
                            readonly property bool hov: innerMa.containsMouse
                            width: 90; height: 90
                            x: radialField.width / 2 + Math.cos(ang) * ringR - width / 2
                            y: radialField.height / 2 + Math.sin(ang) * ringR - height / 2
                            z: hov ? 25 : 10
                            scale: hov ? 1.18 : 1.0
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                            Rectangle { anchors.centerIn: parent; width: parent.width + 14; height: parent.height + 14; radius: width / 2; color: hov ? "#2238E8FF" : "transparent" }

                            Rectangle {
                                anchors.fill: parent; radius: 45
                                color: hov ? root.colOrbHover : "#EE0D1523"
                                border.color: hov ? "#9938E8FF" : "#22FFFFFF"; border.width: hov ? 1.5 : 1.0

                                Column {
                                    anchors.centerIn: parent; spacing: 3
                                    Image { visible: resolvedIcon.length > 0; source: resolvedIcon; width: root.useHoloIcons ? 38 : 30; height: root.useHoloIcons ? 38 : 30; sourceSize.width: 48; sourceSize.height: 48; fillMode: Image.PreserveAspectFit; anchors.horizontalCenter: parent.horizontalCenter }
                                    Text { visible: resolvedIcon.length === 0; anchors.horizontalCenter: parent.horizontalCenter; text: modelData.icon; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 24 }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.name; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                }
                                Rectangle { visible: root.isAppRunning(modelData.id); width: 14; height: 2.5; radius: 1.25; anchors.bottom: parent.bottom; anchors.bottomMargin: 6; anchors.horizontalCenter: parent.horizontalCenter; color: root.colCyan }
                            }

                            MouseArea {
                                id: innerMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                                onEntered: {
                                    root.hoveredTitle = String(modelData.fullName || modelData.name).slice(0, 13);
                                    root.hoveredDesc = modelData.desc + (root.isPinnedOnDesktop(modelData.id) ? "  ·  Right-click to unpin" : "  ·  Right-click to pin on desktop");
                                }
                                onExited: { root.hoveredTitle = "APPLICATIONS"; root.hoveredDesc = "Click to launch  ·  Right-click to pin or unpin on desktop"; }
                                onClicked: (mouse) => { if (mouse.button === Qt.RightButton) root.togglePinDesktop(modelData); else root.launchItem(modelData); }
                            }
                        }
                    }

                    // --- Outer Ring (Up to 10 Auto-Discovered Matte Spatial Orbs) ---
                    Repeater {
                        model: root.activeOuterApps
                        Item {
                            required property var modelData; required property int index
                            readonly property int totalCount: Math.max(1, root.activeOuterApps.length)
                            readonly property real ang: ((index + 0.5) / totalCount) * Math.PI * 2 - Math.PI / 2
                            readonly property real ringR: 246
                            readonly property string resolvedIcon: root.holoIconFor(modelData.id, modelData.fullName || modelData.name, modelData.iconName)
                            readonly property bool hov: outerMa.containsMouse
                            width: 78; height: 78
                            x: radialField.width / 2 + Math.cos(ang) * ringR - width / 2
                            y: radialField.height / 2 + Math.sin(ang) * ringR - height / 2
                            z: hov ? 25 : 5
                            scale: hov ? 1.20 : 1.0
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                            Rectangle { anchors.centerIn: parent; width: parent.width + 12; height: parent.height + 12; radius: width / 2; color: hov ? "#2238E8FF" : "transparent" }

                            Rectangle {
                                anchors.fill: parent; radius: 39
                                color: hov ? root.colOrbHover : "#E60C1320"
                                border.color: hov ? "#9938E8FF" : "#1CFFFFFF"; border.width: hov ? 1.5 : 1.0

                                Column {
                                    anchors.centerIn: parent; spacing: 2
                                    Image { visible: resolvedIcon.length > 0; source: resolvedIcon; width: root.useHoloIcons ? 32 : 24; height: root.useHoloIcons ? 32 : 24; sourceSize.width: 48; sourceSize.height: 48; fillMode: Image.PreserveAspectFit; anchors.horizontalCenter: parent.horizontalCenter }
                                    Text { visible: resolvedIcon.length === 0; anchors.horizontalCenter: parent.horizontalCenter; text: modelData.icon; color: hov ? root.colCyan : "#A9C4DA"; font.family: root.monoFont; font.pixelSize: 20 }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.name; color: hov ? "#FFFFFF" : "#C8DAEA"; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Medium }
                                }
                                Rectangle { visible: root.isAppRunning(modelData.id); width: 12; height: 2.5; radius: 1.25; anchors.bottom: parent.bottom; anchors.bottomMargin: 5; anchors.horizontalCenter: parent.horizontalCenter; color: root.colCyan }
                            }

                            MouseArea {
                                id: outerMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                                onEntered: {
                                    root.hoveredTitle = String(modelData.fullName || modelData.name).slice(0, 13);
                                    root.hoveredDesc = modelData.desc + (root.isPinnedOnDesktop(modelData.id) ? "  ·  Right-click to unpin" : "  ·  Right-click to pin on desktop");
                                }
                                onExited: { root.hoveredTitle = "APPLICATIONS"; root.hoveredDesc = "Click to launch  ·  Right-click to pin or unpin on desktop"; }
                                onClicked: (mouse) => { if (mouse.button === Qt.RightButton) root.togglePinDesktop(modelData); else root.launchItem(modelData); }
                            }
                        }
                    }
                }

                // ---- Bottom Description & Power Pills ----
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 24; spacing: 10
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(620, descText.implicitWidth + 36); height: 32; radius: 16
                        color: root.colSurface; border.color: root.colRim
                        Text { id: descText; anchors.centerIn: parent; width: parent.width - 24; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: root.hoveredDesc; color: root.colText; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium }
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
                        Repeater {
                            model: [
                                { label: "󰌾  Lock",    ask: false, title: "",                body: "", col: "#F5B942", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-lock"] },
                                { label: "󰍃  Log Out", ask: true,  title: "Log Out?",        body: "Close open apps and return to the login screen.", col: "#38E8FF", cmd: ["swaymsg", "exit"] },
                                { label: "󰜉  Restart", ask: true,  title: "Restart System?", body: "Save your work first. JARVIS OS will reboot now.", col: "#F5B942", cmd: ["systemctl", "reboot"] },
                                { label: "󰐥  Power",   ask: true,  title: "Shut Down?",      body: "Save your work first. The computer will power off.", col: "#F43F5E", cmd: ["systemctl", "poweroff"] }
                            ]
                            Rectangle {
                                required property var modelData
                                width: 96; height: 32; radius: 16
                                color: pwrMa.containsMouse ? "#24FFFFFF" : root.colSurface; border.color: pwrMa.containsMouse ? modelData.col : root.colRim
                                Text { anchors.centerIn: parent; text: modelData.label; color: pwrMa.containsMouse ? "#FFFFFF" : "#C5D8E8"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                MouseArea {
                                    id: pwrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { if (modelData.ask) root.askConfirm(modelData.title, modelData.body, modelData.col, modelData.cmd); else { root.launcherOpen = false; root.runCmd(modelData.cmd); } }
                                }
                            }
                        }
                    }
                }

                // ---- Safe Power Confirmation Modal ----
                Rectangle {
                    visible: root.confirmTitle.length > 0; anchors.fill: parent; color: "#BA02050A"; z: 60
                    MouseArea { anchors.fill: parent; onClicked: root.confirmTitle = "" }
                    Rectangle {
                        width: 390; height: 184; radius: 26; anchors.centerIn: parent; color: "#F60B111C"; border.color: root.colRim; border.width: 1.4
                        MouseArea { anchors.fill: parent }
                        Column {
                            anchors.fill: parent; anchors.margins: 24; spacing: 12
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.confirmTitle; color: root.colText; font.family: root.uiFont; font.pixelSize: 16; font.weight: Font.DemiBold }
                            Text { width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter; text: root.confirmBody; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 12 }
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter; spacing: 12
                                Rectangle {
                                    width: 132; height: 38; radius: 19; color: cancelMa.containsMouse ? "#25FFFFFF" : "#12FFFFFF"; border.color: root.colRim
                                    Text { anchors.centerIn: parent; text: "Cancel"; color: root.colText; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }
                                    MouseArea { id: cancelMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.confirmTitle = "" }
                                }
                                Rectangle {
                                    width: 132; height: 38; radius: 19; color: okMa.containsMouse ? root.confirmCol : "#CCF43F5E"
                                    Text { anchors.centerIn: parent; text: "Confirm"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.Bold }
                                    MouseArea { id: okMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { const c = root.confirmCmd; root.confirmTitle = ""; root.launcherOpen = false; root.runCmd(c); } }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 5) SPATIAL LUXURY CONTROL CENTER (MATTE DARK GLASS)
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
                anchors.fill: parent; focus: root.settingsOpen
                Keys.onEscapePressed: { if (root.wifiPromptSsid.length > 0) root.wifiPromptSsid = ""; else root.settingsOpen = false; }

                Rectangle { anchors.fill: parent; color: "#7802050A"; MouseArea { anchors.fill: parent; onClicked: root.settingsOpen = false } }

                Rectangle {
                    width: 432; height: Math.min(parent.height - 84, qsCol.implicitHeight + 40)
                    anchors.top: parent.top; anchors.right: parent.right; anchors.topMargin: 58; anchors.rightMargin: 18
                    radius: 28; clip: true; color: "#F20B111C"; border.color: root.colRim; border.width: 1.2
                    MouseArea { anchors.fill: parent }

                    Flickable {
                        anchors.fill: parent; anchors.margins: 20; contentHeight: qsCol.implicitHeight; contentWidth: width; boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: qsCol; width: parent.width; spacing: 14

                            RowLayout {
                                width: parent.width
                                Text { text: "Control Center"; color: root.colText; font.family: root.uiFont; font.pixelSize: 15; font.weight: Font.DemiBold }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    Layout.preferredWidth: 80; Layout.preferredHeight: 26; radius: 13; color: "#12FFFFFF"; border.color: root.colRim
                                    Text { anchors.centerIn: parent; text: "Gestures"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openGestureGuide() }
                                }
                                Rectangle {
                                    width: 26; height: 26; radius: 13; color: qsCloseMa.containsMouse ? "#CCF43F5E" : "#12FFFFFF"
                                    Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11 }
                                    MouseArea { id: qsCloseMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.settingsOpen = false }
                                }
                            }

                            // ---- 6 Flat Matte Smartwatch Quick-Toggles (2x3) ----
                            Grid {
                                columns: 3; rowSpacing: 12; columnSpacing: 28; anchors.horizontalCenter: parent.horizontalCenter

                                Column {
                                    spacing: 5
                                    Rectangle {
                                        width: 62; height: 62; radius: 31; scale: t1Ma.containsMouse ? 1.08 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.jarvisState === "AWAKE" ? root.colCyan : "#14FFFFFF"
                                        border.color: root.jarvisState === "AWAKE" ? root.colCyan : root.colRim
                                        Text { anchors.centerIn: parent; text: "󰍽"; color: root.jarvisState === "AWAKE" ? "#040A12" : "#B8D0E4"; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: t1Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "toggle"]) }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.jarvisState === "AWAKE" ? "Hands On" : "Hands Off"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                }

                                Column {
                                    spacing: 5
                                    Rectangle {
                                        width: 62; height: 62; radius: 31; scale: t2Ma.containsMouse ? 1.08 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.wifiEnabled ? root.colCyan : "#14FFFFFF"
                                        border.color: root.wifiEnabled ? root.colCyan : root.colRim
                                        Text { anchors.centerIn: parent; text: root.wifiEnabled ? "󰖩" : "󰖪"; color: root.wifiEnabled ? "#040A12" : "#B8D0E4"; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: t2Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd(["nmcli", "radio", "wifi", root.wifiEnabled ? "off" : "on"]); netRefreshDelay.restart(); } }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.wifiEnabled ? "Wi-Fi" : "Wi-Fi Off"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                }

                                Column {
                                    spacing: 5
                                    Rectangle {
                                        width: 62; height: 62; radius: 31; scale: tBtMa.containsMouse ? 1.08 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.btPowered ? root.colCyan : "#14FFFFFF"
                                        border.color: root.btPowered ? root.colCyan : root.colRim
                                        Text { anchors.centerIn: parent; text: root.btPowered ? "󰂯" : "󰂲"; color: root.btPowered ? "#040A12" : "#B8D0E4"; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: tBtMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-bt-helper", root.btPowered ? "off" : "on"]); btRefreshDelay.restart(); } }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.btPowered ? "Bluetooth" : "BT Off"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                }

                                Column {
                                    spacing: 5
                                    Rectangle {
                                        width: 62; height: 62; radius: 31; scale: tNlMa.containsMouse ? 1.08 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.nightLightOn ? root.colGold : "#14FFFFFF"
                                        border.color: root.nightLightOn ? root.colGold : root.colRim
                                        Text { anchors.centerIn: parent; text: "󰖔"; color: root.nightLightOn ? "#040A12" : "#B8D0E4"; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: tNlMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.nightLightOn = !root.nightLightOn; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-display-helper", "night", root.nightLightOn ? "on" : "off"]); dispRefreshDelay.restart(); } }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.nightLightOn ? "Night On" : "Night Light"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                }

                                Column {
                                    spacing: 5
                                    Rectangle {
                                        width: 62; height: 62; radius: 31; scale: tDeskMa.containsMouse ? 1.08 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.showDesktopApps ? root.colCyan : "#14FFFFFF"
                                        border.color: root.showDesktopApps ? root.colCyan : root.colRim
                                        Text { anchors.centerIn: parent; text: "󰀻"; color: root.showDesktopApps ? "#040A12" : "#B8D0E4"; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: tDeskMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.showDesktopApps = !root.showDesktopApps }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.showDesktopApps ? "Desktop" : "Minimal"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                }

                                Column {
                                    spacing: 5
                                    Rectangle {
                                        width: 62; height: 62; radius: 31; scale: t4Ma.containsMouse ? 1.08 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.privacyDark ? root.colRed : "#24F43F5E"
                                        border.color: root.privacyDark ? root.colRed : "#55F43F5E"
                                        Text { anchors.centerIn: parent; text: "󰗹"; color: root.privacyDark ? "#FFFFFF" : "#FDA4AF"; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: t4Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "privacy", "toggle"]) }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.privacyDark ? "Dark Active" : "Go Dark"; color: "#FDA4AF"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                }
                            }

                            Timer { id: netRefreshDelay;   interval: 800; repeat: false; onTriggered: root.refreshNetwork() }
                            Timer { id: btRefreshDelay;    interval: 800; repeat: false; onTriggered: root.refreshBluetooth() }
                            Timer { id: audioRefreshDelay; interval: 450; repeat: false; onTriggered: root.refreshAudioSinks() }
                            Timer { id: dispRefreshDelay;  interval: 450; repeat: false; onTriggered: root.refreshDisplay() }
                            Timer { id: usbRefreshDelay;   interval: 450; repeat: false; onTriggered: root.refreshUsbGuard() }

                            // ---- PRIVACY FORTRESS CARD ----
                            Rectangle {
                                width: parent.width; height: privCol.implicitHeight + 24; radius: 18
                                color: root.spyAlert ? "#28F43F5E" : root.colCardInner
                                border.color: root.spyAlert ? "#88F43F5E" : root.colRimSoft

                                Column {
                                    id: privCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 9
                                    RowLayout {
                                        width: parent.width
                                        Text { text: root.spyAlert ? ("Spy Alert · " + root.spyAlertText) : "Privacy Fortress"; color: root.spyAlert ? "#FDA4AF" : root.colText; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            Layout.preferredWidth: 74; Layout.preferredHeight: 22; radius: 11
                                            color: root.secMicMuted ? "#30F43F5E" : "#14FFFFFF"
                                            Text { anchors.centerIn: parent; text: root.secMicMuted ? "󰍭 Muted" : "󰍬 Mic On"; color: root.secMicMuted ? "#FDA4AF" : root.colText; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Medium }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"]); spyKillRefresh.restart(); } }
                                        }
                                    }

                                    Grid {
                                        columns: 3; rowSpacing: 6; columnSpacing: 6; anchors.horizontalCenter: parent.horizontalCenter
                                        Repeater {
                                            model: [
                                                { label: "Firewall",    ok: root.secFirewall },
                                                { label: "Zero-Keylog", ok: root.secZeroKeylog },
                                                { label: "AppArmor",    ok: root.secAppArmor },
                                                { label: "USBGuard",    ok: root.secUsbGuard },
                                                { label: "DoT DNS",     ok: root.secDotDns },
                                                { label: "MAC Rand",    ok: root.secMacRand }
                                            ]
                                            Rectangle {
                                                required property var modelData
                                                width: 116; height: 24; radius: 12
                                                color: modelData.ok ? "#1C34D399" : "#12FFFFFF"
                                                Text { anchors.centerIn: parent; text: (modelData.ok ? "✓ " : "○ ") + modelData.label; color: modelData.ok ? root.colGreen : root.colMuted; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Medium }
                                            }
                                        }
                                    }

                                    Rectangle {
                                        width: parent.width; height: 32; radius: 16
                                        color: root.vaultMounted ? "#2434D399" : "#1838E8FF"
                                        Text { anchors.centerIn: parent; text: root.vaultMounted ? "󰌿  ~/Vault Unlocked — Open or Lock" : (root.vaultInitialized ? "󰌾  Unlock Encrypted ~/Vault" : "󰌾  Create Encrypted ~/Vault"); color: root.vaultMounted ? root.colGreen : root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openVaultModal() }
                                    }

                                    Column {
                                        width: parent.width; spacing: 4; visible: root.spyAlert
                                        Repeater {
                                            model: root.spyForeignCams.concat(root.spyMicApps)
                                            Rectangle {
                                                required property var modelData; width: parent.width; height: 28; radius: 14; color: "#40F43F5E"
                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 6
                                                    Text { text: modelData.name + " (PID " + modelData.pid + ")"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold; Layout.fillWidth: true; elide: Text.ElideRight }
                                                    Rectangle {
                                                        visible: modelData.pid > 0; Layout.preferredWidth: 48; Layout.preferredHeight: 20; radius: 10; color: "#CCF43F5E"
                                                        Text { anchors.centerIn: parent; text: "KILL"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Bold }
                                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-spy-watchdog", "kill", String(modelData.pid)]); spyKillRefresh.restart(); } }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Column {
                                        width: parent.width; spacing: 2; visible: root.spyRecentLog.length > 0
                                        Text { text: "Recent Hardware Access"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.DemiBold }
                                        Repeater { model: root.spyRecentLog.slice(0, 3); Text { required property var modelData; width: parent.width; elide: Text.ElideRight; text: modelData; color: root.colText; font.family: root.monoFont; font.pixelSize: 8 } }
                                    }
                                }
                            }

                            // ---- USBGUARD SHIELD CARD ----
                            Rectangle {
                                width: parent.width; height: ugCol.implicitHeight + 24; radius: 18
                                color: root.usbBlockedCount > 0 ? "#24F5B942" : root.colCardInner
                                border.color: root.usbBlockedCount > 0 ? "#66F5B942" : root.colRimSoft

                                Column {
                                    id: ugCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 8
                                    RowLayout {
                                        width: parent.width
                                        Text { text: root.usbStrictLock ? "USB Lockdown Active" : "USBGuard Shield"; color: root.usbStrictLock ? "#FDA4AF" : root.colText; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            visible: root.secUsbGuard; Layout.preferredWidth: 88; Layout.preferredHeight: 22; radius: 11
                                            color: root.usbStrictLock ? "#35F43F5E" : "#16FFFFFF"
                                            Text { anchors.centerIn: parent; text: root.usbStrictLock ? "Unlock USB" : "Lock Ports"; color: root.usbStrictLock ? "#FDA4AF" : root.colText; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Medium }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "toggle-lock"]); usbRefreshDelay.restart(); } }
                                        }
                                    }
                                    Text { visible: !root.secUsbGuard || root.usbDevices.length === 0; width: parent.width; wrapMode: Text.WordWrap; text: !root.secUsbGuard ? "USBGuard inactive" : "All connected USB devices authorized. Unknown devices are blocked automatically."; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10 }
                                    Column {
                                        width: parent.width; spacing: 5; visible: root.secUsbGuard && root.usbDevices.length > 0
                                        Repeater {
                                            model: root.usbDevices
                                            Rectangle {
                                                required property var modelData; width: parent.width; height: 30; radius: 15
                                                color: modelData.blocked ? "#30F43F5E" : "#0EFFFFFF"
                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 6; spacing: 5
                                                    Text { text: (modelData.blocked ? "✕ " : "✓ ") + modelData.name; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Rectangle { visible: modelData.blocked; Layout.preferredWidth: 44; Layout.preferredHeight: 20; radius: 10; color: "#2838E8FF"; Text { anchors.centerIn: parent; text: "Once"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.DemiBold } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "allow", String(modelData.id)]); usbRefreshDelay.restart(); } } }
                                                    Rectangle { visible: modelData.blocked; Layout.preferredWidth: 46; Layout.preferredHeight: 20; radius: 10; color: "#2834D399"; Text { anchors.centerIn: parent; text: "Trust"; color: root.colGreen; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.DemiBold } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "trust", String(modelData.id)]); usbRefreshDelay.restart(); } } }
                                                    Rectangle { visible: !modelData.blocked; Layout.preferredWidth: 46; Layout.preferredHeight: 20; radius: 10; color: "#1AFFFFFF"; Text { anchors.centerIn: parent; text: "Block"; color: "#FDA4AF"; font.family: root.uiFont; font.pixelSize: 9 } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "block", String(modelData.id)]); usbRefreshDelay.restart(); } } }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ---- SOUND & AUDIO OUTPUT ----
                            Rectangle {
                                width: parent.width; height: sndCol.implicitHeight + 24; radius: 18; color: root.colCardInner; border.color: root.colRimSoft
                                Column {
                                    id: sndCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 9
                                    RowLayout {
                                        width: parent.width
                                        Text { text: root.volMuted ? "Sound (Muted)" : "Sound & Output"; color: root.colText; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }
                                        Item { Layout.fillWidth: true }
                                        Text { text: root.volPct + "%"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }
                                    }
                                    RowLayout {
                                        width: parent.width; spacing: 10
                                        Rectangle {
                                            Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15; color: root.volMuted ? "#35F43F5E" : "#18FFFFFF"
                                            Text { anchors.centerIn: parent; text: root.volMuted ? "󰖁" : "󰕾"; color: root.volMuted ? "#FDA4AF" : root.colText; font.family: root.monoFont; font.pixelSize: 13 }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]) }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 24; radius: 12; color: "#14FFFFFF"
                                            Rectangle { width: Math.max(24, parent.width * (root.volPct / 100.0)); height: parent.height; radius: 12; color: root.volMuted ? "#AAF43F5E" : root.colCyan }
                                            Rectangle { width: 20; height: 20; radius: 10; y: 2; x: Math.max(2, Math.min(parent.width - 22, parent.width * (root.volPct / 100.0) - 10)); color: "#FFFFFF" }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; function setX(mx) { root.setVolumePct(Math.round(Math.max(0, Math.min(1, mx / width)) * 100)); } onPressed: (m) => setX(m.x); onPositionChanged: (m) => { if (pressed) setX(m.x); } }
                                        }
                                    }
                                    Column {
                                        width: parent.width; spacing: 4; visible: root.audioSinks.length > 0
                                        Repeater {
                                            model: root.audioSinks
                                            Rectangle {
                                                required property var modelData; width: parent.width; height: 28; radius: 14
                                                color: modelData.active ? "#2038E8FF" : (skMa.containsMouse ? "#14FFFFFF" : "#08FFFFFF")
                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                                                    Text { text: modelData.name; color: modelData.active ? "#FFFFFF" : root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: modelData.active ? Font.DemiBold : Font.Normal; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { visible: modelData.active; text: "Active"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.DemiBold }
                                                }
                                                MouseArea { id: skMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-audio-helper", "set", String(modelData.id)]); audioRefreshDelay.restart(); } }
                                            }
                                        }
                                    }
                                }
                            }

                            // ---- DISPLAY BRIGHTNESS ----
                            Rectangle {
                                visible: root.hasBacklight; width: parent.width; height: 76; radius: 18; color: root.colCardInner; border.color: root.colRimSoft
                                Column {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 8
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "Brightness"; color: root.colText; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }
                                        Item { Layout.fillWidth: true }
                                        Text { text: root.brightnessPct + "%"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }
                                    }
                                    Rectangle {
                                        width: parent.width; height: 24; radius: 12; color: "#14FFFFFF"
                                        Rectangle { width: Math.max(24, parent.width * (root.brightnessPct / 100.0)); height: parent.height; radius: 12; color: root.colCyan }
                                        Rectangle { width: 20; height: 20; radius: 10; y: 2; x: Math.max(2, Math.min(parent.width - 22, parent.width * (root.brightnessPct / 100.0) - 10)); color: "#FFFFFF" }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; function setX(mx) { root.setBrightnessPct(5 + Math.round(Math.max(0, Math.min(1, mx / width)) * 95)); } onPressed: (m) => setX(m.x); onPositionChanged: (m) => { if (pressed) setX(m.x); } }
                                    }
                                }
                            }

                            // ---- HAND SPEED & MODE ----
                            Rectangle {
                                width: parent.width; height: 112; radius: 18; color: root.colCardInner; border.color: root.colRimSoft
                                Column {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 9
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "Hand Sensitivity"; color: root.colText; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }
                                        Item { Layout.fillWidth: true }
                                        Text { text: root.jarvisSens.toFixed(2) + "x"; color: root.colGold; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }
                                    }
                                    RowLayout {
                                        width: parent.width; spacing: 8
                                        Rectangle { Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 13; color: "#14FFFFFF"; Text { anchors.centerIn: parent; text: "−"; color: root.colText; font.family: root.uiFont; font.pixelSize: 14; font.bold: true } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.setSensitivity(root.jarvisSens - 0.15) } }
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 24; radius: 12; color: "#14FFFFFF"
                                            readonly property real norm: Math.max(0.0, Math.min(1.0, (root.jarvisSens - 0.4) / 2.0))
                                            Rectangle { width: Math.max(24, parent.width * parent.norm); height: parent.height; radius: 12; color: root.colGold }
                                            Rectangle { width: 20; height: 20; radius: 10; y: 2; x: Math.max(2, Math.min(parent.width - 22, parent.width * parent.norm - 10)); color: "#FFFFFF" }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; function setX(mx) { root.setSensitivity(0.4 + Math.max(0, Math.min(1, mx / width)) * 2.0); } onPressed: (m) => setX(m.x); onPositionChanged: (m) => { if (pressed) setX(m.x); } }
                                        }
                                        Rectangle { Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 13; color: "#14FFFFFF"; Text { anchors.centerIn: parent; text: "+"; color: root.colText; font.family: root.uiFont; font.pixelSize: 14; font.bold: true } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.setSensitivity(root.jarvisSens + 0.15) } }
                                    }
                                    RowLayout {
                                        width: parent.width; spacing: 8
                                        Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 14; color: "#12FFFFFF"; Text { anchors.centerIn: parent; text: root.cmdGesturesOn ? "Swipes: Advanced" : "Mode: Beginner"; color: root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "gestures", "toggle"]) } }
                                        Rectangle { Layout.preferredWidth: 112; Layout.preferredHeight: 28; radius: 14; color: "#1E38E8FF"; Text { anchors.centerIn: parent; text: "Calibrate"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openGestureGuide() } }
                                    }
                                }
                            }

                            // ---- CAMERA SOURCE ----
                            Rectangle {
                                width: parent.width; height: 120; radius: 18; color: root.colCardInner; border.color: root.colRimSoft
                                Column {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 8
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "Vision Sensor"; color: root.colText; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }
                                        Item { Layout.fillWidth: true }
                                        Rectangle { Layout.preferredWidth: 64; Layout.preferredHeight: 22; radius: 11; color: "#14FFFFFF"; Text { anchors.centerIn: parent; text: "Preview"; color: root.colText; font.family: root.uiFont; font.pixelSize: 9 } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"]) } }
                                        Text { text: root.jarvisCamOk ? (" " + root.jarvisFps.toFixed(0) + " FPS") : " Standby"; color: root.jarvisCamOk ? root.colGreen : root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                    }
                                    Row {
                                        spacing: 6; anchors.horizontalCenter: parent.horizontalCenter
                                        Repeater {
                                            model: root.detectedCameras
                                            Rectangle {
                                                required property var modelData
                                                readonly property bool isCur: root.jarvisCamera === String(modelData.src)
                                                width: Math.min(130, Math.max(88, camLbl.implicitWidth + 18)); height: 28; radius: 14
                                                color: isCur ? root.colCyan : "#12FFFFFF"
                                                Text { id: camLbl; anchors.centerIn: parent; text: modelData.label; color: isCur ? "#040A12" : root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.switchCamera(modelData.src) }
                                            }
                                        }
                                        Rectangle {
                                            readonly property bool isCur: root.jarvisCamera.indexOf("http") === 0 && root.jarvisCamera.indexOf("127.0.0.1") === -1
                                            width: 82; height: 28; radius: 14; color: isCur ? root.colCyan : "#12FFFFFF"
                                            Text { anchors.centerIn: parent; text: "Wi-Fi"; color: isCur ? "#040A12" : root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.switchCamera(droidInput.text.trim() || root.savedDroidcam) }
                                        }
                                        Rectangle {
                                            readonly property bool isCur: root.jarvisCamera.indexOf("127.0.0.1:4747") !== -1
                                            width: 88; height: 28; radius: 14; color: isCur ? root.colGreen : "#1A34D399"
                                            Text { anchors.centerIn: parent; text: "󰕓 USB"; color: isCur ? "#040A12" : root.colGreen; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-droidcam-usb"]) }
                                        }
                                    }
                                    RowLayout {
                                        width: parent.width; spacing: 6
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 15; color: "#0EFFFFFF"; border.color: droidInput.activeFocus ? root.colCyan : "transparent"
                                            TextInput { id: droidInput; anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; verticalAlignment: TextInput.AlignVCenter; clip: true; text: root.savedDroidcam; color: root.colText; selectionColor: root.colCyan; selectedTextColor: "#040A12"; font.family: root.monoFont; font.pixelSize: 9; onAccepted: root.switchCamera(text) }
                                        }
                                        Rectangle { Layout.preferredWidth: 52; Layout.preferredHeight: 30; radius: 15; color: "#2838E8FF"; Text { anchors.centerIn: parent; text: "Set"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.switchCamera(droidInput.text) } }
                                    }
                                }
                            }

                            // ---- WI-FI ----
                            Rectangle {
                                width: parent.width; height: netCol.implicitHeight + 24; radius: 18; color: root.colCardInner; border.color: root.colRimSoft
                                Column {
                                    id: netCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 8
                                    RowLayout {
                                        width: parent.width
                                        Text { text: root.netKind; color: root.colText; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }
                                        Item { Layout.fillWidth: true }
                                        Rectangle { Layout.preferredWidth: 56; Layout.preferredHeight: 22; radius: 11; color: "#14FFFFFF"; Text { anchors.centerIn: parent; text: root.wifiScanning ? "..." : "Scan"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Medium } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd(["nmcli", "device", "wifi", "rescan"]); netRefreshDelay.restart(); } } }
                                    }
                                    Text { width: parent.width; elide: Text.ElideRight; text: root.netName + (root.netIp.length > 0 ? ("  ·  " + root.netIp) : ""); color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11 }
                                    Text { visible: root.wifiStatusMsg.length > 0; width: parent.width; elide: Text.ElideRight; text: root.wifiStatusMsg; color: root.wifiStatusMsg.toLowerCase().indexOf("fail") !== -1 ? root.colRed : root.colGreen; font.family: root.uiFont; font.pixelSize: 10 }

                                    Rectangle {
                                        visible: root.wifiPromptSsid.length > 0; width: parent.width; height: 76; radius: 14; color: "#16FFFFFF"
                                        Column {
                                            anchors.fill: parent; anchors.margins: 8; spacing: 6
                                            Text { text: "Password for " + root.wifiPromptSsid; color: root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                            RowLayout {
                                                width: parent.width; spacing: 5
                                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 14; color: "#AA050A12"; border.color: wifiPassInput.activeFocus ? root.colCyan : "#24FFFFFF"; TextInput { id: wifiPassInput; anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; verticalAlignment: TextInput.AlignVCenter; clip: true; echoMode: root.wifiShowPass ? TextInput.Normal : TextInput.Password; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 11; onAccepted: root.connectWifi(root.wifiPromptSsid, wifiPassInput.text) } }
                                                Rectangle { Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14; color: "#18FFFFFF"; Text { anchors.centerIn: parent; text: root.wifiShowPass ? "󰈉" : "󰈈"; color: root.colText; font.family: root.monoFont; font.pixelSize: 12 } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.wifiShowPass = !root.wifiShowPass } }
                                                Rectangle { Layout.preferredWidth: 52; Layout.preferredHeight: 28; radius: 14; color: root.colCyan; Text { anchors.centerIn: parent; text: "Join"; color: "#040A12"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Bold } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.connectWifi(root.wifiPromptSsid, wifiPassInput.text) } }
                                                Rectangle { Layout.preferredWidth: 26; Layout.preferredHeight: 28; radius: 13; color: "#28FFFFFF"; Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 10 } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.wifiPromptSsid = "" } }
                                            }
                                        }
                                    }

                                    Column {
                                        width: parent.width; spacing: 4; visible: root.wifiList.length > 0
                                        Repeater {
                                            model: root.wifiList
                                            Rectangle {
                                                required property var modelData; width: parent.width; height: 30; radius: 15
                                                color: modelData.active ? "#2038E8FF" : (wfMa.containsMouse ? "#14FFFFFF" : "#08FFFFFF")
                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                                                    Text { text: modelData.ssid; color: modelData.active ? "#FFFFFF" : root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: modelData.active ? Font.DemiBold : Font.Normal; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { visible: modelData.secured && !modelData.saved; text: "󰌾"; color: root.colMuted; font.family: root.monoFont; font.pixelSize: 10 }
                                                    Text { text: modelData.signal + "%"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 9 }
                                                }
                                                MouseArea { id: wfMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { if (modelData.active) return; if (modelData.secured && !modelData.saved) { root.wifiPromptSsid = modelData.ssid; wifiPassInput.text = ""; wifiPassInput.forceActiveFocus(); } else root.connectWifi(modelData.ssid, ""); } }
                                            }
                                        }
                                    }
                                }
                            }

                            // ---- BLUETOOTH ----
                            Rectangle {
                                width: parent.width; height: btCol.implicitHeight + 24; radius: 18; color: root.colCardInner; border.color: root.colRimSoft
                                Column {
                                    id: btCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 8
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "Bluetooth"; color: root.colText; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }
                                        Item { Layout.fillWidth: true }
                                        Rectangle { visible: root.btAvailable && root.btPowered; Layout.preferredWidth: 56; Layout.preferredHeight: 22; radius: 11; color: "#14FFFFFF"; Text { anchors.centerIn: parent; text: root.btScanning ? "..." : "Scan"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Medium } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.btScanning = true; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-bt-helper", "scan"]); btScanDone.restart(); } } }
                                    }
                                    Timer { id: btScanDone; interval: 4500; repeat: false; onTriggered: root.refreshBluetooth() }
                                    Text { visible: !root.btAvailable || !root.btPowered || root.btDevices.length === 0; text: !root.btAvailable ? "No Bluetooth adapter detected" : (!root.btPowered ? "Bluetooth is turned off" : "No paired devices yet — click Scan"); width: parent.width; wrapMode: Text.WordWrap; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10 }
                                    Column {
                                        width: parent.width; spacing: 4; visible: root.btAvailable && root.btPowered && root.btDevices.length > 0
                                        Repeater {
                                            model: root.btDevices
                                            Rectangle {
                                                required property var modelData; width: parent.width; height: 30; radius: 15
                                                color: modelData.connected ? "#2234D399" : (btdMa.containsMouse ? "#14FFFFFF" : "#08FFFFFF")
                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                                                    Text { text: modelData.name; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { text: modelData.connected ? "Connected" : "Connect"; color: modelData.connected ? root.colGreen : root.colCyan; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.DemiBold }
                                                }
                                                MouseArea { id: btdMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-bt-helper", modelData.connected ? "disconnect" : "connect", modelData.mac]); btRefreshDelay.restart(); } }
                                            }
                                        }
                                    }
                                }
                            }

                            // ---- SYSTEM & RECOVERY (Holo Toggle · Chimes · E-Stop · Repair) ----
                            RowLayout {
                                width: parent.width; spacing: 6
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 17
                                    color: root.useHoloIcons ? "#2038E8FF" : "#12FFFFFF"
                                    Text { anchors.centerIn: parent; text: root.useHoloIcons ? "󰚀 Holo" : "󰀻 Stock"; color: root.useHoloIcons ? root.colCyan : root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.useHoloIcons = !root.useHoloIcons }
                                }
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 17; color: "#12FFFFFF"
                                    Text { anchors.centerIn: parent; text: root.chimesEnabled ? "󰕾 Chimes" : "󰖁 Muted"; color: root.chimesEnabled ? root.colText : root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.chimesEnabled = !root.chimesEnabled; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", root.chimesEnabled ? "on" : "off"]); if (root.chimesEnabled) root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "click"]); } }
                                }
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 17; color: "#20F43F5E"
                                    Text { anchors.centerIn: parent; text: "󰚦 Stop"; color: "#FDA4AF"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "stop"]) }
                                }
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 17; color: repMa.containsMouse ? "#2838E8FF" : "#12FFFFFF"
                                    Text { anchors.centerIn: parent; text: "󰁪 Repair"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }
                                    MouseArea { id: repMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.settingsOpen = false; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-repair"]); } }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 6) GESTURE GUIDE & CALIBRATION ARENA
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            visible: root.guideOpen
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.guideOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            Item {
                anchors.fill: parent; focus: root.guideOpen
                Keys.onEscapePressed: root.guideOpen = false
                Rectangle { anchors.fill: parent; color: "#C802050A"; MouseArea { anchors.fill: parent; onClicked: root.guideOpen = false } }

                Rectangle {
                    width: Math.min(parent.width - 48, 720)
                    height: Math.min(parent.height - 72, guideCol.implicitHeight + 44)
                    anchors.centerIn: parent; radius: 28; clip: true
                    color: "#F40B111C"; border.color: root.colRim; border.width: 1.2
                    MouseArea { anchors.fill: parent }

                    Flickable {
                        anchors.fill: parent; anchors.margins: 22; contentHeight: guideCol.implicitHeight; contentWidth: width; boundsBehavior: Flickable.StopAtBounds
                        Column {
                            id: guideCol; width: parent.width; spacing: 16

                            RowLayout {
                                width: parent.width
                                Text { text: "Spatial Gesture Guide"; color: root.colText; font.family: root.uiFont; font.pixelSize: 16; font.weight: Font.DemiBold }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    width: 28; height: 28; radius: 14; color: gCloseMa.containsMouse ? "#CCF43F5E" : "#14FFFFFF"
                                    Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11 }
                                    MouseArea { id: gCloseMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.guideOpen = false }
                                }
                            }

                            Grid {
                                columns: 3; rowSpacing: 10; columnSpacing: 10; width: parent.width
                                Repeater {
                                    model: [
                                        { badge: "OPEN HAND",      title: "Move Cursor",  desc: "Glide your palm naturally to steer the pointer.",      col: "#38E8FF" },
                                        { badge: "THUMB + INDEX",  title: "Click & Drag", desc: "Pinch gently to click; hold and move to drag.",        col: "#34D399" },
                                        { badge: "THUMB + MIDDLE", title: "Right-Click",  desc: "Single-hand right-click while index stays raised.",    col: "#A78BFA" },
                                        { badge: "TWO FINGERS",    title: "Scroll",       desc: "Raise index + middle and move up or down.",            col: "#F5B942" },
                                        { badge: "CLOSED FIST",    title: "Pause / Sleep",desc: "Freeze cursor; hold fist 2.5 s to sleep.",             col: "#60A5FA" },
                                        { badge: "TWO PALMS",      title: "Safety Stop",  desc: "Hold both open palms 1.5 s to release everything.",    col: "#F43F5E" }
                                    ]
                                    Rectangle {
                                        required property var modelData
                                        width: (guideCol.width - 20) / 3; height: 90; radius: 18
                                        color: root.colCardInner; border.color: root.colRimSoft
                                        Column {
                                            anchors.fill: parent; anchors.margins: 12; spacing: 4
                                            Text { text: modelData.badge; color: modelData.col; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Bold; font.letterSpacing: 0.8 }
                                            Text { text: modelData.title; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }
                                            Text { width: parent.width; wrapMode: Text.WordWrap; text: modelData.desc; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10 }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                width: parent.width; height: calCol.implicitHeight + 28; radius: 20; color: root.colCardInner; border.color: root.colRimSoft
                                Column {
                                    id: calCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 14; spacing: 12
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "Calibration & Practice"; color: root.colText; font.family: root.uiFont; font.pixelSize: 13; font.weight: Font.DemiBold }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            Layout.preferredWidth: 148; Layout.preferredHeight: 28; radius: 14; color: "#14FFFFFF"
                                            Text { anchors.centerIn: parent; text: root.cmdGesturesOn ? "Swipes: Advanced" : "Mode: Beginner"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "gestures", "toggle"]) }
                                        }
                                    }
                                    Text { width: parent.width; wrapMode: Text.WordWrap; text: root.calibMsg; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11 }
                                    RowLayout {
                                        width: parent.width; spacing: 14
                                        Rectangle {
                                            Layout.preferredWidth: 186; Layout.preferredHeight: 40; radius: 20; color: root.colCyan
                                            Text { anchors.centerIn: parent; text: "Auto-Calibrate"; color: "#040A12"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.Bold }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { if (!calibProc.running) calibProc.running = true; } }
                                        }
                                        Item { Layout.fillWidth: true }
                                        Row {
                                            spacing: 16
                                            Repeater {
                                                model: [ { idx: 1, popped: root.t1Popped }, { idx: 2, popped: root.t2Popped }, { idx: 3, popped: root.t3Popped } ]
                                                Rectangle {
                                                    required property var modelData
                                                    width: 60; height: 60; radius: 30
                                                    scale: ptMa.containsMouse ? 1.14 : 1.0
                                                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }
                                                    color: modelData.popped ? root.colGreen : "#1C38E8FF"
                                                    border.color: modelData.popped ? root.colGreen : "#5538E8FF"
                                                    Text { anchors.centerIn: parent; text: modelData.popped ? "✓" : ("Pop " + modelData.idx); color: modelData.popped ? "#040A12" : "#FFFFFF"; font.family: root.uiFont; font.pixelSize: modelData.popped ? 18 : 11; font.weight: Font.Bold }
                                                    MouseArea { id: ptMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { if (modelData.idx === 1) root.t1Popped = !root.t1Popped; else if (modelData.idx === 2) root.t2Popped = !root.t2Popped; else root.t3Popped = !root.t3Popped; } }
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
    // 7) CLIPBOARD HISTORY DRAWER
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
                anchors.fill: parent; focus: root.clipOpen
                Keys.onEscapePressed: root.clipOpen = false
                Rectangle { anchors.fill: parent; color: "#7802050A"; MouseArea { anchors.fill: parent; onClicked: root.clipOpen = false } }

                Rectangle {
                    width: 400; height: Math.min(parent.height - 96, Math.max(180, clipCol.implicitHeight + 40))
                    anchors.top: parent.top; anchors.right: parent.right; anchors.topMargin: 58; anchors.rightMargin: 18
                    radius: 26; clip: true; color: "#F20B111C"; border.color: root.colRim; border.width: 1.2
                    MouseArea { anchors.fill: parent }

                    Flickable {
                        anchors.fill: parent; anchors.margins: 20; contentHeight: clipCol.implicitHeight; contentWidth: width; boundsBehavior: Flickable.StopAtBounds
                        Column {
                            id: clipCol; width: parent.width; spacing: 10
                            RowLayout {
                                width: parent.width
                                Text { text: "Clipboard"; color: root.colText; font.family: root.uiFont; font.pixelSize: 14; font.weight: Font.DemiBold }
                                Item { Layout.fillWidth: true }
                                Rectangle { visible: root.clipItems.length > 0; Layout.preferredWidth: 64; Layout.preferredHeight: 24; radius: 12; color: "#20F43F5E"; Text { anchors.centerIn: parent; text: "Clear"; color: "#FDA4AF"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-clip-helper", "wipe"]); root.clipItems = []; } } }
                                Rectangle { Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 13; color: "#14FFFFFF"; Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11 } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.clipOpen = false } }
                            }
                            Text { visible: root.clipItems.length === 0; width: parent.width; wrapMode: Text.WordWrap; text: "Copied text and screenshots appear here automatically."; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11 }
                            Repeater {
                                model: root.clipItems
                                Rectangle {
                                    required property var modelData; width: parent.width; height: 38; radius: 15
                                    color: clMa.containsMouse ? "#1E38E8FF" : "#0DFFFFFF"
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 8
                                        Text { text: modelData.is_image ? "󰋩" : "󰆏"; color: modelData.is_image ? root.colPurple : root.colCyan; font.family: root.monoFont; font.pixelSize: 13 }
                                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.preview; color: root.colText; font.family: root.uiFont; font.pixelSize: 11 }
                                        Rectangle { Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 11; color: delClMa.containsMouse ? "#CCF43F5E" : "#18FFFFFF"; Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 9 } MouseArea { id: delClMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-clip-helper", "delete", String(modelData.id)]); clipDelRefresh.restart(); } } }
                                    }
                                    MouseArea { id: clMa; anchors.fill: parent; anchors.rightMargin: 34; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-clip-helper", "copy", String(modelData.id)]); root.clipOpen = false; } }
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
    // 7B) ENCRYPTED PERSONAL VAULT MODAL (gocryptfs)
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            visible: root.vaultOpen
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.vaultOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            Item {
                anchors.fill: parent; focus: root.vaultOpen
                Keys.onEscapePressed: root.vaultOpen = false
                Rectangle { anchors.fill: parent; color: "#C202050A"; MouseArea { anchors.fill: parent; onClicked: root.vaultOpen = false } }

                Rectangle {
                    width: 440; height: vCol.implicitHeight + 48; anchors.centerIn: parent; radius: 28
                    color: "#F50B111C"; border.color: root.vaultMounted ? "#6634D399" : root.colRim; border.width: 1.2
                    MouseArea { anchors.fill: parent }

                    Column {
                        id: vCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 24; spacing: 14
                        RowLayout {
                            width: parent.width
                            Text { text: root.vaultMounted ? "Encrypted Vault · Open" : (root.vaultInitialized ? "Unlock Encrypted Vault" : "Create Encrypted Vault"); color: root.vaultMounted ? root.colGreen : root.colText; font.family: root.uiFont; font.pixelSize: 15; font.weight: Font.DemiBold }
                            Item { Layout.fillWidth: true }
                            Rectangle { width: 28; height: 28; radius: 14; color: "#14FFFFFF"; Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11 } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.vaultOpen = false } }
                        }
                        Text {
                            width: parent.width; wrapMode: Text.WordWrap
                            text: root.vaultMounted ? "Your AES-256-GCM encrypted ~/Vault is unlocked. It auto-locks whenever you lock your screen." : (root.vaultInitialized ? "Enter your passphrase to decrypt and open ~/Vault." : "Choose a strong passphrase (6+ characters) to create your encrypted ~/Vault.")
                            color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11
                        }
                        Text {
                            visible: root.vaultStatusMsg.length > 0; width: parent.width; wrapMode: Text.WordWrap; text: root.vaultStatusMsg
                            color: (root.vaultStatusMsg.toLowerCase().indexOf("wrong") !== -1 || root.vaultStatusMsg.toLowerCase().indexOf("fail") !== -1 || root.vaultStatusMsg.toLowerCase().indexOf("at least") !== -1 || root.vaultStatusMsg.toLowerCase().indexOf("match") !== -1) ? root.colRed : root.colGreen
                            font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold
                        }

                        RowLayout {
                            visible: root.vaultMounted; width: parent.width; spacing: 10
                            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 40; radius: 20; color: root.colCyan; Text { anchors.centerIn: parent; text: "Open ~/Vault"; color: "#040A12"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.Bold } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.vaultOpen = false; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-vault-helper", "open"]); } } }
                            Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 40; radius: 20; color: "#28F43F5E"; Text { anchors.centerIn: parent; text: "Lock Now"; color: "#FDA4AF"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.Bold } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.lockVaultNow() } }
                        }

                        Column {
                            visible: !root.vaultMounted; width: parent.width; spacing: 10
                            RowLayout {
                                width: parent.width; spacing: 6
                                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 40; radius: 20; color: "#0EFFFFFF"; border.color: vPass1.activeFocus ? root.colCyan : root.colRim; TextInput { id: vPass1; anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 14; verticalAlignment: TextInput.AlignVCenter; clip: true; echoMode: root.vaultShowPass ? TextInput.Normal : TextInput.Password; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 12; onAccepted: { if (!root.vaultInitialized) vPass2.forceActiveFocus(); else { const p = vPass1.text; vPass1.text = ""; root.runVaultWithPass("unlock", p); } } Text { visible: vPass1.text.length === 0; text: root.vaultInitialized ? "Vault passphrase..." : "New passphrase (6+ chars)..."; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter } } }
                                Rectangle { Layout.preferredWidth: 40; Layout.preferredHeight: 40; radius: 20; color: "#14FFFFFF"; Text { anchors.centerIn: parent; text: root.vaultShowPass ? "󰈉" : "󰈈"; color: root.colText; font.family: root.monoFont; font.pixelSize: 14 } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.vaultShowPass = !root.vaultShowPass } }
                            }
                            Rectangle {
                                visible: !root.vaultInitialized; width: parent.width; height: 40; radius: 20; color: "#0EFFFFFF"; border.color: vPass2.activeFocus ? root.colCyan : root.colRim
                                TextInput { id: vPass2; anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 14; verticalAlignment: TextInput.AlignVCenter; clip: true; echoMode: root.vaultShowPass ? TextInput.Normal : TextInput.Password; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 12; onAccepted: { if (vPass1.text !== vPass2.text) { root.vaultStatusMsg = "Passphrases do not match"; return; } const p = vPass1.text; vPass1.text = ""; vPass2.text = ""; root.runVaultWithPass("init", p); } Text { visible: vPass2.text.length === 0; text: "Confirm new passphrase..."; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter } }
                            }
                            Rectangle {
                                width: parent.width; height: 42; radius: 21; color: root.colGreen
                                Text { anchors.centerIn: parent; text: root.vaultInitialized ? "Unlock & Open ~/Vault" : "Encrypt & Create ~/Vault"; color: "#040A12"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.Bold }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!root.vaultInitialized) {
                                            if (vPass1.text.length < 6) { root.vaultStatusMsg = "Use at least 6 characters"; return; }
                                            if (vPass1.text !== vPass2.text) { root.vaultStatusMsg = "Passphrases do not match"; return; }
                                            const p = vPass1.text; vPass1.text = ""; vPass2.text = ""; root.runVaultWithPass("init", p);
                                        } else {
                                            const p = vPass1.text; vPass1.text = ""; root.runVaultWithPass("unlock", p);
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
    // 8) SUBTLE LIVE GESTURE CALLOUT PILL
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { bottom: true }
            margins { bottom: 72 }
            implicitWidth: 300; implicitHeight: 34
            visible: !root.launcherOpen && !root.settingsOpen && !root.clipOpen && !root.guideOpen && !root.vaultOpen && (
                  root.jarvisState === "STOPPED"
                  || (root.jarvisState === "AWAKE" && (root.jarvisMode === "PINCH" || root.jarvisMode === "RPINCH" || root.jarvisMode === "SCROLL" || root.jarvisMode === "PAUSED" || root.jarvisMsg.length > 0))
            )
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            Rectangle {
                anchors.fill: parent; radius: 17; color: "#E60B111C"; border.color: root.statusDotColor; border.width: 1
                Row {
                    anchors.centerIn: parent; spacing: 8
                    Rectangle { width: 7; height: 7; radius: 3.5; anchors.verticalCenter: parent.verticalCenter; color: root.statusDotColor }
                    Text { text: root.jarvisState === "STOPPED" ? "Emergency Stop Active" : root.friendlyHandLabel; color: root.colText; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }
                    Text { visible: root.jarvisMsg.length > 0 && root.jarvisState !== "STOPPED"; text: "·  " + root.jarvisMsg; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11 }
                }
            }
        }
    }
}
JARVIS_QML_V70_EOF

echo "[5/5] Ensuring VBoxClient clipboard persistence & reloading Sway/Quickshell live..."
if [[ -f "$HOME/.config/sway/config" ]]; then
  sed -i 's/pkill -f VBoxClient/pkill -x VBoxClient/g' "$HOME/.config/sway/config"
  sed -i "s|wallpaper\.png|wallpaper_v7.png|g" "$HOME/.config/sway/config" 2>/dev/null || true
fi

if [[ -n "${SWAYSOCK:-}" ]]; then
  pkill -x quickshell 2>/dev/null || true
  sleep 0.2
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v7.0 // 'SPATIAL LUXURY' REDESIGN APPLIED!"
echo "  * Rich abstract 3D silk-aurora dark-glass wallpaper (no logo)"
echo "  * Separated floating top-bar glass islands + live bottom dock"
echo "  * Left spatial widgets: Hero Clock, CPU/RAM/VOL rings & Privacy"
echo "  * Right smartwatch honeycomb: Matte-glass orbs + fixed Sound icon"
echo "=============================================================="
