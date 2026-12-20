#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v6.0 // "OBSIDIAN SPATIAL" COMPLETE FUTURISTIC VISUAL REVAMP
#
# Replaces the flat neon wireframe UI with a cinematic, modern spatial OS look
# while keeping 100% of Phases 1-5B (AppArmor, USBGuard, Encrypted Vault,
# Spy Watchdog, Go Dark, Dynamic Radial Hub, Running Dock, Gestures) intact:
#   1. Installs Inter modern UI font + fetches Orbitron futuristic display font
#   2. Generates a multi-pass optical-bloom 1080p Obsidian Spatial wallpaper
#      (also updates Login Screen & Swaylock wallpaper automatically!)
#   3. Deploys Quickshell v6.0 "Obsidian Spatial Glass" HUD:
#        - Volumetric dark-glass floating top bar & dock (zero rainbow borders!)
#        - Multi-pass optical bloom Holographic Core + radar sweep + hover tether
#        - 3D glassmorphic smartwatch desktop orbs with specular light sheen
#        - Unified Obsidian Glass Control Center, Radial Hub, Guide & Vault
#   4. Refines Sway window chrome, Mako notifications, Foot terminal & ReGreet CSS
# ==============================================================================
set -euo pipefail

JARVIS_HOME="$HOME/.jarvis-os"
JARVIS_DATA="$HOME/.local/share/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"
FONT_DIR="$HOME/.local/share/fonts/jarvis"

echo ""
echo "=============================================================="
echo "   J.A.R.V.I.S  O S  v6.0  //  OBSIDIAN SPATIAL REVAMP        "
echo "=============================================================="
echo ""

mkdir -p "$JARVIS_DATA" "$QS_DIR" "$FONT_DIR"

echo "[1/5] Installing modern geometric OS typography (Inter + Orbitron)..."
sudo pacman -S --noconfirm --needed inter-font fontconfig

# Fetch Orbitron futuristic display font (graceful fallback to Inter if offline)
if [[ ! -f "$FONT_DIR/Orbitron-Bold.ttf" ]]; then
  curl -fsSL "https://github.com/google/fonts/raw/main/ofl/orbitron/Orbitron%5Bwght%5D.ttf" \
    -o "$FONT_DIR/Orbitron-Bold.ttf" 2>/dev/null || rm -f "$FONT_DIR/Orbitron-Bold.ttf"
fi
fc-cache -f >/dev/null 2>&1 || true

echo "[2/5] Rendering multi-pass optical-bloom Obsidian Spatial wallpaper (1920x1080)..."
PY_BIN="$JARVIS_HOME/venv/bin/python"
[[ -x "$PY_BIN" ]] || PY_BIN="python3"

"$PY_BIN" - <<'WALL_PY_EOF'
import math, os
import cv2
import numpy as np

W, H = 1920, 1080
cx, cy = W // 2, H // 2
yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
nx = (xx - cx) / (W * 0.5)
ny = (yy - cy) / (H * 0.5)
dist = np.sqrt(nx * nx + ny * ny)

core_glow = np.exp(-(dist * dist) * 2.2)
top_aura  = np.exp(-(((nx) ** 2) * 1.4 + ((ny + 0.75) ** 2) * 2.4))
side_aura = np.exp(-(((nx - 0.65) ** 2) * 2.0 + ((ny - 0.35) ** 2) * 2.5))

base = np.zeros((H, W, 3), dtype=np.float32)
base[:, :, 0] = 12.0 + 36.0 * core_glow + 22.0 * top_aura + 14.0 * side_aura
base[:, :, 1] = 7.0  + 24.0 * core_glow + 14.0 * top_aura + 8.0  * side_aura
base[:, :, 2] = 4.0  + 10.0 * core_glow + 5.0  * top_aura + 4.0  * side_aura

# Micro-dot constellation matrix
dot_layer = np.zeros((H, W, 3), dtype=np.float32)
for y in range(36, H, 48):
    for x in range(36, W, 48):
        d_pt = math.hypot((x - cx) / 960.0, (y - cy) / 540.0)
        alpha = max(0.0, 0.24 - d_pt * 0.16)
        if alpha > 0.01:
            dot_layer[y, x] = (255.0 * alpha, 210.0 * alpha, 90.0 * alpha)
base += dot_layer

glow_src = np.zeros((H, W, 3), dtype=np.float32)
sharp    = np.zeros((H, W, 3), dtype=np.float32)

ice_cyan   = (255.0, 232.0, 56.0)   # #38E8FF
deep_az    = (233.0, 165.0, 14.0)   # #0EA5E9
stark_gold = (66.0, 185.0, 245.0)   # #F5B942

cv2.circle(sharp, (cx, cy), 340, (90, 68, 22), 1, cv2.LINE_AA)
cv2.circle(sharp, (cx, cy), 286, (120, 92, 28), 1, cv2.LINE_AA)

for a0, a1, r, col, th in (
    (-55, 42, 314, ice_cyan, 3),
    (125, 222, 314, ice_cyan, 3),
    (58, 108, 314, stark_gold, 2),
    (240, 288, 314, deep_az, 2),
    (-18, 72, 244, deep_az, 2),
    (165, 255, 244, ice_cyan, 2),
):
    cv2.ellipse(sharp, (cx, cy), (r, r), 0, a0, a1, col, th, cv2.LINE_AA)
    cv2.ellipse(glow_src, (cx, cy), (r, r), 0, a0, a1, col, th + 3, cv2.LINE_AA)

for i in range(72):
    ang = math.radians(i * 5)
    major = (i % 6 == 0)
    r1 = 256 if major else 264
    r2 = 278
    p1 = (int(cx + r1 * math.cos(ang)), int(cy + r1 * math.sin(ang)))
    p2 = (int(cx + r2 * math.cos(ang)), int(cy + r2 * math.sin(ang)))
    col = ice_cyan if major else (95, 72, 22)
    cv2.line(sharp, p1, p2, col, 2 if major else 1, cv2.LINE_AA)
    if major:
        cv2.line(glow_src, p1, p2, ice_cyan, 3, cv2.LINE_AA)

cv2.circle(sharp, (cx, cy), 192, ice_cyan, 2, cv2.LINE_AA)
cv2.circle(glow_src, (cx, cy), 192, ice_cyan, 5, cv2.LINE_AA)
cv2.circle(sharp, (cx, cy), 156, (100, 82, 30), 1, cv2.LINE_AA)
cv2.ellipse(sharp, (cx, cy), (168, 168), 0, 200, 325, stark_gold, 2, cv2.LINE_AA)
cv2.ellipse(glow_src, (cx, cy), (168, 168), 0, 200, 325, stark_gold, 4, cv2.LINE_AA)

cv2.line(sharp, (cx - 520, cy), (cx - 355, cy), (85, 68, 24), 1, cv2.LINE_AA)
cv2.line(sharp, (cx + 355, cy), (cx + 520, cy), (85, 68, 24), 1, cv2.LINE_AA)
cv2.circle(sharp, (cx - 355, cy), 3, ice_cyan, -1, cv2.LINE_AA)
cv2.circle(sharp, (cx + 355, cy), 3, ice_cyan, -1, cv2.LINE_AA)

bloom_tight = cv2.GaussianBlur(glow_src, (0, 0), sigmaX=7.5, sigmaY=7.5)
bloom_wide  = cv2.GaussianBlur(glow_src, (0, 0), sigmaX=26.0, sigmaY=26.0)
final = base + bloom_wide * 0.55 + bloom_tight * 0.65 + sharp * 0.92
vig = np.clip(1.0 - (dist ** 2.6) * 0.35, 0.55, 1.0)[:, :, None]
final = np.clip(final * vig, 0, 255).astype(np.uint8)

out = os.path.expanduser("~/.local/share/jarvis/wallpaper.png")
cv2.imwrite(out, final)
print("      Saved bloom wallpaper:", out)
WALL_PY_EOF

if [[ -d /usr/share/jarvis-os ]]; then
  sudo cp "$JARVIS_DATA/wallpaper.png" /usr/share/jarvis-os/wallpaper.png
  sudo chmod 644 /usr/share/jarvis-os/wallpaper.png
fi

