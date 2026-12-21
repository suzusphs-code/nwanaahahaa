#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v8.1 // MULTIMODAL HYBRID UPGRADE
# (Full Stabilized Camera Gestures + Air-Commands Mode + Offline Vosk Voice)
#
#   1. Upgrades `jarvisd_linux.py` (v6):
#        - KEEPS your full current camera gestures intact (`hand_mode="pointer"`,
#          still the default so nothing disappears!) with looser, steadier
#          MediaPipe thresholds (640x480 / 448px, conf 0.40/0.35, LOST_GRACE=16,
#          wider edge zone, EXT_ANGLE=132) to cut dropouts and edge pauses!
#        - Adds forgiving `hand_mode="commands"` (**Air Commands**) for daily use:
#          broad L/R/U/D waves, open palm play/pause, thumbs up/down volume —
#          zero continuous cursor fighting! Toggle with Super+Shift+J or Control Center.
#   2. Installs sandboxed offline Push-to-Talk voice daemon (`jarvis-voiced`):
#        - Runs in isolated `~/.jarvis-os/voice-venv` with `vosk` + ~40 MB
#          `vosk-model-small-en-us-0.15` (Apache-2.0, grammar-constrained)
#        - Systemd template unit `/etc/systemd/system/jarvis-voiced@.service`
#          enforces `PrivateNetwork=yes` + `RestrictAddressFamilies=AF_UNIX`
#          (TRUE zero-network isolation — even stronger than jarvisd!)
#        - Uses native `pw-record` (fallback: `parec`/`arecord`) only when active
#        - Respects Go Dark (`Super + Shift + D`): cuts mic immediately
#        - Optional "Hey Jarvis" wake word (`openWakeWord` ONNX) via helper
#          `~/.local/bin/jarvis-install-wakeword` (OFF by default to stay light)
#   3. Updates `jarvisctl` (unified `mode` + `voice` CLI) & `jarvis-spy-watchdog`
#      (whitelists `JARVIS Voice`, checks `voice_airgap`, fixes CIDR airgap check!)
#   4. Patches Quickshell HUD (`shell.qml`) with top-bar mic pill + Multimodal
#      Input card in Control Center (`Pointer + Gestures` | `Air Commands` |
#      `Talk (Super+A)` | `Wake`) — zero `Variants` `index` bug!
#   5. Adds deduplicated Sway shortcuts: `Super+A` (Talk) & `Super+Shift+J` (Mode)
# ==============================================================================
set -euo pipefail

JARVIS_HOME="$HOME/.jarvis-os"
JARVIS_CFG="$HOME/.config/jarvis"
JARVIS_DATA="$HOME/.local/share/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"
BIN_DIR="$HOME/.local/bin"
VOICE_VENV="$JARVIS_HOME/voice-venv"
VOSK_DIR="$JARVIS_DATA/vosk-model-small-en-us-0.15"
VOSK_URL="https://alphacephei.com/vosk/models/vosk-model-small-en-us-0.15.zip"
MY_UID="$(id -u)"

echo ""
echo "=============================================================="
echo "   J.A.R.V.I.S  O S  v8.1  //  MULTIMODAL HYBRID UPGRADE      "
echo "=============================================================="
echo ""

mkdir -p "$JARVIS_HOME" "$JARVIS_CFG" "$JARVIS_DATA" "$QS_DIR" "$BIN_DIR"

echo "[1/7] Installing unzip & curl (needed for Vosk model setup)..."
sudo pacman -S --noconfirm --needed unzip curl >/dev/null

echo "[2/7] Upgrading jarvisd_linux.py (v6: Stabilized Pointer Gestures + Air-Commands)..."
cp "$JARVIS_HOME/jarvisd_linux.py" "$JARVIS_HOME/jarvisd_linux.py.bak-pre-v81" 2>/dev/null || true
cat <<'JARVISD_V6_EOF' > "$JARVIS_HOME/jarvisd_linux.py"
#!/usr/bin/env python3
"""
JARVIS OS - Linux Kernel-Level Gesture Daemon (jarvisd_linux.py)

Runs as a native Linux user service on Arch / EndeavourOS (Wayland / Sway / KDE Plasma):
  * Input backend: Linux kernel /dev/uinput via python-evdev (virtual mouse + wheel + keyboard).
  * Vision backend: MediaPipe Tasks HandLandmarker (1.x, Python 3.9-3.14) with automatic fallback
    to legacy mp.solutions.hands. Supports both V4L2 webcams (/dev/video0) and DroidCam HTTP URLs.
  * OS backend: Sway IPC (swaymsg) + PipeWire (wpctl) + playerctl + brightnessctl + grim + wofi
    + notify-send, with automatic uinput hotkey fallbacks on KDE Plasma / X11.
  * Control socket: /tmp/jarvisd.sock (JSON-line API for hotkeys, Waybar, voice, and future AI).
  * HUD telemetry: /tmp/jarvis_status.json (polled live by Waybar).

Gestures (same effortless core + anti-flutter engine):
  Open hand move       Smooth 120 Hz trackpad-style cursor (4-point palm anchor + anti-jump)
  Thumb + Index pinch  Left click / drag (lookback aiming + soft lock)
  Index + Middle up    Native mouse-wheel scrolling
  Fist                 Clutch / pause (hold 2.5 s -> sleep)
  Open palm (asleep)   Hold 0.6 s -> wake
  THREE + swipe L/R    Previous / Next workspace (or browser tab in browser context)
  THREE + swipe U/D    Launcher / Switch window
  THREE + hold         Screenshot (grim -> ~/Pictures)
  HORNS + swipe L/R/U  Move/tile window left / right / fullscreen
  HORNS + hold         Close active window (asks for repeat confirmation)
  ILY + swipe U/D/L/R  Brightness up/down, Mute, Play/Pause (hold -> cycle profile)
  THUMB UP / DOWN      Volume up / down (repeats while held)
  TWO OPEN PALMS 1.5s  EMERGENCY STOP (releases all buttons, sleeps, latches until hands away)

Usage:
  python jarvisd_linux.py --awake --camera http://192.168.1.5:4747/mjpegfeed?640x480
  python jarvisd_linux.py --camera 0 --preview
  python jarvisd_linux.py --selftest
"""
import argparse
import atexit
import collections
import glob
import json
import math
import os
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
import urllib.request

import cv2
import numpy as np

try:
    import mediapipe as mp
except ImportError:
    mp = None

try:
    import evdev
    from evdev import UInput, ecodes as e
except ImportError:
    evdev = None
    UInput = None
    e = None

# ====================== Config ======================
CONFIG_DIR = os.path.expanduser("~/.config/jarvis")
DATA_DIR = os.path.expanduser("~/.local/share/jarvis")
CONFIG_FILE = os.path.join(CONFIG_DIR, "config.json")
RUNTIME_DIR = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}", "jarvis")
os.makedirs(RUNTIME_DIR, mode=0o700, exist_ok=True)
try:
    os.chmod(RUNTIME_DIR, 0o700)
except OSError:
    pass
STATUS_FILE = os.path.join(RUNTIME_DIR, "status.json")
SOCK_PATH = os.path.join(RUNTIME_DIR, "jarvisd.sock")
MODEL_PATH = os.path.join(DATA_DIR, "hand_landmarker.task")
MODEL_URL = "https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/latest/hand_landmarker.task"

WIDTH, HEIGHT = 640, 480
PROC_WIDTH = 448
CAM_FPS = 30
CAMERA_TIMEOUT = 1.5
RECONNECT_EVERY = 2.5

DOMINANT = "Right"
SINGLE_HAND_ANY = True
MAX_HANDS_DETECTED = 2
MIN_PALM_FRAC = 0.035
REL_SIZE_MIN = 0.60

# Gestures & anti-flutter motion (carried over from tuned smooth build)
Z_WEIGHT = 0.2
EXT_ANGLE = 132.0
CURLED_ANGLE = 105.0
CONFIRM_FRAMES = 2
CONFIRM_BY_MODE = {"SCROLL": 4, "PAUSED": 3}
PINCH_LOOKBACK = 0.06
DEFAULT_PINCH_ON = 0.30
DEFAULT_PINCH_OFF = 0.42
RIGHT_PINCH_ON = 0.27
RIGHT_PINCH_OFF = 0.40
DOUBLE_CLICK_WINDOW = 0.45
DOUBLE_CLICK_DAMP = 0.25
DEFAULT_ZONE_X = (0.10, 0.90)
DEFAULT_ZONE_Y = (0.10, 0.85)
CURSOR_POINTS = (0, 5, 9, 17)
DRAG_THRESHOLD = 35.0
LOST_GRACE = 16
PINCH_DRAG_RELEASE_EXTRA = 2

MIN_CUTOFF = 0.65
BETA = 0.002
GLIDE_SPEED = 20.0
CURSOR_DEADZONE = 1.6
CURSOR_MAX_STEP = 60.0
CURSOR_MIN_ZONE_X = 0.30
CURSOR_MIN_ZONE_Y = 0.24
RAW_JUMP_PALMS = 0.65
DROPOUT_RESET_S = 0.12

REACH_BOOST = 0.75
ACCEL_MIN = 0.35
ACCEL_MAX = 1.40
ACCEL_SPEED = 1800.0
GLITCH_FRAC = 0.12
DEFAULT_PALM_FRAC = 0.09
SCROLL_GAIN = 0.18
SCROLL_DEADZONE = 1.8

# Wake / Sleep
AUTO_WAKE = True
WAKE_HOLD = 0.6
WAKE_GRACE = 0.35
SLEEP_IDLE = 30.0
SLEEP_FIST_HOLD = 2.5
ASLEEP_FPS_IDLE = 4
ASLEEP_FPS_ACTIVE = 10

# Command gestures
COMMAND_GESTURES = False
HAND_MODE = "pointer"  # "pointer" (full current camera gestures) or "commands" (forgiving Air-Commands, no cursor stealing)
AIR_SWIPE_DIST = 1.10
AIR_SWIPE_SPEED = 2.0
AIR_SWIPE_WINDOW = 0.70
AIR_AXIS_RATIO = 1.45
AIR_COOLDOWN = 0.85
AIR_PALM_HOLD = 0.95
AIR_THUMB_HOLD = 0.55
CMD_ARM_TIME = 0.25
CMD_FREEZE_AFTER = 0.20
CMD_GRACE = 0.20
CMD_REARM = 0.35
CMD_COOLDOWN = 0.9
CMD_HOLD_TIME = 1.15
CMD_STILL = 0.45
CMD_SWIPE_DIST = 1.45
CMD_SWIPE_SPEED = 2.8
CMD_SWIPE_WINDOW = 0.45
CMD_AXIS_RATIO = 1.65
THUMB_HOLD = 0.65
THUMB_REPEAT = 0.40
THUMB_MAX_REPEATS = 12
THUMB_VERT_MIN = 0.45
THUMB_AXIS = 1.5
THUMB_CLEAR = 0.15
KEYBOARD_THUMB_OUT = 0.75

ESTOP_HOLD = 1.5
ESTOP_COOLDOWN = 3.0
ESTOP_CLEAR_AFTER = 1.5
CONFIRM_TIMEOUT = 4.0
ACTION_GLOBAL_GAP = 0.35
PROFILE_TIMEOUT = 90.0

SCREEN_W, SCREEN_H = 1920, 1080
HAND_CONNECTIONS = (
    (0, 1), (1, 2), (2, 3), (3, 4),
    (0, 5), (5, 6), (6, 7), (7, 8),
    (5, 9), (9, 10), (10, 11), (11, 12),
    (9, 13), (13, 14), (14, 15), (15, 16),
    (13, 17), (0, 17), (17, 18), (18, 19), (19, 20),
)
FINGER_JOINTS = ((5, 6, 8), (9, 10, 12), (13, 14, 16), (17, 18, 20))
THUMB_POSES = ("thumbup", "thumbdown")


# ====================== Config persistence ======================
class Settings:
    def __init__(self):
        self.camera = 0               # int index OR str URL (DroidCam)
        self.sens = 1.0
        self.pinch_on = DEFAULT_PINCH_ON
        self.pinch_off = DEFAULT_PINCH_OFF
        self.zone_x = DEFAULT_ZONE_X
        self.zone_y = DEFAULT_ZONE_Y
        self.owner_palm = None
        self.dominant = DOMINANT
        self.cmd_gestures = COMMAND_GESTURES
        self.hand_mode = HAND_MODE

    def load(self):
        try:
            with open(CONFIG_FILE, "r", encoding="utf-8") as f:
                d = json.load(f)
        except Exception:
            return
        if "camera" in d:
            self.camera = d["camera"]
        if "sens" in d:
            self.sens = min(3.0, max(0.3, float(d["sens"])))
        if "pinch_on" in d and "pinch_off" in d:
            on, off = float(d["pinch_on"]), float(d["pinch_off"])
            if 0.10 <= on < off <= 0.60:
                self.pinch_on, self.pinch_off = on, off
        if "zone_x" in d and "zone_y" in d:
            self.zone_x = (float(d["zone_x"][0]), float(d["zone_x"][1]))
            self.zone_y = (float(d["zone_y"][0]), float(d["zone_y"][1]))
        if d.get("owner_palm"):
            self.owner_palm = float(d["owner_palm"])
        if d.get("dominant") in ("Right", "Left"):
            self.dominant = d["dominant"]
        if "cmd_gestures" in d:
            self.cmd_gestures = bool(d["cmd_gestures"])
        if d.get("hand_mode") in ("pointer", "commands"):
            self.hand_mode = str(d["hand_mode"])

    def save(self):
        os.makedirs(CONFIG_DIR, exist_ok=True)
        d = {
            "camera": self.camera,
            "sens": round(self.sens, 2),
            "pinch_on": round(self.pinch_on, 4),
            "pinch_off": round(self.pinch_off, 4),
            "zone_x": list(self.zone_x),
            "zone_y": list(self.zone_y),
            "owner_palm": self.owner_palm,
            "dominant": self.dominant,
            "cmd_gestures": bool(self.cmd_gestures),
            "hand_mode": str(self.hand_mode),
        }
        try:
            with open(CONFIG_FILE, "w", encoding="utf-8") as f:
                json.dump(d, f, indent=2)
        except Exception as err:
            print("[jarvisd] Could not save config:", err)


# ====================== Linux Kernel uinput Virtual Hardware ======================
class LinuxVirtualInput:
    """Creates a native Linux virtual mouse + keyboard via /dev/uinput.
    A 120 Hz background thread smoothly drains queued relative cursor motion so pointer
    gliding stays silky even when camera tracking runs at 25-30 FPS."""

    def __init__(self, fake=False):
        self.fake = fake or (UInput is None)
        self.ui = None
        self.lock = threading.RLock()
        self.rem_x = 0.0
        self.rem_y = 0.0
        self.frac_x = 0.0
        self.frac_y = 0.0
        self.btn_down = False
        self.running = True
        self.events = []              # populated in fake/selftest mode
        if not self.fake:
            cap = {
                e.EV_REL: [e.REL_X, e.REL_Y, e.REL_WHEEL, e.REL_HWHEEL],
                e.EV_KEY: (
                    [e.BTN_LEFT, e.BTN_RIGHT, e.BTN_MIDDLE]
                    + list(range(1, 128))
                    + [e.KEY_LEFTMETA, e.KEY_RIGHTMETA, e.KEY_VOLUMEUP, e.KEY_VOLUMEDOWN,
                       e.KEY_MUTE, e.KEY_PLAYPAUSE, e.KEY_NEXTSONG, e.KEY_PREVIOUSSONG]
                ),
            }
            self.ui = UInput(cap, name="JARVIS-OS Virtual Hand Controller", version=0x1)
            threading.Thread(target=self._glide_loop, daemon=True).start()

    def queue_move(self, dx, dy):
        with self.lock:
            self.rem_x += float(dx)
            self.rem_y += float(dy)
            if self.fake and (abs(dx) > 1e-6 or abs(dy) > 1e-6):
                self.events.append(("rel", round(dx, 2), round(dy, 2)))

    def clear_motion(self):
        with self.lock:
            self.rem_x = self.rem_y = 0.0
            self.frac_x = self.frac_y = 0.0

    def _glide_loop(self):
        last = time.perf_counter()
        while self.running:
            time.sleep(0.008)
            now = time.perf_counter()
            dt = min(now - last, 0.05)
            last = now
            with self.lock:
                if abs(self.rem_x) < 0.05 and abs(self.rem_y) < 0.05:
                    continue
                a = 1.0 - math.exp(-GLIDE_SPEED * dt)
                sx = self.rem_x * a
                sy = self.rem_y * a
                self.rem_x -= sx
                self.rem_y -= sy
                self.frac_x += sx
                self.frac_y += sy
                ix = int(round(self.frac_x))
                iy = int(round(self.frac_y))
                if ix or iy:
                    self.frac_x -= ix
                    self.frac_y -= iy
                    if self.ui is not None:
                        if ix:
                            self.ui.write(e.EV_REL, e.REL_X, ix)
                        if iy:
                            self.ui.write(e.EV_REL, e.REL_Y, iy)
                        self.ui.syn()

    def mouse_down(self, btn="left"):
        with self.lock:
            if btn == "left":
                self.btn_down = True
            if self.fake:
                self.events.append(("down", btn))
                return
            code = {"left": e.BTN_LEFT, "right": e.BTN_RIGHT, "middle": e.BTN_MIDDLE}[btn]
            self.ui.write(e.EV_KEY, code, 1)
            self.ui.syn()

    def mouse_up(self, btn="left"):
        with self.lock:
            if btn == "left":
                if not self.btn_down:
                    return
                self.btn_down = False
            if self.fake:
                self.events.append(("up", btn))
                return
            code = {"left": e.BTN_LEFT, "right": e.BTN_RIGHT, "middle": e.BTN_MIDDLE}[btn]
            self.ui.write(e.EV_KEY, code, 0)
            self.ui.syn()

    def click(self, btn="right"):
        self.mouse_down(btn)
        time.sleep(0.015)
        self.mouse_up(btn)

    def scroll(self, steps):
        steps = int(steps)
        if not steps:
            return
        with self.lock:
            if self.fake:
                self.events.append(("scroll", steps))
                return
            self.ui.write(e.EV_REL, e.REL_WHEEL, steps)
            self.ui.syn()

    def send_combo(self, key_names):
        if self.fake:
            self.events.append(("combo", tuple(key_names)))
            return True
        name_map = {
            "ctrl": e.KEY_LEFTCTRL, "shift": e.KEY_LEFTSHIFT, "alt": e.KEY_LEFTALT,
            "super": e.KEY_LEFTMETA, "tab": e.KEY_TAB, "esc": e.KEY_ESC, "enter": e.KEY_ENTER,
            "left": e.KEY_LEFT, "right": e.KEY_RIGHT, "up": e.KEY_UP, "down": e.KEY_DOWN,
            "c": e.KEY_C, "v": e.KEY_V, "x": e.KEY_X, "z": e.KEY_Z, "y": e.KEY_Y,
            "a": e.KEY_A, "w": e.KEY_W, "t": e.KEY_T, "q": e.KEY_Q, "f": e.KEY_F,
            "d": e.KEY_D, "f4": e.KEY_F4, "volup": e.KEY_VOLUMEUP, "voldown": e.KEY_VOLUMEDOWN,
            "mute": e.KEY_MUTE, "play": e.KEY_PLAYPAUSE, "next": e.KEY_NEXTSONG, "prev": e.KEY_PREVIOUSSONG,
        }
        codes = [name_map[k] for k in key_names if k in name_map]
        if not codes:
            return False
        with self.lock:
            for c_ in codes:
                self.ui.write(e.EV_KEY, c_, 1)
            self.ui.syn()
            time.sleep(0.015)
            for c_ in reversed(codes):
                self.ui.write(e.EV_KEY, c_, 0)
            self.ui.syn()
        return True

    def close(self):
        self.running = False
        self.mouse_up("left")
        if self.ui is not None:
            try:
                self.ui.close()
            except Exception:
                pass


# ====================== Linux OS & Compositor Controller ======================
def discover_session_env(base_env=None):
    """Discovers live Sway/Wayland/DBus sockets inside /run/user/<uid> so jarvisd works
    reliably even when launched from a kernel-air-gapped systemd system unit."""
    env = dict(os.environ if base_env is None else base_env)
    uid = os.getuid()
    rt = env.get("XDG_RUNTIME_DIR") or f"/run/user/{uid}"
    env["XDG_RUNTIME_DIR"] = rt
    bus = os.path.join(rt, "bus")
    if not env.get("DBUS_SESSION_BUS_ADDRESS") and os.path.exists(bus):
        env["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path={bus}"
    cur_sway = env.get("SWAYSOCK", "")
    if not cur_sway or not os.path.exists(cur_sway):
        cands = sorted(glob.glob(os.path.join(rt, f"sway-ipc.{uid}.*.sock")),
                       key=lambda p: os.path.getmtime(p) if os.path.exists(p) else 0, reverse=True)
        if cands:
            env["SWAYSOCK"] = cands[0]
    cur_wl = env.get("WAYLAND_DISPLAY", "")
    if not cur_wl or not os.path.exists(os.path.join(rt, cur_wl)):
        wl_cands = sorted(glob.glob(os.path.join(rt, "wayland-*")))
        wl_cands = [os.path.basename(p) for p in wl_cands if not p.endswith(".lock")]
        if wl_cands:
            env["WAYLAND_DISPLAY"] = wl_cands[0]
    env.setdefault("QT_QPA_PLATFORM", "wayland;xcb")
    return env


class LinuxSystem:
    """Native Linux OS control: Sway IPC (with KDE/uinput fallbacks), PipeWire audio,
    playerctl media, brightnessctl, grim screenshots, wofi launcher, and HUD notifications."""

    def __init__(self, vinput, dry_run=False):
        self.vinput = vinput
        self.dry_run = dry_run
        self._has_sway_override = None
        self.log = []

    @property
    def has_sway(self):
        if self._has_sway_override is not None:
            return self._has_sway_override
        if not shutil.which("swaymsg"):
            return False
        env = discover_session_env()
        return bool(env.get("SWAYSOCK") and os.path.exists(env["SWAYSOCK"]))

    @has_sway.setter
    def has_sway(self, val):
        self._has_sway_override = bool(val)

    def _run(self, cmd, check_out=False):
        if self.dry_run:
            self.log.append(tuple(cmd))
            return True, ""
        env = discover_session_env()
        try:
            if check_out:
                out = subprocess.check_output(cmd, stderr=subprocess.DEVNULL, timeout=1.5, env=env)
                return True, out.decode("utf-8", "ignore").strip()
            subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True, env=env)
            return True, ""
        except Exception as err:
            return False, str(err)

    def notify(self, title, body="", urgency="normal"):
        if self.dry_run:
            self.log.append(("notify", title, body))
            return
        if shutil.which("notify-send"):
            self._run(["notify-send", "-u", urgency, "-t", "2200", "-a", "JARVIS OS", title, body])

    def _sway(self, command):
        if not self.has_sway:
            return False
        ok, _ = self._run(["swaymsg", command])
        return ok

    def screen_resolution(self):
        if not self.has_sway or self.dry_run:
            return SCREEN_W, SCREEN_H
        ok, raw = self._run(["swaymsg", "-t", "get_outputs"], check_out=True)
        if not ok or not raw:
            return SCREEN_W, SCREEN_H
        try:
            outs = json.loads(raw)
            for o in outs:
                if o.get("focused") or o.get("active"):
                    rect = o.get("rect") or {}
                    w_ = int(rect.get("width", 0))
                    h_ = int(rect.get("height", 0))
                    if w_ >= 640 and h_ >= 480:
                        return w_, h_
        except Exception:
            pass
        return SCREEN_W, SCREEN_H

    def active_app(self):
        if not self.has_sway or self.dry_run:
            return ""
        ok, raw = self._run(["swaymsg", "-t", "get_tree"], check_out=True)
        if not ok or not raw:
            return ""
        try:
            tree = json.loads(raw)
        except Exception:
            return ""
        stack = [tree]
        while stack:
            node = stack.pop()
            if node.get("focused"):
                return (node.get("app_id") or (node.get("window_properties") or {}).get("class") or "").lower()
            stack.extend(node.get("nodes", []))
            stack.extend(node.get("floating_nodes", []))
        return ""

    def workspace_prev(self):
        if self._sway("workspace prev"):
            return True, "Previous workspace"
        self.vinput.send_combo(["ctrl", "super", "left"])
        return True, "Previous workspace"

    def workspace_next(self):
        if self._sway("workspace next"):
            return True, "Next workspace"
        self.vinput.send_combo(["ctrl", "super", "right"])
        return True, "Next workspace"

    def launcher(self):
        hub = os.path.expanduser("~/.local/bin/jarvis-apps")
        if os.path.isfile(hub):
            self._run([hub])
            return True, "Radial App Hub"
        if shutil.which("wofi"):
            self._run(["pkill", "-x", "wofi"])
            time.sleep(0.05)
            self._run(["wofi", "--show", "drun", "--prompt", "JARVIS LAUNCH //"])
            return True, "App launcher"
        self.vinput.send_combo(["super"])
        return True, "App launcher"

    def window_switch(self):
        if self._sway("focus next"):
            return True, "Switched window"
        self.vinput.send_combo(["alt", "tab"])
        return True, "Switched window"

    def window_move_left(self):
        if self._sway("move left"):
            return True, "Window moved left"
        self.vinput.send_combo(["super", "left"])
        return True, "Window snapped left"

    def window_move_right(self):
        if self._sway("move right"):
            return True, "Window moved right"
        self.vinput.send_combo(["super", "right"])
        return True, "Window snapped right"

    def window_fullscreen(self):
        if self._sway("fullscreen toggle"):
            return True, "Fullscreen toggled"
        self.vinput.send_combo(["super", "up"])
        return True, "Maximize toggled"

    def window_floating(self):
        if self._sway("floating toggle"):
            return True, "Floating toggled"
        self.vinput.send_combo(["super", "down"])
        return True, "Window minimized"

    def window_close(self):
        if self._sway("kill"):
            return True, "Window closed"
        self.vinput.send_combo(["alt", "f4"])
        return True, "Window closed"

    def volume_step(self, delta_pct):
        if shutil.which("wpctl"):
            amt = f"{abs(delta_pct)}%" + ("+" if delta_pct > 0 else "-")
            self._run(["wpctl", "set-volume", "-l", "1.5", "@DEFAULT_AUDIO_SINK@", amt])
            return True, f"Volume {'+' if delta_pct > 0 else '-'}{abs(delta_pct)}%"
        self.vinput.send_combo(["volup" if delta_pct > 0 else "voldown"])
        return True, "Volume adjusted"

    def volume_mute(self):
        if shutil.which("wpctl"):
            self._run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
            return True, "Mute toggled"
        self.vinput.send_combo(["mute"])
        return True, "Mute toggled"

    def media(self, cmd):
        if shutil.which("playerctl"):
            self._run(["playerctl", cmd])
            return True, f"Media: {cmd}"
        key = {"play-pause": "play", "next": "next", "previous": "prev"}.get(cmd, "play")
        self.vinput.send_combo([key])
        return True, f"Media: {cmd}"

    def brightness_step(self, delta_pct):
        if shutil.which("brightnessctl"):
            arg = f"+{delta_pct}%" if delta_pct > 0 else f"{abs(delta_pct)}%-"
            self._run(["brightnessctl", "set", arg])
            return True, f"Brightness {delta_pct:+d}%"
        return False, "brightnessctl not installed"

    def screenshot(self):
        pics = os.path.expanduser("~/Pictures")
        os.makedirs(pics, exist_ok=True)
        path = os.path.join(pics, time.strftime("jarvis_%Y%m%d_%H%M%S.png"))
        if shutil.which("grim"):
            self._run(["grim", path])
            return True, f"Screenshot saved"
        return False, "grim not installed"

    def toggle_keyboard(self):
        if shutil.which("wvkbd-mobintl"):
            rc = subprocess.run(["pgrep", "-x", "wvkbd-mobintl"], stdout=subprocess.DEVNULL).returncode
            if rc == 0:
                self._run(["pkill", "-x", "wvkbd-mobintl"])
                return True, "Keyboard closed"
            self._run(["wvkbd-mobintl", "-L", "260"])
            return True, "On-screen keyboard opened"
        return False, "wvkbd not installed"

    def launch_app(self, app_id):
        allow = {
            "terminal": ["foot"],
            "browser": ["firefox"],
            "files": ["dolphin"],
            "launcher": ["wofi", "--show", "drun"],
        }
        cmd = allow.get(app_id)
        if not cmd:
            return False, f"Unknown app {app_id}"
        if self.has_sway:
            self._sway("exec -- " + " ".join(cmd))
        else:
            self._run(cmd)
        return True, f"Opening {app_id}"


# ====================== Action Manager (Gesture + Voice/AI Socket Ready) ======================
PROFILES = {
    "default": {
        "three.left": "workspace.prev", "three.right": "workspace.next",
        "three.up": "launcher", "three.down": "window.switch", "three.hold": "screenshot",
        "horns.left": "window.left", "horns.right": "window.right",
        "horns.up": "window.fullscreen", "horns.down": "window.floating", "horns.hold": "window.close",
        "ily.up": "brightness.up", "ily.down": "brightness.down",
        "ily.left": "volume.mute", "ily.right": "media.playpause", "ily.hold": "profile.next",
        "thumbup.hold": "volume.up", "thumbdown.hold": "volume.down",
        "shaka.hold": "keyboard.toggle",
        "air.left": "workspace.prev", "air.right": "workspace.next",
        "air.up": "launcher", "air.down": "window.switch", "air.palm": "media.playpause",
    },
    "edit": {
        "three.left": "edit.copy", "three.right": "edit.paste",
        "three.up": "edit.cut", "three.down": "edit.select_all",
        "horns.left": "edit.undo", "horns.right": "edit.redo",
    },
    "media": {
        "three.left": "media.prev", "three.right": "media.next",
        "three.up": "volume.up", "three.down": "volume.down",
        "three.hold": "media.playpause",
    },
}
PROFILE_ORDER = ("default", "edit", "media")
BROWSER_HINTS = ("firefox", "chromium", "chrome", "brave", "zen", "vivaldi")


class ActionManager:
    def __init__(self, osys, clock=time.time):
        self.osys = osys
        self.clock = clock
        self.lock = threading.RLock()
        self.profile = "default"
        self.profile_last = clock()
        self.last_any = -1e9
        self.last_run = {}
        self.pending = None
        self.estopped = False
        self.estop_at = -1e9
        self.estop_clear_since = None
        self.on_estop = None
        self.reg = {
            "workspace.prev": (lambda: osys.workspace_prev(), "safe", 0.5, False),
            "workspace.next": (lambda: osys.workspace_next(), "safe", 0.5, False),
            "launcher": (lambda: osys.launcher(), "safe", 0.8, False),
            "window.switch": (lambda: osys.window_switch(), "safe", 0.5, False),
            "window.left": (lambda: osys.window_move_left(), "safe", 0.5, False),
            "window.right": (lambda: osys.window_move_right(), "safe", 0.5, False),
            "window.fullscreen": (lambda: osys.window_fullscreen(), "safe", 0.6, False),
            "window.floating": (lambda: osys.window_floating(), "safe", 0.6, False),
            "window.close": (lambda: osys.window_close(), "confirm", 1.2, False),
            "screenshot": (lambda: osys.screenshot(), "safe", 1.5, False),
            "volume.up": (lambda: osys.volume_step(+5), "safe", 0.2, True),
            "volume.down": (lambda: osys.volume_step(-5), "safe", 0.2, True),
            "volume.mute": (lambda: osys.volume_mute(), "safe", 0.6, False),
            "media.playpause": (lambda: osys.media("play-pause"), "safe", 0.6, False),
            "media.next": (lambda: osys.media("next"), "safe", 0.6, False),
            "media.prev": (lambda: osys.media("previous"), "safe", 0.6, False),
            "brightness.up": (lambda: osys.brightness_step(+10), "safe", 0.4, False),
            "brightness.down": (lambda: osys.brightness_step(-10), "safe", 0.4, False),
            "keyboard.toggle": (lambda: osys.toggle_keyboard(), "safe", 1.0, False),
            "edit.copy": (lambda: (osys.vinput.send_combo(["ctrl", "c"]), "Copied"), "safe", 0.5, False),
            "edit.paste": (lambda: (osys.vinput.send_combo(["ctrl", "v"]), "Pasted"), "safe", 0.5, False),
            "edit.cut": (lambda: (osys.vinput.send_combo(["ctrl", "x"]), "Cut"), "safe", 0.5, False),
            "edit.select_all": (lambda: (osys.vinput.send_combo(["ctrl", "a"]), "Selected all"), "safe", 0.5, False),
            "edit.undo": (lambda: (osys.vinput.send_combo(["ctrl", "z"]), "Undo"), "safe", 0.4, False),
            "edit.redo": (lambda: (osys.vinput.send_combo(["ctrl", "y"]), "Redo"), "safe", 0.4, False),
            "browser.tab_prev": (lambda: (osys.vinput.send_combo(["ctrl", "shift", "tab"]), "Previous tab"), "safe", 0.35, False),
            "browser.tab_next": (lambda: (osys.vinput.send_combo(["ctrl", "tab"]), "Next tab"), "safe", 0.35, False),
            "browser.tab_new": (lambda: (osys.vinput.send_combo(["ctrl", "t"]), "New tab"), "safe", 0.7, False),
            "browser.tab_close": (lambda: (osys.vinput.send_combo(["ctrl", "w"]), "Closed tab"), "confirm", 1.0, False),
            "profile.next": (lambda: self._next_profile(), "safe", 0.7, False),
            "app.terminal": (lambda: osys.launch_app("terminal"), "safe", 1.0, False),
            "app.browser": (lambda: osys.launch_app("browser"), "safe", 1.0, False),
            "app.files": (lambda: osys.launch_app("files"), "safe", 1.0, False),
        }

    def _next_profile(self):
        idx = (PROFILE_ORDER.index(self.profile) + 1) % len(PROFILE_ORDER)
        self.profile = PROFILE_ORDER[idx]
        self.profile_last = self.clock()
        return True, f"PROFILE: {self.profile.upper()}"

    def emergency_stop(self):
        with self.lock:
            self.estopped = True
            self.estop_at = self.clock()
            self.estop_clear_since = None
            self.pending = None
            self.profile = "default"
            if self.on_estop:
                self.on_estop()
            self.osys.notify("EMERGENCY STOP", "All input released. Lower hands to clear.", "critical")
            self.osys._run([os.path.expanduser("~/.local/bin/jarvis-sound"), "estop"])
            return {"ok": True, "status": "ok", "message": "EMERGENCY STOP"}

    def resume(self):
        with self.lock:
            self.estopped = False
            self.estop_clear_since = None
            return {"ok": True, "status": "ok", "message": "Resumed"}

    def execute(self, action_id, source="api", repeat=False):
        with self.lock:
            now = self.clock()
            if self.estopped:
                return {"ok": False, "status": "blocked", "message": "Emergency stop active"}
            spec = self.reg.get(action_id)
            if not spec:
                return {"ok": False, "status": "rejected", "message": f"Unknown action: {action_id}"}
            fn, risk, cd, repeatable = spec
            if repeat and not repeatable:
                return {"ok": False, "status": "cooldown", "message": "Repeat ignored"}
            if not (repeat and repeatable):
                if source == "gesture" and now - self.last_any < ACTION_GLOBAL_GAP:
                    return {"ok": False, "status": "cooldown", "message": "Global gap"}
                if now - self.last_run.get(action_id, -1e9) < cd:
                    return {"ok": False, "status": "cooldown", "message": "Cooling down"}
            if risk == "confirm":
                if self.pending and self.pending["action"] == action_id and now <= self.pending["expires"] and not repeat:
                    self.pending = None
                else:
                    self.pending = {"action": action_id, "expires": now + CONFIRM_TIMEOUT}
                    msg = f"Repeat gesture to confirm: {action_id}"
                    self.osys.notify("Confirm Action", msg)
                    return {"ok": False, "status": "pending", "message": msg}
            else:
                self.pending = None
            self.last_run[action_id] = now
            self.last_any = now
            ok, msg = fn()
            if ok and not repeat:
                self.osys.notify("JARVIS", msg)
            return {"ok": bool(ok), "status": "ok" if ok else "failed", "message": msg}

    def on_gesture(self, slot, repeat=False):
        with self.lock:
            now = self.clock()
            action = None
            if self.profile == "default":
                app = self.osys.active_app()
                if any(b in app for b in BROWSER_HINTS):
                    ctx = {
                        "three.left": "browser.tab_prev", "three.right": "browser.tab_next",
                        "three.up": "browser.tab_new", "horns.hold": "browser.tab_close",
                        "air.left": "browser.tab_prev", "air.right": "browser.tab_next",
                    }
                    action = ctx.get(slot)
            if action is None:
                action = PROFILES.get(self.profile, {}).get(slot) or PROFILES["default"].get(slot)
            if not action:
                return {"ok": False, "status": "rejected", "message": f"Unbound slot: {slot}"}
            self.profile_last = now
            return self.execute(action, source="gesture", repeat=repeat)

    def tick(self, now, hands_visible):
        with self.lock:
            if self.pending and now > self.pending["expires"]:
                self.pending = None
            if self.profile != "default" and PROFILE_TIMEOUT and now - self.profile_last > PROFILE_TIMEOUT:
                self.profile = "default"
            if self.estopped:
                if hands_visible:
                    self.estop_clear_since = None
                elif self.estop_clear_since is None:
                    self.estop_clear_since = now
                elif now - self.estop_clear_since >= ESTOP_CLEAR_AFTER and now - self.estop_at >= ESTOP_COOLDOWN:
                    self.estopped = False
                    self.estop_clear_since = None
                    self.osys.notify("JARVIS", "Emergency stop cleared - open palm to wake")


# ====================== Filters, Camera & Hand Tracking ======================
class OneEuro:
    def __init__(self, min_cutoff, beta, d_cutoff=1.0):
        self.mc, self.b, self.dc = min_cutoff, beta, d_cutoff
        self.x = self.dx = self.t = None

    @staticmethod
    def _alpha(cutoff, dt):
        tau = 1.0 / (2 * math.pi * cutoff)
        return 1.0 / (1.0 + tau / dt)

    def reset(self):
        self.x = self.dx = self.t = None

    def __call__(self, x, t):
        if self.x is None:
            self.x, self.dx, self.t = x, 0.0, t
            return x
        dt = max(t - self.t, 1e-3)
        raw_dx = (x - self.x) / dt
        self.dx += self._alpha(self.dc, dt) * (raw_dx - self.dx)
        cutoff = self.mc + self.b * abs(self.dx)
        self.x += self._alpha(cutoff, dt) * (x - self.x)
        self.t = t
        return self.x