echo "[3/5] Deploying Quickshell v6.0 'Obsidian Spatial' HUD -> $QS_DIR/shell.qml..."
cat <<'JARVIS_QML_EOF' > "$QS_DIR/shell.qml"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// ============================================================================
//  J.A.R.V.I.S  O S  v6.0  //  "OBSIDIAN SPATIAL" FUTURISTIC REVAMP
//  - Frosted Obsidian Glass & Volumetric Ice-Cyan / Stark-Gold Aesthetic
//  - Zero garish rainbow neon borders; clean Inter + Orbitron typography
//  - Multi-layered Optical Bloom Holographic Core + Radar Sweep + Live Tether
//  - 3D Spatial Glass Smartwatch Honeycomb Orbs on Desktop & Radial App Hub
//  - Sleek Floating Obsidian Top Bar, Running-Apps Glass Dock, Quick Settings,
//    6-Shield Privacy Fortress (AppArmor/USBGuard/Firewall/DoT/MAC/Zero-Keylog),
//    Encrypted ~/Vault Modal, Clipboard Drawer, and Gesture Calibration Arena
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

    // ---- Desktop Smartwatch Honeycomb & Hover Tether State ----
    property bool showDesktopApps: true
    property bool chimesEnabled: true
    property bool privacyDark: false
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
    readonly property string runtimeDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/jarvis"

    property var desktopApps: []
    property string desktopHoverTitle: ""
    property string desktopHoverDesc: ""
    property color desktopHoverCol: colCyan
    property real hoverTetherX: -1
    property real hoverTetherY: -1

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
    property color hoveredColor: colCyan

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

    // ---- System, Windows, Battery, Audio, Display, Cameras & Clipboard State ----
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
    property string clockDate: "--- -- ---"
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
    //  OBSIDIAN SPATIAL DESIGN TOKENS (Luxury Dark Glass + Ice Cyan + Stark Gold)
    // ========================================================================
    readonly property color colVoid: "#04070D"
    readonly property color colGlassTop: "#E8101A2B"
    readonly property color colGlassBot: "#F0070C15"
    readonly property color colCardBg: "#12A8D8FF"
    readonly property color colCardSub: "#0BFFFFFF"
    readonly property color colRim: "#22FFFFFF"
    readonly property color colRimHover: "#7538E8FF"
    readonly property color colSheen: "#1EFFFFFF"
    readonly property color colCyan: "#38E8FF"
    readonly property color colAzure: "#0EA5E9"
    readonly property color colGold: "#F5B942"
    readonly property color colGreen: "#34D399"
    readonly property color colRed: "#F43F5E"
    readonly property color colPurple: "#A78BFA"
    readonly property color colText: "#F1F7FF"
    readonly property color colMuted: "#7E97AE"
    readonly property color colDim: "#4A6175"

    readonly property string displayFont: "Orbitron"
    readonly property string uiFont: "Inter"
    readonly property string monoFont: "JetBrainsMono Nerd Font"

    readonly property color statusDotColor: {
        if (privacyDark || jarvisState === "DARK") return colRed;
        if (jarvisState === "STOPPED") return colRed;
        if (!jarvisCamOk) return "#5A7287";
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
        { id: "pavucontrol",     name: "Sound",   icon: "󰕾", iconName: "multimedia-volume-control", desc: "Audio & microphone mixer",          col: "#F5B942", cmd: ["pavucontrol"] }
    ]

    readonly property var junkKeywords: [
        "lstopo", "qdbus", "designer", "assistant", "linguist", "foot-server",
        "avahi", "bssh", "bvnc", "qv4l2", "qvidcap", "qt6ct", "qt5ct", "cmake",
        "uuctl", "icon browser", "hardware locality", "kuserfeedback",
        "drkonqi", "kwallet", "polkit", "xdg", "welcome", "eos-", "reflector",
        "calamares", "gparted", "xterm", "uxterm", "discover notifier", "appstream"
    ]

    readonly property var ringPalette: [
        "#38E8FF", "#0EA5E9", "#34D399", "#A78BFA", "#F5B942", "#60A5FA"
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
            const col = root.ringPalette[out.length % root.ringPalette.length];
            out.push({
                id: idLow,
                name: nm.length > 10 ? nm.slice(0, 9) + "…" : nm,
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
            root.hoveredColor = root.colCyan;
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
                    root.calibMsg = d.ok ? ("Calibrated! Optimal palm scale saved (" + Number(d.owner_palm).toFixed(3) + "). Practice popping the 3 glass orbs below.") : (d.message || "Hold your hand in camera view first");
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
        onLoaded: {
            const url = droidcamFile.text().trim();
            if (url.indexOf("http") === 0) root.savedDroidcam = url;
        }
    }

    FileView {
        id: appsToggleFile; path: root.runtimeDir + "/apps_toggle"
        onLoaded: {
            const tok = appsToggleFile.text().trim();
            if (!tok) return;
            if (root.lastAppsToken === "") root.lastAppsToken = tok;
            else if (tok !== root.lastAppsToken) { root.lastAppsToken = tok; root.openAppsHub(); }
        }
    }
    FileView {
        id: settingsToggleFile; path: root.runtimeDir + "/settings_toggle"
        onLoaded: {
            const tok = settingsToggleFile.text().trim();
            if (!tok) return;
            if (root.lastSettingsToken === "") root.lastSettingsToken = tok;
            else if (tok !== root.lastSettingsToken) { root.lastSettingsToken = tok; root.openQuickSettings(); }
        }
    }
    FileView {
        id: clipToggleFile; path: root.runtimeDir + "/clip_toggle"
        onLoaded: {
            const tok = clipToggleFile.text().trim();
            if (!tok) return;
            if (root.lastClipToken === "") root.lastClipToken = tok;
            else if (tok !== root.lastClipToken) { root.lastClipToken = tok; root.openClipboardDrawer(); }
        }
    }
    FileView {
        id: guideToggleFile; path: root.runtimeDir + "/guide_toggle"
        onLoaded: {
            const tok = guideToggleFile.text().trim();
            if (!tok) return;
            if (root.lastGuideToken === "") root.lastGuideToken = tok;
            else if (tok !== root.lastGuideToken) { root.lastGuideToken = tok; root.openGestureGuide(); }
        }
    }
    FileView {
        id: vaultToggleFile; path: root.runtimeDir + "/vault_toggle"
        onLoaded: {
            const tok = vaultToggleFile.text().trim();
            if (!tok) return;
            if (root.lastVaultToken === "") root.lastVaultToken = tok;
            else if (tok !== root.lastVaultToken) { root.lastVaultToken = tok; root.openVaultModal(); }
        }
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
    Process {
        id: deskAppsProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-desktop-apps", "list"]
        stdout: StdioCollector { onStreamFinished: { try { const d = JSON.parse(this.text.trim()); if (Array.isArray(d.apps)) root.desktopApps = d.apps; } catch (err) {} } }
    }
    function refreshDesktopApps() { if (!deskAppsProc.running) deskAppsProc.running = true; }
    Timer { id: deskRefreshDelay; interval: 220; repeat: false; onTriggered: root.refreshDesktopApps() }

    Process {
        id: camListProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-cameras-helper"]
        stdout: StdioCollector { onStreamFinished: { try { const d = JSON.parse(this.text.trim()); if (Array.isArray(d.cameras) && d.cameras.length > 0) root.detectedCameras = d.cameras; } catch (err) {} } }
    }
    function refreshCameras() { if (!camListProc.running) camListProc.running = true; }

    Process {
        id: soundStateProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "status"]
        stdout: StdioCollector { onStreamFinished: { try { const d = JSON.parse(this.text.trim()); if (d.enabled !== undefined) root.chimesEnabled = Boolean(d.enabled); } catch (err) {} } }
    }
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
        id: usbGuardProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "status"]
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
        id: vaultStatusProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-vault-helper", "status"]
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
        id: vaultActionProc
        stdinEnabled: true
        onStarted: {
            if (root.pendingVaultPw.length > 0) {
                vaultActionProc.write(root.pendingVaultPw + "\n");
                root.pendingVaultPw = "";
            }
        }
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
                } catch (err) {
                    root.vaultStatusMsg = "Vault action failed";
                }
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
        onTriggered: {
            root.refreshSpyWatchdog();
            root.refreshUsbGuard();
            root.refreshVault();
        }
    }

    Timer {
        interval: 1000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: {
            const now = new Date();
            const pad = (n) => (n < 10 ? "0" + n : "" + n);
            const days = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"];
            const mons = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"];
            root.clockTime = pad(now.getHours()) + ":" + pad(now.getMinutes());
            root.clockDate = days[now.getDay()] + " " + pad(now.getDate()) + " " + mons[now.getMonth()];
        }
    }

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
                    } else root.hasBattery = false;
                    try {
                        const wlist = JSON.parse(parts.slice(7).join("|"));
                        if (Array.isArray(wlist)) root.openWindows = wlist;
                    } catch (err) {}
                }
            }
        }
    }
    Timer { interval: 600; running: true; repeat: true; triggeredOnStart: true; onTriggered: { if (!sysProc.running) sysProc.running = true; } }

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
        interval: 5000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: {
            if (!netProc.running) netProc.running = true;
            if (root.desktopApps.length === 0) root.refreshDesktopApps();
            if (root.settingsOpen) { refreshBluetooth(); refreshAudioSinks(); refreshDisplay(); }
        }
    }

    // ========================================================================
    // 1) CINEMATIC HOLOGRAPHIC DESKTOP CORE + 3D GLASS SMARTWATCH HONEYCOMB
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

            Canvas {
                id: hudCanvas
                anchors.fill: parent
                property real phase: 0.0

                Timer {
                    interval: 50
                    running: !root.hasVisibleWindows && !root.launcherOpen && !root.settingsOpen && !root.clipOpen && !root.guideOpen && !root.vaultOpen
                    repeat: true
                    onTriggered: {
                        hudCanvas.phase = (hudCanvas.phase + 0.020) % (Math.PI * 2);
                        hudCanvas.requestPaint();
                    }
                }

                onPaint: {
                    const ctx = getContext("2d");
                    const w = width, h = height;
                    const cx = w * 0.5, cy = h * 0.50;
                    ctx.reset();

                    // --- A. Volumetric Obsidian-Midnight Atmospheric Backdrop ---
                    const bg = ctx.createRadialGradient(cx, cy * 0.94, 24, cx, cy, Math.max(w, h) * 0.72);
                    bg.addColorStop(0.0, "#10253D");
                    bg.addColorStop(0.32, "#081424");
                    bg.addColorStop(0.70, "#050A13");
                    bg.addColorStop(1.0, "#020408");
                    ctx.fillStyle = bg;
                    ctx.fillRect(0, 0, w, h);

                    // Subtle top-center ambient sky-glow (gives depth behind floating top bar)
                    const topGlow = ctx.createRadialGradient(cx, 0, 10, cx, 0, w * 0.42);
                    topGlow.addColorStop(0.0, "rgba(56, 232, 255, 0.09)");
                    topGlow.addColorStop(1.0, "rgba(56, 232, 255, 0.0)");
                    ctx.fillStyle = topGlow;
                    ctx.fillRect(0, 0, w, h * 0.4);

                    // --- B. Micro-Dot Constellation Matrix (replaces clunky square grid) ---
                    ctx.fillStyle = "rgba(140, 210, 255, 0.09)";
                    const step = 48;
                    for (let x = 24; x < w; x += step) {
                        for (let y = 24; y < h; y += step) {
                            ctx.fillRect(x, y, 1.3, 1.3);
                        }
                    }

                    const R = Math.min(w, h) * (root.showDesktopApps ? 0.22 : 0.27);
                    const active = (root.jarvisState === "AWAKE" && root.jarvisCamOk);

                    // --- C. Soft Volumetric Core Aura ---
                    const coreAura = ctx.createRadialGradient(cx, cy, R * 0.15, cx, cy, R * 1.48);
                    coreAura.addColorStop(0.0, active ? "rgba(56, 232, 255, 0.16)" : "rgba(14, 165, 233, 0.09)");
                    coreAura.addColorStop(0.55, "rgba(14, 165, 233, 0.04)");
                    coreAura.addColorStop(1.0, "rgba(0, 0, 0, 0.0)");
                    ctx.fillStyle = coreAura;
                    ctx.beginPath(); ctx.arc(cx, cy, R * 1.48, 0, Math.PI * 2); ctx.fill();

                    // Helper to paint multi-pass simulated optical bloom arcs
                    function bloomArc(radius, a0, a1, rC, gC, bC, lw, intensity) {
                        ctx.lineCap = "round";
                        ctx.strokeStyle = "rgba(" + rC + "," + gC + "," + bC + "," + (0.10 * intensity) + ")";
                        ctx.lineWidth = lw + 10;
                        ctx.beginPath(); ctx.arc(0, 0, radius, a0, a1); ctx.stroke();

                        ctx.strokeStyle = "rgba(" + rC + "," + gC + "," + bC + "," + (0.24 * intensity) + ")";
                        ctx.lineWidth = lw + 4;
                        ctx.beginPath(); ctx.arc(0, 0, radius, a0, a1); ctx.stroke();

                        ctx.strokeStyle = "rgba(" + rC + "," + gC + "," + bC + "," + (0.90 * intensity) + ")";
                        ctx.lineWidth = lw;
                        ctx.beginPath(); ctx.arc(0, 0, radius, a0, a1); ctx.stroke();
                    }

                    // --- D. Subtle Rotating Radar Scanner Cone inside Core ---
                    ctx.save();
                    ctx.translate(cx, cy);
                    ctx.rotate(phase * 0.85);
                    for (let s = 0; s < 10; s++) {
                        const a0 = -s * 0.065;
                        const a1 = a0 + 0.07;
                        const alpha = (1.0 - s / 10.0) * (active ? 0.075 : 0.04);
                        ctx.fillStyle = "rgba(56, 232, 255, " + alpha + ")";
                        ctx.beginPath();
                        ctx.moveTo(0, 0);
                        ctx.arc(0, 0, R * 0.94, a0, a1);
                        ctx.closePath();
                        ctx.fill();
                    }
                    ctx.restore();

                    // --- E. Precision 72-Tick Vernier Dial & Luminous Orbital Segments ---
                    ctx.save();
                    ctx.translate(cx, cy);
                    ctx.rotate(phase * 0.35);

                    // Hairline outer guide track
                    ctx.strokeStyle = "rgba(120, 200, 255, 0.14)";
                    ctx.lineWidth = 1;
                    ctx.beginPath(); ctx.arc(0, 0, R * 1.18, 0, Math.PI * 2); ctx.stroke();

                    // 72 precision vernier ticks
                    for (let i = 0; i < 72; i++) {
                        const a = (i / 72) * Math.PI * 2;
                        const major = (i % 6 === 0);
                        const r1 = major ? R * 0.94 : R * 0.985;
                        const r2 = R * 1.045;
                        ctx.strokeStyle = major ? "rgba(56, 232, 255, 0.65)" : "rgba(126, 170, 205, 0.18)";
                        ctx.lineWidth = major ? 1.8 : 1;
                        ctx.beginPath();
                        ctx.moveTo(Math.cos(a) * r1, Math.sin(a) * r1);
                        ctx.lineTo(Math.cos(a) * r2, Math.sin(a) * r2);
                        ctx.stroke();
                    }

                    // Bloomed outer holographic segments
                    const bInt = active ? 1.0 : 0.65;
                    bloomArc(R * 1.11, -0.75, 0.62, 56, 232, 255, 2.2, bInt);
                    bloomArc(R * 1.11, 2.38, 3.72, 56, 232, 255, 2.2, bInt);
                    bloomArc(R * 1.11, 1.05, 1.88, 245, 185, 66, 1.8, 0.85);
                    ctx.restore();

                    // --- F. Counter-Rotating Inner Gyro Ring ---
                    ctx.save();
                    ctx.translate(cx, cy);
                    ctx.rotate(-phase * 0.72);
                    ctx.strokeStyle = "rgba(255, 255, 255, 0.08)";
                    ctx.lineWidth = 1;
                    ctx.beginPath(); ctx.arc(0, 0, R * 0.76, 0, Math.PI * 2); ctx.stroke();

                    bloomArc(R * 0.82, 0.2, 1.95, 14, 165, 233, 1.8, bInt);
                    bloomArc(R * 0.82, 3.55, 5.10, 56, 232, 255, 1.6, bInt);
                    bloomArc(R * 0.67, 2.1, 3.35, 245, 185, 66, 1.4, 0.75);
                    ctx.restore();

                    // --- G. Live Pinch Progress Energy Ring ---
                    if (root.jarvisPinch > 0.05) {
                        ctx.save();
                        ctx.translate(cx, cy);
                        bloomArc(R * 0.90, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * root.jarvisPinch, 52, 211, 153, 3.0, 1.0);
                        ctx.restore();
                    }

                    // --- H. Orbital Wing Guide Curves + Luminous Hover Tether Beam ---
                    if (root.showDesktopApps) {
                        ctx.strokeStyle = "rgba(56, 232, 255, 0.09)";
                        ctx.lineWidth = 1.2;
                        ctx.beginPath(); ctx.arc(cx, cy, R * 1.66, Math.PI * 0.70, Math.PI * 1.30); ctx.stroke();
                        ctx.beginPath(); ctx.arc(cx, cy, R * 1.66, -Math.PI * 0.30, Math.PI * 0.30); ctx.stroke();

                        // Subtle glowing tether line from hovered desktop orb to the core!
                        if (root.hoverTetherX > 0 && root.hoverTetherY > 0) {
                            const ang = Math.atan2(root.hoverTetherY - cy, root.hoverTetherX - cx);
                            const sx = cx + Math.cos(ang) * (R * 1.12);
                            const sy = cy + Math.sin(ang) * (R * 1.12);
                            const tGrad = ctx.createLinearGradient(sx, sy, root.hoverTetherX, root.hoverTetherY);
                            tGrad.addColorStop(0.0, "rgba(56, 232, 255, 0.65)");
                            tGrad.addColorStop(1.0, "rgba(56, 232, 255, 0.05)");
                            ctx.strokeStyle = tGrad;
                            ctx.lineWidth = 1.6;
                            ctx.beginPath(); ctx.moveTo(sx, sy); ctx.lineTo(root.hoverTetherX, root.hoverTetherY); ctx.stroke();
                            ctx.fillStyle = "rgba(56, 232, 255, 0.95)";
                            ctx.beginPath(); ctx.arc(sx, sy, 3.2, 0, Math.PI * 2); ctx.fill();
                        }
                    }

                    // --- I. Minimal Corner Optical Reticles (subtle architectural framing) ---
                    ctx.strokeStyle = "rgba(180, 225, 255, 0.14)";
                    ctx.lineWidth = 1.2;
                    const m = 24, L = 18;
                    const pts = [[m, 64, 1, 1], [w - m, 64, -1, 1], [m, h - m, 1, -1], [w - m, h - m, -1, -1]];
                    for (let i = 0; i < pts.length; i++) {
                        const [px, py, dx, dy] = pts[i];
                        ctx.beginPath(); ctx.moveTo(px + dx * L, py); ctx.lineTo(px, py); ctx.lineTo(px, py + dy * L); ctx.stroke();
                    }
                }
            }

            // --- Center Holographic Typography Core ---
            Column {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 2
                spacing: 8
                z: 5

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.desktopHoverTitle.length > 0 ? root.desktopHoverTitle : "J.A.R.V.I.S"
                    color: root.colText
                    font.family: root.displayFont
                    font.pixelSize: root.desktopHoverTitle.length > 0 ? 18 : 24
                    font.bold: true
                    font.letterSpacing: root.desktopHoverTitle.length > 0 ? 3 : 7
                }

                // Sleek Hairline Accent Bar
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 68; height: 2; radius: 1
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 0.5; color: root.desktopHoverTitle.length > 0 ? root.desktopHoverCol : root.colCyan }
                        GradientStop { position: 1.0; color: "transparent" }
                    }
                }

                // Clean Glass Telemetry Pill inside Core
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: coreStatRow.implicitWidth + 24
                    height: 24; radius: 12
                    color: "#220A1626"
                    border.color: "#24FFFFFF"; border.width: 1

                    Row {
                        id: coreStatRow; anchors.centerIn: parent; spacing: 7
                        Rectangle {
                            visible: root.desktopHoverDesc.length === 0
                            width: 6; height: 6; radius: 3; anchors.verticalCenter: parent.verticalCenter
                            color: root.statusDotColor
                        }
                        Text {
                            text: root.desktopHoverDesc.length > 0
                                ? root.desktopHoverDesc
                                : (root.jarvisCamOk && root.jarvisState === "AWAKE"
                                    ? ("SPATIAL TRACKING  ·  " + root.jarvisFps.toFixed(0) + " FPS")
                                    : (root.privacyDark ? "PRIVACY LOCKDOWN  ·  GO DARK" : "SPATIAL OS  ·  " + root.friendlyHandLabel.toUpperCase()))
                            color: root.desktopHoverDesc.length > 0 ? root.colText : root.colMuted
                            font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium
                        }
                    }
                }
            }

            // ---- 3D SPATIAL GLASS SMARTWATCH HONEYCOMB DESKTOP ORBS (Left 6 + Right 6) ----
            Item {
                anchors.fill: parent
                visible: root.showDesktopApps
                z: 10

                readonly property real cx: width * 0.5
                readonly property real cy: height * 0.50
                readonly property real bSize: Math.max(72, Math.min(88, Math.min(width, height) * 0.104))
                readonly property real wingOffX: Math.min(width * 0.34, Math.max(bSize * 3.15, width * 0.29))
                readonly property real hexDx: bSize * 1.16
                readonly property real hexDy: bSize * 1.20

                readonly property var honeycombSlots: [
                    { side: -1, col: 0, row: -1.0, stagger:  0.0 },
                    { side: -1, col: 0, row:  0.0, stagger:  0.0 },
                    { side: -1, col: 0, row:  1.0, stagger:  0.0 },
                    { side: -1, col: 1, row: -0.9, stagger: -0.35 },
                    { side: -1, col: 1, row:  0.1, stagger: -0.35 },
                    { side: -1, col: 1, row:  1.1, stagger: -0.35 },
                    { side:  1, col: 0, row: -1.0, stagger:  0.0 },
                    { side:  1, col: 0, row:  0.0, stagger:  0.0 },
                    { side:  1, col: 0, row:  1.0, stagger:  0.0 },
                    { side:  1, col: 1, row: -0.9, stagger: -0.35 },
                    { side:  1, col: 1, row:  0.1, stagger: -0.35 },
                    { side:  1, col: 1, row:  1.1, stagger: -0.35 }
                ]

                Repeater {
                    model: root.desktopApps

                    Item {
                        required property var modelData
                        required property int index
                        visible: index < parent.honeycombSlots.length
                        readonly property var slot: index < parent.honeycombSlots.length ? parent.honeycombSlots[index] : parent.honeycombSlots[0]
                        readonly property string resolvedIcon: root.safeIconPath(modelData.iconName)
                        readonly property real sz: parent.bSize
                        readonly property bool hov: dMa.containsMouse

                        width: sz; height: sz
                        x: parent.cx + slot.side * (parent.wingOffX + slot.col * parent.hexDx) - width / 2
                        y: parent.cy + (slot.row + slot.stagger) * parent.hexDy - height / 2
                        z: hov ? 30 : 10
                        scale: hov ? 1.18 : 1.0
                        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }

                        // Outer Soft Ambient Halo Bloom on Hover
                        Rectangle {
                            anchors.centerIn: parent
                            width: parent.width + 20; height: parent.height + 20; radius: width / 2
                            color: hov ? "#1838E8FF" : "#06000000"
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: parent.width + 8; height: parent.height + 8; radius: width / 2
                            color: hov ? "#2438E8FF" : "#35000000"
                            Behavior on color { ColorAnimation { duration: 150 } }
                        }

                        // Main 3D Obsidian Glass Orb Body
                        Rectangle {
                            anchors.fill: parent
                            radius: sz / 2
                            gradient: Gradient {
                                GradientStop { position: 0.0; color: hov ? "#F0182C46" : "#DD101C2D" }
                                GradientStop { position: 0.55; color: hov ? "#F20E1D31" : "#E609111D" }
                                GradientStop { position: 1.0; color: "#F2050A12" }
                            }
                            border.color: hov ? root.colCyan : "#24FFFFFF"
                            border.width: hov ? 1.6 : 1.0

                            // Delicate Top Specular Glass Crescent Reflection
                            Rectangle {
                                width: parent.width * 0.64; height: parent.height * 0.24
                                radius: height / 2
                                anchors.top: parent.top; anchors.topMargin: 4
                                anchors.horizontalCenter: parent.horizontalCenter
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: hov ? "#2EFFFFFF" : "#18FFFFFF" }
                                    GradientStop { position: 1.0; color: "transparent" }
                                }
                            }

                            Column {
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: 1
                                spacing: 4
                                Image {
                                    visible: resolvedIcon.length > 0
                                    source: resolvedIcon
                                    width: Math.round(sz * 0.34); height: Math.round(sz * 0.34)
                                    sourceSize.width: 36; sourceSize.height: 36
                                    fillMode: Image.PreserveAspectFit
                                    anchors.horizontalCenter: parent.horizontalCenter
                                }
                                Text {
                                    visible: resolvedIcon.length === 0
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.icon || "◉"
                                    color: hov ? root.colCyan : (modelData.col || root.colCyan)
                                    font.family: root.monoFont; font.pixelSize: Math.round(sz * 0.28); font.bold: true
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: modelData.name || "App"
                                    color: hov ? "#FFFFFF" : "#C8DAEA"
                                    font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold
                                }
                            }

                            // Refined Luminous Running Pill Indicator
                            Rectangle {
                                visible: root.isAppRunning(modelData.id)
                                width: 16; height: 3; radius: 1.5
                                anchors.bottom: parent.bottom; anchors.bottomMargin: 6
                                anchors.horizontalCenter: parent.horizontalCenter
                                color: root.colCyan
                            }
                        }

                        MouseArea {
                            id: dMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: {
                                root.desktopHoverTitle = String(modelData.name || "").toUpperCase();
                                root.desktopHoverDesc = String(modelData.desc || "");
                                root.desktopHoverCol = root.colCyan;
                                root.hoverTetherX = parent.x + parent.width / 2;
                                root.hoverTetherY = parent.y + parent.height / 2;
                                hudCanvas.requestPaint();
                            }
                            onExited: {
                                root.desktopHoverTitle = "";
                                root.desktopHoverDesc = "";
                                root.desktopHoverCol = root.colCyan;
                                root.hoverTetherX = -1;
                                root.hoverTetherY = -1;
                                hudCanvas.requestPaint();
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
        }
    }

    // ========================================================================
    // 2) ULTRA-SLEEK FLOATING OBSIDIAN GLASS TOP BAR (ZERO RAINBOW BORDERS!)
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { top: true; left: true; right: true }
            margins { top: 8; left: 16; right: 16 }
            implicitHeight: 40
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: "transparent"

            Rectangle {
                anchors.fill: parent
                radius: 20
                gradient: Gradient {
                    GradientStop { position: 0.0; color: root.colGlassTop }
                    GradientStop { position: 1.0; color: root.colGlassBot }
                }
                border.color: root.spyAlert ? "#88F43F5E" : root.colRim
                border.width: 1

                // Subtle Top Specular Glass Hairline
                Rectangle {
                    height: 1; anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                    anchors.leftMargin: 22; anchors.rightMargin: 22; anchors.topMargin: 1
                    color: root.colSheen
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 10
                    spacing: 8

                    // --- Quiet Glass Hand Status Capsule ---
                    Rectangle {
                        Layout.preferredHeight: 26
                        Layout.preferredWidth: coreRow.implicitWidth + 20
                        radius: 13
                        color: coreMa.containsMouse ? "#1E38E8FF" : "#12FFFFFF"
                        border.color: root.jarvisState === "AWAKE" ? "#4538E8FF" : "#18FFFFFF"
                        border.width: 1

                        Row {
                            id: coreRow; anchors.centerIn: parent; spacing: 7
                            Rectangle {
                                width: 7; height: 7; radius: 3.5; anchors.verticalCenter: parent.verticalCenter
                                color: root.statusDotColor
                                SequentialAnimation on opacity {
                                    loops: Animation.Infinite; running: root.jarvisState === "AWAKE"
                                    NumberAnimation { to: 0.35; duration: 850 }
                                    NumberAnimation { to: 1.0; duration: 850 }
                                }
                            }
                            Text {
                                text: root.friendlyHandLabel
                                color: root.colText; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium
                            }
                        }

                        MouseArea {
                            id: coreMa; anchors.fill: parent; hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton) root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"]);
                                else root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "toggle"]);
                            }
                        }
                    }

                    // --- Morphing Pill Workspace Switcher ---
                    Row {
                        spacing: 5
                        Repeater {
                            model: root.workspaces
                            Rectangle {
                                required property var modelData
                                width: modelData.focused ? 32 : 24
                                height: 24; radius: 12
                                Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: modelData.focused ? "#38E8FF" : (modelData.exists ? "#1AFFFFFF" : "#08FFFFFF") }
                                    GradientStop { position: 1.0; color: modelData.focused ? "#0EA5E9" : (modelData.exists ? "#10FFFFFF" : "#05FFFFFF") }
                                }
                                border.color: modelData.focused ? "#88FFFFFF" : "#16FFFFFF"
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent; text: String(modelData.num)
                                    color: modelData.focused ? "#040A12" : (modelData.exists ? root.colText : root.colDim)
                                    font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Bold
                                }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "workspace", "number", String(modelData.num)]) }
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // --- Center Minimal Stark Chronometer ---
                    Row {
                        spacing: 8
                        Text { text: root.clockTime; color: root.colText; font.family: root.displayFont; font.pixelSize: 13; font.bold: true; font.letterSpacing: 1.2 }
                        Text { text: "|"; color: "#30FFFFFF"; font.family: root.uiFont; font.pixelSize: 11 }
                        Text { text: root.clockDate; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium }
                    }

                    Item { Layout.fillWidth: true }

                    // --- Live Spy Alert Pill (ONLY visible when an unauthorized app touches Cam/Mic) ---
                    Rectangle {
                        visible: root.spyAlert
                        Layout.preferredHeight: 26
                        Layout.preferredWidth: spyAlertRow.implicitWidth + 16
                        radius: 13
                        color: "#DDF43F5E"; border.color: "#88FFFFFF"
                        Row {
                            id: spyAlertRow; anchors.centerIn: parent; spacing: 7
                            Text { text: "󰛐 " + root.spyAlertText; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Bold }
                            Rectangle {
                                visible: root.spyKillPid > 0; width: 42; height: 18; radius: 9; color: "#55000000"
                                Text { anchors.centerIn: parent; text: "KILL"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 8; font.weight: Font.Bold }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-spy-watchdog", "kill", String(root.spyKillPid)]); spyKillRefresh.restart(); }
                                }
                            }
                        }
                    }
                    Timer { id: spyKillRefresh; interval: 450; repeat: false; onTriggered: root.refreshSpyWatchdog() }

                    // --- Blocked USB Alert Chip ---
                    Rectangle {
                        visible: root.usbBlockedCount > 0
                        Layout.preferredHeight: 26; Layout.preferredWidth: usbBlkTxt.implicitWidth + 16; radius: 13
                        color: "#DCF5B942"
                        Text { id: usbBlkTxt; anchors.centerIn: parent; text: "󰕓 " + root.usbBlockedCount + " Blocked"; color: "#050A12"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Bold }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openQuickSettings() }
                    }

                    // --- Unlocked Vault Indicator ---
                    Rectangle {
                        visible: root.vaultMounted
                        Layout.preferredHeight: 26; Layout.preferredWidth: 68; radius: 13
                        color: "#2834D399"; border.color: "#6634D399"
                        Text { anchors.centerIn: parent; text: "󰌿 Vault"; color: root.colGreen; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openVaultModal() }
                    }

                    // --- Unified Quiet Glass Utility Capsule (Shield · Guide · Crop · Clip) ---
                    Rectangle {
                        Layout.preferredHeight: 26
                        Layout.preferredWidth: utilRow.implicitWidth + 10
                        radius: 13
                        color: "#0FFFFFFF"; border.color: "#18FFFFFF"

                        Row {
                            id: utilRow; anchors.centerIn: parent; spacing: 2

                            // Go Dark Shield
                            Rectangle {
                                width: root.privacyDark ? 62 : 26; height: 22; radius: 11
                                color: root.privacyDark ? "#CCF43F5E" : (shMa.containsMouse ? "#2038E8FF" : "transparent")
                                Text {
                                    anchors.centerIn: parent
                                    text: root.privacyDark ? "󰗹 Dark" : "󰒃"
                                    color: root.privacyDark ? "#FFFFFF" : (shMa.containsMouse ? root.colCyan : "#9BB4CA")
                                    font.family: root.privacyDark ? root.uiFont : root.monoFont; font.pixelSize: root.privacyDark ? 10 : 12; font.bold: root.privacyDark
                                }
                                MouseArea {
                                    id: shMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                                    onClicked: (m) => { if (m.button === Qt.RightButton) root.openQuickSettings(); else root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "privacy", "toggle"]); }
                                }
                            }
                            // Gesture Guide
                            Rectangle {
                                width: 26; height: 22; radius: 11
                                color: root.guideOpen ? "#2838E8FF" : (gMa.containsMouse ? "#1EFFFFFF" : "transparent")
                                Text { anchors.centerIn: parent; text: "󰋖"; color: root.guideOpen || gMa.containsMouse ? root.colCyan : "#9BB4CA"; font.family: root.monoFont; font.pixelSize: 12 }
                                MouseArea { id: gMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openGestureGuide() }
                            }
                            // Region Crop
                            Rectangle {
                                width: 26; height: 22; radius: 11
                                color: crMa.containsMouse ? "#1EFFFFFF" : "transparent"
                                Text { anchors.centerIn: parent; text: "󰩭"; color: crMa.containsMouse ? root.colCyan : "#9BB4CA"; font.family: root.monoFont; font.pixelSize: 12 }
                                MouseArea { id: crMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.triggerRegionCrop() }
                            }
                            // Clipboard
                            Rectangle {
                                width: 26; height: 22; radius: 11
                                color: root.clipOpen ? "#2838E8FF" : (clTopMa.containsMouse ? "#1EFFFFFF" : "transparent")
                                Text { anchors.centerIn: parent; text: "󰅌"; color: root.clipOpen || clTopMa.containsMouse ? root.colCyan : "#9BB4CA"; font.family: root.monoFont; font.pixelSize: 12 }
                                MouseArea { id: clTopMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openClipboardDrawer() }
                            }
                        }
                    }

                    // --- Battery (auto-shown on laptops) ---
                    Rectangle {
                        visible: root.hasBattery
                        Layout.preferredHeight: 26; Layout.preferredWidth: batRow.implicitWidth + 14; radius: 13
                        color: "#0FFFFFFF"; border.color: "#18FFFFFF"
                        Row {
                            id: batRow; anchors.centerIn: parent; spacing: 4
                            Text { text: root.batStatus === "Charging" ? "󰂄" : "󰁹"; color: root.batStatus === "Charging" ? root.colGreen : (root.batPct <= 20 ? root.colRed : "#9BB4CA"); font.family: root.monoFont; font.pixelSize: 12 }
                            Text { text: root.batPct + "%"; color: root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                        }
                    }

                    // --- Unified System & Control Center Pill ---
                    Rectangle {
                        Layout.preferredHeight: 26; Layout.preferredWidth: qsRow.implicitWidth + 18; radius: 13
                        color: root.settingsOpen ? "#3038E8FF" : (qsTopMa.containsMouse ? "#1CFFFFFF" : "#0FFFFFFF")
                        border.color: root.settingsOpen ? root.colCyan : "#18FFFFFF"
                        Row {
                            id: qsRow; anchors.centerIn: parent; spacing: 8
                            Text { text: root.netKind === "Offline" ? "󰤭" : (root.netKind === "Wi-Fi" ? "󰖩" : "󰈀"); color: root.netKind === "Offline" ? root.colRed : "#B8D0E4"; font.family: root.monoFont; font.pixelSize: 12 }
                            Text { visible: root.nightLightOn; text: "󰖔"; color: root.colGold; font.family: root.monoFont; font.pixelSize: 11 }
                            Text { text: root.volMuted ? "󰖁" : ("󰕾 " + root.volPct + "%"); color: root.volMuted ? root.colRed : root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                            Text { text: "󰒓"; color: root.settingsOpen ? root.colCyan : "#9BB4CA"; font.family: root.monoFont; font.pixelSize: 12 }
                        }
                        MouseArea { id: qsTopMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openQuickSettings() }
                    }

                    // --- Clean Window Controls Capsule (only shown when a window is focused) ---
                    Rectangle {
                        visible: root.activeWin.length > 0
                        Layout.preferredHeight: 26; Layout.preferredWidth: 108; radius: 13
                        color: "#0FFFFFFF"; border.color: "#18FFFFFF"

                        Row {
                            anchors.centerIn: parent; spacing: 3
                            Rectangle {
                                width: 24; height: 22; radius: 11; color: minMa.containsMouse ? "#25F5B942" : "transparent"
                                Text { anchors.centerIn: parent; text: "─"; color: minMa.containsMouse ? root.colGold : "#9BB4CA"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                MouseArea { id: minMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-windows", "minimize"]) }
                            }
                            Rectangle {
                                width: 24; height: 22; radius: 11; color: flMa.containsMouse ? "#2538E8FF" : "transparent"
                                Text { anchors.centerIn: parent; text: "⧉"; color: flMa.containsMouse ? root.colCyan : "#9BB4CA"; font.family: root.monoFont; font.pixelSize: 11 }
                                MouseArea { id: flMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "floating", "toggle"]) }
                            }
                            Rectangle {
                                width: 24; height: 22; radius: 11; color: fuMa.containsMouse ? "#2538E8FF" : "transparent"
                                Text { anchors.centerIn: parent; text: "▢"; color: fuMa.containsMouse ? root.colCyan : "#9BB4CA"; font.family: root.monoFont; font.pixelSize: 11 }
                                MouseArea { id: fuMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "fullscreen", "toggle"]) }
                            }
                            Rectangle {
                                width: 24; height: 22; radius: 11; color: xMa.containsMouse ? "#DDF43F5E" : "#22F43F5E"
                                Text { anchors.centerIn: parent; text: "✕"; color: xMa.containsMouse ? "#FFFFFF" : "#FDA4AF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                MouseArea { id: xMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "kill"]) }
                            }
                        }
                    }

                    // --- Quiet Lock Icon ---
                    Rectangle {
                        Layout.preferredHeight: 26; Layout.preferredWidth: 26; radius: 13
                        color: lkMa.containsMouse ? "#24F5B942" : "#0FFFFFFF"; border.color: "#18FFFFFF"
                        Text { anchors.centerIn: parent; text: "󰌾"; color: lkMa.containsMouse ? root.colGold : "#9BB4CA"; font.family: root.monoFont; font.pixelSize: 11 }
                        MouseArea { id: lkMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-lock"]) }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 3) SLEEK SPATIAL GLASS BOTTOM DOCK (RUNNING APPS + MINIMIZE/RESTORE)
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { bottom: true }
            margins { bottom: 12 }
            implicitWidth: Math.min(modelData.width - 48, Math.max(580, dockRow.implicitWidth + 28))
            implicitHeight: 50
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: "transparent"

            Rectangle {
                anchors.fill: parent; radius: 25
                gradient: Gradient {
                    GradientStop { position: 0.0; color: root.colGlassTop }
                    GradientStop { position: 1.0; color: root.colGlassBot }
                }
                border.color: root.colRim; border.width: 1

                // Top Specular Highlight Line
                Rectangle {
                    height: 1; anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
                    anchors.leftMargin: 28; anchors.rightMargin: 28; anchors.topMargin: 1
                    color: root.colSheen
                }

                Row {
                    id: dockRow; anchors.centerIn: parent; spacing: 8

                    // --- Centerpiece Luminous APPS Pill ---
                    Rectangle {
                        width: 88; height: 34; radius: 17
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: root.launcherOpen ? "#38E8FF" : (appsMa.containsMouse ? "#3838E8FF" : "#2238E8FF") }
                            GradientStop { position: 1.0; color: root.launcherOpen ? "#0EA5E9" : (appsMa.containsMouse ? "#240EA5E9" : "#140EA5E9") }
                        }
                        border.color: root.launcherOpen ? "#AAFFFFFF" : "#5538E8FF"; border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: root.launcherOpen ? "CLOSE" : "◉  APPS"
                            color: root.launcherOpen ? "#040A12" : "#FFFFFF"
                            font.family: root.displayFont; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1
                        }
                        MouseArea { id: appsMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openAppsHub() }
                    }

                    Rectangle { width: 1; height: 20; anchors.verticalCenter: parent.verticalCenter; color: "#20FFFFFF" }

                    // --- Empty-Desktop Quick Shortcuts (unified quiet glass pills!) ---
                    Row {
                        visible: root.openWindows.length === 0; spacing: 6
                        Repeater {
                            model: [
                                { label: "󰈹  Browser", cmd: ["firefox"] },
                                { label: "󰉋  Files",   cmd: ["dolphin"] },
                                { label: "󰏖  Store",   cmd: ["plasma-discover"] },
                                { label: "󰎚  Notes",   cmd: ["kate"] },
                                { label: "󰌾  Vault",   cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-vault"] }
                            ]
                            Rectangle {
                                required property var modelData
                                width: 86; height: 34; radius: 17
                                color: qlMa.containsMouse ? "#2038E8FF" : "#0BFFFFFF"
                                border.color: qlMa.containsMouse ? "#5538E8FF" : "#14FFFFFF"
                                Text {
                                    anchors.centerIn: parent; text: modelData.label
                                    color: qlMa.containsMouse ? "#FFFFFF" : "#BFD4E6"
                                    font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium
                                }
                                MouseArea {
                                    id: qlMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "launch"]); root.runCmd(modelData.cmd); }
                                }
                            }
                        }
                    }

                    // --- Live Running & Minimized Windows Taskbar ---
                    Row {
                        visible: root.openWindows.length > 0; spacing: 6
                        Repeater {
                            model: root.openWindows
                            Rectangle {
                                required property var modelData
                                width: Math.min(126, Math.max(82, winLbl.implicitWidth + 24)); height: 34; radius: 17
                                color: modelData.minimized
                                    ? (winMa.containsMouse ? "#28F5B942" : "#14F5B942")
                                    : (modelData.focused ? "#2638E8FF" : (winMa.containsMouse ? "#18FFFFFF" : "#0BFFFFFF"))
                                border.color: modelData.minimized ? "#66F5B942" : (modelData.focused ? "#7538E8FF" : "#16FFFFFF")
                                border.width: 1

                                Text {
                                    id: winLbl; anchors.centerIn: parent; width: parent.width - 14
                                    horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                                    text: (modelData.minimized ? "↓ " : "") + modelData.label
                                    color: modelData.minimized ? root.colGold : (modelData.focused ? "#FFFFFF" : "#B8CCE0")
                                    font.family: root.uiFont; font.pixelSize: 11; font.weight: modelData.focused ? Font.DemiBold : Font.Medium
                                }
                                Rectangle {
                                    width: modelData.focused ? 18 : 6; height: 2.5; radius: 1.25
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
                            width: 34; height: 34; radius: 17
                            color: tabMa.containsMouse ? "#2038E8FF" : "#0BFFFFFF"; border.color: "#16FFFFFF"
                            Text { anchors.centerIn: parent; text: "󰕰"; color: tabMa.containsMouse ? root.colCyan : "#9BB4CA"; font.family: root.monoFont; font.pixelSize: 13 }
                            MouseArea { id: tabMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "layout", "toggle", "tabbed", "split"]) }
                        }
                    }

                    Rectangle { width: 1; height: 20; anchors.verticalCenter: parent.verticalCenter; color: "#20FFFFFF" }

                    // --- Control Center Trigger ---
                    Rectangle {
                        width: 96; height: 34; radius: 17
                        color: root.settingsOpen ? "#3538E8FF" : (qsDockMa.containsMouse ? "#1EFFFFFF" : "#0EFFFFFF")
                        border.color: root.settingsOpen ? root.colCyan : "#22FFFFFF"; border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: root.settingsOpen ? "DONE" : "󰒓  CONTROL"
                            color: root.settingsOpen ? root.colCyan : root.colText
                            font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 0.6
                        }
                        MouseArea { id: qsDockMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openQuickSettings() }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 4) SPATIAL GLASS SMARTWATCH RADIAL APP HUB (WlrLayer.Overlay)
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
                    anchors.fill: parent; color: "#D603060C"
                    MouseArea { anchors.fill: parent; onClicked: { if (root.confirmTitle.length > 0) root.confirmTitle = ""; else root.launcherOpen = false; } }
                }

                // ---- Top Glass Search Capsule + Pagination ----
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; anchors.top: parent.top; anchors.topMargin: 26; spacing: 10; z: 30

                    Rectangle {
                        width: 360; height: 40; radius: 20
                        gradient: Gradient { GradientStop { position: 0.0; color: root.colGlassTop } GradientStop { position: 1.0; color: root.colGlassBot } }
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
                                Text { visible: searchInput.text.length === 0; text: "Search installed applications..."; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 12; anchors.verticalCenter: parent.verticalCenter }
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
                            width: 36; height: 36; radius: 18; color: "#E60C1524"; border.color: root.colRim
                            Text { anchors.centerIn: parent; text: "◀"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 11 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.outerPage = (root.outerPage - 1 + root.outerPageCount) % root.outerPageCount }
                        }
                        Rectangle {
                            width: 64; height: 36; radius: 18; color: "#E60C1524"; border.color: root.colRim
                            Text { anchors.centerIn: parent; text: (root.outerPage + 1) + " / " + root.outerPageCount; color: root.colText; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium }
                        }
                        Rectangle {
                            width: 36; height: 36; radius: 18; color: "#E60C1524"; border.color: root.colRim
                            Text { anchors.centerIn: parent; text: "▶"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 11 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.outerPage = (root.outerPage + 1) % root.outerPageCount }
                        }
                    }
                }

                // ---- Centered Smartwatch Radial Constellation ----
                Item {
                    id: radialField; width: 640; height: 640; anchors.centerIn: parent; anchors.verticalCenterOffset: 2
                    scale: root.launcherOpen ? 1.0 : 0.86; opacity: root.launcherOpen ? 1.0 : 0.0
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
                    Behavior on opacity { NumberAnimation { duration: 150 } }

                    Canvas {
                        anchors.fill: parent
                        onPaint: {
                            const ctx = getContext("2d"); const cx = width / 2, cy = height / 2; ctx.reset();
                            const aura = ctx.createRadialGradient(cx, cy, 40, cx, cy, 310);
                            aura.addColorStop(0.0, "rgba(56, 232, 255, 0.10)");
                            aura.addColorStop(1.0, "rgba(0, 0, 0, 0.0)");
                            ctx.fillStyle = aura; ctx.beginPath(); ctx.arc(cx, cy, 310, 0, Math.PI * 2); ctx.fill();

                            ctx.strokeStyle = "rgba(180, 225, 255, 0.14)"; ctx.lineWidth = 1;
                            ctx.beginPath(); ctx.arc(cx, cy, 136, 0, Math.PI * 2); ctx.stroke();
                            ctx.strokeStyle = "rgba(180, 225, 255, 0.09)";
                            ctx.beginPath(); ctx.arc(cx, cy, 246, 0, Math.PI * 2); ctx.stroke();
                            ctx.strokeStyle = "rgba(56, 232, 255, 0.16)"; ctx.setLineDash([4, 10]);
                            ctx.beginPath(); ctx.arc(cx, cy, 296, 0, Math.PI * 2); ctx.stroke();
                        }
                    }

                    // --- Center Obsidian Core Orb ---
                    Rectangle {
                        id: centerHub; width: 120; height: 120; radius: 60; anchors.centerIn: parent
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: centerMa.containsMouse ? "#F21E293B" : "#F00F1B2C" }
                            GradientStop { position: 1.0; color: "#F6050A12" }
                        }
                        border.color: centerMa.containsMouse ? root.colRed : "#5038E8FF"; border.width: 1.8
                        scale: centerMa.containsMouse ? 1.06 : 1.0
                        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }

                        Column {
                            anchors.centerIn: parent; spacing: 4
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: centerMa.containsMouse ? "✕" : "◉"; color: centerMa.containsMouse ? root.colRed : root.colCyan; font.family: root.monoFont; font.pixelSize: 20 }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: centerMa.containsMouse ? "CLOSE" : root.hoveredTitle; color: "#FFFFFF"; font.family: root.displayFont; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1 }
                        }
                        MouseArea { id: centerMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.launcherOpen = false }
                    }

                    // --- Inner Ring (6 Spatial Glass Orbs) ---
                    Repeater {
                        model: root.activeInnerApps
                        Item {
                            required property var modelData; required property int index
                            readonly property int totalCount: Math.max(1, root.activeInnerApps.length)
                            readonly property real ang: (index / totalCount) * Math.PI * 2 - Math.PI / 2
                            readonly property real ringR: 136
                            readonly property string resolvedIcon: root.safeIconPath(modelData.iconName)
                            readonly property bool hov: innerMa.containsMouse
                            width: 92; height: 92
                            x: radialField.width / 2 + Math.cos(ang) * ringR - width / 2
                            y: radialField.height / 2 + Math.sin(ang) * ringR - height / 2
                            z: hov ? 25 : 10
                            scale: hov ? 1.20 : 1.0
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                            Rectangle { anchors.centerIn: parent; width: parent.width + 16; height: parent.height + 16; radius: width / 2; color: hov ? "#2238E8FF" : "transparent" }

                            Rectangle {
                                anchors.fill: parent; radius: 46
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: hov ? "#F4192E49" : "#EE111E30" }
                                    GradientStop { position: 1.0; color: "#F5060B14" }
                                }
                                border.color: hov ? root.colCyan : "#28FFFFFF"; border.width: hov ? 1.8 : 1.0

                                Rectangle {
                                    width: parent.width * 0.62; height: 18; radius: 9; anchors.top: parent.top; anchors.topMargin: 4; anchors.horizontalCenter: parent.horizontalCenter
                                    gradient: Gradient { GradientStop { position: 0.0; color: hov ? "#30FFFFFF" : "#18FFFFFF" } GradientStop { position: 1.0; color: "transparent" } }
                                }

                                Column {
                                    anchors.centerIn: parent; spacing: 4
                                    Image { visible: resolvedIcon.length > 0; source: resolvedIcon; width: 30; height: 30; sourceSize.width: 34; sourceSize.height: 34; fillMode: Image.PreserveAspectFit; anchors.horizontalCenter: parent.horizontalCenter }
                                    Text { visible: resolvedIcon.length === 0; anchors.horizontalCenter: parent.horizontalCenter; text: modelData.icon; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 25 }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.name; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }
                                }
                                Rectangle { visible: root.isAppRunning(modelData.id); width: 16; height: 3; radius: 1.5; anchors.bottom: parent.bottom; anchors.bottomMargin: 6; anchors.horizontalCenter: parent.horizontalCenter; color: root.colCyan }
                            }

                            MouseArea {
                                id: innerMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                                onEntered: {
                                    root.hoveredTitle = String(modelData.fullName || modelData.name).toUpperCase().slice(0, 12);
                                    root.hoveredDesc = modelData.desc + (root.isPinnedOnDesktop(modelData.id) ? "  ·  Right-click to unpin" : "  ·  Right-click to pin on desktop");
                                    root.hoveredColor = root.colCyan;
                                }
                                onExited: { root.hoveredTitle = "APPLICATIONS"; root.hoveredDesc = "Click to launch  ·  Right-click to pin or unpin on desktop"; root.hoveredColor = root.colCyan; }
                                onClicked: (mouse) => { if (mouse.button === Qt.RightButton) root.togglePinDesktop(modelData); else root.launchItem(modelData); }
                            }
                        }
                    }

                    // --- Outer Ring (Up to 10 Auto-Discovered Spatial Glass Orbs) ---
                    Repeater {
                        model: root.activeOuterApps
                        Item {
                            required property var modelData; required property int index
                            readonly property int totalCount: Math.max(1, root.activeOuterApps.length)
                            readonly property real ang: ((index + 0.5) / totalCount) * Math.PI * 2 - Math.PI / 2
                            readonly property real ringR: 246
                            readonly property string resolvedIcon: root.safeIconPath(modelData.iconName)
                            readonly property bool hov: outerMa.containsMouse
                            width: 78; height: 78
                            x: radialField.width / 2 + Math.cos(ang) * ringR - width / 2
                            y: radialField.height / 2 + Math.sin(ang) * ringR - height / 2
                            z: hov ? 25 : 5
                            scale: hov ? 1.22 : 1.0
                            Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutBack } }

                            Rectangle { anchors.centerIn: parent; width: parent.width + 14; height: parent.height + 14; radius: width / 2; color: hov ? "#2238E8FF" : "transparent" }

                            Rectangle {
                                anchors.fill: parent; radius: 39
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: hov ? "#F4192E49" : "#E40D1829" }
                                    GradientStop { position: 1.0; color: "#F2050A12" }
                                }
                                border.color: hov ? root.colCyan : "#20FFFFFF"; border.width: hov ? 1.6 : 1.0

                                Column {
                                    anchors.centerIn: parent; spacing: 3
                                    Image { visible: resolvedIcon.length > 0; source: resolvedIcon; width: 24; height: 24; sourceSize.width: 28; sourceSize.height: 28; fillMode: Image.PreserveAspectFit; anchors.horizontalCenter: parent.horizontalCenter }
                                    Text { visible: resolvedIcon.length === 0; anchors.horizontalCenter: parent.horizontalCenter; text: modelData.icon; color: hov ? root.colCyan : "#A9C4DA"; font.family: root.monoFont; font.pixelSize: 20 }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.name; color: hov ? "#FFFFFF" : "#C8DAEA"; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Medium }
                                }
                                Rectangle { visible: root.isAppRunning(modelData.id); width: 12; height: 2.5; radius: 1.25; anchors.bottom: parent.bottom; anchors.bottomMargin: 5; anchors.horizontalCenter: parent.horizontalCenter; color: root.colCyan }
                            }

                            MouseArea {
                                id: outerMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                                onEntered: {
                                    root.hoveredTitle = String(modelData.fullName || modelData.name).toUpperCase().slice(0, 12);
                                    root.hoveredDesc = modelData.desc + (root.isPinnedOnDesktop(modelData.id) ? "  ·  Right-click to unpin" : "  ·  Right-click to pin on desktop");
                                    root.hoveredColor = root.colCyan;
                                }
                                onExited: { root.hoveredTitle = "APPLICATIONS"; root.hoveredDesc = "Click to launch  ·  Right-click to pin or unpin on desktop"; root.hoveredColor = root.colCyan; }
                                onClicked: (mouse) => { if (mouse.button === Qt.RightButton) root.togglePinDesktop(modelData); else root.launchItem(modelData); }
                            }
                        }
                    }
                }

                // ---- Bottom Description & Clean Power Capsules ----
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 24; spacing: 10
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(620, descText.implicitWidth + 36); height: 32; radius: 16
                        color: "#E80A1220"; border.color: root.colRim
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
                                color: pwrMa.containsMouse ? "#28FFFFFF" : "#D80A1220"; border.color: pwrMa.containsMouse ? modelData.col : root.colRim
                                Text { anchors.centerIn: parent; text: modelData.label; color: pwrMa.containsMouse ? "#FFFFFF" : "#C5D8E8"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                MouseArea {
                                    id: pwrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { if (modelData.ask) root.askConfirm(modelData.title, modelData.body, modelData.col, modelData.cmd); else { root.launcherOpen = false; root.runCmd(modelData.cmd); } }
                                }
                            }
                        }
                    }
                }

                // ---- Safe Power Confirmation Glass Modal ----
                Rectangle {
                    visible: root.confirmTitle.length > 0; anchors.fill: parent; color: "#BA02050A"; z: 60
                    MouseArea { anchors.fill: parent; onClicked: root.confirmTitle = "" }
                    Rectangle {
                        width: 390; height: 184; radius: 26; anchors.centerIn: parent
                        gradient: Gradient { GradientStop { position: 0.0; color: "#F6121D30" } GradientStop { position: 1.0; color: "#FA070C15" } }
                        border.color: root.colRim; border.width: 1.5
                        MouseArea { anchors.fill: parent }
                        Column {
                            anchors.fill: parent; anchors.margins: 24; spacing: 12
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.confirmTitle; color: root.colText; font.family: root.displayFont; font.pixelSize: 15; font.bold: true; font.letterSpacing: 1 }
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
    // 5) OBSIDIAN SPATIAL CONTROL CENTER (QUICK SETTINGS + PRIVACY FORTRESS)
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
                    anchors.top: parent.top; anchors.right: parent.right; anchors.topMargin: 58; anchors.rightMargin: 16
                    radius: 28; clip: true
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "#F2101B2D" }
                        GradientStop { position: 1.0; color: "#F6060B14" }
                    }
                    border.color: root.colRim; border.width: 1.2
                    MouseArea { anchors.fill: parent }

                    Flickable {
                        anchors.fill: parent; anchors.margins: 20; contentHeight: qsCol.implicitHeight; contentWidth: width; boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: qsCol; width: parent.width; spacing: 14

                            // ---- Header ----
                            RowLayout {
                                width: parent.width
                                Text { text: "CONTROL CENTER"; color: root.colText; font.family: root.displayFont; font.pixelSize: 13; font.bold: true; font.letterSpacing: 2 }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    Layout.preferredWidth: 84; Layout.preferredHeight: 26; radius: 13; color: "#14FFFFFF"; border.color: root.colRim
                                    Text { anchors.centerIn: parent; text: "Gestures"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openGestureGuide() }
                                }
                                Rectangle {
                                    width: 26; height: 26; radius: 13; color: qsCloseMa.containsMouse ? "#CCF43F5E" : "#14FFFFFF"
                                    Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11 }
                                    MouseArea { id: qsCloseMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.settingsOpen = false }
                                }
                            }

                            // ---- 6 Unified Glass Smartwatch Toggles (2x3) ----
                            Grid {
                                columns: 3; rowSpacing: 12; columnSpacing: 28; anchors.horizontalCenter: parent.horizontalCenter

                                // 1) Hands
                                Column {
                                    spacing: 5
                                    Rectangle {
                                        width: 64; height: 64; radius: 32; scale: t1Ma.containsMouse ? 1.08 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: root.jarvisState === "AWAKE" ? "#38E8FF" : "#18FFFFFF" }
                                            GradientStop { position: 1.0; color: root.jarvisState === "AWAKE" ? "#0EA5E9" : "#0BFFFFFF" }
                                        }
                                        border.color: root.jarvisState === "AWAKE" ? "#88FFFFFF" : root.colRim
                                        Text { anchors.centerIn: parent; text: "󰍽"; color: root.jarvisState === "AWAKE" ? "#040A12" : "#B8D0E4"; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: t1Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "toggle"]) }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.jarvisState === "AWAKE" ? "Hands On" : "Hands Off"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                }

                                // 2) Wi-Fi
                                Column {
                                    spacing: 5
                                    Rectangle {
                                        width: 64; height: 64; radius: 32; scale: t2Ma.containsMouse ? 1.08 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: root.wifiEnabled ? "#38E8FF" : "#18FFFFFF" }
                                            GradientStop { position: 1.0; color: root.wifiEnabled ? "#0EA5E9" : "#0BFFFFFF" }
                                        }
                                        border.color: root.wifiEnabled ? "#88FFFFFF" : root.colRim
                                        Text { anchors.centerIn: parent; text: root.wifiEnabled ? "󰖩" : "󰖪"; color: root.wifiEnabled ? "#040A12" : "#B8D0E4"; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: t2Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd(["nmcli", "radio", "wifi", root.wifiEnabled ? "off" : "on"]); netRefreshDelay.restart(); } }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.wifiEnabled ? "Wi-Fi" : "Wi-Fi Off"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                }

                                // 3) Bluetooth
                                Column {
                                    spacing: 5
                                    Rectangle {
                                        width: 64; height: 64; radius: 32; scale: tBtMa.containsMouse ? 1.08 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: root.btPowered ? "#38E8FF" : "#18FFFFFF" }
                                            GradientStop { position: 1.0; color: root.btPowered ? "#0EA5E9" : "#0BFFFFFF" }
                                        }
                                        border.color: root.btPowered ? "#88FFFFFF" : root.colRim
                                        Text { anchors.centerIn: parent; text: root.btPowered ? "󰂯" : "󰂲"; color: root.btPowered ? "#040A12" : "#B8D0E4"; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: tBtMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-bt-helper", root.btPowered ? "off" : "on"]); btRefreshDelay.restart(); } }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.btPowered ? "Bluetooth" : "BT Off"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                }

                                // 4) Night Light
                                Column {
                                    spacing: 5
                                    Rectangle {
                                        width: 64; height: 64; radius: 32; scale: tNlMa.containsMouse ? 1.08 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: root.nightLightOn ? "#F5B942" : "#18FFFFFF" }
                                            GradientStop { position: 1.0; color: root.nightLightOn ? "#D97706" : "#0BFFFFFF" }
                                        }
                                        border.color: root.nightLightOn ? "#88FFFFFF" : root.colRim
                                        Text { anchors.centerIn: parent; text: "󰖔"; color: root.nightLightOn ? "#040A12" : "#B8D0E4"; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: tNlMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.nightLightOn = !root.nightLightOn; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-display-helper", "night", root.nightLightOn ? "on" : "off"]); dispRefreshDelay.restart(); } }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.nightLightOn ? "Night On" : "Night Light"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                }

                                // 5) Desktop Orbs Toggle
                                Column {
                                    spacing: 5
                                    Rectangle {
                                        width: 64; height: 64; radius: 32; scale: tDeskMa.containsMouse ? 1.08 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: root.showDesktopApps ? "#38E8FF" : "#18FFFFFF" }
                                            GradientStop { position: 1.0; color: root.showDesktopApps ? "#0EA5E9" : "#0BFFFFFF" }
                                        }
                                        border.color: root.showDesktopApps ? "#88FFFFFF" : root.colRim
                                        Text { anchors.centerIn: parent; text: "󰀻"; color: root.showDesktopApps ? "#040A12" : "#B8D0E4"; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: tDeskMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.showDesktopApps = !root.showDesktopApps }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.showDesktopApps ? "Desktop" : "Minimal"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                }

                                // 6) Go Dark Kill-Switch
                                Column {
                                    spacing: 5
                                    Rectangle {
                                        width: 64; height: 64; radius: 32; scale: t4Ma.containsMouse ? 1.08 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: root.privacyDark ? "#F43F5E" : "#22F43F5E" }
                                            GradientStop { position: 1.0; color: root.privacyDark ? "#BE123C" : "#12F43F5E" }
                                        }
                                        border.color: root.privacyDark ? "#99FFFFFF" : "#55F43F5E"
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
                                color: root.spyAlert ? "#28F43F5E" : root.colCardSub
                                border.color: root.spyAlert ? "#88F43F5E" : root.colRim

                                Column {
                                    id: privCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 9

                                    RowLayout {
                                        width: parent.width
                                        Text { text: root.spyAlert ? ("SPY ALERT: " + root.spyAlertText) : "PRIVACY FORTRESS"; color: root.spyAlert ? "#FDA4AF" : root.colText; font.family: root.displayFont; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1.2 }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            Layout.preferredWidth: 74; Layout.preferredHeight: 22; radius: 11
                                            color: root.secMicMuted ? "#30F43F5E" : "#14FFFFFF"; border.color: root.secMicMuted ? "#66F43F5E" : root.colRim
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
                                                color: modelData.ok ? "#1834D399" : "#14FFFFFF"
                                                border.color: modelData.ok ? "#4434D399" : "#18FFFFFF"
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: (modelData.ok ? "✓ " : "○ ") + modelData.label
                                                    color: modelData.ok ? root.colGreen : root.colMuted
                                                    font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Medium
                                                }
                                            }
                                        }
                                    }

                                    // Encrypted ~/Vault Action Button
                                    Rectangle {
                                        width: parent.width; height: 32; radius: 16
                                        color: root.vaultMounted ? "#2434D399" : "#1638E8FF"
                                        border.color: root.vaultMounted ? "#5534D399" : "#4038E8FF"
                                        Text {
                                            anchors.centerIn: parent
                                            text: root.vaultMounted ? "󰌿  ~/Vault Unlocked — Open or Lock" : (root.vaultInitialized ? "󰌾  Unlock Encrypted ~/Vault" : "󰌾  Create Encrypted ~/Vault")
                                            color: root.vaultMounted ? root.colGreen : root.colText
                                            font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold
                                        }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openVaultModal() }
                                    }

                                    // Active Spy Process Kill Row
                                    Column {
                                        width: parent.width; spacing: 4; visible: root.spyAlert
                                        Repeater {
                                            model: root.spyForeignCams.concat(root.spyMicApps)
                                            Rectangle {
                                                required property var modelData; width: parent.width; height: 28; radius: 14
                                                color: "#40F43F5E"; border.color: "#88F43F5E"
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

                                    // Audit Log
                                    Column {
                                        width: parent.width; spacing: 2; visible: root.spyRecentLog.length > 0
                                        Text { text: "Recent Hardware Access"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.DemiBold }
                                        Repeater {
                                            model: root.spyRecentLog.slice(0, 3)
                                            Text { required property var modelData; width: parent.width; elide: Text.ElideRight; text: modelData; color: root.colText; font.family: root.monoFont; font.pixelSize: 8 }
                                        }
                                    }
                                }
                            }

                            // ---- USBGUARD SHIELD CARD ----
                            Rectangle {
                                width: parent.width; height: ugCol.implicitHeight + 24; radius: 18
                                color: root.usbBlockedCount > 0 ? "#24F5B942" : root.colCardSub
                                border.color: root.usbBlockedCount > 0 ? "#66F5B942" : root.colRim

                                Column {
                                    id: ugCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 8
                                    RowLayout {
                                        width: parent.width
                                        Text { text: root.usbStrictLock ? "USB LOCKDOWN ACTIVE" : "USBGUARD SHIELD"; color: root.usbStrictLock ? "#FDA4AF" : root.colText; font.family: root.displayFont; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1.2 }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            visible: root.secUsbGuard; Layout.preferredWidth: 88; Layout.preferredHeight: 22; radius: 11
                                            color: root.usbStrictLock ? "#35F43F5E" : "#16FFFFFF"; border.color: root.usbStrictLock ? "#88F43F5E" : root.colRim
                                            Text { anchors.centerIn: parent; text: root.usbStrictLock ? "Unlock USB" : "Lock Ports"; color: root.usbStrictLock ? "#FDA4AF" : root.colText; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Medium }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "toggle-lock"]); usbRefreshDelay.restart(); } }
                                        }
                                    }
                                    Text {
                                        visible: !root.secUsbGuard || root.usbDevices.length === 0; width: parent.width; wrapMode: Text.WordWrap
                                        text: !root.secUsbGuard ? "USBGuard inactive" : "All connected USB devices authorized. Unknown devices are blocked automatically."
                                        color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10
                                    }
                                    Column {
                                        width: parent.width; spacing: 5; visible: root.secUsbGuard && root.usbDevices.length > 0
                                        Repeater {
                                            model: root.usbDevices
                                            Rectangle {
                                                required property var modelData; width: parent.width; height: 30; radius: 15
                                                color: modelData.blocked ? "#30F43F5E" : "#0EFFFFFF"; border.color: modelData.blocked ? "#77F43F5E" : "#14FFFFFF"
                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 6; spacing: 5
                                                    Text { text: (modelData.blocked ? "✕ " : "✓ ") + modelData.name; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 10; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Rectangle { visible: modelData.blocked; Layout.preferredWidth: 44; Layout.preferredHeight: 20; radius: 10; color: "#2838E8FF"; Text { anchors.centerIn: parent; text: "Once"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.DemiBold } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "allow", String(modelData.id)]); usbRefreshDelay.restart(); } } }
                                                    Rectangle { visible: modelData.blocked; Layout.preferredWidth: 46; Layout.preferredHeight: 20; radius: 10; color: "#2834D399"; Text { anchors.centerIn: parent; text: "Trust"; color: root.colGreen; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.DemiBold } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "trust", String(modelData.id)]); usbRefreshDelay.restart(); } } }
                                                    Rectangle { visible: !modelData.blocked; Layout.preferredWidth: 46; Layout.preferredHeight: 20; radius: 10; color: "#20FFFFFF"; Text { anchors.centerIn: parent; text: "Block"; color: "#FDA4AF"; font.family: root.uiFont; font.pixelSize: 9 } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "block", String(modelData.id)]); usbRefreshDelay.restart(); } } }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // ---- SOUND & AUDIO OUTPUT ----
                            Rectangle {
                                width: parent.width; height: sndCol.implicitHeight + 24; radius: 18
                                color: root.colCardSub; border.color: root.colRim
                                Column {
                                    id: sndCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 9
                                    RowLayout {
                                        width: parent.width
                                        Text { text: root.volMuted ? "SOUND (MUTED)" : "SOUND & OUTPUT"; color: root.colText; font.family: root.displayFont; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1.2 }
                                        Item { Layout.fillWidth: true }
                                        Text { text: root.volPct + "%"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }
                                    }
                                    RowLayout {
                                        width: parent.width; spacing: 10
                                        Rectangle {
                                            Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15
                                            color: root.volMuted ? "#35F43F5E" : "#18FFFFFF"
                                            Text { anchors.centerIn: parent; text: root.volMuted ? "󰖁" : "󰕾"; color: root.volMuted ? "#FDA4AF" : root.colText; font.family: root.monoFont; font.pixelSize: 13 }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]) }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 24; radius: 12; color: "#14FFFFFF"
                                            Rectangle {
                                                width: Math.max(24, parent.width * (root.volPct / 100.0)); height: parent.height; radius: 12
                                                gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0.0; color: root.volMuted ? "#88F43F5E" : "#0EA5E9" } GradientStop { position: 1.0; color: root.volMuted ? "#F43F5E" : "#38E8FF" } }
                                            }
                                            Rectangle { width: 20; height: 20; radius: 10; y: 2; x: Math.max(2, Math.min(parent.width - 22, parent.width * (root.volPct / 100.0) - 10)); color: "#FFFFFF" }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                function setX(mx) { root.setVolumePct(Math.round(Math.max(0, Math.min(1, mx / width)) * 100)); }
                                                onPressed: (m) => setX(m.x); onPositionChanged: (m) => { if (pressed) setX(m.x); }
                                            }
                                        }
                                    }
                                    Column {
                                        width: parent.width; spacing: 4; visible: root.audioSinks.length > 0
                                        Repeater {
                                            model: root.audioSinks
                                            Rectangle {
                                                required property var modelData; width: parent.width; height: 28; radius: 14
                                                color: modelData.active ? "#2038E8FF" : (skMa.containsMouse ? "#14FFFFFF" : "#08FFFFFF")
                                                border.color: modelData.active ? "#5538E8FF" : "transparent"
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

                            // ---- DISPLAY BRIGHTNESS (auto-shown on laptops) ----
                            Rectangle {
                                visible: root.hasBacklight; width: parent.width; height: 76; radius: 18; color: root.colCardSub; border.color: root.colRim
                                Column {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 8
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "BRIGHTNESS"; color: root.colText; font.family: root.displayFont; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1.2 }
                                        Item { Layout.fillWidth: true }
                                        Text { text: root.brightnessPct + "%"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }
                                    }
                                    Rectangle {
                                        width: parent.width; height: 24; radius: 12; color: "#14FFFFFF"
                                        Rectangle { width: Math.max(24, parent.width * (root.brightnessPct / 100.0)); height: parent.height; radius: 12; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0.0; color: "#0EA5E9" } GradientStop { position: 1.0; color: "#38E8FF" } } }
                                        Rectangle { width: 20; height: 20; radius: 10; y: 2; x: Math.max(2, Math.min(parent.width - 22, parent.width * (root.brightnessPct / 100.0) - 10)); color: "#FFFFFF" }
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; function setX(mx) { root.setBrightnessPct(5 + Math.round(Math.max(0, Math.min(1, mx / width)) * 95)); } onPressed: (m) => setX(m.x); onPositionChanged: (m) => { if (pressed) setX(m.x); } }
                                    }
                                }
                            }

                            // ---- HAND SPEED & MODE ----
                            Rectangle {
                                width: parent.width; height: 112; radius: 18; color: root.colCardSub; border.color: root.colRim
                                Column {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 9
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "HAND SENSITIVITY"; color: root.colText; font.family: root.displayFont; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1.2 }
                                        Item { Layout.fillWidth: true }
                                        Text { text: root.jarvisSens.toFixed(2) + "x"; color: root.colGold; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }
                                    }
                                    RowLayout {
                                        width: parent.width; spacing: 8
                                        Rectangle {
                                            Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 13; color: "#14FFFFFF"
                                            Text { anchors.centerIn: parent; text: "−"; color: root.colText; font.family: root.uiFont; font.pixelSize: 14; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.setSensitivity(root.jarvisSens - 0.15) }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 24; radius: 12; color: "#14FFFFFF"
                                            readonly property real norm: Math.max(0.0, Math.min(1.0, (root.jarvisSens - 0.4) / 2.0))
                                            Rectangle { width: Math.max(24, parent.width * parent.norm); height: parent.height; radius: 12; gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0.0; color: "#D97706" } GradientStop { position: 1.0; color: "#F5B942" } } }
                                            Rectangle { width: 20; height: 20; radius: 10; y: 2; x: Math.max(2, Math.min(parent.width - 22, parent.width * parent.norm - 10)); color: "#FFFFFF" }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; function setX(mx) { root.setSensitivity(0.4 + Math.max(0, Math.min(1, mx / width)) * 2.0); } onPressed: (m) => setX(m.x); onPositionChanged: (m) => { if (pressed) setX(m.x); } }
                                        }
                                        Rectangle {
                                            Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 13; color: "#14FFFFFF"
                                            Text { anchors.centerIn: parent; text: "+"; color: root.colText; font.family: root.uiFont; font.pixelSize: 14; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.setSensitivity(root.jarvisSens + 0.15) }
                                        }
                                    }
                                    RowLayout {
                                        width: parent.width; spacing: 8
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 14; color: "#12FFFFFF"; border.color: root.colRim
                                            Text { anchors.centerIn: parent; text: root.cmdGesturesOn ? "Swipes: Advanced" : "Mode: Beginner"; color: root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "gestures", "toggle"]) }
                                        }
                                        Rectangle {
                                            Layout.preferredWidth: 112; Layout.preferredHeight: 28; radius: 14; color: "#1E38E8FF"; border.color: "#4438E8FF"
                                            Text { anchors.centerIn: parent; text: "Calibrate"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openGestureGuide() }
                                        }
                                    }
                                }
                            }

                            // ---- CAMERA SOURCE (WEBCAM / WI-FI / ZERO-WIFI USB) ----
                            Rectangle {
                                width: parent.width; height: 120; radius: 18; color: root.colCardSub; border.color: root.colRim
                                Column {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 8
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "VISION SENSOR"; color: root.colText; font.family: root.displayFont; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1.2 }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            Layout.preferredWidth: 64; Layout.preferredHeight: 22; radius: 11; color: "#16FFFFFF"; border.color: root.colRim
                                            Text { anchors.centerIn: parent; text: "Preview"; color: root.colText; font.family: root.uiFont; font.pixelSize: 9 }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"]) }
                                        }
                                        Text { text: root.jarvisCamOk ? (" " + root.jarvisFps.toFixed(0) + " FPS") : " OFF"; color: root.jarvisCamOk ? root.colGreen : root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }
                                    }
                                    Row {
                                        spacing: 6; anchors.horizontalCenter: parent.horizontalCenter
                                        Repeater {
                                            model: root.detectedCameras
                                            Rectangle {
                                                required property var modelData
                                                readonly property bool isCur: root.jarvisCamera === String(modelData.src)
                                                width: Math.min(130, Math.max(88, camLbl.implicitWidth + 18)); height: 28; radius: 14
                                                color: isCur ? root.colCyan : "#12FFFFFF"; border.color: isCur ? root.colCyan : root.colRim
                                                Text { id: camLbl; anchors.centerIn: parent; text: modelData.label; color: isCur ? "#040A12" : root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.switchCamera(modelData.src) }
                                            }
                                        }
                                        Rectangle {
                                            readonly property bool isCur: root.jarvisCamera.indexOf("http") === 0 && root.jarvisCamera.indexOf("127.0.0.1") === -1
                                            width: 82; height: 28; radius: 14; color: isCur ? root.colCyan : "#12FFFFFF"; border.color: isCur ? root.colCyan : root.colRim
                                            Text { anchors.centerIn: parent; text: "Wi-Fi"; color: isCur ? "#040A12" : root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.switchCamera(droidInput.text.trim() || root.savedDroidcam) }
                                        }
                                        Rectangle {
                                            readonly property bool isCur: root.jarvisCamera.indexOf("127.0.0.1:4747") !== -1
                                            width: 88; height: 28; radius: 14; color: isCur ? root.colGreen : "#1A34D399"; border.color: "#5534D399"
                                            Text { anchors.centerIn: parent; text: "󰕓 USB"; color: isCur ? "#040A12" : root.colGreen; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-droidcam-usb"]) }
                                        }
                                    }
                                    RowLayout {
                                        width: parent.width; spacing: 6
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 15; color: "#0CFFFFFF"; border.color: droidInput.activeFocus ? root.colCyan : "#18FFFFFF"
                                            TextInput {
                                                id: droidInput; anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; verticalAlignment: TextInput.AlignVCenter; clip: true
                                                text: root.savedDroidcam; color: root.colText; selectionColor: root.colCyan; selectedTextColor: "#040A12"
                                                font.family: root.monoFont; font.pixelSize: 9; onAccepted: root.switchCamera(text)
                                            }
                                        }
                                        Rectangle {
                                            Layout.preferredWidth: 52; Layout.preferredHeight: 30; radius: 15; color: "#2838E8FF"
                                            Text { anchors.centerIn: parent; text: "Set"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.switchCamera(droidInput.text) }
                                        }
                                    }
                                }
                            }

                            // ---- WI-FI & INLINE PASSWORD ----
                            Rectangle {
                                width: parent.width; height: netCol.implicitHeight + 24; radius: 18; color: root.colCardSub; border.color: root.colRim
                                Column {
                                    id: netCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 8
                                    RowLayout {
                                        width: parent.width
                                        Text { text: root.netKind.toUpperCase(); color: root.colText; font.family: root.displayFont; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1.2 }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            Layout.preferredWidth: 56; Layout.preferredHeight: 22; radius: 11; color: "#14FFFFFF"
                                            Text { anchors.centerIn: parent; text: root.wifiScanning ? "..." : "Scan"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Medium }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd(["nmcli", "device", "wifi", "rescan"]); netRefreshDelay.restart(); } }
                                        }
                                    }
                                    Text { width: parent.width; elide: Text.ElideRight; text: root.netName + (root.netIp.length > 0 ? ("  ·  " + root.netIp) : ""); color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11 }
                                    Text { visible: root.wifiStatusMsg.length > 0; width: parent.width; elide: Text.ElideRight; text: root.wifiStatusMsg; color: root.wifiStatusMsg.toLowerCase().indexOf("fail") !== -1 ? root.colRed : root.colGreen; font.family: root.uiFont; font.pixelSize: 10 }

                                    Rectangle {
                                        visible: root.wifiPromptSsid.length > 0; width: parent.width; height: 76; radius: 14; color: "#16FFFFFF"; border.color: "#4438E8FF"
                                        Column {
                                            anchors.fill: parent; anchors.margins: 8; spacing: 6
                                            Text { text: "Password for " + root.wifiPromptSsid; color: root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                            RowLayout {
                                                width: parent.width; spacing: 5
                                                Rectangle {
                                                    Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 14; color: "#AA050A12"; border.color: wifiPassInput.activeFocus ? root.colCyan : "#24FFFFFF"
                                                    TextInput { id: wifiPassInput; anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; verticalAlignment: TextInput.AlignVCenter; clip: true; echoMode: root.wifiShowPass ? TextInput.Normal : TextInput.Password; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 11; onAccepted: root.connectWifi(root.wifiPromptSsid, wifiPassInput.text) }
                                                }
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

                            // ---- BLUETOOTH ----
                            Rectangle {
                                width: parent.width; height: btCol.implicitHeight + 24; radius: 18; color: root.colCardSub; border.color: root.colRim
                                Column {
                                    id: btCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 8
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "BLUETOOTH"; color: root.colText; font.family: root.displayFont; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1.2 }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            visible: root.btAvailable && root.btPowered; Layout.preferredWidth: 56; Layout.preferredHeight: 22; radius: 11; color: "#14FFFFFF"
                                            Text { anchors.centerIn: parent; text: root.btScanning ? "..." : "Scan"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Medium }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.btScanning = true; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-bt-helper", "scan"]); btScanDone.restart(); } }
                                        }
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

                            // ---- SYSTEM & RECOVERY ----
                            RowLayout {
                                width: parent.width; spacing: 8
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 17; color: "#12FFFFFF"; border.color: root.colRim
                                    Text { anchors.centerIn: parent; text: root.chimesEnabled ? "󰕾  Chimes" : "󰖁  Muted"; color: root.chimesEnabled ? root.colText : root.colMuted; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.chimesEnabled = !root.chimesEnabled; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", root.chimesEnabled ? "on" : "off"]); if (root.chimesEnabled) root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "click"]); } }
                                }
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 17; color: "#1EF43F5E"; border.color: "#44F43F5E"
                                    Text { anchors.centerIn: parent; text: "󰚦  E-Stop"; color: "#FDA4AF"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "stop"]) }
                                }
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 17; color: repMa.containsMouse ? "#2838E8FF" : "#12FFFFFF"; border.color: root.colRim
                                    Text { anchors.centerIn: parent; text: "󰁪  Repair"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }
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
    // 6) GESTURE GUIDE & CALIBRATION ARENA (OBSIDIAN GLASS)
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
                    gradient: Gradient { GradientStop { position: 0.0; color: "#F4101B2D" } GradientStop { position: 1.0; color: "#F8060B14" } }
                    border.color: root.colRim; border.width: 1.4
                    MouseArea { anchors.fill: parent }

                    Flickable {
                        anchors.fill: parent; anchors.margins: 22; contentHeight: guideCol.implicitHeight; contentWidth: width; boundsBehavior: Flickable.StopAtBounds
                        Column {
                            id: guideCol; width: parent.width; spacing: 16

                            RowLayout {
                                width: parent.width
                                Text { text: "SPATIAL GESTURE GUIDE"; color: root.colText; font.family: root.displayFont; font.pixelSize: 14; font.bold: true; font.letterSpacing: 2 }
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
                                        width: (guideCol.width - 20) / 3; height: 92; radius: 18
                                        color: "#0EFFFFFF"; border.color: root.colRim
                                        Column {
                                            anchors.fill: parent; anchors.margins: 12; spacing: 4
                                            Text { text: modelData.badge; color: modelData.col; font.family: root.displayFont; font.pixelSize: 8; font.bold: true; font.letterSpacing: 1 }
                                            Text { text: modelData.title; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }
                                            Text { width: parent.width; wrapMode: Text.WordWrap; text: modelData.desc; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10 }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                width: parent.width; height: calCol.implicitHeight + 28; radius: 20; color: "#0EFFFFFF"; border.color: root.colRim
                                Column {
                                    id: calCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 14; spacing: 12
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "CALIBRATION & PRACTICE"; color: root.colText; font.family: root.displayFont; font.pixelSize: 11; font.bold: true; font.letterSpacing: 1.5 }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            Layout.preferredWidth: 148; Layout.preferredHeight: 28; radius: 14; color: "#14FFFFFF"; border.color: root.colRim
                                            Text { anchors.centerIn: parent; text: root.cmdGesturesOn ? "Swipes: Advanced" : "Mode: Beginner"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "gestures", "toggle"]) }
                                        }
                                    }
                                    Text { width: parent.width; wrapMode: Text.WordWrap; text: root.calibMsg; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11 }
                                    RowLayout {
                                        width: parent.width; spacing: 14
                                        Rectangle {
                                            Layout.preferredWidth: 186; Layout.preferredHeight: 40; radius: 20
                                            gradient: Gradient { GradientStop { position: 0.0; color: "#38E8FF" } GradientStop { position: 1.0; color: "#0EA5E9" } }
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
                                                    width: 62; height: 62; radius: 31
                                                    scale: ptMa.containsMouse ? 1.16 : 1.0
                                                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }
                                                    gradient: Gradient {
                                                        GradientStop { position: 0.0; color: modelData.popped ? "#34D399" : "#2238E8FF" }
                                                        GradientStop { position: 1.0; color: modelData.popped ? "#059669" : "#100EA5E9" }
                                                    }
                                                    border.color: modelData.popped ? "#88FFFFFF" : "#5538E8FF"
                                                    Text { anchors.centerIn: parent; text: modelData.popped ? "✓" : ("Pop " + modelData.idx); color: modelData.popped ? "#040A12" : "#FFFFFF"; font.family: root.uiFont; font.pixelSize: modelData.popped ? 18 : 11; font.weight: Font.Bold }
                                                    MouseArea {
                                                        id: ptMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                        onClicked: { if (modelData.idx === 1) root.t1Popped = !root.t1Popped; else if (modelData.idx === 2) root.t2Popped = !root.t2Popped; else root.t3Popped = !root.t3Popped; }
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
    // 7) CLIPBOARD HISTORY GLASS DRAWER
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
                    anchors.top: parent.top; anchors.right: parent.right; anchors.topMargin: 58; anchors.rightMargin: 16
                    radius: 26; clip: true
                    gradient: Gradient { GradientStop { position: 0.0; color: "#F2101B2D" } GradientStop { position: 1.0; color: "#F6060B14" } }
                    border.color: root.colRim; border.width: 1.2
                    MouseArea { anchors.fill: parent }

                    Flickable {
                        anchors.fill: parent; anchors.margins: 20; contentHeight: clipCol.implicitHeight; contentWidth: width; boundsBehavior: Flickable.StopAtBounds
                        Column {
                            id: clipCol; width: parent.width; spacing: 10
                            RowLayout {
                                width: parent.width
                                Text { text: "CLIPBOARD"; color: root.colText; font.family: root.displayFont; font.pixelSize: 12; font.bold: true; font.letterSpacing: 1.6 }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    visible: root.clipItems.length > 0; Layout.preferredWidth: 68; Layout.preferredHeight: 24; radius: 12; color: "#20F43F5E"
                                    Text { anchors.centerIn: parent; text: "Clear"; color: "#FDA4AF"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-clip-helper", "wipe"]); root.clipItems = []; } }
                                }
                                Rectangle {
                                    Layout.preferredWidth: 26; Layout.preferredHeight: 26; radius: 13; color: "#14FFFFFF"
                                    Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11 }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.clipOpen = false }
                                }
                            }
                            Text { visible: root.clipItems.length === 0; width: parent.width; wrapMode: Text.WordWrap; text: "Copied text and screenshots appear here automatically."; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11 }
                            Repeater {
                                model: root.clipItems
                                Rectangle {
                                    required property var modelData; width: parent.width; height: 38; radius: 15
                                    color: clMa.containsMouse ? "#1E38E8FF" : "#0EFFFFFF"; border.color: clMa.containsMouse ? "#5538E8FF" : "#14FFFFFF"
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 8
                                        Text { text: modelData.is_image ? "󰋩" : "󰆏"; color: modelData.is_image ? root.colPurple : root.colCyan; font.family: root.monoFont; font.pixelSize: 13 }
                                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.preview; color: root.colText; font.family: root.uiFont; font.pixelSize: 11 }
                                        Rectangle {
                                            Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 11; color: delClMa.containsMouse ? "#CCF43F5E" : "#18FFFFFF"
                                            Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 9 }
                                            MouseArea { id: delClMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-clip-helper", "delete", String(modelData.id)]); clipDelRefresh.restart(); } }
                                        }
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
    // 7B) ENCRYPTED PERSONAL VAULT GLASS MODAL (gocryptfs)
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
                    gradient: Gradient { GradientStop { position: 0.0; color: "#F5101B2D" } GradientStop { position: 1.0; color: "#FA060B14" } }
                    border.color: root.vaultMounted ? "#6634D399" : root.colRim; border.width: 1.4
                    MouseArea { anchors.fill: parent }

                    Column {
                        id: vCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 24; spacing: 14
                        RowLayout {
                            width: parent.width
                            Text { text: root.vaultMounted ? "ENCRYPTED VAULT · OPEN" : (root.vaultInitialized ? "UNLOCK VAULT" : "CREATE VAULT"); color: root.vaultMounted ? root.colGreen : root.colText; font.family: root.displayFont; font.pixelSize: 13; font.bold: true; font.letterSpacing: 1.4 }
                            Item { Layout.fillWidth: true }
                            Rectangle { width: 28; height: 28; radius: 14; color: "#14FFFFFF"; Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11 } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.vaultOpen = false } }
                        }

                        Text {
                            width: parent.width; wrapMode: Text.WordWrap
                            text: root.vaultMounted
                                ? "Your AES-256-GCM encrypted ~/Vault is unlocked. It auto-locks whenever you lock your screen."
                                : (root.vaultInitialized ? "Enter your passphrase to decrypt and open ~/Vault." : "Choose a strong passphrase (6+ characters) to create your encrypted ~/Vault.")
                            color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11
                        }

                        Text {
                            visible: root.vaultStatusMsg.length > 0; width: parent.width; wrapMode: Text.WordWrap; text: root.vaultStatusMsg
                            color: (root.vaultStatusMsg.toLowerCase().indexOf("wrong") !== -1 || root.vaultStatusMsg.toLowerCase().indexOf("fail") !== -1 || root.vaultStatusMsg.toLowerCase().indexOf("at least") !== -1 || root.vaultStatusMsg.toLowerCase().indexOf("match") !== -1) ? root.colRed : root.colGreen
                            font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold
                        }

                        RowLayout {
                            visible: root.vaultMounted; width: parent.width; spacing: 10
                            Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 40; radius: 20
                                gradient: Gradient { GradientStop { position: 0.0; color: "#38E8FF" } GradientStop { position: 1.0; color: "#0EA5E9" } }
                                Text { anchors.centerIn: parent; text: "Open ~/Vault"; color: "#040A12"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.Bold }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.vaultOpen = false; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-vault-helper", "open"]); } }
                            }
                            Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 40; radius: 20; color: "#28F43F5E"; border.color: "#66F43F5E"
                                Text { anchors.centerIn: parent; text: "Lock Now"; color: "#FDA4AF"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.Bold }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.lockVaultNow() }
                            }
                        }

                        Column {
                            visible: !root.vaultMounted; width: parent.width; spacing: 10
                            RowLayout {
                                width: parent.width; spacing: 6
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 40; radius: 20; color: "#0EFFFFFF"; border.color: vPass1.activeFocus ? root.colCyan : root.colRim
                                    TextInput {
                                        id: vPass1; anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 14; verticalAlignment: TextInput.AlignVCenter; clip: true
                                        echoMode: root.vaultShowPass ? TextInput.Normal : TextInput.Password; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 12
                                        onAccepted: { if (!root.vaultInitialized) vPass2.forceActiveFocus(); else { const p = vPass1.text; vPass1.text = ""; root.runVaultWithPass("unlock", p); } }
                                        Text { visible: vPass1.text.length === 0; text: root.vaultInitialized ? "Vault passphrase..." : "New passphrase (6+ chars)..."; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
                                    }
                                }
                                Rectangle { Layout.preferredWidth: 40; Layout.preferredHeight: 40; radius: 20; color: "#14FFFFFF"; Text { anchors.centerIn: parent; text: root.vaultShowPass ? "󰈉" : "󰈈"; color: root.colText; font.family: root.monoFont; font.pixelSize: 14 } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.vaultShowPass = !root.vaultShowPass } }
                            }
                            Rectangle {
                                visible: !root.vaultInitialized; width: parent.width; height: 40; radius: 20; color: "#0EFFFFFF"; border.color: vPass2.activeFocus ? root.colCyan : root.colRim
                                TextInput {
                                    id: vPass2; anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 14; verticalAlignment: TextInput.AlignVCenter; clip: true
                                    echoMode: root.vaultShowPass ? TextInput.Normal : TextInput.Password; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 12
                                    onAccepted: { if (vPass1.text !== vPass2.text) { root.vaultStatusMsg = "Passphrases do not match"; return; } const p = vPass1.text; vPass1.text = ""; vPass2.text = ""; root.runVaultWithPass("init", p); }
                                    Text { visible: vPass2.text.length === 0; text: "Confirm new passphrase..."; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
                                }
                            }
                            Rectangle {
                                width: parent.width; height: 42; radius: 21
                                gradient: Gradient { GradientStop { position: 0.0; color: "#34D399" } GradientStop { position: 1.0; color: "#059669" } }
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
                anchors.fill: parent; radius: 17
                gradient: Gradient { GradientStop { position: 0.0; color: root.colGlassTop } GradientStop { position: 1.0; color: root.colGlassBot } }
                border.color: root.statusDotColor; border.width: 1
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
JARVIS_QML_EOF

echo "[4/5] Polishing Sway window chrome, Mako notifications, Foot terminal & Login CSS..."
# Refine Sway window border & titlebar colors in-place (preserves all Phase 1-5B bindings!)
if [[ -f "$HOME/.config/sway/config" ]]; then
  sed -i 's|^font pango:.*|font pango:Inter SemiBold 9|' "$HOME/.config/sway/config"
  sed -i 's|^default_border .*|default_border normal 1|' "$HOME/.config/sway/config"
  sed -i 's|^default_floating_border .*|default_floating_border normal 1|' "$HOME/.config/sway/config"
  sed -i 's|^client\.focused .*|client.focused          #38e8ff   #0b1422   #f1f7ff   #38e8ff   #2a5a78|' "$HOME/.config/sway/config"
  sed -i 's|^client\.focused_inactive .*|client.focused_inactive #172536   #070d16   #7e97ae   #172536   #142030|' "$HOME/.config/sway/config"
  sed -i 's|^client\.unfocused .*|client.unfocused        #111b28   #050910   #587085   #111b28   #111b28|' "$HOME/.config/sway/config"
fi

# Sleek Frosted Obsidian Mako Notifications
mkdir -p "$HOME/.config/mako"
cat <<'EOF' > "$HOME/.config/mako/config"
font=Inter 10
background-color=#0A1220EB
text-color=#F1F7FF
border-color=#38E8FF66
border-size=1
border-radius=16
padding=14
margin=16
width=340
default-timeout=2600

[urgency=critical]
border-color=#F43F5ECC
background-color=#1E0910F2
text-color=#FFE4E6
EOF

# Refined Obsidian Foot Terminal
mkdir -p "$HOME/.config/foot"
cat <<'EOF' > "$HOME/.config/foot/foot.ini"
[main]
font=JetBrainsMono Nerd Font:size=10.5
pad=16x16

[colors-dark]
alpha=0.92
background=060b14
foreground=e6f1ff
regular4=0ea5e9
regular6=38e8ff
regular3=f5b942
regular2=34d399
regular1=f43f5e
EOF

# Update ReGreet Login Screen CSS if Phase 4 installed greetd
if [[ -f /etc/greetd/regreet.css ]]; then
cat <<'REGREET_V6_EOF' | sudo tee /etc/greetd/regreet.css >/dev/null
window {
  background-color: rgba(4, 7, 13, 0.42);
  color: #f1f7ff;
  font-family: "Inter", sans-serif;
}
frame, box.background, .card {
  background-color: rgba(10, 17, 29, 0.86);
  border: 1px solid rgba(255, 255, 255, 0.16);
  border-radius: 26px;
  padding: 22px;
}
entry {
  background-color: rgba(255, 255, 255, 0.06);
  color: #ffffff;
  border: 1px solid rgba(255, 255, 255, 0.16);
  border-radius: 16px;
  padding: 9px 16px;
  caret-color: #38e8ff;
}
entry:focus {
  border-color: #38e8ff;
  box-shadow: 0 0 12px rgba(56, 232, 255, 0.30);
}
button {
  background-color: rgba(255, 255, 255, 0.08);
  color: #f1f7ff;
  border: 1px solid rgba(255, 255, 255, 0.14);
  border-radius: 16px;
  padding: 8px 18px;
  font-weight: 600;
}
button:hover {
  background-color: rgba(56, 232, 255, 0.22);
  border-color: rgba(56, 232, 255, 0.65);
}
button.suggested-action {
  background-color: #38e8ff;
  color: #040a12;
  border-color: #38e8ff;
}
REGREET_V6_EOF
fi

echo "[5/5] Reloading Sway, Mako & Quickshell live..."
if [[ -n "${SWAYSOCK:-}" ]]; then
  pkill -x quickshell 2>/dev/null || true
  pkill -x mako 2>/dev/null || true
  sleep 0.2
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v6.0 'OBSIDIAN SPATIAL' REVAMP APPLIED!"
echo "  * Zero rainbow neon boxes — frosted obsidian glass + ice cyan"
echo "  * Multi-pass optical bloom Core + radar sweep + hover tether"
echo "  * 3D specular-glass Smartwatch Desktop Orbs & Radial Hub"
echo "  * Inter + Orbitron typography across shell, apps & login"
echo "=============================================================="