class RelativeMotion:
    """Anti-flutter, anti-jump relative cursor engine."""

    def __init__(self):
        self.fx = OneEuro(MIN_CUTOFF, BETA)
        self.fy = OneEuro(MIN_CUTOFF, BETA)
        self.reset()

    def reset(self):
        self.fx.reset()
        self.fy.reset()
        self.prev = None
        self.palm = None
        self.last_raw = None
        self.last_raw_t = None
        self.outlier_cnt = 0

    def _reanchor(self):
        self.fx.reset()
        self.fy.reset()
        self.prev = None
        self.last_raw = None
        self.last_raw_t = None
        self.outlier_cnt = 0

    def step(self, ax, ay, palm, fw, fh, S, now, sw=SCREEN_W, sh=SCREEN_H):
        if self.last_raw is not None and self.last_raw_t is not None:
            dt_raw = max(now - self.last_raw_t, 1e-3)
            if dt_raw > DROPOUT_RESET_S:
                self._reanchor()
            else:
                ref_palm = max(self.palm or palm, 1.0)
                max_raw = max(RAW_JUMP_PALMS * ref_palm, 6.0 * ref_palm * dt_raw)
                if math.hypot(ax - self.last_raw[0], ay - self.last_raw[1]) > max_raw:
                    self.outlier_cnt += 1
                    if self.outlier_cnt < 2:
                        return 0.0, 0.0
                    self._reanchor()
                else:
                    self.outlier_cnt = 0
        self.last_raw, self.last_raw_t = (ax, ay), now

        zw = max(max(S.zone_x[1] - S.zone_x[0], CURSOR_MIN_ZONE_X) * fw, 1.0)
        zh = max(max(S.zone_y[1] - S.zone_y[0], CURSOR_MIN_ZONE_Y) * fh, 1.0)
        vx = self.fx(ax * sw / zw, now)
        vy = self.fy(ay * sh / zh, now)
        self.palm = palm if self.palm is None else 0.9 * self.palm + 0.1 * palm
        if self.prev is None:
            self.prev = (vx, vy)
            return 0.0, 0.0
        dx, dy = vx - self.prev[0], vy - self.prev[1]
        self.prev = (vx, vy)
        if math.hypot(dx, dy) > GLITCH_FRAC * sw:
            return 0.0, 0.0
        speed = math.hypot(self.fx.dx, self.fy.dx)
        t = min(1.0, speed / ACCEL_SPEED)
        accel = ACCEL_MIN + (ACCEL_MAX - ACCEL_MIN) * t * t
        nominal = (S.owner_palm or DEFAULT_PALM_FRAC) * fw
        corr = min(1.6, max(0.6, nominal / max(self.palm, 1.0)))
        k = REACH_BOOST * S.sens * accel * corr
        dx, dy = dx * k, dy * k
        sp = math.hypot(dx, dy)
        if sp <= CURSOR_DEADZONE:
            return 0.0, 0.0
        net = sp - CURSOR_DEADZONE
        f = min(net, CURSOR_MAX_STEP) / sp
        return dx * f, dy * f


class Camera:
    """Supports both Linux V4L2 indices (0, 1, ...) and DroidCam HTTP MJPEG URLs."""

    def __init__(self, source, w=WIDTH, h=HEIGHT):
        self.source, self.w, self.h = source, w, h
        self.frame, self.n, self.last_time = None, 0, 0.0
        self.lock = threading.Lock()
        self.gen = 0
        self.ok = False
        self._open()

    def _open(self):
        cap = None
        try:
            if isinstance(self.source, int):
                cap = cv2.VideoCapture(self.source, cv2.CAP_V4L2)
                if not cap.isOpened():
                    cap = cv2.VideoCapture(self.source)
                if cap.isOpened():
                    cap.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*"MJPG"))
                    cap.set(cv2.CAP_PROP_FRAME_WIDTH, self.w)
                    cap.set(cv2.CAP_PROP_FRAME_HEIGHT, self.h)
                    cap.set(cv2.CAP_PROP_FPS, CAM_FPS)
                    cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
            else:
                cap = cv2.VideoCapture(str(self.source))
                if cap.isOpened():
                    cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
            self.ok = bool(cap and cap.isOpened())
        except Exception:
            cap, self.ok = None, False
        if self.ok:
            threading.Thread(target=self._loop, args=(cap, self.gen), daemon=True).start()
        elif cap is not None:
            cap.release()

    def _loop(self, cap, gen):
        while gen == self.gen:
            try:
                ok, f = cap.read()
            except Exception:
                ok, f = False, None
            if ok and f is not None:
                with self.lock:
                    if gen == self.gen:
                        self.frame = f
                        self.n += 1
                        self.last_time = time.time()
            else:
                time.sleep(0.01)
        cap.release()

    def alive(self):
        return self.ok and (time.time() - self.last_time) < CAMERA_TIMEOUT

    def restart(self, new_source=None):
        if new_source is not None:
            self.source = new_source
        self.gen += 1
        self._open()

    def read(self, last_n):
        with self.lock:
            if self.frame is None or self.n == last_n:
                return None, last_n
            return self.frame, self.n

    def release(self):
        self.gen += 1
        self.ok = False
        with self.lock:
            self.frame = None


class HandTracker:
    """Unified wrapper: MediaPipe 1.x Tasks HandLandmarker (Python 3.9-3.14) with legacy fallback."""

    def __init__(self, model_path=MODEL_PATH):
        self.backend = None
        self.detector = None
        self.ts_ms = 0
        if mp is None:
            raise RuntimeError("mediapipe is not installed")
        if hasattr(mp, "tasks") and hasattr(mp.tasks, "vision"):
            if not os.path.isfile(model_path):
                os.makedirs(os.path.dirname(model_path), exist_ok=True)
                print("[jarvisd] Downloading hand_landmarker.task (~8 MB)...")
                urllib.request.urlretrieve(MODEL_URL, model_path)
            opts = mp.tasks.vision.HandLandmarkerOptions(
                base_options=mp.tasks.BaseOptions(model_asset_path=model_path),
                running_mode=mp.tasks.vision.RunningMode.VIDEO,
                num_hands=MAX_HANDS_DETECTED,
                min_hand_detection_confidence=0.40,
                min_hand_presence_confidence=0.40,
                min_tracking_confidence=0.35,
            )
            self.detector = mp.tasks.vision.HandLandmarker.create_from_options(opts)
            self.backend = "tasks"
        elif hasattr(mp, "solutions") and hasattr(mp.solutions, "hands"):
            self.detector = mp.solutions.hands.Hands(
                max_num_hands=MAX_HANDS_DETECTED, model_complexity=1,
                min_detection_confidence=0.40, min_tracking_confidence=0.35,
            )
            self.backend = "solutions"
        else:
            raise RuntimeError("Unsupported mediapipe package layout")

    def process(self, rgb_img, w, h):
        found = []
        if self.backend == "tasks":
            self.ts_ms = max(self.ts_ms + 1, int(time.monotonic() * 1000))
            mp_img = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb_img)
            res = self.detector.detect_for_video(mp_img, self.ts_ms)
            for lms, hdns in zip(res.hand_landmarks or [], res.handedness or []):
                pts = [(p.x * w, p.y * h, p.z * w) for p in lms]
                label = hdns[0].category_name if hdns else "Right"
                found.append({"pts": pts, "label": label, "palm": palm_size(pts), "x": pts[0][0]})
        else:
            res = self.detector.process(rgb_img)
            if res.multi_hand_landmarks:
                for hl, hd in zip(res.multi_hand_landmarks, res.multi_handedness):
                    pts = [(p.x * w, p.y * h, p.z * w) for p in hl.landmark]
                    label = hd.classification[0].label
                    found.append({"pts": pts, "label": label, "palm": palm_size(pts), "x": pts[0][0]})
        return found

    def close(self):
        if self.detector is not None:
            try:
                self.detector.close()
            except Exception:
                pass


# ====================== Geometry & Gesture State Machines ======================
def d3(a, b):
    return math.sqrt((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 + (Z_WEIGHT * (a[2] - b[2])) ** 2)


def angle_at(a, b, c):
    v1 = (a[0] - b[0], a[1] - b[1], Z_WEIGHT * (a[2] - b[2]))
    v2 = (c[0] - b[0], c[1] - b[1], Z_WEIGHT * (c[2] - b[2]))
    n1 = math.sqrt(sum(x * x for x in v1))
    n2 = math.sqrt(sum(x * x for x in v2))
    if n1 < 1e-6 or n2 < 1e-6:
        return 180.0
    cosv = sum(x * y for x, y in zip(v1, v2)) / (n1 * n2)
    return math.degrees(math.acos(max(-1.0, min(1.0, cosv))))


def palm_size(pts):
    return (d3(pts[0], pts[9]) + d3(pts[5], pts[17])) / 2.0


def pinch_ratio(pts, tip=8):
    return d3(pts[4], pts[tip]) / max(palm_size(pts), 1.0)


def finger_angles(pts):
    return [angle_at(pts[m], pts[p], pts[t]) for m, p, t in FINGER_JOINTS]


def finger_states(pts):
    return [a > EXT_ANGLE for a in finger_angles(pts)]


def is_open_palm(pts):
    return all(finger_states(pts))


def thumb_out(pts):
    return (angle_at(pts[2], pts[3], pts[4]) > EXT_ANGLE
            and d3(pts[4], pts[5]) / max(palm_size(pts), 1.0) > KEYBOARD_THUMB_OUT)


def thumb_dir(pts, ext=None):
    if ext is None:
        ext = finger_states(pts)
    if any(ext):
        return None
    ps = max(palm_size(pts), 1.0)
    if angle_at(pts[2], pts[3], pts[4]) < EXT_ANGLE:
        return None
    dx, dy = pts[4][0] - pts[2][0], pts[4][1] - pts[2][1]
    if abs(dy) < THUMB_VERT_MIN * ps or abs(dy) < THUMB_AXIS * abs(dx):
        return None
    knuckles = [pts[i][1] for i in (5, 9, 13, 17)]
    if dy < 0:
        return "up" if pts[4][1] < min(knuckles) - THUMB_CLEAR * ps else None
    return "down" if pts[4][1] > max(knuckles) + THUMB_CLEAR * ps else None


def command_pose(pts):
    angles = finger_angles(pts)
    ext = [a > EXT_ANGLE for a in angles]
    if not any(ext):
        d = thumb_dir(pts, ext)
        return None if d is None else "thumb" + d
    if ext == [True, True, True, False] and angles[3] < CURLED_ANGLE:
        return "three"
    if ext == [True, False, False, True] and angles[1] < CURLED_ANGLE and angles[2] < CURLED_ANGLE:
        return "ily" if thumb_out(pts) else "horns"
    return None


def shaka_pose(pts, S):
    angles = finger_angles(pts)
    ext = [a > EXT_ANGLE for a in angles]
    if ext != [False, False, False, True] or any(angles[i] >= CURLED_ANGLE for i in (0, 1, 2)):
        return False
    if pinch_ratio(pts) < S.pinch_off * 1.5:
        return False
    return thumb_out(pts)


def classify(pts, cur_mode, S):
    ext = finger_states(pts)
    ratio = pinch_ratio(pts, tip=8)
    mid_ratio = pinch_ratio(pts, tip=12)
    near = ratio < S.pinch_on or (cur_mode == "PINCH" and ratio < S.pinch_off)
    if near and any(ext[1:]):
        return "PINCH", ratio
    # Single-handed Right-Click: thumb + middle finger pinch while index finger stays up
    near_r = (mid_ratio < RIGHT_PINCH_ON or (cur_mode == "RPINCH" and mid_ratio < RIGHT_PINCH_OFF))
    if near_r and ext[0] and ratio > S.pinch_off:
        return "RPINCH", ratio
    if not any(ext):
        return "PAUSED", ratio
    if ext[0] and ext[1] and not ext[2] and not ext[3]:
        return "SCROLL", ratio
    return "CURSOR", ratio


class Track:
    def __init__(self):
        self.reset()

    def reset(self):
        self.mode, self.cand, self.cnt = "NO HAND", None, 0
        self.lost, self.ratio = 0, None
        self.leave_extra = 0

    def update(self, pts, S):
        raw, self.ratio = classify(pts, self.mode, S)
        self.lost = 0
        if raw == self.cand:
            self.cnt += 1
        else:
            self.cand, self.cnt = raw, 1
        need = CONFIRM_BY_MODE.get(self.cand, CONFIRM_FRAMES)
        if self.mode == "PINCH" and self.cand != "PINCH":
            need += self.leave_extra
        if self.cnt >= need and self.cand != self.mode:
            old, self.mode = self.mode, self.cand
            return old
        return None

    def miss(self):
        self.lost += 1
        if self.lost > LOST_GRACE and self.mode != "NO HAND":
            self.reset()
            return True
        return False


class HoldTrigger:
    def __init__(self, hold, cooldown=2.0, release=0.35, grace=0.20, still=0.6):
        self.hold, self.cooldown, self.release, self.grace, self.still = hold, cooldown, release, grace, still
        self.armed, self.last_fire, self.gap_since = True, -1e9, None
        self.reset()

    def reset(self):
        self.since = self.anchor = None

    def update(self, now, present, center=None, palm=1.0):
        if not present:
            if self.gap_since is None:
                self.gap_since = now
            gap = now - self.gap_since
            if self.since is not None and gap > self.grace:
                self.reset()
            if gap >= self.release:
                self.armed = True
            return False
        self.gap_since = None
        if not self.armed:
            return False
        moved = (center is not None and self.anchor is not None and
                 math.hypot(center[0] - self.anchor[0], center[1] - self.anchor[1]) > self.still * max(palm, 1.0))
        if self.since is None or moved:
            self.since, self.anchor = now, center
            return False
        if now - self.since >= self.hold and now - self.last_fire >= self.cooldown:
            self.last_fire, self.armed = now, False
            self.reset()
            return True
        return False


class CommandGestures:
    def __init__(self):
        self.armed = True
        self.gap_since = None
        self.last_fire = -1e9
        self._reset()

    def _reset(self):
        self.pose = None
        self.since = self.anchor = self.still_since = None
        self.hist = collections.deque()
        self.ready = False
        self.repeats = 0
        self.next_repeat = None

    def holding(self, now):
        return self.pose is not None and self.since is not None and now - self.since >= CMD_FREEZE_AFTER

    def update(self, now, pose, center=None, palm=1.0):
        if pose is None:
            if self.gap_since is None:
                self.gap_since = now
            gap = now - self.gap_since
            if self.pose is not None and gap > CMD_GRACE:
                self._reset()
            if gap >= CMD_REARM:
                self.armed = True
            return None
        self.gap_since = None
        palm = max(palm, 1.0)
        cx, cy = center
        if pose != self.pose:
            self._reset()
            self.pose, self.since, self.anchor, self.still_since = pose, now, (cx, cy), now
            self.hist.append((now, cx, cy))
            return None
        self.hist.append((now, cx, cy))
        while len(self.hist) > 1 and self.hist[0][0] < now - CMD_SWIPE_WINDOW - 0.1:
            self.hist.popleft()
        if not self.armed:
            return None
        moved = math.hypot(cx - self.anchor[0], cy - self.anchor[1])
        if not self.ready:
            if moved > CMD_STILL * palm:
                self.anchor, self.since, self.still_since = (cx, cy), now, now
                self.hist.clear()
                self.hist.append((now, cx, cy))
                return None
            if now - self.since >= CMD_ARM_TIME:
                self.ready = True
                self.anchor, self.still_since = (cx, cy), now
                self.hist.clear()
                self.hist.append((now, cx, cy))
                return ("ready", pose, False)
            return None
        if pose in THUMB_POSES:
            if moved > palm:
                self.anchor = (cx, cy)
                if self.next_repeat is None:
                    self.still_since = now
                return None
            g = pose + ".hold"
            if self.next_repeat is None:
                if now - self.still_since >= THUMB_HOLD and now - self.last_fire >= CMD_COOLDOWN:
                    self.last_fire = now
                    self.next_repeat = now + THUMB_REPEAT
                    return ("fire", g, False)
                return None
            if now >= self.next_repeat:
                if self.repeats >= THUMB_MAX_REPEATS:
                    self.armed = False
                    return None
                self.repeats += 1
                self.next_repeat = now + THUMB_REPEAT
                self.last_fire = now
                return ("fire", g, True)
            return None
        # Swipe check
        while len(self.hist) > 1 and self.hist[0][0] < now - CMD_SWIPE_WINDOW:
            self.hist.popleft()
        t0, x0, y0 = self.hist[0]
        dt = now - t0
        if dt >= 0.08:
            dx, dy = cx - x0, cy - y0
            dist = math.hypot(dx, dy)
            ax, ay = abs(dx), abs(dy)
            if (dist >= CMD_SWIPE_DIST * palm and dist >= CMD_SWIPE_SPEED * palm * dt
                    and max(ax, ay) >= CMD_AXIS_RATIO * min(ax, ay) and now - self.last_fire >= CMD_COOLDOWN):
                self.armed = False
                self.last_fire = now
                self.hist.clear()
                d = ("right" if dx > 0 else "left") if ax > ay else ("down" if dy > 0 else "up")
                return ("fire", pose + "." + d, False)
        if moved > CMD_STILL * palm:
            self.anchor, self.still_since = (cx, cy), now
            return None
        if now - self.still_since >= CMD_HOLD_TIME and now - self.last_fire >= CMD_COOLDOWN:
            self.armed = False
            self.last_fire = now
            self.hist.clear()
            return ("fire", pose + ".hold", False)
        return None



class AirCommands:
    """Forgiving macro gesture detector for daily-driver Air-Commands mode.
    Does not require holding rigid finger poses or fighting tight frame edges:
      * Broad wave Left / Right  -> workspace prev/next (or browser tabs)
      * Broad wave Up / Down     -> launcher / switch window
      * Open palm hold (0.95s)   -> media play/pause
      * Thumb up / down hold     -> volume up/down (repeats smoothly)
    """

    def __init__(self):
        self.last_fire = -1e9
        self.hist = collections.deque()
        self.palm_hold = HoldTrigger(hold=AIR_PALM_HOLD, cooldown=2.0, release=0.45, grace=0.35, still=0.75)
        self.thumb_pose = None
        self.thumb_since = None
        self.thumb_next = None
        self.thumb_repeats = 0
        self.suppress_palm_until = 0.0

    def reset(self, suppress_palm_s=0.0, now=None):
        self.hist.clear()
        self.palm_hold.reset()
        self.palm_hold.armed = False if suppress_palm_s > 0 else True
        self.thumb_pose = None
        self.thumb_since = None
        self.thumb_next = None
        self.thumb_repeats = 0
        if suppress_palm_s > 0 and now is not None:
            self.suppress_palm_until = now + suppress_palm_s

    def update(self, now, pts, palm):
        if pts is None:
            self.hist.clear()
            self.palm_hold.update(now, False)
            self.thumb_pose = None
            self.thumb_since = None
            self.thumb_next = None
            return None

        palm = max(palm, 1.0)
        cx, cy = pts[9][0], pts[9][1]
        self.hist.append((now, cx, cy))
        while len(self.hist) > 1 and self.hist[0][0] < now - AIR_SWIPE_WINDOW:
            self.hist.popleft()

        # 1) Thumbs up/down volume control
        td = thumb_dir(pts)
        if td is not None:
            self.palm_hold.update(now, False)
            pose = "thumb" + td
            if pose != self.thumb_pose:
                self.thumb_pose = pose
                self.thumb_since = now
                self.thumb_next = None
                self.thumb_repeats = 0
                return None
            if self.thumb_next is None:
                if now - self.thumb_since >= AIR_THUMB_HOLD and now - self.last_fire >= 0.45:
                    self.last_fire = now
                    self.thumb_next = now + THUMB_REPEAT
                    return (pose + ".hold", False)
            elif now >= self.thumb_next and self.thumb_repeats < THUMB_MAX_REPEATS:
                self.thumb_repeats += 1
                self.thumb_next = now + THUMB_REPEAT
                self.last_fire = now
                return (pose + ".hold", True)
            return None
        else:
            self.thumb_pose = None
            self.thumb_since = None
            self.thumb_next = None

        # 2) Broad directional wave (works even if fingertips slightly clip edge!)
        if len(self.hist) >= 2 and now - self.last_fire >= AIR_COOLDOWN:
            t0, x0, y0 = self.hist[0]
            dt = now - t0
            if dt >= 0.10:
                dx, dy = cx - x0, cy - y0
                dist = math.hypot(dx, dy)
                ax, ay = abs(dx), abs(dy)
                if (dist >= AIR_SWIPE_DIST * palm
                        and dist >= AIR_SWIPE_SPEED * palm * dt
                        and max(ax, ay) >= AIR_AXIS_RATIO * max(min(ax, ay), 1e-3)):
                    self.last_fire = now
                    self.hist.clear()
                    self.palm_hold.reset()
                    d = ("right" if dx > 0 else "left") if ax > ay else ("down" if dy > 0 else "up")
                    return ("air." + d, False)

        # 3) Steady open palm hold -> Play/Pause (suppressed briefly right after waking!)
        if now >= self.suppress_palm_until and is_open_palm(pts):
            if self.palm_hold.update(now, True, (cx, cy), palm):
                self.last_fire = now
                self.hist.clear()
                return ("air.palm", False)
        else:
            self.palm_hold.update(now, False)
        return None

class Power:
    def __init__(self, awake=False):
        self.awake = awake
        self.last_hand = time.time()
        self.palm_since = self.palm_seen = self.palm_anchor = None
        self.fist_since = None

    def set(self, awake, now):
        self.awake = awake
        self.last_hand = now
        self.palm_since = self.palm_seen = self.palm_anchor = self.fist_since = None

    def feed(self, now, hand):
        if hand is not None:
            self.last_hand = now
        if not self.awake:
            if not AUTO_WAKE:
                return None
            if hand is not None and is_open_palm(hand["pts"]):
                wrist = hand["pts"][0]
                moved = (self.palm_anchor is not None and
                         math.hypot(wrist[0] - self.palm_anchor[0], wrist[1] - self.palm_anchor[1]) > 0.8 * hand["palm"])
                if self.palm_since is None or moved:
                    self.palm_since, self.palm_anchor = now, wrist
                self.palm_seen = now
                if now - self.palm_since >= WAKE_HOLD:
                    self.set(True, now)
                    return "wake"
            elif self.palm_since is not None and now - self.palm_seen > WAKE_GRACE:
                self.palm_since = self.palm_seen = self.palm_anchor = None
            return None
        if SLEEP_IDLE and now - self.last_hand > SLEEP_IDLE:
            self.set(False, now)
            return "sleep"
        if SLEEP_FIST_HOLD and hand is not None and not any(finger_states(hand["pts"])) and thumb_dir(hand["pts"]) is None:
            if self.fist_since is None:
                self.fist_since = now
            elif now - self.fist_since >= SLEEP_FIST_HOLD:
                self.set(False, now)
                return "sleep"
        else:
            self.fist_since = None
        return None


# ====================== Waybar Telemetry & Unix Control Socket ======================
def write_hud_status(state, mode, profile, fps, cam_ok, msg="", pinch_prog=0.0, sens=1.0, camera="0", cmd_gestures=True, owner_palm=None, privacy=False, hand_mode="pointer"):
    cls = "stopped" if state == "STOPPED" else ("awake" if state == "AWAKE" else "asleep")
    icon = "◉" if state == "AWAKE" else ("✕" if state == "STOPPED" else "○")
    text = f"{icon} JARVIS // {state}"
    if state == "AWAKE":
        text = f"{icon} JARVIS // {mode} · {profile.upper()}"
    if not cam_ok:
        text = "◌ JARVIS // NO CAM"
        cls = "nocam"
    payload = {
        "text": text,
        "tooltip": f"State: {state}\nMode: {mode}\nProfile: {profile}\nFPS: {fps:.1f}\n{msg}".strip(),
        "class": cls,
        "state": state,
        "mode": mode,
        "profile": profile,
        "fps": round(float(fps), 1),
        "cam_ok": bool(cam_ok),
        "msg": str(msg or ""),
        "pinch": round(max(0.0, min(1.0, float(pinch_prog))), 2),
        "sens": round(float(sens), 2),
        "camera": str(camera),
        "cmd_gestures": bool(cmd_gestures),
        "calibrated": bool(owner_palm is not None),
        "privacy": bool(privacy),
        "hand_mode": str(hand_mode),
        "ts": round(time.time(), 2),
    }
    tmp = STATUS_FILE + ".tmp"
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(payload, f)
        os.replace(tmp, STATUS_FILE)
    except Exception:
        pass


class ControlServer:
    """Unix domain socket server (/tmp/jarvisd.sock) for jarvisctl, hotkeys, and future voice/AI."""

    def __init__(self, handler):
        self.handler = handler
        self.running = True
        self.sock = None

    def start(self):
        if os.path.exists(SOCK_PATH):
            try:
                os.unlink(SOCK_PATH)
            except OSError:
                pass
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.bind(SOCK_PATH)
        os.chmod(SOCK_PATH, 0o600)
        self.sock.listen(5)
        self.sock.settimeout(0.5)
        threading.Thread(target=self._loop, daemon=True).start()

    def _loop(self):
        while self.running:
            try:
                conn, _ = self.sock.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            try:
                data = conn.recv(4096).decode("utf-8", "ignore").strip()
                req = json.loads(data) if data else {}
                resp = self.handler(req)
                conn.sendall((json.dumps(resp) + "\n").encode("utf-8"))
            except Exception as err:
                try:
                    conn.sendall((json.dumps({"ok": False, "message": str(err)}) + "\n").encode("utf-8"))
                except Exception:
                    pass
            finally:
                conn.close()

    def stop(self):
        self.running = False
        if self.sock:
            try:
                self.sock.close()
            except Exception:
                pass
        if os.path.exists(SOCK_PATH):
            try:
                os.unlink(SOCK_PATH)
            except OSError:
                pass


# ====================== Self-test (no camera / uinput needed) ======================
def selftest():
    fails = []

    def check(name, ok, detail=""):
        print(("PASS  " if ok else "FAIL  ") + name + (f"   [{detail}]" if detail else ""))
        if not ok:
            fails.append(name)

    vi = LinuxVirtualInput(fake=True)
    osys = LinuxSystem(vi, dry_run=True)
    osys.has_sway = True
    t_now = [1000.0]
    am = ActionManager(osys, clock=lambda: t_now[0])

    # 1. Sway action + confirm safety
    r1 = am.on_gesture("three.left")
    check("three.left switches workspace via swaymsg", r1["ok"] and ("swaymsg", "workspace prev") in osys.log)
    t_now[0] += 1.0
    r2 = am.on_gesture("horns.hold")
    check("horns.hold asks for confirmation before killing window", r2["status"] == "pending" and ("swaymsg", "kill") not in osys.log)
    t_now[0] += 1.0
    r3 = am.on_gesture("horns.hold")
    check("repeated horns.hold executes swaymsg kill", r3["ok"] and ("swaymsg", "kill") in osys.log)

    # 2. Anti-flutter + anti-jump RelativeMotion
    S = Settings()
    rm = RelativeMotion()
    t = 100.0
    max_j = 0.0
    for i in range(60):
        t += 1.0 / 30.0
        dx, dy = rm.step(320.0 + 1.4 * math.sin(i * 1.9), 240.0 + 1.4 * math.cos(i * 2.3), 60.0, 640, 480, S, t)
        max_j = max(max_j, math.hypot(dx, dy))
    check("resting hand tremor stays under 1.0 px/frame", max_j < 1.0, f"max={max_j:.2f}")
    t += 1.0 / 30.0
    d_spike = rm.step(450.0, 320.0, 60.0, 640, 480, S, t)
    t += 1.0 / 30.0
    d_back = rm.step(320.0, 240.0, 60.0, 640, 480, S, t)
    check("single-frame teleport spike is rejected with zero jump", d_spike == (0.0, 0.0) and d_back == (0.0, 0.0))

    # 3. Pinky deadband in command_pose
    P = {0: (640, 560), 5: (600, 430), 9: (640, 420), 13: (680, 430), 17: (715, 445)}
    pts = dict(P)
    for (m, p_, t_) in ((5, 6, 8), (9, 10, 12), (13, 14, 16)):
        mx, my = P[m]
        pts[p_] = (mx, my - 45)
        pts[t_] = (mx, my - 90)
    pts[18] = (715, 400)
    pts[20] = (715 + 45 * math.sin(math.radians(60)), 400 - 45 * math.cos(math.radians(60)))
    pts.update({2: (580, 515), 3: (540, 490), 4: (500, 465)})
    for i in range(21):
        pts.setdefault(i, (600, 550))
    droopy = [(pts[i][0], pts[i][1], 0.0) for i in range(21)]
    check("slightly droopy pinky (120 deg) does NOT fire THREE pose", command_pose(droopy) is None)

    # 4. Emergency stop latch
    am.emergency_stop()
    check("emergency stop blocks actions until cleared", am.execute("volume.up")["status"] == "blocked")
    am.tick(t_now[0] + 10.0, hands_visible=False)
    am.tick(t_now[0] + 12.0, hands_visible=False)
    check("hands away clears emergency stop latch", not am.estopped)

    # 5. Smart DroidCam IP auto-expand
    check("plain IP expands to DroidCam MJPEG URL", parse_camera_arg("192.168.1.5") == "http://192.168.1.5:4747/mjpegfeed?640x480")
    check("numeric string stays int camera index", parse_camera_arg("0") == 0)

    # 6. Single-handed right-click (thumb + middle finger pinch while index up)
    rp = [(600.0, 550.0, 0.0)] * 21
    rp[0] = (640.0, 560.0, 0.0)
    rp[5] = (600.0, 440.0, 0.0); rp[6] = (600.0, 390.0, 0.0); rp[8] = (600.0, 340.0, 0.0)  # index extended
    rp[9] = (640.0, 430.0, 0.0); rp[10] = (640.0, 470.0, 0.0); rp[12] = (625.0, 490.0, 0.0) # middle touches thumb
    rp[13] = (680.0, 440.0, 0.0); rp[14] = (680.0, 480.0, 0.0); rp[16] = (680.0, 520.0, 0.0)
    rp[17] = (715.0, 455.0, 0.0); rp[18] = (715.0, 495.0, 0.0); rp[20] = (715.0, 535.0, 0.0)
    rp[4] = (628.0, 492.0, 0.0)  # thumb tip right on middle tip
    rmode, _ = classify(rp, "CURSOR", S)
    check("thumb+middle pinch with index up triggers single-hand RPINCH", rmode == "RPINCH", f"got={rmode}")

    check("IPC socket lives inside private XDG runtime dir", SOCK_PATH.startswith(RUNTIME_DIR) and not SOCK_PATH.startswith("/tmp/"), SOCK_PATH)
    check("Beginner Mode (COMMAND_GESTURES=False) is the safe public default", S.cmd_gestures is False)
    env_d = discover_session_env({"XDG_RUNTIME_DIR": RUNTIME_DIR})
    check("discover_session_env sets XDG_RUNTIME_DIR and QT_QPA_PLATFORM", env_d.get("XDG_RUNTIME_DIR") == RUNTIME_DIR and "wayland" in env_d.get("QT_QPA_PLATFORM", ""))
    check("Default hand_mode keeps full Pointer & Gestures enabled", S.hand_mode == "pointer")
    # Test Air-Commands broad wave right -> workspace.next
    ac = AirCommands()
    ac_pts = [(300.0, 300.0, 0.0)] * 21
    ac_res = None
    for i in range(6):
        pts_step = list(ac_pts)
        pts_step[9] = (260.0 + i * 32.0, 300.0, 0.0)
        r_ac = ac.update(2000.0 + i * 0.06, pts_step, 80.0)
        if r_ac:
            ac_res = r_ac
    check("AirCommands broad swipe right emits air.right", ac_res == ("air.right", False), f"got={ac_res}")
    # Test Air-Commands palm suppression right after wake
    ac2 = AirCommands()
    ac2.reset(suppress_palm_s=1.4, now=3000.0)
    open_p = [(640.0, 560.0, 0.0)] * 21
    for m_, p_, t_ in ((5, 6, 8), (9, 10, 12), (13, 14, 16), (17, 18, 20)):
        bx = 580 + (m_ - 5) * 10
        open_p[m_] = (bx, 430.0, 0.0)
        open_p[p_] = (bx, 385.0, 0.0)
        open_p[t_] = (bx, 340.0, 0.0)
    check("AirCommands suppresses palm hold right after wake", ac2.update(3000.5, open_p, 80.0) is None)
    ac2.palm_hold.armed = True
    ac2.update(3002.0, open_p, 80.0)
    r_palm = ac2.update(3003.1, open_p, 80.0)
    check("AirCommands steady open palm hold emits air.palm (play/pause)", r_palm == ("air.palm", False), f"got={r_palm}")
    vi.close()
    print("\nLINUX JARVISD SELFTEST:", "ALL PASSED" if not fails else f"FAILED: {fails}")
    return not fails


# ====================== Main Daemon Loop ======================
def parse_camera_arg(val):
    if val is None:
        return None
    if isinstance(val, int):
        return val
    s = str(val).strip()
    if s.isdigit():
        return int(s)
    # Allow entering a plain IP or IP:port for DroidCam (e.g. "192.168.1.5")
    if not s.startswith(("http://", "https://", "rtsp://", "/")):
        parts = s.split(":")[0].split(".")
        if len(parts) == 4 and all(p.isdigit() and 0 <= int(p) <= 255 for p in parts):
            host = s if ":" in s else f"{s}:4747"
            return f"http://{host}/mjpegfeed?640x480"
    return s


def main():
    ap = argparse.ArgumentParser(description="JARVIS OS Linux Gesture Daemon")
    ap.add_argument("--camera", help="camera index (0, 1) or DroidCam URL (http://IP:4747/mjpegfeed?640x480)")
    ap.add_argument("--awake", action="store_true", help="start awake")
    ap.add_argument("--preview", action="store_true", help="show OpenCV HUD preview window")
    ap.add_argument("--selftest", action="store_true", help="run offline logic checks and exit")
    args = ap.parse_args()

    if args.selftest:
        raise SystemExit(0 if selftest() else 1)

    S = Settings()
    S.load()
    if args.camera is not None:
        S.camera = parse_camera_arg(args.camera)
        S.save()

    vinput = LinuxVirtualInput()
    osys = LinuxSystem(vinput)
    actions = ActionManager(osys)
    cam = Camera(S.camera)
    tracker = HandTracker()
    motion = RelativeMotion()
    power = Power(awake=args.awake)
    cmd = CommandGestures()
    air = AirCommands()
    shaka_hold = HoldTrigger(hold=0.9, cooldown=2.0)
    estop_hold = HoldTrigger(hold=ESTOP_HOLD, cooldown=ESTOP_COOLDOWN, still=1.2)
    D, M = Track(), Track()

    running = [True]
    show_preview = [args.preview]
    mouse_down = [False]
    locked = [False]
    lock_d = [0.0, 0.0]
    scroll_ref = [None]
    scroll_acc = [0.0]
    status_msg = [""]
    last_hud_t = [0.0]
    privacy_dark = [False]
    last_pinch_up = [-1e9]
    last_palm_frac = [None]
    screen_wh = list(osys.screen_resolution())
    last_res_t = [time.time()]

    def release_all():
        vinput.mouse_up("left")
        vinput.clear_motion()
        mouse_down[0] = False
        locked[0] = False
        scroll_ref[0] = None

    def sleep_now():
        release_all()
        power.set(False, time.time())
        motion.reset()
        D.reset()
        M.reset()
        cmd._reset()
        air.reset()
        status_msg[0] = "Asleep"
        osys._run([os.path.expanduser("~/.local/bin/jarvis-sound"), "sleep"])

    def go_dark_on():
        privacy_dark[0] = True
        release_all()
        power.set(False, time.time())
        motion.reset()
        D.reset()
        M.reset()
        cmd._reset()
        cam.release()
        show_preview[0] = False
        try:
            cv2.destroyAllWindows()
        except Exception:
            pass
        if shutil.which("wpctl"):
            osys._run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "1"])
        status_msg[0] = "Go Dark — Camera Released & Mic Muted"
        write_hud_status("DARK", "OFF", actions.profile, 0.0, False, status_msg[0],
                         0.0, S.sens, S.camera, S.cmd_gestures, S.owner_palm, True, S.hand_mode)
        osys._run([os.path.expanduser("~/.local/bin/jarvis-sound"), "sleep"])
        osys.notify("GO DARK ACTIVE", "Camera hardware released & microphone muted.", "critical")

    def go_dark_off():
        if not privacy_dark[0]:
            return
        privacy_dark[0] = False
        cam.restart()
        status_msg[0] = "Camera Restored — Open palm to wake"
        osys._run([os.path.expanduser("~/.local/bin/jarvis-sound"), "wake"])
        osys.notify("JARVIS Privacy", "Camera feed re-enabled (microphone stays muted until unmuted).")

    def wake_now():
        if privacy_dark[0]:
            go_dark_off()
        power.set(True, time.time())
        motion.reset()
        D.reset()
        M.reset()
        air.reset(suppress_palm_s=1.4, now=time.time())
        status_msg[0] = "Awake"
        osys.notify("JARVIS OS", "Gesture engine active")
        osys._run([os.path.expanduser("~/.local/bin/jarvis-sound"), "wake"])

    actions.on_estop = sleep_now

    def handle_ipc(req):
        op = req.get("op", "status")
        if op == "status":
            return {"ok": True, "awake": power.awake, "privacy": privacy_dark[0], "estopped": actions.estopped,
                    "profile": actions.profile, "sens": S.sens, "camera": S.camera, "mode": D.mode, "hand_mode": S.hand_mode}
        if op == "privacy":
            mode_val = str(req.get("mode", "toggle")).lower()
            if mode_val in ("on", "true", "1", "dark"):
                go_dark_on()
            elif mode_val in ("off", "false", "0"):
                go_dark_off()
            else:
                if privacy_dark[0]:
                    go_dark_off()
                else:
                    go_dark_on()
            return {"ok": True, "privacy": privacy_dark[0]}
        if op == "wake":
            actions.resume()
            wake_now()
            return {"ok": True, "message": "Awake"}
        if op == "sleep":
            sleep_now()
            return {"ok": True, "message": "Asleep"}
        if op == "toggle":
            if power.awake:
                sleep_now()
            else:
                actions.resume()
                wake_now()
            return {"ok": True, "awake": power.awake}
        if op == "stop":
            return actions.emergency_stop()
        if op == "faster":
            S.sens = round(min(3.0, S.sens * 1.2), 2)
            S.save()
            osys.notify("JARVIS", f"Sensitivity x{S.sens}")
            return {"ok": True, "sens": S.sens}
        if op == "slower":
            S.sens = round(max(0.3, S.sens / 1.2), 2)
            S.save()
            osys.notify("JARVIS", f"Sensitivity x{S.sens}")
            return {"ok": True, "sens": S.sens}
        if op == "sens" and req.get("value") is not None:
            S.sens = round(min(3.0, max(0.3, float(req["value"]))), 2)
            S.save()
            return {"ok": True, "sens": S.sens}
        if op == "mode":
            val = str(req.get("value", "toggle")).lower()
            if val in ("pointer", "cursor", "full"):
                S.hand_mode = "pointer"
            elif val in ("commands", "air", "easy", "cmd"):
                S.hand_mode = "commands"
            else:
                S.hand_mode = "commands" if S.hand_mode == "pointer" else "pointer"
            release_all()
            motion.reset()
            cmd._reset()
            air.reset(suppress_palm_s=0.8, now=time.time())
            S.save()
            label = "Air-Commands (No cursor stealing)" if S.hand_mode == "commands" else "Full Pointer & Gestures"
            osys.notify("JARVIS Camera Mode", label)
            status_msg[0] = label
            return {"ok": True, "hand_mode": S.hand_mode, "message": label}
        if op == "gestures":
            mode_val = str(req.get("mode", "toggle")).lower()
            if mode_val in ("on", "true", "1"):
                S.cmd_gestures = True
            elif mode_val in ("off", "false", "0"):
                S.cmd_gestures = False
            else:
                S.cmd_gestures = not S.cmd_gestures
            S.save()
            osys.notify("JARVIS Gestures", "Advanced gestures ON" if S.cmd_gestures else "Beginner mode (pointer + click + scroll only)")
            return {"ok": True, "cmd_gestures": S.cmd_gestures}
        if op == "calibrate":
            if last_palm_frac[0] and 0.03 <= last_palm_frac[0] <= 0.35:
                S.owner_palm = round(float(last_palm_frac[0]), 4)
                S.save()
                osys.notify("JARVIS Calibration", f"Hand distance calibrated ({S.owner_palm:.3f})")
                return {"ok": True, "owner_palm": S.owner_palm, "message": "Calibrated!"}
            return {"ok": False, "message": "Hold your open hand in front of the camera first"}
        if op == "profile":
            name = req.get("name")
            if name in PROFILES:
                actions.profile = name
                actions.profile_last = time.time()
                osys.notify("JARVIS", f"Profile: {name.upper()}")
                return {"ok": True, "profile": name}
            return actions.execute("profile.next", source="api")
        if op == "camera" and req.get("source") is not None:
            S.camera = parse_camera_arg(req["source"])
            S.save()
            if isinstance(S.camera, str) and S.camera.startswith("http"):
                try:
                    os.makedirs(CONFIG_DIR, exist_ok=True)
                    open(os.path.join(CONFIG_DIR, "last_droidcam.txt"), "w", encoding="utf-8").write(S.camera + "\n")
                except Exception:
                    pass
            cam.restart(S.camera)
            osys.notify("JARVIS Camera", f"Switched to {S.camera}")
            return {"ok": True, "camera": S.camera}
        if op == "preview":
            if not show_preview[0]:
                env_now = discover_session_env()
                for k in ("WAYLAND_DISPLAY", "SWAYSOCK", "DBUS_SESSION_BUS_ADDRESS", "QT_QPA_PLATFORM"):
                    if env_now.get(k):
                        os.environ[k] = env_now[k]
            show_preview[0] = not show_preview[0]
            return {"ok": True, "preview": show_preview[0]}
        if op == "exec" and req.get("action"):
            return actions.execute(req["action"], source="api")
        return {"ok": False, "message": f"Unknown op: {op}"}

    server = ControlServer(handle_ipc)
    server.start()

    def on_sig(_sig, _frame):
        running[0] = False

    signal.signal(signal.SIGINT, on_sig)
    signal.signal(signal.SIGTERM, on_sig)
    atexit.register(vinput.close)

    last_n = 0
    last_reconnect = time.time()
    seen_hand_t = 0.0
    next_detect = 0.0
    next_awake_t = 0.0
    prev_t = time.time()
    fps = 0.0
    osys.notify("JARVIS OS", "Gesture daemon online — hold open palm to wake")

    try:
        while running[0]:
            now = time.time()
            if privacy_dark[0]:
                if now - last_hud_t[0] > 0.4:
                    write_hud_status("DARK", "OFF", actions.profile, 0.0, False, "Go Dark — Camera Released",
                                     0.0, S.sens, S.camera, S.cmd_gestures, S.owner_palm, True, S.hand_mode)
                    last_hud_t[0] = now
                time.sleep(0.12)
                continue
            actions.tick(now, now - seen_hand_t < 1.0)
            cam_ok = cam.alive()
            if not cam_ok:
                release_all()
                motion.reset()
                D.reset()
                M.reset()
                if now - last_reconnect > RECONNECT_EVERY:
                    cam.restart()
                    last_reconnect = now
                if now - last_hud_t[0] > 0.25:
                    write_hud_status("STOPPED" if actions.estopped else ("AWAKE" if power.awake else "ASLEEP"),
                                     "NO CAM", actions.profile, 0.0, False, f"Reconnecting {S.camera}...",
                                     0.0, S.sens, S.camera, S.cmd_gestures, S.owner_palm, False, S.hand_mode)
                    last_hud_t[0] = now
                time.sleep(0.05)
                continue

            frame, last_n = cam.read(last_n)
            if frame is None:
                time.sleep(0.004)
                continue

            frame = cv2.flip(frame, 1)
            h, w = frame.shape[:2]
            if power.awake:
                if now < next_awake_t:
                    time.sleep(min(0.008, next_awake_t - now))
                    continue
                next_awake_t = now + (1.0 / 20.0)
            elif now < next_detect:
                time.sleep(0.015)
                continue

            small = frame if w <= PROC_WIDTH else cv2.resize(frame, (PROC_WIDTH, int(PROC_WIDTH * h / w)))
            rgb = cv2.cvtColor(small, cv2.COLOR_BGR2RGB)
            rgb.flags.writeable = False
            found = tracker.process(rgb, w, h)
            if found:
                seen_hand_t = now
            if not power.awake:
                next_detect = now + 1.0 / (ASLEEP_FPS_ACTIVE if (now - seen_hand_t < 1.5) else ASLEEP_FPS_IDLE)

            # Filter hands by size
            chosen = []
            if found:
                biggest = max(f["palm"] for f in found)
                chosen = [f for f in found if f["palm"] / w >= MIN_PALM_FRAC and f["palm"] >= REL_SIZE_MIN * biggest]
                chosen.sort(key=lambda f: -f["palm"])
                chosen = chosen[:2]

            if not power.awake:
                best = chosen[0] if chosen else None
                if not actions.estopped and power.feed(now, best) == "wake":
                    wake_now()
            else:
                dom = mod = None
                if len(chosen) >= 2:
                    chosen.sort(key=lambda f: f["x"])
                    dom, mod = (chosen[-1], chosen[0]) if S.dominant == "Right" else (chosen[0], chosen[-1])
                elif len(chosen) == 1:
                    dom = chosen[0] if (SINGLE_HAND_ANY or chosen[0]["label"] == S.dominant) else None
                    mod = None if dom else chosen[0]

                if power.feed(now, dom or mod) == "sleep":
                    sleep_now()
                    dom = mod = None

                # Two open palms -> Emergency stop
                if len(chosen) >= 2 and is_open_palm(chosen[0]["pts"]) and is_open_palm(chosen[1]["pts"]):
                    mid = ((chosen[0]["pts"][9][0] + chosen[1]["pts"][9][0]) / 2,
                           (chosen[0]["pts"][9][1] + chosen[1]["pts"][9][1]) / 2)
                    if estop_hold.update(now, True, mid, (chosen[0]["palm"] + chosen[1]["palm"]) / 2):
                        actions.emergency_stop()
                        dom = mod = None
                else:
                    estop_hold.update(now, False)

                if S.hand_mode == "commands":
                    # Air-Commands Mode: forgiving broad waves / palm / thumb, ZERO cursor stealing!
                    if mouse_down[0]:
                        release_all()
                    cmd.update(now, None)
                    shaka_hold.update(now, False)
                    if dom is None:
                        air.update(now, None, 1.0)
                        D.miss()
                    else:
                        D.mode = "AIR CMD"
                        last_palm_frac[0] = dom["palm"] / max(w, 1.0)
                        a_ev = air.update(now, dom["pts"], dom["palm"])
                        if a_ev:
                            res = actions.on_gesture(a_ev[0], repeat=a_ev[1])
                            status_msg[0] = res.get("message", "")
                    dom_handled_as_air = True
                else:
                    dom_handled_as_air = False
                    D.leave_extra = PINCH_DRAG_RELEASE_EXTRA if (mouse_down[0] and not locked[0]) else 0
                    d_old = D.update(dom["pts"], S) if dom else None
                if not dom_handled_as_air:
                    d_lost = (dom is None) and D.miss()
                    m_old = M.update(mod["pts"], S) if mod else None
                    if mod is None:
                        M.miss()

                    frozen = (M.mode == "PAUSED")
                    cmd_hold = False
                    cmd_pose = None
                    if S.cmd_gestures and dom is not None and D.mode in ("CURSOR", "PAUSED") and not mouse_down[0] and not frozen:
                        cmd_pose = command_pose(dom["pts"])
                        want = "PAUSED" if cmd_pose in THUMB_POSES else "CURSOR"
                        if cmd_pose and D.mode == want and D.cand == want:
                            ev = cmd.update(now, cmd_pose, (dom["pts"][9][0], dom["pts"][9][1]), dom["palm"])
                        else:
                            ev = cmd.update(now, None)
                        cmd_hold = cmd.holding(now)
                        if ev:
                            if ev[0] == "ready":
                                status_msg[0] = f"{ev[1].upper()} READY"
                            elif ev[0] == "fire":
                                res = actions.on_gesture(ev[1], repeat=ev[2])
                                status_msg[0] = res.get("message", "")
                    else:
                        cmd.update(now, None)

                    # Shaka -> on-screen keyboard
                    if dom is not None and D.mode == "CURSOR" and D.cand == "CURSOR" and not mouse_down[0] and not frozen:
                        if shaka_hold.update(now, shaka_pose(dom["pts"], S), dom["pts"][9], dom["palm"]):
                            actions.on_gesture("shaka.hold")
                    else:
                        shaka_hold.update(now, False)

                    # Motion & clicks
                    if dom is None:
                        if motion.prev is not None:
                            motion.reset()
                        if d_lost:
                            release_all()
                    else:
                        if now - last_res_t[0] > 5.0:
                            screen_wh[0], screen_wh[1] = osys.screen_resolution()
                            last_res_t[0] = now
                        pts = dom["pts"]
                        last_palm_frac[0] = dom["palm"] / max(w, 1.0)
                        ax = sum(pts[i][0] for i in CURSOR_POINTS) / len(CURSOR_POINTS)
                        ay = sum(pts[i][1] for i in CURSOR_POINTS) / len(CURSOR_POINTS)
                        dx, dy = motion.step(ax, ay, dom["palm"], w, h, S, now, screen_wh[0], screen_wh[1])

                        # Double-click snap assist: dampen tiny drift right after releasing a pinch
                        if now - last_pinch_up[0] < DOUBLE_CLICK_WINDOW and not mouse_down[0]:
                            dx *= DOUBLE_CLICK_DAMP
                            dy *= DOUBLE_CLICK_DAMP

                        if d_old is not None:
                            scroll_ref[0], scroll_acc[0] = None, 0.0
                            if d_old == "PINCH":
                                release_all()
                                last_pinch_up[0] = now
                            if D.mode == "PINCH":
                                vinput.clear_motion()
                                vinput.mouse_down("left")
                                mouse_down[0] = True
                                locked[0] = True
                                lock_d[0] = lock_d[1] = 0.0
                            elif D.mode == "RPINCH":
                                vinput.clear_motion()
                                vinput.click("right")
                                status_msg[0] = "Right Click"

                        if m_old is not None and M.mode == "PINCH":
                            vinput.click("right")

                        if D.mode == "CURSOR":
                            if D.cand != "PINCH" and not frozen and not cmd_hold:
                                vinput.queue_move(dx, dy)
                        elif D.mode == "PINCH":
                            if mouse_down[0] and locked[0]:
                                lock_d[0] += dx
                                lock_d[1] += dy
                                if math.hypot(lock_d[0], lock_d[1]) > DRAG_THRESHOLD:
                                    locked[0] = False
                            elif not frozen:
                                vinput.queue_move(dx, dy)
                        elif D.mode == "SCROLL":
                            y = (pts[8][1] + pts[12][1]) / 2.0
                            if scroll_ref[0] is not None:
                                dyy = scroll_ref[0] - y
                                if abs(dyy) > SCROLL_DEADZONE:
                                    scroll_acc[0] += dyy * SCROLL_GAIN
                                    steps = int(scroll_acc[0])
                                    if steps:
                                        vinput.scroll(steps)
                                        scroll_acc[0] -= steps
                            scroll_ref[0] = y

            dt_f = max(now - prev_t, 1e-6)
            fps = 0.9 * fps + 0.1 * (1.0 / dt_f)
            prev_t = now

            if now - last_hud_t[0] > 0.10:
                st = "STOPPED" if actions.estopped else ("AWAKE" if power.awake else "ASLEEP")
                p_prog = 0.0
                if D.ratio is not None:
                    top_r = S.pinch_off * 1.35
                    p_prog = max(0.0, min(1.0, (top_r - D.ratio) / max(top_r - S.pinch_on, 1e-3)))
                write_hud_status(st, ("AIR CMD" if (S.hand_mode == "commands" and power.awake) else D.mode), actions.profile, fps, True, status_msg[0], p_prog, S.sens, S.camera, S.cmd_gestures, S.owner_palm, False, S.hand_mode)
                last_hud_t[0] = now

            if show_preview[0]:
                for f in chosen:
                    P = [(int(p[0]), int(p[1])) for p in f["pts"]]
                    for a_, b_ in HAND_CONNECTIONS:
                        cv2.line(frame, P[a_], P[b_], (140, 120, 0), 2, cv2.LINE_AA)
                    for p_ in P:
                        cv2.circle(frame, p_, 3, (255, 220, 0), -1)
                cv2.putText(frame, f"JARVIS OS // {S.hand_mode.upper()} · {D.mode} | {fps:4.1f} FPS | {actions.profile}",
                            (16, 32), cv2.FONT_HERSHEY_SIMPLEX, 0.65, (255, 220, 0), 2, cv2.LINE_AA)
                cv2.imshow("JARVIS OS PREVIEW", frame)
                if (cv2.waitKey(1) & 0xFF) == ord("q"):
                    show_preview[0] = False
                    cv2.destroyAllWindows()
    finally:
        server.stop()
        release_all()
        vinput.close()
        tracker.close()
        cam.release()
        cv2.destroyAllWindows()


if __name__ == "__main__":
    main()
JARVISD_V6_EOF
chmod +x "$JARVIS_HOME/jarvisd_linux.py"

if [[ -x "$JARVIS_HOME/venv/bin/python" ]]; then
  echo "      Running jarvisd v6 offline self-test..."
  "$JARVIS_HOME/venv/bin/python" "$JARVIS_HOME/jarvisd_linux.py" --selftest
fi

echo "[3/7] Installing isolated offline voice environment (Vosk ~40 MB model)..."
cat <<'VOICED_EOF' > "$JARVIS_HOME/jarvis-voiced.py"
#!/usr/bin/env python3
"""
JARVIS OS v8.1 - Sandboxed Offline Voice Command Daemon (jarvis-voiced.py)

Runs under /etc/systemd/system/jarvis-voiced@.service with:
  * PrivateNetwork=yes  (zero TCP/UDP network interfaces — kernel namespace!)
  * RestrictAddressFamilies=AF_UNIX (PipeWire, D-Bus, jarvisd.sock only)
  * NoNewPrivileges=yes, PrivateTmp=yes, Nice=5

Speech backend:
  * Vosk offline STT (vosk-model-small-en-us-0.15, ~40 MB, grammar-constrained)
  * Audio capture via native `pw-record` (fallback: `parec` / `arecord`)
  * Default trigger: Push-to-Talk (`Super + A` or HUD mic button -> mic stays OFF when idle!)
  * Optional trigger: "Hey Jarvis" wake word via `openWakeWord` (ONNX, opt-in toggle)

Respects Go Dark (`Super + Shift + D`): immediately stops mic capture & refuses to listen!
"""
import argparse
import glob
import json
import os
import re
import select
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time

try:
    import numpy as np
except ImportError:
    np = None

try:
    from vosk import Model as VoskModel, KaldiRecognizer, SetLogLevel
except ImportError:
    VoskModel = None
    KaldiRecognizer = None
    SetLogLevel = None

CONFIG_DIR = os.path.expanduser("~/.config/jarvis")
DATA_DIR = os.path.expanduser("~/.local/share/jarvis")
VOICE_CFG = os.path.join(CONFIG_DIR, "voice.json")
DEFAULT_MODEL_DIR = os.path.join(DATA_DIR, "vosk-model-small-en-us-0.15")

RUNTIME_DIR = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}", "jarvis")
os.makedirs(RUNTIME_DIR, mode=0o700, exist_ok=True)
JARVIS_STATUS = os.path.join(RUNTIME_DIR, "status.json")
JARVIS_SOCK = os.path.join(RUNTIME_DIR, "jarvisd.sock")
VOICE_STATUS = os.path.join(RUNTIME_DIR, "voice_status.json")
VOICE_SOCK = os.path.join(RUNTIME_DIR, "voice.sock")

SAMPLE_RATE = 16000
CHUNK_SAMPLES = 1280            # 80 ms frame (matches openWakeWord native frame size!)
CHUNK_BYTES = CHUNK_SAMPLES * 2 # signed 16-bit mono PCM
PTT_MAX_SECONDS = 5.5
PTT_SILENCE_TAIL = 1.4

# Strict allowlist of phrases mapped to actions (zero shell=True, zero eval!)
COMMAND_MAP = {
    # Apps
    "open browser":      ("ipc", {"op": "exec", "action": "app.browser"},   "Opening Browser"),
    "launch browser":    ("ipc", {"op": "exec", "action": "app.browser"},   "Opening Browser"),
    "browser":           ("ipc", {"op": "exec", "action": "app.browser"},   "Opening Browser"),
    "open files":        ("ipc", {"op": "exec", "action": "app.files"},     "Opening Files"),
    "files":             ("ipc", {"op": "exec", "action": "app.files"},     "Opening Files"),
    "open terminal":     ("ipc", {"op": "exec", "action": "app.terminal"},  "Opening Terminal"),
    "terminal":          ("ipc", {"op": "exec", "action": "app.terminal"},  "Opening Terminal"),
    "open apps":         ("ipc", {"op": "exec", "action": "launcher"},      "App Hub"),
    "app hub":           ("ipc", {"op": "exec", "action": "launcher"},      "App Hub"),
    "launcher":          ("ipc", {"op": "exec", "action": "launcher"},      "App Hub"),
    "open notes":        ("bin", ["swaymsg", "exec", "kate"],               "Opening Notes"),
    "notes":             ("bin", ["swaymsg", "exec", "kate"],               "Opening Notes"),
    "open settings":     ("bin", ["~/.local/bin/jarvis-settings"],          "Control Center"),
    "control center":    ("bin", ["~/.local/bin/jarvis-settings"],          "Control Center"),
    "settings":          ("bin", ["~/.local/bin/jarvis-settings"],          "Control Center"),
    "show keyboard":     ("ipc", {"op": "exec", "action": "keyboard.toggle"}, "Keyboard"),
    "keyboard":          ("ipc", {"op": "exec", "action": "keyboard.toggle"}, "Keyboard"),

    # Workspaces & tabs
    "next workspace":    ("ipc", {"op": "exec", "action": "workspace.next"}, "Next Workspace"),
    "workspace right":   ("ipc", {"op": "exec", "action": "workspace.next"}, "Next Workspace"),
    "previous workspace":("ipc", {"op": "exec", "action": "workspace.prev"}, "Prev Workspace"),
    "workspace left":    ("ipc", {"op": "exec", "action": "workspace.prev"}, "Prev Workspace"),
    "workspace one":     ("bin", ["swaymsg", "workspace", "number", "1"],    "Workspace 1"),
    "workspace two":     ("bin", ["swaymsg", "workspace", "number", "2"],    "Workspace 2"),
    "workspace three":   ("bin", ["swaymsg", "workspace", "number", "3"],    "Workspace 3"),
    "workspace four":    ("bin", ["swaymsg", "workspace", "number", "4"],    "Workspace 4"),
    "workspace five":    ("bin", ["swaymsg", "workspace", "number", "5"],    "Workspace 5"),
    "next tab":          ("ipc", {"op": "exec", "action": "browser.tab_next"}, "Next Tab"),
    "previous tab":      ("ipc", {"op": "exec", "action": "browser.tab_prev"}, "Prev Tab"),
    "new tab":           ("ipc", {"op": "exec", "action": "browser.tab_new"},  "New Tab"),

    # Window control
    "next window":       ("ipc", {"op": "exec", "action": "window.switch"},    "Switch Window"),
    "switch window":     ("ipc", {"op": "exec", "action": "window.switch"},    "Switch Window"),
    "full screen":       ("ipc", {"op": "exec", "action": "window.fullscreen"},"Fullscreen"),
    "fullscreen":        ("ipc", {"op": "exec", "action": "window.fullscreen"},"Fullscreen"),
    "float window":      ("ipc", {"op": "exec", "action": "window.floating"},  "Float Toggle"),
    "snap left":         ("ipc", {"op": "exec", "action": "window.left"},      "Snap Left"),
    "move left":         ("ipc", {"op": "exec", "action": "window.left"},      "Snap Left"),
    "snap right":        ("ipc", {"op": "exec", "action": "window.right"},     "Snap Right"),
    "move right":        ("ipc", {"op": "exec", "action": "window.right"},     "Snap Right"),
    "close window":      ("ipc", {"op": "exec", "action": "window.close"},     "Confirm Close"),

    # Audio, Media & Brightness
    "volume up":         ("ipc", {"op": "exec", "action": "volume.up"},       "Volume +5%"),
    "louder":            ("ipc", {"op": "exec", "action": "volume.up"},       "Volume +5%"),
    "volume down":       ("ipc", {"op": "exec", "action": "volume.down"},     "Volume -5%"),
    "quieter":           ("ipc", {"op": "exec", "action": "volume.down"},     "Volume -5%"),
    "mute":              ("ipc", {"op": "exec", "action": "volume.mute"},     "Mute Toggle"),
    "unmute":            ("ipc", {"op": "exec", "action": "volume.mute"},     "Mute Toggle"),
    "play":              ("ipc", {"op": "exec", "action": "media.playpause"}, "Play / Pause"),
    "pause":             ("ipc", {"op": "exec", "action": "media.playpause"}, "Play / Pause"),
    "play pause":        ("ipc", {"op": "exec", "action": "media.playpause"}, "Play / Pause"),
    "next track":        ("ipc", {"op": "exec", "action": "media.next"},      "Next Track"),
    "next song":         ("ipc", {"op": "exec", "action": "media.next"},      "Next Track"),
    "previous track":    ("ipc", {"op": "exec", "action": "media.prev"},      "Previous Track"),
    "previous song":     ("ipc", {"op": "exec", "action": "media.prev"},      "Previous Track"),
    "brightness up":     ("ipc", {"op": "exec", "action": "brightness.up"},   "Brightness +10%"),
    "brighter":          ("ipc", {"op": "exec", "action": "brightness.up"},   "Brightness +10%"),
    "brightness down":   ("ipc", {"op": "exec", "action": "brightness.down"}, "Brightness -10%"),
    "dimmer":            ("ipc", {"op": "exec", "action": "brightness.down"}, "Brightness -10%"),
    "screenshot":        ("ipc", {"op": "exec", "action": "screenshot"},      "Screenshot"),
    "take screenshot":   ("ipc", {"op": "exec", "action": "screenshot"},      "Screenshot"),

    # JARVIS Modes & Privacy Fortress
    "go dark":           ("ipc", {"op": "privacy", "mode": "on"},             "Go Dark"),
    "privacy mode":      ("ipc", {"op": "privacy", "mode": "on"},             "Go Dark"),
    "wake up":           ("ipc", {"op": "wake"},                              "Hands On"),
    "hands on":          ("ipc", {"op": "wake"},                              "Hands On"),
    "hands off":         ("ipc", {"op": "sleep"},                             "Hands Off"),
    "sleep hands":       ("ipc", {"op": "sleep"},                             "Hands Off"),
    "pointer mode":      ("ipc", {"op": "mode", "value": "pointer"},          "Pointer Mode"),
    "cursor mode":       ("ipc", {"op": "mode", "value": "pointer"},          "Pointer Mode"),
    "air commands":      ("ipc", {"op": "mode", "value": "commands"},         "Air Commands"),
    "command mode":      ("ipc", {"op": "mode", "value": "commands"},         "Air Commands"),
    "gesture mode":      ("ipc", {"op": "mode", "value": "commands"},         "Air Commands"),
    "emergency stop":    ("ipc", {"op": "stop"},                              "Emergency Stop"),
    "freeze":            ("ipc", {"op": "stop"},                              "Emergency Stop"),
    "lock screen":       ("bin", ["~/.local/bin/jarvis-lock"],                "Screen Locked"),
    "lock vault":        ("bin", ["~/.local/bin/jarvis-vault"],               "Vault Control"),
    "open vault":        ("bin", ["~/.local/bin/jarvis-vault"],               "Vault Control"),
    "cancel":            ("noop", None,                                       "Cancelled"),
    "never mind":        ("noop", None,                                       "Cancelled"),
}

# Build Vosk grammar list cleanly (with [unk] catch-all to reduce false matches!)
GRAMMAR_PHRASES = sorted(COMMAND_MAP.keys()) + ["[unk]"]
GRAMMAR_JSON = json.dumps(GRAMMAR_PHRASES)


def discover_session_env():
    env = dict(os.environ)
    uid = os.getuid()
    rt = env.get("XDG_RUNTIME_DIR") or f"/run/user/{uid}"
    env["XDG_RUNTIME_DIR"] = rt
    env.setdefault("PIPEWIRE_RUNTIME_DIR", rt)
    pulse = os.path.join(rt, "pulse", "native")
    if os.path.exists(pulse):
        env.setdefault("PULSE_SERVER", f"unix:{pulse}")
    bus = os.path.join(rt, "bus")
    if not env.get("DBUS_SESSION_BUS_ADDRESS") and os.path.exists(bus):
        env["DBUS_SESSION_BUS_ADDRESS"] = f"unix:path={bus}"
    cur_sway = env.get("SWAYSOCK", "")
    if not cur_sway or not os.path.exists(cur_sway):
        cands = sorted(glob.glob(os.path.join(rt, f"sway-ipc.{uid}.*.sock")),
                       key=lambda p: os.path.getmtime(p) if os.path.exists(p) else 0, reverse=True)
        if cands:
            env["SWAYSOCK"] = cands[0]
    wl_cands = [os.path.basename(p) for p in sorted(glob.glob(os.path.join(rt, "wayland-*"))) if not p.endswith(".lock")]
    if wl_cands and not env.get("WAYLAND_DISPLAY"):
        env["WAYLAND_DISPLAY"] = wl_cands[0]
    return env


def parse_command(raw_text):
    """Normalizes Vosk output and resolves exact/prefix command match."""
    txt = re.sub(r"[^a-z\s]", " ", (raw_text or "").lower())
    txt = re.sub(r"\s+", " ", txt).strip()
    if not txt or txt == "unk":
        return None
    # Strip optional leading wake filler
    for prefix in ("hey jarvis ", "jarvis ", "ok jarvis ", "please "):
        if txt.startswith(prefix):
            txt = txt[len(prefix):].strip()
    # Exact match first
    if txt in COMMAND_MAP:
        return (txt, *COMMAND_MAP[txt])
    # Longest contained phrase match (e.g., "jarvis open browser please")
    for phrase in sorted(COMMAND_MAP.keys(), key=len, reverse=True):
        if re.search(rf"\b{re.escape(phrase)}\b", txt):
            return (phrase, *COMMAND_MAP[phrase])
    return None


def send_jarvisd(payload):
    if not os.path.exists(JARVIS_SOCK):
        return {"ok": False, "message": "jarvisd offline"}
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(1.5)
    try:
        s.connect(JARVIS_SOCK)
        s.sendall((json.dumps(payload) + "\n").encode("utf-8"))
        raw = s.recv(4096).decode("utf-8", "ignore").strip()
        return json.loads(raw) if raw else {"ok": False}
    except Exception as err:
        return {"ok": False, "message": str(err)}
    finally:
        s.close()


def notify(title, body=""):
    if shutil.which("notify-send"):
        try:
            subprocess.Popen(["notify-send", "-t", "2000", "-a", "JARVIS Voice", title, body],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=discover_session_env())
        except Exception:
            pass


def play_chime(kind="wake"):
    snd = os.path.expanduser("~/.local/bin/jarvis-sound")
    if os.path.isfile(snd):
        try:
            subprocess.Popen([snd, kind], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=discover_session_env())
        except Exception:
            pass


def is_privacy_dark_or_muted():
    try:
        if os.path.isfile(JARVIS_STATUS):
            d = json.load(open(JARVIS_STATUS, "r", encoding="utf-8"))
            if d.get("privacy") is True or d.get("state") == "DARK":
                return True
    except Exception:
        pass
    return False


def open_mic_proc():
    env = discover_session_env()
    if shutil.which("pw-record"):
        cmd = [
            "pw-record", "--raw", "--format", "s16", "--rate", str(SAMPLE_RATE),
            "--channels", "1", "--latency", "80ms",
            "-P", '{ application.name = "JARVIS Voice" node.name = "jarvis-voice-input" }',
            "-",
        ]
    elif shutil.which("parec"):
        cmd = [
            "parec", "--format=s16le", f"--rate={SAMPLE_RATE}", "--channels=1",
            "--property=application.name=JARVIS Voice",
        ]
    elif shutil.which("arecord"):
        cmd = ["arecord", "-q", "-f", "S16_LE", "-r", str(SAMPLE_RATE), "-c", "1", "-t", "raw", "-"]
    else:
        return None
    return subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0, env=env)


def load_voice_cfg():
    cfg = {
        "model_path": DEFAULT_MODEL_DIR,
        "wake_enabled": False,
        "wake_threshold": 0.50,
    }
    if os.path.isfile(VOICE_CFG):
        try:
            raw = json.load(open(VOICE_CFG, "r", encoding="utf-8"))
            if isinstance(raw, dict):
                if raw.get("model_path"):
                    cfg["model_path"] = os.path.expanduser(str(raw["model_path"]))
                if "wake_enabled" in raw:
                    cfg["wake_enabled"] = bool(raw["wake_enabled"])
                if "wake_threshold" in raw:
                    cfg["wake_threshold"] = max(0.25, min(0.90, float(raw["wake_threshold"])))
        except Exception:
            pass
    return cfg


def save_voice_cfg(cfg):
    os.makedirs(CONFIG_DIR, exist_ok=True)
    tmp = VOICE_CFG + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(cfg, f, indent=2)
    os.replace(tmp, VOICE_CFG)


def check_wakeword_available():
    try:
        import openwakeword  # noqa: F401
        from openwakeword.model import Model as OwwModel  # noqa: F401
        return True
    except Exception:
        return False


def write_voice_status(state, wake_enabled, wake_avail, model_ready, last_heard="", last_action=""):
    payload = {
        "state": state,
        "wake_enabled": bool(wake_enabled),
        "wake_available": bool(wake_avail),
        "model_ready": bool(model_ready),
        "last_heard": str(last_heard or "")[:40],
        "last_action": str(last_action or "")[:40],
        "ts": round(time.time(), 2),
    }
    tmp = VOICE_STATUS + ".tmp"
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(payload, f)
        os.replace(tmp, VOICE_STATUS)
    except Exception:
        pass


def execute_match(match):
    phrase, kind, payload, label = match
    if kind == "noop":
        return label
    if kind == "ipc":
        send_jarvisd(payload)
        notify("Voice Command", label)
        return label
    if kind == "bin":
        args = [os.path.expanduser(a) for a in payload]
        try:
            subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             start_new_session=True, env=discover_session_env())
            notify("Voice Command", label)
            return label
        except Exception as err:
            return f"Err: {err}"
    return label


class VoiceDaemon:
    def __init__(self):
        self.cfg = load_voice_cfg()
        self.lock = threading.Lock()
        self.running = True
        self.ptt_event = threading.Event()
        self.stop_event = threading.Event()
        self.wake_avail = check_wakeword_available()
        self.vosk_model = None
        self.oww_model = None
        self.state = "IDLE"
        self.last_heard = ""
        self.last_action = ""
        self._load_vosk()

    def _load_vosk(self):
        if SetLogLevel is not None:
            try:
                SetLogLevel(-1)
            except Exception:
                pass
        mp = self.cfg["model_path"]
        if VoskModel is not None and os.path.isdir(mp):
            try:
                self.vosk_model = VoskModel(mp)
            except Exception as err:
                print(f"[jarvis-voiced] Failed loading Vosk model at {mp}: {err}", file=sys.stderr)
                self.vosk_model = None

    def _ensure_oww(self):
        if self.oww_model is not None:
            return True
        if not self.wake_avail:
            return False
        try:
            from openwakeword.model import Model as OwwModel
            self.oww_model = OwwModel(
                wakeword_models=["hey_jarvis"],
                inference_framework="onnx",
                vad_threshold=0.5,
            )
            return True
        except Exception as err:
            print(f"[jarvis-voiced] Could not initialize openWakeWord: {err}", file=sys.stderr)
            self.wake_avail = False
            return False

    def publish(self, state=None):
        if state is not None:
            self.state = state
        write_voice_status(
            self.state,
            self.cfg["wake_enabled"],
            self.wake_avail,
            self.vosk_model is not None,
            self.last_heard,
            self.last_action,
        )

    def _decode_command_from_stream(self, proc):
        rec = KaldiRecognizer(self.vosk_model, SAMPLE_RATE, GRAMMAR_JSON)
        start = time.monotonic()
        last_speech = start
        heard_any = False
        best_text = ""
        play_chime("wake")
        self.publish("LISTENING")
        while self.running and not self.stop_event.is_set():
            if is_privacy_dark_or_muted():
                self.last_action = "Blocked (Go Dark)"
                return None
            if time.monotonic() - start >= PTT_MAX_SECONDS:
                break
            if heard_any and (time.monotonic() - last_speech >= PTT_SILENCE_TAIL):
                break
            ready, _, _ = select.select([proc.stdout], [], [], 0.15)
            if not ready:
                continue
            chunk = proc.stdout.read(CHUNK_BYTES)
            if not chunk:
                break
            if rec.AcceptWaveform(chunk):
                res = json.loads(rec.Result() or "{}")
                txt = (res.get("text") or "").strip()
                if txt:
                    best_text = txt
                    break
            else:
                part = json.loads(rec.PartialResult() or "{}").get("partial", "").strip()
                if part and part != "[unk]":
                    heard_any = True
                    last_speech = time.monotonic()
                    best_text = part
        if not best_text:
            fin = json.loads(rec.FinalResult() or "{}")
            best_text = (fin.get("text") or "").strip()
        self.last_heard = best_text or "(silence)"
        match = parse_command(best_text)
        if match:
            self.last_action = execute_match(match)
            play_chime("click")
        else:
            self.last_action = "Unrecognized" if best_text else "Timed out"
        return match

    def _run_ptt_once(self):
        if self.vosk_model is None:
            self._load_vosk()
        if self.vosk_model is None:
            self.last_action = "Missing Vosk model"
            notify("Voice Offline", "Vosk model not found in ~/.local/share/jarvis/")
            self.publish("NO_MODEL")
            return
        if is_privacy_dark_or_muted():
            self.last_action = "Blocked (Go Dark)"
            notify("Voice Blocked", "Disable Go Dark (Super+Shift+D) to use voice.")
            self.publish("DARK")
            return
        self.stop_event.clear()
        proc = open_mic_proc()
        if proc is None:
            self.last_action = "No pw-record/parec"
            self.publish("IDLE")
            return
        try:
            self._decode_command_from_stream(proc)
        finally:
            try:
                proc.terminate()
                proc.wait(timeout=1.0)
            except Exception:
                try:
                    proc.kill()
                except Exception:
                    pass
        self.publish("WAKE_IDLE" if (self.cfg["wake_enabled"] and self.wake_avail) else "IDLE")

    def worker_loop(self):
        while self.running:
            if is_privacy_dark_or_muted():
                self.publish("DARK")
                time.sleep(0.35)
                continue
            if self.vosk_model is None:
                self.publish("NO_MODEL")
                if self.ptt_event.wait(timeout=2.0):
                    self.ptt_event.clear()
                    self._load_vosk()
                continue

            if self.ptt_event.is_set():
                self.ptt_event.clear()
                self._run_ptt_once()
                continue

            if self.cfg["wake_enabled"]:
                if not self.wake_avail or np is None or not self._ensure_oww():
                    self.cfg["wake_enabled"] = False
                    save_voice_cfg(self.cfg)
                    self.last_action = "Run jarvis-install-wakeword"
                    self.publish("IDLE")
                    continue
                self.publish("WAKE_IDLE")
                proc = open_mic_proc()
                if proc is None:
                    time.sleep(1.5)
                    continue
                try:
                    buf = b""
                    while self.running and self.cfg["wake_enabled"] and not is_privacy_dark_or_muted():
                        if self.ptt_event.is_set():
                            self.ptt_event.clear()
                            self.stop_event.clear()
                            self._decode_command_from_stream(proc)
                            self.oww_model.reset()
                            self.publish("WAKE_IDLE")
                            continue
                        ready, _, _ = select.select([proc.stdout], [], [], 0.25)
                        if not ready:
                            continue
                        data = proc.stdout.read(CHUNK_BYTES - len(buf))
                        if not data:
                            break
                        buf += data
                        if len(buf) < CHUNK_BYTES:
                            continue
                        frame = np.frombuffer(buf, dtype=np.int16)
                        buf = b""
                        scores = self.oww_model.predict(frame)
                        hit = any(float(v) >= self.cfg["wake_threshold"] for v in scores.values())
                        if hit:
                            self.stop_event.clear()
                            self._decode_command_from_stream(proc)
                            self.oww_model.reset()
                            self.publish("WAKE_IDLE")
                finally:
                    try:
                        proc.terminate()
                        proc.wait(timeout=1.0)
                    except Exception:
                        try:
                            proc.kill()
                        except Exception:
                            pass
                continue

            self.publish("IDLE")
            self.ptt_event.wait(timeout=0.5)

    def handle_ipc(self, req):
        op = str(req.get("op", "status")).lower()
        if op == "status":
            return {
                "ok": True, "state": self.state,
                "wake_enabled": self.cfg["wake_enabled"],
                "wake_available": self.wake_avail,
                "model_ready": self.vosk_model is not None,
                "last_heard": self.last_heard,
                "last_action": self.last_action,
            }
        if op in ("ptt", "listen"):
            if is_privacy_dark_or_muted():
                self.publish("DARK")
                return {"ok": False, "message": "Go Dark active — microphone disabled"}
            self.ptt_event.set()
            return {"ok": True, "message": "Listening..."}
        if op == "stop":
            self.stop_event.set()
            return {"ok": True, "message": "Stopped listening"}
        if op == "wake":
            mode = str(req.get("mode", "toggle")).lower()
            if mode in ("on", "true", "1"):
                want = True
            elif mode in ("off", "false", "0"):
                want = False
            else:
                want = not self.cfg["wake_enabled"]
            if want and not check_wakeword_available():
                self.wake_avail = False
                self.last_action = "Run jarvis-install-wakeword"
                notify("Wake Word Missing", "Run 'jarvis-install-wakeword' in terminal to enable Hey Jarvis.")
                self.publish("IDLE")
                return {"ok": False, "wake_enabled": False, "message": "openWakeWord not installed"}
            self.wake_avail = check_wakeword_available()
            self.cfg["wake_enabled"] = want
            save_voice_cfg(self.cfg)
            self.stop_event.set()
            self.publish("WAKE_IDLE" if want else "IDLE")
            notify("Wake Word", '"Hey Jarvis" ON' if want else "Push-to-Talk only (mic idle)")
            return {"ok": True, "wake_enabled": want}
        return {"ok": False, "message": f"Unknown op: {op}"}

    def run_ipc_server(self):
        if os.path.exists(VOICE_SOCK):
            try:
                os.unlink(VOICE_SOCK)
            except OSError:
                pass
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(VOICE_SOCK)
        os.chmod(VOICE_SOCK, 0o600)
        srv.listen(4)
        srv.settimeout(0.5)
        while self.running:
            try:
                conn, _ = srv.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            try:
                raw = conn.recv(4096).decode("utf-8", "ignore").strip()
                req = json.loads(raw) if raw else {}
                conn.sendall((json.dumps(self.handle_ipc(req)) + "\n").encode("utf-8"))
            except Exception as err:
                try:
                    conn.sendall((json.dumps({"ok": False, "message": str(err)}) + "\n").encode("utf-8"))
                except Exception:
                    pass
            finally:
                conn.close()
        srv.close()
        try:
            os.unlink(VOICE_SOCK)
        except OSError:
            pass


def selftest():
    cases = [
        ("open browser", ("open browser", "ipc", {"op": "exec", "action": "app.browser"}, "Opening Browser")),
        ("hey jarvis go dark please", ("go dark", "ipc", {"op": "privacy", "mode": "on"}, "Go Dark")),
        ("next workspace", ("next workspace", "ipc", {"op": "exec", "action": "workspace.next"}, "Next Workspace")),
        ("air commands", ("air commands", "ipc", {"op": "mode", "value": "commands"}, "Air Commands")),
        ("pointer mode", ("pointer mode", "ipc", {"op": "mode", "value": "pointer"}, "Pointer Mode")),
        ("workspace three", ("workspace three", "bin", ["swaymsg", "workspace", "number", "3"], "Workspace 3")),
        ("lock screen", ("lock screen", "bin", ["~/.local/bin/jarvis-lock"], "Screen Locked")),
        ("random gibberish foo", None),
        ("[unk]", None),
    ]
    for phrase, expected in cases:
        got = parse_command(phrase)
        assert got == expected, f"parse_command({phrase!r}) got {got!r}, expected {expected!r}"
        print(f"PASS  {phrase!r} -> {got[3] if got else None}")
    assert VOICE_SOCK.startswith(RUNTIME_DIR) and not VOICE_SOCK.startswith("/tmp/")
    print("PASS  voice.sock lives inside private XDG runtime dir")
    print("\nJARVIS-VOICED SELFTEST: ALL PASSED")


def main():
    ap = argparse.ArgumentParser(description="JARVIS OS Sandboxed Offline Voice Daemon")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()
    if args.selftest:
        selftest()
        return

    daemon = VoiceDaemon()

    def on_sig(_sig, _frame):
        daemon.running = False
        daemon.stop_event.set()
        daemon.ptt_event.set()

    signal.signal(signal.SIGINT, on_sig)
    signal.signal(signal.SIGTERM, on_sig)

    t_ipc = threading.Thread(target=daemon.run_ipc_server, daemon=True)
    t_ipc.start()
    daemon.worker_loop()
    daemon.publish("IDLE")


if __name__ == "__main__":
    main()
VOICED_EOF
chmod +x "$JARVIS_HOME/jarvis-voiced.py"
python3 "$JARVIS_HOME/jarvis-voiced.py" --selftest

if [[ ! -x "$VOICE_VENV/bin/python" ]]; then
  python3 -m venv "$VOICE_VENV"
fi
"$VOICE_VENV/bin/pip" install --quiet --upgrade pip
"$VOICE_VENV/bin/pip" install --quiet vosk numpy

if [[ ! -d "$VOSK_DIR" ]]; then
  echo "      Downloading vosk-model-small-en-us-0.15 (~40 MB) from alphacephei.com..."
  TMP_ZIP="$(mktemp /tmp/vosk-model-XXXXXX.zip)"
  if curl -fL --retry 3 -o "$TMP_ZIP" "$VOSK_URL"; then
    unzip -q -o "$TMP_ZIP" -d "$JARVIS_DATA"
    rm -f "$TMP_ZIP"
    echo "      Installed Vosk model at $VOSK_DIR"
  else
    rm -f "$TMP_ZIP"
    echo "      WARNING: Download failed (offline?). Re-run this script when online to grab the Vosk model."
  fi
else
  echo "      Vosk model already present at $VOSK_DIR"
fi

echo "[4/7] Installing zero-network jarvis-voiced@${MY_UID}.service (PrivateNetwork=yes)..."
cat <<'VLAUNCH_EOF' | sudo tee /usr/local/bin/jarvis-voiced-launch >/dev/null
#!/usr/bin/env bash
set -euo pipefail
UID_NOW="$(id -u)"
HOME_DIR="$(getent passwd "$UID_NOW" | cut -d: -f6)"
export HOME="$HOME_DIR"
export XDG_RUNTIME_DIR="/run/user/$UID_NOW"
export PIPEWIRE_RUNTIME_DIR="/run/user/$UID_NOW"
[[ -S "$XDG_RUNTIME_DIR/pulse/native" ]] && export PULSE_SERVER="unix:$XDG_RUNTIME_DIR/pulse/native"
[[ -S "$XDG_RUNTIME_DIR/bus" ]] && export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
mkdir -p -m 700 "$XDG_RUNTIME_DIR/jarvis"
exec "$HOME_DIR/.jarvis-os/voice-venv/bin/python" "$HOME_DIR/.jarvis-os/jarvis-voiced.py"
VLAUNCH_EOF
sudo chmod 755 /usr/local/bin/jarvis-voiced-launch

cat <<'VUNIT_EOF' | sudo tee /etc/systemd/system/jarvis-voiced@.service >/dev/null
[Unit]
Description=JARVIS OS Zero-Network Offline Voice Daemon (UID %i)
BindsTo=user@%i.service
After=user@%i.service

[Service]
Type=simple
User=%i
SupplementaryGroups=audio
ExecStart=/usr/local/bin/jarvis-voiced-launch
Restart=on-failure
RestartSec=2
Nice=5
Environment=OMP_NUM_THREADS=2
Environment=OPENBLAS_NUM_THREADS=1
PrivateNetwork=yes
RestrictAddressFamilies=AF_UNIX
NoNewPrivileges=yes
LockPersonality=yes
RestrictSUIDSGID=yes
RestrictRealtime=yes
PrivateTmp=yes
UMask=0077

[Install]
WantedBy=user@%i.service
VUNIT_EOF

sudo mkdir -p /etc/polkit-1/rules.d
cat <<'VPOL_EOF' | sudo tee /etc/polkit-1/rules.d/61-jarvis-voiced.rules >/dev/null
polkit.addRule(function(action, subject) {
    if (action.id == "org.freedesktop.systemd1.manage-units" &&
        /^jarvis-voiced@[0-9]+\.service$/.test(action.lookup("unit")) &&
        subject.isInGroup("wheel")) {
        return polkit.Result.YES;
    }
});
VPOL_EOF

echo "[5/7] Updating jarvisctl, jarvis-spy-watchdog & optional wake-word installer..."
cat <<'JCTL_EOF' > "$BIN_DIR/jarvisctl"
#!/usr/bin/env python3
"""
JARVIS OS v8.1 - Unified Control CLI (jarvisctl)
Talks to:
  * $XDG_RUNTIME_DIR/jarvis/jarvisd.sock  (camera gestures, pointer/air-commands mode, privacy)
  * $XDG_RUNTIME_DIR/jarvis/voice.sock    (offline Vosk Push-to-Talk & wake word daemon)
"""
import json
import os
import socket
import sys

RT_DIR = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}", "jarvis")
JARVIS_SOCK = os.path.join(RT_DIR, "jarvisd.sock")
VOICE_SOCK = os.path.join(RT_DIR, "voice.sock")


def send(sock_path, payload):
    if not os.path.exists(sock_path):
        return {"ok": False, "message": f"Service socket not found: {sock_path}"}
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(2.5)
    try:
        s.connect(sock_path)
        s.sendall((json.dumps(payload) + "\n").encode("utf-8"))
        raw = s.recv(4096).decode("utf-8", "ignore").strip()
        return json.loads(raw) if raw else {"ok": False, "message": "Empty response"}
    except Exception as err:
        return {"ok": False, "message": str(err)}
    finally:
        s.close()


def main():
    args = sys.argv[1:]
    if not args:
        print("Usage: jarvisctl <status|wake|sleep|toggle|stop|mode|voice|privacy|gestures|sens|faster|slower|calibrate|profile|camera|preview|exec>")
        raise SystemExit(1)

    cmd = args[0].lower()
    if cmd == "voice":
        sub = args[1].lower() if len(args) > 1 else "ptt"
        if sub in ("ptt", "listen", "talk"):
            res = send(VOICE_SOCK, {"op": "ptt"})
        elif sub == "stop":
            res = send(VOICE_SOCK, {"op": "stop"})
        elif sub == "status":
            res = send(VOICE_SOCK, {"op": "status"})
        elif sub == "wake":
            mode = args[2].lower() if len(args) > 2 else "toggle"
            res = send(VOICE_SOCK, {"op": "wake", "mode": mode})
        else:
            res = send(VOICE_SOCK, {"op": sub})
    elif cmd == "mode":
        val = args[1].lower() if len(args) > 1 else "toggle"
        res = send(JARVIS_SOCK, {"op": "mode", "value": val})
    elif cmd == "privacy":
        mode = args[1].lower() if len(args) > 1 else "toggle"
        res = send(JARVIS_SOCK, {"op": "privacy", "mode": mode})
    elif cmd == "gestures":
        mode = args[1].lower() if len(args) > 1 else "toggle"
        res = send(JARVIS_SOCK, {"op": "gestures", "mode": mode})
    elif cmd == "sens" and len(args) > 1:
        res = send(JARVIS_SOCK, {"op": "sens", "value": float(args[1])})
    elif cmd == "profile":
        payload = {"op": "profile"}
        if len(args) > 1:
            payload["name"] = args[1]
        res = send(JARVIS_SOCK, payload)
    elif cmd == "camera" and len(args) > 1:
        res = send(JARVIS_SOCK, {"op": "camera", "source": args[1]})
    elif cmd == "exec" and len(args) > 1:
        res = send(JARVIS_SOCK, {"op": "exec", "action": args[1]})
    else:
        res = send(JARVIS_SOCK, {"op": cmd})

    print(json.dumps(res))
    raise SystemExit(0 if res.get("ok") else 1)


if __name__ == "__main__":
    main()
JCTL_EOF
chmod +x "$BIN_DIR/jarvisctl"

cat <<'SPY_V81_EOF' > "$BIN_DIR/jarvis-spy-watchdog"
#!/usr/bin/env python3
"""
JARVIS OS Privacy Fortress v8.1 - Live Camera & Microphone Spy Watchdog
  * Whitelists authorized `jarvisd_linux.py` camera access ("JARVIS Hands")
  * Whitelists authorized `jarvis-voiced.py` mic capture ("JARVIS Voice")
    via PipeWire application.name OR parent PID check
  * Recognizes expanded systemd CIDR syntax (`0.0.0.0/0` + `::/0`) for air-gap
  * Verifies `jarvis-voiced@<uid>.service` PrivateNetwork=yes|true zero-net isolation
"""
import glob
import json
import os
import shutil
import signal
import subprocess
import sys
import time

AUDIT_LOG = os.path.expanduser("~/.local/share/jarvis/privacy_audit.log")
STATE_CACHE = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}", "jarvis", "spy_seen.json")


def read_cmdline(pid):
    try:
        return open(f"/proc/{pid}/cmdline", "rb").read().replace(b"\x00", b" ").decode("utf-8", "ignore").strip()
    except Exception:
        return ""


def read_ppid(pid):
    try:
        st = open(f"/proc/{pid}/stat", "r", encoding="utf-8", errors="ignore").read()
        # Fields after final ')' are: state ppid ...
        tail = st.rsplit(")", 1)[1].split()
        return int(tail[1]) if len(tail) > 1 else 0
    except Exception:
        return 0


def is_jarvis_voice_proc(pid, app_name=""):
    if "jarvis voice" in (app_name or "").lower() or "jarvis-voice-input" in (app_name or "").lower():
        return True
    if pid and pid > 1:
        cur = pid
        for _ in range(3):
            cl = read_cmdline(cur)
            if "jarvis-voiced" in cl or "JARVIS Voice" in cl or "jarvis-voice-input" in cl:
                return True
            cur = read_ppid(cur)
            if cur <= 1:
                break
    return False


def proc_info(pid):
    name = ""
    try:
        name = open(f"/proc/{pid}/comm", "r", encoding="utf-8", errors="ignore").read().strip()
    except Exception:
        pass
    cmdline = read_cmdline(pid)
    is_jarvis = ("jarvisd_linux.py" in cmdline)
    label = "JARVIS Hands" if is_jarvis else (name or f"PID {pid}")
    return label, is_jarvis


def scan_cameras():
    found = {}
    my_pid = os.getpid()
    for pdir in glob.glob("/proc/[0-9]*"):
        base = os.path.basename(pdir)
        if not base.isdigit():
            continue
        pid = int(base)
        if pid == my_pid:
            continue
        fd_dir = os.path.join(pdir, "fd")
        try:
            entries = os.listdir(fd_dir)
        except Exception:
            continue
        for fd in entries:
            try:
                target = os.readlink(os.path.join(fd_dir, fd))
            except Exception:
                continue
            if target.startswith("/dev/video"):
                if pid not in found:
                    label, is_j = proc_info(pid)
                    found[pid] = {"pid": pid, "name": label, "device": target, "is_jarvis": is_j}
                break
    return list(found.values())


def scan_microphones():
    found = {}
    if not shutil.which("pw-dump"):
        return []
    try:
        out = subprocess.check_output(["pw-dump"], stderr=subprocess.DEVNULL, text=True, timeout=1.5)
        objs = json.loads(out)
    except Exception:
        return []
    for obj in objs:
        if obj.get("type") != "PipeWire:Interface:Node":
            continue
        info = obj.get("info") or {}
        if info.get("state") != "running":
            continue
        props = info.get("props") or {}
        if str(props.get("media.class", "")) != "Stream/Input/Audio":
            continue
        raw_app = str(props.get("application.name") or props.get("node.name") or "Audio App").strip()
        node_name = str(props.get("node.name") or "")
        pid = int(props.get("application.process.id") or 0)
        is_j = is_jarvis_voice_proc(pid, f"{raw_app} {node_name}")
        label = "JARVIS Voice" if is_j else raw_app[:22]
        key = (pid, label)
        if key not in found:
            found[key] = {"pid": pid, "name": label, "is_jarvis": is_j}
    return list(found.values())


def check_security_posture():
    fw_on = False
    for svc in ("nftables.service", "ufw.service"):
        try:
            if subprocess.run(["systemctl", "is-active", svc], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
                fw_on = True
                break
        except Exception:
            pass

    dot_on = os.path.isfile("/etc/systemd/resolved.conf.d/99-jarvis-dot.conf")
    mac_on = os.path.isfile("/etc/NetworkManager/conf.d/99-jarvis-mac-privacy.conf")

    in_input_grp = False
    try:
        gout = subprocess.check_output(["id", "-Gn"], text=True, timeout=1.0).split()
        in_input_grp = ("input" in gout)
    except Exception:
        pass

    mic_muted = False
    if shutil.which("wpctl"):
        try:
            v = subprocess.check_output(["wpctl", "get-volume", "@DEFAULT_AUDIO_SOURCE@"], stderr=subprocess.DEVNULL, text=True, timeout=1.0)
            mic_muted = ("MUTED" in v)
        except Exception:
            pass

    aa_on = False
    try:
        lsm = open("/sys/kernel/security/lsm", "r", encoding="utf-8", errors="ignore").read()
        aa_on = ("apparmor" in lsm)
    except Exception:
        pass

    ug_on = False
    try:
        ug_on = (subprocess.run(["systemctl", "is-active", "usbguard.service"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0)
    except Exception:
        pass

    airgap_on = False
    try:
        unit = f"jarvisd@{os.getuid()}.service"
        if subprocess.run(["systemctl", "is-active", unit], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
            props = subprocess.check_output(
                ["systemctl", "show", "-p", "IPAddressDeny,Group", unit],
                stderr=subprocess.DEVNULL, text=True, timeout=1.5
            )
            deny_ok = ("IPAddressDeny=any" in props) or ("0.0.0.0/0" in props and "::/0" in props)
            if deny_ok and "Group=jarvis-uinput" in props:
                airgap_on = True
    except Exception:
        pass

    voice_airgap_on = False
    try:
        vunit = f"jarvis-voiced@{os.getuid()}.service"
        if subprocess.run(["systemctl", "is-active", vunit], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
            vprops = subprocess.check_output(
                ["systemctl", "show", "-p", "PrivateNetwork", vunit],
                stderr=subprocess.DEVNULL, text=True, timeout=1.5
            )
            if "PrivateNetwork=yes" in vprops or "PrivateNetwork=true" in vprops:
                voice_airgap_on = True
    except Exception:
        pass

    return {
        "firewall": fw_on,
        "dot_dns": dot_on,
        "mac_rand": mac_on,
        "zero_keylog": (not in_input_grp),
        "apparmor": aa_on,
        "usbguard": ug_on,
        "airgap": airgap_on,
        "voice_airgap": voice_airgap_on,
        "mic_muted": mic_muted,
    }


def update_audit_log(cam_apps, foreign_mics):
    os.makedirs(os.path.dirname(AUDIT_LOG), exist_ok=True)
    os.makedirs(os.path.dirname(STATE_CACHE), exist_ok=True)
    prev_keys = set()
    try:
        prev_keys = set(json.load(open(STATE_CACHE, "r", encoding="utf-8")))
    except Exception:
        pass

    cur_keys = set()
    new_lines = []
    ts = time.strftime("%H:%M:%S")
    for c in cam_apps:
        if c["is_jarvis"]:
            continue
        k = f"CAM:{c['pid']}:{c['name']}"
        cur_keys.add(k)
        if k not in prev_keys:
            new_lines.append(f"{ts}  CAM  {c['name']} (PID {c['pid']})")
    for m in foreign_mics:
        k = f"MIC:{m['pid']}:{m['name']}"
        cur_keys.add(k)
        if k not in prev_keys:
            new_lines.append(f"{ts}  MIC  {m['name']} (PID {m['pid']})")

    try:
        with open(STATE_CACHE, "w", encoding="utf-8") as f:
            json.dump(sorted(cur_keys), f)
    except Exception:
        pass

    existing = []
    if os.path.isfile(AUDIT_LOG):
        try:
            existing = [ln.strip() for ln in open(AUDIT_LOG, "r", encoding="utf-8").read().splitlines() if ln.strip()]
        except Exception:
            pass
    if new_lines:
        existing = (existing + new_lines)[-80:]
        try:
            with open(AUDIT_LOG, "w", encoding="utf-8") as f:
                f.write("\n".join(existing) + "\n")
        except Exception:
            pass
    return list(reversed(existing[-6:]))


def kill_pid(pid):
    try:
        pid = int(pid)
        if pid <= 1 or pid == os.getpid():
            return
        name, is_j = proc_info(pid)
        if is_j or is_jarvis_voice_proc(pid, name):
            return
        os.kill(pid, signal.SIGTERM)
        time.sleep(0.15)
        try:
            os.kill(pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        if shutil.which("notify-send"):
            subprocess.Popen(["notify-send", "-u", "critical", "-t", "2200", "-a", "JARVIS Shield",
                              "Terminated App", f"Killed {name} (PID {pid}) for hardware access"])
    except Exception:
        pass


def main():
    op = sys.argv[1] if len(sys.argv) > 1 else "status"
    if op == "kill" and len(sys.argv) > 2:
        kill_pid(sys.argv[2])
        return
    if op == "clear-log":
        try:
            if os.path.isfile(AUDIT_LOG):
                open(AUDIT_LOG, "w").close()
        except Exception:
            pass
        return

    cam_apps = scan_cameras()
    mic_apps = scan_microphones()
    foreign_cams = [c for c in cam_apps if not c["is_jarvis"]]
    foreign_mics = [m for m in mic_apps if not m.get("is_jarvis")]
    posture = check_security_posture()
    recent_log = update_audit_log(cam_apps, foreign_mics)

    alert = bool(foreign_cams or foreign_mics)
    alert_text = ""
    kill_target_pid = 0
    kill_target_name = ""
    if foreign_cams:
        alert_text = f"CAM: {foreign_cams[0]['name']}"
        kill_target_pid = foreign_cams[0]["pid"]
        kill_target_name = foreign_cams[0]["name"]
    elif foreign_mics:
        alert_text = f"MIC: {foreign_mics[0]['name']}"
        kill_target_pid = foreign_mics[0]["pid"]
        kill_target_name = foreign_mics[0]["name"]

    print(json.dumps({
        "cam_apps": cam_apps,
        "foreign_cams": foreign_cams,
        "mic_apps": foreign_mics,
        "jarvis_mic_active": any(m.get("is_jarvis") for m in mic_apps),
        "alert": alert,
        "alert_text": alert_text,
        "kill_pid": kill_target_pid,
        "kill_name": kill_target_name,
        "posture": posture,
        "recent_log": recent_log,
    }))


if __name__ == "__main__":
    main()
SPY_V81_EOF
chmod +x "$BIN_DIR/jarvis-spy-watchdog"

cat <<'WW_INST_EOF' > "$BIN_DIR/jarvis-install-wakeword"
#!/usr/bin/env bash
# Optional installer for "Hey Jarvis" local wake word (openWakeWord + ONNX Runtime)
# Runs inside the isolated voice venv so your main vision venv is untouched.
set -euo pipefail
VENV="$HOME/.jarvis-os/voice-venv"
if [[ ! -x "$VENV/bin/python" ]]; then
  echo "Voice venv not found at $VENV. Run jarvis_v81_multimodal_hybrid.sh first."
  exit 1
fi
echo "[1/3] Installing onnxruntime & openwakeword dependencies (skips broken tflite-runtime on Python 3.13+)..."
"$VENV/bin/pip" install --upgrade onnxruntime numpy scipy scikit-learn tqdm requests
"$VENV/bin/pip" install --no-deps openwakeword
echo "[2/3] Downloading local 'hey_jarvis' ONNX wake-word model + Silero VAD..."
"$VENV/bin/python" -c 'import openwakeword.utils as u; u.download_models(model_names=["hey_jarvis"])'
echo "[3/3] Restarting sandboxed jarvis-voiced service..."
sudo systemctl restart "jarvis-voiced@$(id -u).service"
echo ""
echo "Done! Toggle 'Wake: On' inside Control Center (Super+S) or run:"
echo "  jarvisctl voice wake on"
WW_INST_EOF
chmod +x "$BIN_DIR/jarvis-install-wakeword"

echo "[6/7] Patching Quickshell HUD & adding deduplicated Sway keys (Super+A, Super+Shift+J)..."
if [[ -f "$QS_DIR/shell.qml" ]]; then
  cp "$QS_DIR/shell.qml" "$QS_DIR/shell.qml.bak-pre-v81"
  python3 - <<'QML_V81_EOF'
import os

qml_path = os.path.expanduser('~/.config/quickshell/jarvis/shell.qml')
src = open(qml_path, 'r', encoding='utf-8').read()

v81_props = '    // ---- v8.1 Multimodal Hybrid (Camera Mode + Offline Voice Daemon) ----\n    property string jarvisHandMode: "pointer"\n    property string voiceState: "IDLE"\n    property bool voiceWakeEnabled: false\n    property bool voiceWakeAvailable: false\n    property bool voiceModelReady: false\n    property string voiceLastHeard: ""\n    property string voiceLastAction: ""\n    property bool secVoiceAirGap: false'
if 'property string jarvisHandMode' not in src:
    anchor = '    property bool isCalibrated: false'
    assert anchor in src, 'Missing isCalibrated anchor'
    src = src.replace(anchor, anchor + '\n\n' + v81_props, 1)

src = src.replace(
    '        if (jarvisMode === "PAUSED") return "Paused";\n        return "Tracking";',
    '        if (jarvisMode === "PAUSED") return "Paused";\n        if (jarvisHandMode === "commands") return "Air Cmd";\n        return "Tracking";',
    1,
)

if 'root.jarvisHandMode' not in src:
    src = src.replace(
        '                if (d.privacy !== undefined) root.privacyDark = Boolean(d.privacy);',
        '                if (d.privacy !== undefined) root.privacyDark = Boolean(d.privacy);\n                if (d.hand_mode !== undefined) root.jarvisHandMode = String(d.hand_mode);',
        1,
    )

if 'root.secVoiceAirGap' not in src:
    src = src.replace(
        'root.secUsbGuard = Boolean(d.posture.usbguard);',
        'root.secUsbGuard = Boolean(d.posture.usbguard);\n                        if (d.posture.voice_airgap !== undefined) root.secVoiceAirGap = Boolean(d.posture.voice_airgap);',
        1,
    )

v81_fv = '    FileView {\n        id: voiceStatusFile\n        path: root.runtimeDir + "/voice_status.json"\n        onLoaded: {\n            try {\n                const raw = voiceStatusFile.text();\n                if (!raw) return;\n                const d = JSON.parse(raw);\n                if (d.state !== undefined) root.voiceState = String(d.state);\n                if (d.wake_enabled !== undefined) root.voiceWakeEnabled = Boolean(d.wake_enabled);\n                if (d.wake_available !== undefined) root.voiceWakeAvailable = Boolean(d.wake_available);\n                if (d.model_ready !== undefined) root.voiceModelReady = Boolean(d.model_ready);\n                if (d.last_heard !== undefined) root.voiceLastHeard = String(d.last_heard);\n                if (d.last_action !== undefined) root.voiceLastAction = String(d.last_action);\n            } catch (err) {}\n        }\n    }'
if 'id: voiceStatusFile' not in src:
    anchor_dc = '    FileView {\n        id: droidcamFile'
    assert anchor_dc in src, 'Missing droidcamFile anchor'
    src = src.replace(anchor_dc, v81_fv + '\n\n' + anchor_dc, 1)
if 'voiceStatusFile.reload();' not in src:
    src = src.replace('            jarvisStatusFile.reload();', '            jarvisStatusFile.reload();\n            voiceStatusFile.reload();', 1)

v81_mic = '                        // Offline Voice Push-to-Talk trigger (Super + A)\n                        Rectangle {\n                            height: 24; width: voicePillRow.implicitWidth + 12; radius: 12\n                            color: root.voiceState === "LISTENING" ? "#2E38E8FF" : (voiceTopMa.containsMouse ? "#18FFFFFF" : "transparent")\n                            border.color: root.voiceState === "LISTENING" ? root.colCyan : "transparent"\n                            Row {\n                                id: voicePillRow; anchors.centerIn: parent; spacing: 5\n                                Text {\n                                    text: (root.privacyDark || root.voiceState === "DARK") ? "\U000f036d" : "\U000f036c"\n                                    color: root.voiceState === "LISTENING" ? root.colCyan : ((root.privacyDark || root.voiceState === "DARK") ? root.colRed : (root.voiceWakeEnabled ? root.colGreen : root.colMuted))\n                                    font.family: root.monoFont; font.pixelSize: 12\n                                }\n                                Text {\n                                    visible: root.voiceState === "LISTENING"\n                                    text: "Listening"\n                                    color: root.colCyan; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold\n                                }\n                            }\n                            MouseArea {\n                                id: voiceTopMa; anchors.fill: parent; hoverEnabled: true\n                                acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor\n                                onClicked: (m) => {\n                                    if (m.button === Qt.RightButton) root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "voice", "wake", "toggle"]);\n                                    else root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "voice", "ptt"]);\n                                }\n                            }\n                        }'
if 'id: voiceTopMa' not in src:
    anchor_sep = '                        Rectangle { width: 1; height: 14; anchors.verticalCenter: parent.verticalCenter; color: "#22FFFFFF" }'
    assert anchor_sep in src, 'Missing top-bar separator anchor'
    src = src.replace(anchor_sep, v81_mic + '\n\n' + anchor_sep, 1)

v81_card = '                            // ---- MULTIMODAL INPUT: CAMERA MODE + OFFLINE VOICE ----\n                            Rectangle {\n                                width: parent.width; height: mmCol.implicitHeight + 24; radius: 18; color: root.colCardInner; border.color: root.colRimSoft\n                                Column {\n                                    id: mmCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 9\n\n                                    RowLayout {\n                                        width: parent.width\n                                        Text { text: "Multimodal Input"; color: root.colText; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }\n                                        Item { Layout.fillWidth: true }\n                                        Rectangle {\n                                            height: 20; width: vAirTxt.implicitWidth + 14; radius: 10\n                                            color: root.secVoiceAirGap ? "#1C34D399" : "#14F5B942"\n                                            Text {\n                                                id: vAirTxt; anchors.centerIn: parent\n                                                text: root.secVoiceAirGap ? "✓ Voice Air-Gap" : "Voice Idle"\n                                                color: root.secVoiceAirGap ? root.colGreen : root.colGold\n                                                font.family: root.uiFont; font.pixelSize: 8; font.weight: Font.DemiBold\n                                            }\n                                        }\n                                    }\n\n                                    // Camera Mode Toggle: Keeps FULL Pointer+Gestures AND adds forgiving Air-Commands!\n                                    RowLayout {\n                                        width: parent.width; spacing: 6\n                                        Rectangle {\n                                            Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 15\n                                            color: root.jarvisHandMode === "pointer" ? root.colCyan : "#12FFFFFF"\n                                            Text {\n                                                anchors.centerIn: parent; text: "Pointer + Gestures"\n                                                color: root.jarvisHandMode === "pointer" ? "#040A12" : root.colText\n                                                font.family: root.uiFont; font.pixelSize: 10; font.weight: root.jarvisHandMode === "pointer" ? Font.Bold : Font.Medium\n                                            }\n                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "mode", "pointer"]) }\n                                        }\n                                        Rectangle {\n                                            Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 15\n                                            color: root.jarvisHandMode === "commands" ? root.colCyan : "#12FFFFFF"\n                                            Text {\n                                                anchors.centerIn: parent; text: "Air Commands"\n                                                color: root.jarvisHandMode === "commands" ? "#040A12" : root.colText\n                                                font.family: root.uiFont; font.pixelSize: 10; font.weight: root.jarvisHandMode === "commands" ? Font.Bold : Font.Medium\n                                            }\n                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "mode", "commands"]) }\n                                        }\n                                    }\n\n                                    // Offline Voice Buttons (Push-to-Talk default + optional "Hey Jarvis" Wake Word)\n                                    RowLayout {\n                                        width: parent.width; spacing: 6\n                                        Rectangle {\n                                            Layout.fillWidth: true; Layout.preferredHeight: 32; radius: 16\n                                            color: root.voiceState === "LISTENING" ? root.colCyan : "#2238E8FF"\n                                            border.color: root.voiceState === "LISTENING" ? root.colCyan : "#5538E8FF"\n                                            Text {\n                                                anchors.centerIn: parent\n                                                text: root.voiceState === "LISTENING" ? "\U000f036c Listening..." : "\U000f036c Talk (Super+A)"\n                                                color: root.voiceState === "LISTENING" ? "#040A12" : root.colCyan\n                                                font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Bold\n                                            }\n                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "voice", "ptt"]) }\n                                        }\n                                        Rectangle {\n                                            Layout.preferredWidth: 112; Layout.preferredHeight: 32; radius: 16\n                                            color: root.voiceWakeEnabled ? "#2634D399" : "#12FFFFFF"\n                                            border.color: root.voiceWakeEnabled ? "#6634D399" : root.colRimSoft\n                                            Text {\n                                                anchors.centerIn: parent\n                                                text: root.voiceWakeEnabled ? "Wake: On" : (root.voiceWakeAvailable ? "Wake: Off" : "Wake: Setup")\n                                                color: root.voiceWakeEnabled ? root.colGreen : root.colMuted\n                                                font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium\n                                            }\n                                            MouseArea {\n                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor\n                                                onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "voice", "wake", "toggle"])\n                                            }\n                                        }\n                                    }\n\n                                    Text {\n                                        width: parent.width; elide: Text.ElideRight\n                                        text: root.voiceState === "NO_MODEL" ? "Offline model missing — check ~/.local/share/jarvis/"\n                                            : (root.voiceState === "DARK" ? "Mic locked while Go Dark is active."\n                                            : (root.voiceLastAction.length > 0 ? ("Last: \\"" + root.voiceLastHeard + "\\"  →  " + root.voiceLastAction)\n                                            : "Broad wave/palm/thumb in Air Cmd · Say \\"open browser\\", \\"go dark\\""))\n                                        color: root.colMuted; font.family: root.uiFont; font.pixelSize: 9\n                                    }\n                                }\n                            }'
if 'text: "Multimodal Input"' not in src:
    anchor_hs = '                            // ---- HAND SPEED & MODE ----'
    assert anchor_hs in src, 'Missing HAND SPEED & MODE anchor'
    src = src.replace(anchor_hs, v81_card + '\n\n' + anchor_hs, 1)

with open(qml_path, 'w', encoding='utf-8') as f:
    f.write(src)
print('      Patched shell.qml cleanly for v8.1 (Multimodal Hybrid: Pointer + Air Cmd + Offline Voice).')
QML_V81_EOF
fi

SWAY_CFG="$HOME/.config/sway/config"
if [[ -f "$SWAY_CFG" ]]; then
  cp "$SWAY_CFG" "$SWAY_CFG.bak-pre-v81"
  python3 - "$SWAY_CFG" <<'SWAY_DEDUP_EOF'
import re, sys

p = sys.argv[1]
txt = open(p, "r", encoding="utf-8").read()
block = (
    "
# === JARVIS v8.1 MULTIMODAL SHORTCUTS ===
"
    "bindsym $mod+a exec $HOME/.local/bin/jarvisctl voice ptt
"
    "bindsym $mod+Shift+j exec $HOME/.local/bin/jarvisctl mode toggle
"
)
# Remove older $mod+a / $mod+Shift+j lines cleanly so Sway never throws a duplicate-binding error!
out = []
for ln in txt.splitlines():
    if re.match(r"^\s*bindsym\s+(?:--[a-z-]+\s+)*\$mod\+(a|Shift\+j)\s+", ln):
        continue
    if ln.strip() == "# === JARVIS v8.1 MULTIMODAL SHORTCUTS ===":
        continue
    out.append(ln)
open(p, "w", encoding="utf-8").write("
".join(out) + "
" + block)
print("      Added Super+A (Push-to-Talk) & Super+Shift+J (Pointer/Air-Commands toggle) safely.")
SWAY_DEDUP_EOF
fi

echo "[7/7] Starting jarvisd v6 + jarvis-voiced@${MY_UID}.service & reloading HUD..."
sudo systemctl daemon-reload
sudo systemctl restart "jarvisd@${MY_UID}.service"
sudo systemctl enable --now "jarvis-voiced@${MY_UID}.service"

if [[ -n "${SWAYSOCK:-}" ]]; then
  pkill -x quickshell 2>/dev/null || true
  sleep 0.25
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v8.1 // MULTIMODAL HYBRID COMPLETE!"
echo "  * Camera Pointer + Gestures KEPT (default) & stabilized!"
echo "    - Higher 640x480 / 448px tracking, looser conf (0.40/0.35),"
echo "      longer grace (16 frames), wider edge zone (0.10-0.90)"
echo "  * New forgiving Air-Commands mode: Super+Shift+J (or Control"
echo "    Center -> Air Commands) — zero cursor fighting!"
echo "  * Offline Voice (Vosk, PrivateNetwork=yes): press Super+A"
echo "    (or click the top-bar mic icon) & say 'open browser',"
echo "    'next workspace', 'volume up', 'air commands', 'go dark'!"
echo "  * Optional 'Hey Jarvis' wake word: run jarvis-install-wakeword"
echo "=============================================================="
