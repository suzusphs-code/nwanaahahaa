#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v5.2 // PHASE 5A: CAMERA & PRIVACY FORTRESS
#
# Hardens JARVIS OS from the webcam up to the network stack:
#   1. Zero-Keylogger Input Isolation: removes $USER from dangerous `input`
#      group and isolates /dev/uinput under a dedicated `jarvis-uinput` group.
#   2. Private IPC ($XDG_RUNTIME_DIR/jarvis, 0700): moves jarvisd.sock,
#      status.json, and all HUD triggers out of world-writable /tmp.
#   3. True Hardware "Go Dark" Kill-Switch (Super+Shift+D or Top-Bar Shield):
#      physically closes the camera handle (LED off) and mutes microphones.
#   4. Kernel-Enforced Air-Gap + Default-Deny Firewall (nftables):
#      blocks all unsolicited incoming traffic AND drops any public-internet
#      packets from jarvisd's `jarvis-uinput` group (allows only localhost/LAN).
#   5. Zero-Wi-Fi USB DroidCam Tunnel (adb forward -> 127.0.0.1:4747).
#   6. Live Camera & Mic "Spy Detector" in Top Bar + Quick Settings Privacy Card
#      with 1-click Process Kill and local Camera/Mic Audit Log.
#   7. Kernel Sysctl Hardening, Core-Dump Block, DNS-over-TLS, Wi-Fi MAC
#      Randomization, and Hardened Firefox Privacy Preferences.
# ==============================================================================
set -euo pipefail

JARVIS_HOME="$HOME/.jarvis-os"
JARVIS_DATA="$HOME/.local/share/jarvis"
JARVIS_CFG="$HOME/.config/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"
BIN_DIR="$HOME/.local/bin"
RT_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/jarvis"

echo ""
echo "=============================================================="
echo "   J.A.R.V.I.S  O S  v5.2  //  PHASE 5A PRIVACY FORTRESS      "
echo "=============================================================="
echo ""

mkdir -p "$JARVIS_HOME" "$JARVIS_DATA" "$JARVIS_CFG" "$QS_DIR" "$BIN_DIR"
mkdir -p -m 700 "$RT_DIR"
chmod 700 "$RT_DIR"

echo "[1/9] Installing security & USB-tunnel packages (nftables, android-tools)..."
sudo pacman -S --noconfirm --needed nftables android-tools jq

echo "[2/9] Isolating /dev/uinput & removing user from keylogger 'input' group..."
sudo groupadd -f -r jarvis-uinput
sudo usermod -aG jarvis-uinput "$USER"
if id -nG "$USER" | grep -qw "input"; then
  sudo gpasswd -d "$USER" input || true
  echo "      Removed $USER from 'input' group (eliminates raw keylogger access after reboot)."
fi

cat <<'EOF' | sudo tee /etc/udev/rules.d/99-jarvis-uinput.rules >/dev/null
KERNEL=="uinput", MODE="0660", GROUP="jarvis-uinput", OPTIONS+="static_node=uinput"
EOF
sudo udevadm control --reload-rules && sudo udevadm trigger || true
if [[ -e /dev/uinput ]]; then
  sudo chgrp jarvis-uinput /dev/uinput 2>/dev/null || true
  sudo chmod 0660 /dev/uinput 2>/dev/null || true
fi

echo "[3/9] Deploying hardened jarvisd v4 (Private IPC + Hardware Go Dark) & jarvisctl v4..."
cat <<'JARVISD_V4_EOF' > "$JARVIS_HOME/jarvisd_linux.py"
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
PROC_WIDTH = 640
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
EXT_ANGLE = 140.0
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
DEFAULT_ZONE_X = (0.20, 0.80)
DEFAULT_ZONE_Y = (0.15, 0.70)
CURSOR_POINTS = (0, 5, 9, 17)
DRAG_THRESHOLD = 35.0
LOST_GRACE = 6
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
SLEEP_IDLE = 15.0
SLEEP_FIST_HOLD = 2.5
ASLEEP_FPS_IDLE = 6
ASLEEP_FPS_ACTIVE = 15

# Command gestures
COMMAND_GESTURES = True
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
class LinuxSystem:
    """Native Linux OS control: Sway IPC (with KDE/uinput fallbacks), PipeWire audio,
    playerctl media, brightnessctl, grim screenshots, wofi launcher, and HUD notifications."""

    def __init__(self, vinput, dry_run=False):
        self.vinput = vinput
        self.dry_run = dry_run
        self.has_sway = bool(os.environ.get("SWAYSOCK") and shutil.which("swaymsg"))
        self.log = []

    def _run(self, cmd, check_out=False):
        if self.dry_run:
            self.log.append(tuple(cmd))
            return True, ""
        try:
            if check_out:
                out = subprocess.check_output(cmd, stderr=subprocess.DEVNULL, timeout=1.5)
                return True, out.decode("utf-8", "ignore").strip()
            subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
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
                min_hand_detection_confidence=0.65,
                min_hand_presence_confidence=0.65,
                min_tracking_confidence=0.70,
            )
            self.detector = mp.tasks.vision.HandLandmarker.create_from_options(opts)
            self.backend = "tasks"
        elif hasattr(mp, "solutions") and hasattr(mp.solutions, "hands"):
            self.detector = mp.solutions.hands.Hands(
                max_num_hands=MAX_HANDS_DETECTED, model_complexity=1,
                min_detection_confidence=0.65, min_tracking_confidence=0.70,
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
def write_hud_status(state, mode, profile, fps, cam_ok, msg="", pinch_prog=0.0, sens=1.0, camera="0", cmd_gestures=True, owner_palm=None, privacy=False):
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
                         0.0, S.sens, S.camera, S.cmd_gestures, S.owner_palm, True)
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
        status_msg[0] = "Awake"
        osys.notify("JARVIS OS", "Gesture engine active")
        osys._run([os.path.expanduser("~/.local/bin/jarvis-sound"), "wake"])

    actions.on_estop = sleep_now

    def handle_ipc(req):
        op = req.get("op", "status")
        if op == "status":
            return {"ok": True, "awake": power.awake, "privacy": privacy_dark[0], "estopped": actions.estopped,
                    "profile": actions.profile, "sens": S.sens, "camera": S.camera, "mode": D.mode}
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
    prev_t = time.time()
    fps = 0.0
    osys.notify("JARVIS OS", "Gesture daemon online — hold open palm to wake")

    try:
        while running[0]:
            now = time.time()
            if privacy_dark[0]:
                if now - last_hud_t[0] > 0.4:
                    write_hud_status("DARK", "OFF", actions.profile, 0.0, False, "Go Dark — Camera Released",
                                     0.0, S.sens, S.camera, S.cmd_gestures, S.owner_palm, True)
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
                                     0.0, S.sens, S.camera, S.cmd_gestures, S.owner_palm)
                    last_hud_t[0] = now
                time.sleep(0.05)
                continue

            frame, last_n = cam.read(last_n)
            if frame is None:
                time.sleep(0.004)
                continue

            frame = cv2.flip(frame, 1)
            h, w = frame.shape[:2]
            detect = power.awake or now >= next_detect
            if not detect:
                time.sleep(0.01)
                continue

            small = frame if w <= PROC_WIDTH else cv2.resize(frame, (PROC_WIDTH, int(PROC_WIDTH * h / w)))
            rgb = cv2.cvtColor(small, cv2.COLOR_BGR2RGB)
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

                D.leave_extra = PINCH_DRAG_RELEASE_EXTRA if (mouse_down[0] and not locked[0]) else 0
                d_old = D.update(dom["pts"], S) if dom else None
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
                write_hud_status(st, D.mode, actions.profile, fps, True, status_msg[0], p_prog, S.sens, S.camera, S.cmd_gestures, S.owner_palm)
                last_hud_t[0] = now

            if show_preview[0]:
                for f in chosen:
                    P = [(int(p[0]), int(p[1])) for p in f["pts"]]
                    for a_, b_ in HAND_CONNECTIONS:
                        cv2.line(frame, P[a_], P[b_], (140, 120, 0), 2, cv2.LINE_AA)
                    for p_ in P:
                        cv2.circle(frame, p_, 3, (255, 220, 0), -1)
                cv2.putText(frame, f"JARVIS OS // {D.mode} | {fps:4.1f} FPS | {actions.profile}",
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
JARVISD_V4_EOF

cat <<'JARVISCTL_V4_EOF' > "$JARVIS_HOME/jarvisctl.py"
#!/usr/bin/env python3
"""JARVIS OS CLI Controller (jarvisctl v4) - talks to jarvisd over private $XDG_RUNTIME_DIR/jarvis/jarvisd.sock."""
import json
import os
import socket
import sys

RUNTIME_DIR = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}", "jarvis")
SOCK_PATH = os.path.join(RUNTIME_DIR, "jarvisd.sock")


def send(req):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(2.0)
    s.connect(SOCK_PATH)
    s.sendall((json.dumps(req) + "\n").encode("utf-8"))
    data = s.recv(4096).decode("utf-8", "ignore").strip()
    s.close()
    return json.loads(data) if data else {}


def main():
    args = sys.argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print("Usage: jarvisctl [status|wake|sleep|toggle|privacy [on|off|toggle]|stop|faster|slower|sens <val>|calibrate|gestures [on|off|toggle]|preview|profile [name]|camera <idx|ip|url>|exec <action>]")
        return
    cmd = args[0]
    req = {"op": cmd}
    if cmd == "profile" and len(args) > 1:
        req["name"] = args[1]
    elif cmd == "camera" and len(args) > 1:
        req["source"] = args[1]
    elif cmd == "sens" and len(args) > 1:
        req["value"] = float(args[1])
    elif cmd in ("gestures", "privacy") and len(args) > 1:
        req["mode"] = args[1]
    elif cmd == "exec" and len(args) > 1:
        req["action"] = args[1]
    try:
        resp = send(req)
        print(json.dumps(resp, indent=2))
    except Exception as err:
        print(f"jarvisctl error (is jarvisd running?): {err}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
JARVISCTL_V4_EOF
chmod +x "$JARVIS_HOME/jarvisd_linux.py" "$JARVIS_HOME/jarvisctl.py"

# Sandbox launcher: runs jarvisd under the kernel-air-gapped `jarvis-uinput` GID
cat <<EOF > "$BIN_DIR/jarvisd-sandbox"
#!/usr/bin/env bash
set -euo pipefail
RT="\${XDG_RUNTIME_DIR:-/run/user/\$(id -u)}/jarvis"
mkdir -p -m 700 "\$RT"
if id -nG | grep -qw "jarvis-uinput"; then
  exec sg jarvis-uinput -c "exec '$JARVIS_HOME/venv/bin/python' '$JARVIS_HOME/jarvisd_linux.py'"
else
  exec "$JARVIS_HOME/venv/bin/python" "$JARVIS_HOME/jarvisd_linux.py"
fi
EOF
chmod +x "$BIN_DIR/jarvisd-sandbox"

if [[ -x "$JARVIS_HOME/venv/bin/python" ]]; then
  echo "      Running jarvisd v4 offline self-test..."
  "$JARVIS_HOME/venv/bin/python" "$JARVIS_HOME/jarvisd_linux.py" --selftest
fi

# Hardened systemd user service
mkdir -p "$HOME/.config/systemd/user"
cat <<EOF > "$HOME/.config/systemd/user/jarvisd.service"
[Unit]
Description=JARVIS OS Hardened Spatial Gesture Daemon
After=graphical-session.target

[Service]
Type=simple
ExecStart=$BIN_DIR/jarvisd-sandbox
Restart=on-failure
RestartSec=2
NoNewPrivileges=yes
LockPersonality=yes
RestrictSUIDSGID=yes
RestrictRealtime=yes
UMask=0077

[Install]
WantedBy=default.target
EOF
systemctl --user daemon-reload || true

echo "[4/9] Installing Live Spy Detector, USB DroidCam Tunnel & Private Runtime Triggers..."
cat <<'SPY_EOF' > "$BIN_DIR/jarvis-spy-watchdog"
#!/usr/bin/env python3
"""
JARVIS OS Privacy Fortress - Live Camera & Microphone Spy Watchdog
Inspects /proc/<pid>/fd for /dev/video* handles and PipeWire (pw-dump) for
active microphone recording streams, maintains a session audit log, and lets
the HUD 1-click terminate unauthorized camera/mic accessors.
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


def proc_info(pid):
    name = ""
    cmdline = ""
    try:
        name = open(f"/proc/{pid}/comm", "r", encoding="utf-8", errors="ignore").read().strip()
    except Exception:
        pass
    try:
        raw = open(f"/proc/{pid}/cmdline", "rb").read()
        cmdline = raw.replace(b"\x00", b" ").decode("utf-8", "ignore").strip()
    except Exception:
        pass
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
        mclass = str(props.get("media.class", ""))
        if mclass != "Stream/Input/Audio":
            continue
        app = str(props.get("application.name") or props.get("node.name") or "Audio App").strip()
        pid = int(props.get("application.process.id") or 0)
        key = (pid, app)
        if key not in found:
            found[key] = {"pid": pid, "name": app[:22]}
    return list(found.values())


def check_security_posture():
    fw_on = False
    try:
        r = subprocess.run(["systemctl", "is-active", "nftables.service"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        fw_on = (r.returncode == 0)
    except Exception:
        pass
    if not fw_on:
        try:
            r = subprocess.run(["systemctl", "is-active", "ufw.service"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            fw_on = (r.returncode == 0)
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

    return {
        "firewall": fw_on,
        "dot_dns": dot_on,
        "mac_rand": mac_on,
        "zero_keylog": (not in_input_grp),
        "mic_muted": mic_muted,
    }


def update_audit_log(cam_apps, mic_apps):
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
    for m in mic_apps:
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
        if is_j:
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
    posture = check_security_posture()
    recent_log = update_audit_log(cam_apps, mic_apps)

    foreign_cams = [c for c in cam_apps if not c["is_jarvis"]]
    alert = bool(foreign_cams or mic_apps)
    alert_text = ""
    kill_target_pid = 0
    kill_target_name = ""
    if foreign_cams:
        alert_text = f"CAM: {foreign_cams[0]['name']}"
        kill_target_pid = foreign_cams[0]["pid"]
        kill_target_name = foreign_cams[0]["name"]
    elif mic_apps:
        alert_text = f"MIC: {mic_apps[0]['name']}"
        kill_target_pid = mic_apps[0]["pid"]
        kill_target_name = mic_apps[0]["name"]

    print(json.dumps({
        "cam_apps": cam_apps,
        "foreign_cams": foreign_cams,
        "mic_apps": mic_apps,
        "alert": alert,
        "alert_text": alert_text,
        "kill_pid": kill_target_pid,
        "kill_name": kill_target_name,
        "posture": posture,
        "recent_log": recent_log,
    }))


if __name__ == "__main__":
    main()
SPY_EOF
chmod +x "$BIN_DIR/jarvis-spy-watchdog"

cat <<'USB_EOF' > "$BIN_DIR/jarvis-droidcam-usb"
#!/usr/bin/env bash
# Zero-Wi-Fi Encrypted USB ADB Tunnel for DroidCam (routes phone stream over localhost 127.0.0.1:4747)
set -euo pipefail

if ! command -v adb >/dev/null 2>&1; then
  notify-send -u critical -t 3000 -a "JARVIS Shield" "ADB Missing" "Install android-tools first" 2>/dev/null || true
  exit 1
fi

adb start-server >/dev/null 2>&1 || true
DEV="$(adb devices | awk 'NR>1 && $2=="device" {print $1; exit}')"
if [[ -z "$DEV" ]]; then
  notify-send -u normal -t 4000 -a "JARVIS Shield" "No USB Phone Detected" \
    "Plug in your phone via USB (pass USB device in VirtualBox) & enable USB Debugging." 2>/dev/null || true
  exit 1
fi

adb -s "$DEV" forward tcp:4747 tcp:4747
"$HOME/.local/bin/jarvisctl" camera "http://127.0.0.1:4747/mjpegfeed?640x480" >/dev/null 2>&1 || true
"$HOME/.local/bin/jarvisctl" wake >/dev/null 2>&1 || true
notify-send -t 2800 -a "JARVIS Shield" "USB Camera Tunnel Active" "Zero Wi-Fi exposure (127.0.0.1:4747)" 2>/dev/null || true
USB_EOF
chmod +x "$BIN_DIR/jarvis-droidcam-usb"

# Migrate toggle trigger scripts from /tmp to private $XDG_RUNTIME_DIR/jarvis (0700)
for trig in apps settings clip guide; do
  cat <<EOF > "$BIN_DIR/jarvis-${trig}"
#!/usr/bin/env bash
RT="\${XDG_RUNTIME_DIR:-/run/user/\$(id -u)}/jarvis"
mkdir -p -m 700 "\$RT"
date +%s%N > "\$RT/${trig}_toggle"
EOF
  chmod +x "$BIN_DIR/jarvis-${trig}"
  date +%s%N > "$RT_DIR/${trig}_toggle"
done

# Clean up any legacy /tmp JARVIS IPC files
rm -f /tmp/jarvisd.sock /tmp/jarvis_status.json /tmp/jarvis_*_toggle 2>/dev/null || true

echo "[5/9] Configuring Default-Deny Firewall + Kernel Air-Gap for jarvisd (nftables)..."
VIRT_TYPE="$(systemd-detect-virt 2>/dev/null || echo none)"
SSH_RULE=""
if [[ "$VIRT_TYPE" != "none" ]] && systemctl is-active sshd.service >/dev/null 2>&1; then
  SSH_RULE="    # Preserve VirtualBox NAT host-only SSH port-forwarding (10.0.2.2 -> 22)
    ip saddr 10.0.2.2 tcp dport 22 accept"
  echo "      Detected active SSH inside VM: allowing host-only NAT (10.0.2.2:22) while dropping all other inbound traffic."
fi

cat <<EOF | sudo tee /etc/nftables.conf >/dev/null
#!/usr/sbin/nft -f
# JARVIS OS Privacy Fortress Firewall (Default-Deny Inbound + Air-Gapped Vision Engine)

flush ruleset

table inet jarvis_fortress {
  chain input {
    type filter hook input priority 0; policy drop;

    # Allow local loopback
    iif "lo" accept

    # Drop invalid packets immediately
    ct state invalid drop

    # Allow replies to our own outgoing connections
    ct state established,related accept

    # Essential ICMPv6 for IPv6 networking & basic ping replies
    ip6 nexthdr icmpv6 icmpv6 type { destination-unreachable, packet-too-big, time-exceeded, parameter-problem, nd-router-advert, nd-neighbor-solicit, nd-neighbor-advert } accept
    ip protocol icmp icmp type { destination-unreachable, time-exceeded, parameter-problem } accept

${SSH_RULE}
  }

  chain forward {
    type filter hook forward priority 0; policy drop;
  }

  chain output {
    type filter hook output priority 0; policy accept;

    # KERNEL AIR-GAP: jarvisd (group jarvis-uinput) can ONLY talk to loopback (USB ADB)
    # or private LAN (local DroidCam). It CANNOT reach the public internet!
    meta skgid "jarvis-uinput" ip daddr != { 127.0.0.0/8, 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16 } counter drop
    meta skgid "jarvis-uinput" ip6 daddr != ::1 counter drop
  }
}
EOF

sudo nft -c -f /etc/nftables.conf
sudo systemctl enable --now nftables.service
sudo nft -f /etc/nftables.conf

echo "[6/9] Applying Kernel Sysctl Hardening & Disabling Core Dumps..."
cat <<'EOF' | sudo tee /etc/sysctl.d/99-jarvis-hardening.conf >/dev/null
# JARVIS OS Kernel & Network Stack Hardening
kernel.kptr_restrict = 2
kernel.dmesg_restrict = 1
kernel.yama.ptrace_scope = 2
kernel.unprivileged_bpf_disabled = 1
fs.suid_dumpable = 0
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
fs.protected_fifos = 2
fs.protected_regular = 2

# TCP/IP anti-spoofing, SYN flood & redirect defenses
net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv4.conf.all.secure_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_source_route = 0
EOF
sudo sysctl --system >/dev/null 2>&1 || true

cat <<'EOF' | sudo tee /etc/security/limits.d/99-jarvis-nocore.conf >/dev/null
* hard core 0
* soft core 0
EOF

echo "[7/9] Enabling Encrypted DNS-over-TLS & Wi-Fi MAC Address Randomization..."
sudo mkdir -p /etc/systemd/resolved.conf.d /etc/NetworkManager/conf.d

cat <<'EOF' | sudo tee /etc/systemd/resolved.conf.d/99-jarvis-dot.conf >/dev/null
[Resolve]
DNS=1.1.1.1#cloudflare-dns.com 9.9.9.9#dns.quad9.net
FallbackDNS=1.0.0.1#cloudflare-dns.com 149.112.112.112#dns.quad9.net
DNSOverTLS=opportunistic
EOF
if systemctl is-active systemd-resolved.service >/dev/null 2>&1; then
  sudo systemctl reload-or-restart systemd-resolved.service || true
fi

cat <<'EOF' | sudo tee /etc/NetworkManager/conf.d/99-jarvis-mac-privacy.conf >/dev/null
[device]
wifi.scan-rand-mac-address=yes

[connection]
wifi.cloned-mac-address=random
ethernet.cloned-mac-address=preserve
EOF
sudo systemctl reload NetworkManager.service 2>/dev/null || true

echo "[8/9] Hardening Firefox Privacy Defaults (HTTPS-Only, Anti-Tracking, WebRTC IP Shield)..."
python3 - <<'FF_PRIV_EOF'
import configparser
import glob
import os

ff_dir = os.path.expanduser("~/.mozilla/firefox")
profiles = set()
ini_path = os.path.join(ff_dir, "profiles.ini")
if os.path.isfile(ini_path):
    cp = configparser.ConfigParser(interpolation=None)
    cp.read(ini_path, encoding="utf-8")
    for sec in cp.sections():
        if sec.startswith("Profile") and cp.has_option(sec, "Path"):
            p = cp.get(sec, "Path")
            full = os.path.join(ff_dir, p) if cp.get(sec, "IsRelative", fallback="1") == "1" else p
            if os.path.isdir(full):
                profiles.add(full)
for cand in glob.glob(os.path.join(ff_dir, "*.default*")):
    if os.path.isdir(cand):
        profiles.add(cand)

PRIV_JS = """
// JARVIS OS Phase 5A Hardened Privacy Defaults
user_pref("dom.security.https_only_mode", true);
user_pref("browser.contentblocking.category", "strict");
user_pref("privacy.trackingprotection.enabled", true);
user_pref("privacy.trackingprotection.socialtracking.enabled", true);
user_pref("privacy.globalprivacycontrol.enabled", true);
user_pref("media.peerconnection.ice.default_address_only", true);
user_pref("media.peerconnection.ice.no_host", true);
user_pref("toolkit.telemetry.enabled", false);
user_pref("toolkit.telemetry.unified", false);
user_pref("datareporting.healthreport.uploadEnabled", false);
user_pref("app.shield.optoutstudies.enabled", false);
user_pref("extensions.pocket.enabled", false);
user_pref("beacon.enabled", false);
user_pref("geo.enabled", false);
"""

for prof in sorted(profiles):
    ujs = os.path.join(prof, "user.js")
    existing = open(ujs, "r", encoding="utf-8", errors="ignore").read() if os.path.isfile(ujs) else ""
    if "JARVIS OS Phase 5A Hardened Privacy Defaults" not in existing:
        with open(ujs, "a", encoding="utf-8") as f:
            f.write(PRIV_JS)
        print("      Applied hardened privacy prefs to Firefox profile:", os.path.basename(prof))
FF_PRIV_EOF

echo "[9/9] Deploying Quickshell HUD v5.2 (Live Spy Detector + Go Dark Shield) & Sway Hotkey..."
cat <<'JARVIS_QML_EOF' > "$QS_DIR/shell.qml"
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// ============================================================================
//  J.A.R.V.I.S  O S  v5.0  //  PHASE 3: DESKTOP SMARTWATCH HONEYCOMB + GESTURE UX
//  - Interactive Smartwatch-Style Circular App Bubbles RIGHT ON THE DESKTOP
//    (staggered watchOS honeycomb wings flanking the Arc Reactor — right-click
//    any app in APPS Hub to pin/unpin it to the desktop, or drop .desktop files
//    in ~/Desktop!)
//  - Full Smartwatch Radial APPS Hub intact (Super+Space / ◉ APPS)
//  - Visual Running-Apps Dock with Minimize/Restore + Clipboard + Crop Shot
//  - Complete Quick Settings (Friendly Camera Names, Smart DroidCam IP,
//    Desktop Bubbles toggle, Audio Output, Brightness, Night Light, Wi-Fi, BT)
//  - Visual [?] Gesture Cheat-Sheet + 30-Second Calibration & Practice Arena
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

    // ---- Desktop Smartwatch Honeycomb State ----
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
    property bool secMicMuted: false
    readonly property string runtimeDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/jarvis"
    property var desktopApps: []
    property string desktopHoverTitle: ""
    property string desktopHoverDesc: ""
    property color desktopHoverCol: colCyan

    // ---- Overlays & Modal State ----
    property bool launcherOpen: false
    property bool settingsOpen: false
    property bool clipOpen: false
    property bool guideOpen: false
    property string lastAppsToken: ""
    property string lastSettingsToken: ""
    property string lastClipToken: ""
    property string lastGuideToken: ""
    property string hoveredTitle: "APPS"
    property string hoveredDesc: "Click to launch  ·  Right-click to pin/unpin on Desktop"
    property color hoveredColor: colCyan

    // ---- Calibration & Practice Target State ----
    property string calibMsg: "Hold your open hand comfortably in front of the camera, then click Calibrate."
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

    // ---- Pinned Inner Ring for Radial Hub ----
    readonly property var pinnedInnerApps: [
        { id: "firefox",         name: "Browser", icon: "󰈹", iconName: "firefox",                   desc: "Surf the web with Firefox",       col: "#FF8A3D", cmd: ["firefox"] },
        { id: "dolphin",         name: "Files",   icon: "󰉋", iconName: "system-file-manager",       desc: "Browse folders & downloads",      col: "#00DCFF", cmd: ["dolphin"] },
        { id: "plasma-discover", name: "Store",   icon: "󰏖", iconName: "plasmadiscover",            desc: "Install apps easily (App Store)", col: "#78FF78", cmd: ["plasma-discover"] },
        { id: "kate",            name: "Notes",   icon: "󰎚", iconName: "kate",                      desc: "Write & edit text files",         col: "#5CE1FF", cmd: ["kate"] },
        { id: "gwenview",        name: "Photos",  icon: "󰋩", iconName: "gwenview",                  desc: "View pictures & screenshots",     col: "#C084FC", cmd: ["gwenview"] },
        { id: "pavucontrol",     name: "Sound",   icon: "󰕾", iconName: "multimedia-volume-control", desc: "Audio & microphone mixer",        col: "#FFBE00", cmd: ["pavucontrol"] }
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
            { id: "crop",     name: "Crop Shot", fullName: "Crop Screenshot", icon: "󰩭", iconName: "", desc: "Select screen region & annotate", col: "#78FF78", entry: null, cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-screenshot", "region"] },
            { id: "clip",     name: "Clipboard", fullName: "Clipboard",       icon: "󰅌", iconName: "", desc: "Open recent copied items",       col: "#5CE1FF", entry: null, cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-clip"] },
            { id: "guide",    name: "Gestures",  fullName: "Gesture Guide",   icon: "󰋖", iconName: "", desc: "Visual hand guide & calibration", col: "#FFBE00", entry: null, cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-guide"] },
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
        if (privacyDark || jarvisState === "DARK") return colRed;
        if (!jarvisCamOk || jarvisState === "STOPPED") return colRed;
        if (jarvisState !== "AWAKE") return "#527585";
        if (jarvisMode === "PINCH") return colGreen;
        if (jarvisMode === "RPINCH") return "#C084FC";
        if (jarvisMode === "SCROLL") return colAmber;
        if (jarvisMode === "PAUSED") return colRed;
        return colCyan;
    }

    readonly property string friendlyHandLabel: {
        if (privacyDark || jarvisState === "DARK") return "GO DARK (OFF)";
        if (!jarvisCamOk) return "Camera Offline";
        if (jarvisState === "STOPPED") return "Emergency Stop";
        if (jarvisState !== "AWAKE") return "Hands: Sleeping";
        if (jarvisMode === "PINCH") return "Hands: Clicking";
        if (jarvisMode === "RPINCH") return "Hands: Right-Click";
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

    function closeAllOverlays() {
        root.launcherOpen = false;
        root.settingsOpen = false;
        root.clipOpen = false;
        root.guideOpen = false;
        root.confirmTitle = "";
    }

    function openAppsHub() {
        const was = root.launcherOpen;
        closeAllOverlays();
        root.launcherOpen = !was;
        if (root.launcherOpen) {
            root.appSearch = "";
            root.outerPage = 0;
            root.hoveredTitle = "APPS";
            root.hoveredDesc = "Click to launch  ·  Right-click to pin/unpin on Desktop";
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
                ? "Distance calibrated! Hold hand naturally and click Calibrate anytime to re-tune."
                : "Hold your open hand comfortably in front of the camera, then click Calibrate.";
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
        root.hoveredTitle = "APPS";
        root.hoveredDesc = "Click to launch  ·  Right-click to pin/unpin on Desktop";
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
            col: String(app.col || "#00DCFF"),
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
                    root.calibMsg = d.ok ? ("Calibrated! Optimal palm scale saved (" + Number(d.owner_palm).toFixed(3) + "). Try popping the 3 bubbles below!") : (d.message || "Hold hand in view first");
                    if (d.ok) root.isCalibrated = true;
                } catch (err) {
                    root.calibMsg = "Hold your hand in camera view (Hands: Active) and try again.";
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

    Timer {
        interval: 150; running: true; repeat: true
        onTriggered: {
            jarvisStatusFile.reload();
            appsToggleFile.reload();
            settingsToggleFile.reload();
            clipToggleFile.reload();
            guideToggleFile.reload();
        }
    }

    // ---- Desktop Smartwatch Apps Loader ----
    Process {
        id: deskAppsProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-desktop-apps", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    if (Array.isArray(d.apps)) root.desktopApps = d.apps;
                } catch (err) {}
            }
        }
    }
    function refreshDesktopApps() { if (!deskAppsProc.running) deskAppsProc.running = true; }
    Timer { id: deskRefreshDelay; interval: 220; repeat: false; onTriggered: root.refreshDesktopApps() }

    // ---- Friendly V4L2 Cameras Loader ----
    Process {
        id: camListProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-cameras-helper"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(this.text.trim());
                    if (Array.isArray(d.cameras) && d.cameras.length > 0) root.detectedCameras = d.cameras;
                } catch (err) {}
            }
        }
    }
    function refreshCameras() { if (!camListProc.running) camListProc.running = true; }

    Process {
        id: soundStateProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { const d = JSON.parse(this.text.trim()); if (d.enabled !== undefined) root.chimesEnabled = Boolean(d.enabled); } catch (err) {}
            }
        }
    }
    function refreshSoundState() { if (!soundStateProc.running) soundStateProc.running = true; }

    // ---- Live Camera & Microphone Spy Detector Watchdog ----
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
                        root.secMicMuted = Boolean(d.posture.mic_muted);
                    }
                } catch (err) {}
            }
        }
    }
    function refreshSpyWatchdog() { if (!spyProc.running) spyProc.running = true; }

    Timer {
        interval: 2000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: root.refreshSpyWatchdog()
    }

    // ---- Live Clock ----
    Timer {
        interval: 1000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: {
            const now = new Date();
            const pad = (n) => (n < 10 ? "0" + n : "" + n);
            const days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
            const mons = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
            root.clockTime = pad(now.getHours()) + ":" + pad(now.getMinutes());
            root.clockDate = days[now.getDay()] + " " + pad(now.getDate()) + " " + mons[now.getMonth()];
        }
    }

    // ---- System, Battery, Workspaces & Running Windows Poller ----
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

    Timer {
        interval: 600; running: true; repeat: true; triggeredOnStart: true
        onTriggered: { if (!sysProc.running) sysProc.running = true; }
    }

    // ---- Audio, Display, Clipboard, Wi-Fi & Bluetooth Pollers ----
    Process {
        id: audioProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-audio-helper", "list"]
        stdout: StdioCollector { onStreamFinished: { try { const d = JSON.parse(this.text.trim()); if (Array.isArray(d.sinks)) root.audioSinks = d.sinks; } catch (err) {} } }
    }
    function refreshAudioSinks() { if (!audioProc.running) audioProc.running = true; }

    Process {
        id: dispProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-display-helper", "status"]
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

    Process {
        id: clipProc
        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-clip-helper", "list"]
        stdout: StdioCollector { onStreamFinished: { try { const d = JSON.parse(this.text.trim()); if (Array.isArray(d.items)) root.clipItems = d.items; } catch (err) {} } }
    }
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

    // Initial & periodic background refresh
    Timer {
        interval: 5000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: {
            if (!netProc.running) netProc.running = true;
            if (root.desktopApps.length === 0) root.refreshDesktopApps();
            if (root.settingsOpen) { refreshBluetooth(); refreshAudioSinks(); refreshDisplay(); }
        }
    }

    // ========================================================================
    // 1) DESKTOP LAYER: ANIMATED ARC REACTOR + SMARTWATCH HONEYCOMB APP BUBBLES
    //    (WlrLayer.Bottom: sits behind app windows, 100% clickable on desktop!)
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
            color: root.colBgSolid

            Canvas {
                id: hudCanvas
                anchors.fill: parent
                property real phase: 0.0

                Timer {
                    interval: 55
                    running: !root.hasVisibleWindows && !root.launcherOpen && !root.settingsOpen && !root.clipOpen && !root.guideOpen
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

                    const R = Math.min(w, h) * (root.showDesktopApps ? 0.21 : 0.25);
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

                    // Subtle orbital connector arcs behind left & right smartwatch desktop wings
                    if (root.showDesktopApps) {
                        ctx.strokeStyle = "rgba(0, 220, 255, 0.13)";
                        ctx.lineWidth = 1.5;
                        ctx.beginPath(); ctx.arc(cx, cy, R * 1.62, Math.PI * 0.68, Math.PI * 1.32); ctx.stroke();
                        ctx.beginPath(); ctx.arc(cx, cy, R * 1.62, -Math.PI * 0.32, Math.PI * 0.32); ctx.stroke();
                    }

                    if (root.jarvisPinch > 0.05) {
                        ctx.strokeStyle = "rgba(120, 255, 120, 0.90)";
                        ctx.lineWidth = 4;
                        ctx.beginPath();
                        ctx.arc(cx, cy, R * 0.84, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * root.jarvisPinch);
                        ctx.stroke();
                    }
                }
            }

            // Center Arc Reactor Label + Live Desktop Hover Readout
            Column {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: -4
                spacing: 5
                z: 5

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.desktopHoverTitle.length > 0 ? root.desktopHoverTitle : "J.A.R.V.I.S  OS"
                    color: root.desktopHoverTitle.length > 0 ? root.desktopHoverCol : root.colCyan
                    font.family: root.monoFont; font.pixelSize: 20; font.bold: true; font.letterSpacing: 2.5
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.desktopHoverDesc.length > 0
                        ? root.desktopHoverDesc
                        : (root.friendlyHandLabel + (root.jarvisCamOk && root.jarvisState === "AWAKE" ? ("  ·  " + root.jarvisFps.toFixed(0) + " FPS") : ""))
                    color: root.desktopHoverDesc.length > 0 ? root.colText : (root.jarvisCamOk ? root.colAmber : root.colRed)
                    font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                }
                Text {
                    visible: root.desktopHoverTitle.length === 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Click any circle to launch  ·  [?] Gesture Guide"
                    color: root.colSub; font.family: root.monoFont; font.pixelSize: 9
                }
            }

            // ---- DESKTOP SMARTWATCH HONEYCOMB WINGS (Left 6 + Right 6 Circular Bubbles) ----
            // Uses staggered hexagonal smartwatch geometry sized safely for 1280x800 through 4K!
            Item {
                anchors.fill: parent
                visible: root.showDesktopApps
                z: 10

                readonly property real cx: width * 0.5
                readonly property real cy: height * 0.49
                readonly property real bSize: Math.max(70, Math.min(86, Math.min(width, height) * 0.10))
                readonly property real wingOffX: Math.min(width * 0.34, Math.max(bSize * 3.1, width * 0.29))
                readonly property real hexDx: bSize * 1.12
                readonly property real hexDy: bSize * 1.16

                // 12 staggered watchOS honeycomb slots: 6 on left wing (2 cols x 3 staggered rows), 6 on right wing
                readonly property var honeycombSlots: [
                    // Left Wing (closer column + outer staggered column)
                    { side: -1, col: 0, row: -1.0, stagger:  0.0 },
                    { side: -1, col: 0, row:  0.0, stagger:  0.0 },
                    { side: -1, col: 0, row:  1.0, stagger:  0.0 },
                    { side: -1, col: 1, row: -0.9, stagger: -0.35 },
                    { side: -1, col: 1, row:  0.1, stagger: -0.35 },
                    { side: -1, col: 1, row:  1.1, stagger: -0.35 },
                    // Right Wing (mirrored honeycomb symmetry)
                    { side:  1, col: 0, row: -1.0, stagger:  0.0 },
                    { side:  1, col: 0, row:  0.0, stagger:  0.0 },
                    { side:  1, col: 0, row:  1.0, stagger:  0.0 },
                    { side:  1, col: 1, row: -0.9, stagger: -0.35 },
                    { side:  1, col: 1, row:  0.1, stagger: -0.35 },
                    { side:  1, col: 1, row:  1.1, stagger: -0.35 }
                ]

                Repeater {
                    model: root.desktopApps

                    Rectangle {
                        required property var modelData
                        required property int index
                        visible: index < parent.honeycombSlots.length
                        readonly property var slot: index < parent.honeycombSlots.length ? parent.honeycombSlots[index] : parent.honeycombSlots[0]
                        readonly property string resolvedIcon: root.safeIconPath(modelData.iconName)
                        readonly property real sz: parent.bSize

                        width: sz; height: sz; radius: sz / 2
                        x: parent.cx + slot.side * (parent.wingOffX + slot.col * parent.hexDx) - width / 2
                        y: parent.cy + (slot.row + slot.stagger) * parent.hexDy - height / 2
                        z: dMa.containsMouse ? 25 : 10
                        scale: dMa.containsMouse ? 1.20 : 1.0
                        Behavior on scale { NumberAnimation { duration: 135; easing.type: Easing.OutBack } }

                        color: dMa.containsMouse ? "#F0102D46" : "#CC071626"
                        border.color: dMa.containsMouse ? modelData.col : "#5500DCFF"
                        border.width: dMa.containsMouse ? 2.4 : 1.4

                        // Subtle inner glow ring when hovered
                        Rectangle {
                            anchors.fill: parent; anchors.margins: 3; radius: width / 2
                            color: "transparent"
                            border.color: dMa.containsMouse ? modelData.col : "transparent"
                            border.width: 1; opacity: 0.45
                        }

                        Column {
                            anchors.centerIn: parent
                            spacing: 3
                            Image {
                                visible: resolvedIcon.length > 0
                                source: resolvedIcon
                                width: Math.round(sz * 0.34); height: Math.round(sz * 0.34)
                                sourceSize.width: 32; sourceSize.height: 32
                                fillMode: Image.PreserveAspectFit
                                anchors.horizontalCenter: parent.horizontalCenter
                            }
                            Text {
                                visible: resolvedIcon.length === 0
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: modelData.icon || "◉"
                                color: modelData.col || root.colCyan
                                font.family: root.monoFont; font.pixelSize: Math.round(sz * 0.30); font.bold: true
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: modelData.name || "App"
                                color: "#FFFFFF"
                                font.family: root.monoFont; font.pixelSize: 9; font.bold: true
                            }
                        }

                        // Running-app glowing green dot
                        Rectangle {
                            visible: root.isAppRunning(modelData.id)
                            width: 7; height: 7; radius: 3.5
                            anchors.bottom: parent.bottom; anchors.bottomMargin: 5
                            anchors.horizontalCenter: parent.horizontalCenter
                            color: root.colGreen
                        }

                        MouseArea {
                            id: dMa
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: {
                                root.desktopHoverTitle = String(modelData.name || "").toUpperCase();
                                root.desktopHoverDesc = String(modelData.desc || "");
                                root.desktopHoverCol = modelData.col || root.colCyan;
                            }
                            onExited: {
                                root.desktopHoverTitle = "";
                                root.desktopHoverDesc = "";
                                root.desktopHoverCol = root.colCyan;
                            }
                            onClicked: {
                                if (modelData.cmd) { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "launch"]); root.runCmd(modelData.cmd); }
                            }
                        }
                    }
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
                anchors.fill: parent; radius: 21; color: root.colBg
                border.color: root.accentColor; border.width: 1

                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12; spacing: 7

                    // --- Hand Control Pill ---
                    Rectangle {
                        Layout.preferredHeight: 28; Layout.preferredWidth: coreRow.implicitWidth + 20; radius: 14
                        color: root.jarvisState === "AWAKE" ? "#2600DCFF" : "#181C2836"
                        border.color: root.accentColor; border.width: 1
                        Row {
                            id: coreRow; anchors.centerIn: parent; spacing: 7
                            Rectangle {
                                width: 9; height: 9; radius: 5; anchors.verticalCenter: parent.verticalCenter; color: root.accentColor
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
                                Text { anchors.centerIn: parent; text: String(modelData.num); color: modelData.focused ? "#04101B" : (modelData.exists ? root.colText : "#537C8E"); font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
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

                    // --- LIVE SPY DETECTOR ALERT PILL (appears whenever a non-JARVIS app uses Camera/Mic) ---
                    Rectangle {
                        visible: root.spyAlert
                        Layout.preferredHeight: 28
                        Layout.preferredWidth: spyAlertRow.implicitWidth + 18
                        radius: 14
                        color: "#CCFF2424"
                        border.color: "#FFB4B4"; border.width: 1.4

                        SequentialAnimation on opacity {
                            loops: Animation.Infinite; running: root.spyAlert
                            NumberAnimation { to: 0.72; duration: 550 }
                            NumberAnimation { to: 1.0; duration: 550 }
                        }

                        Row {
                            id: spyAlertRow; anchors.centerIn: parent; spacing: 7
                            Text { text: "󰛐 " + root.spyAlertText; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                            Rectangle {
                                visible: root.spyKillPid > 0
                                width: 46; height: 20; radius: 10
                                color: "#FF000000"; border.color: "#FFFFFF"
                                Text { anchors.centerIn: parent; text: "✕ KILL"; color: "#FF9090"; font.family: root.monoFont; font.pixelSize: 8; font.bold: true }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-spy-watchdog", "kill", String(root.spyKillPid)]);
                                        spyKillRefresh.restart();
                                    }
                                }
                            }
                        }
                    }
                    Timer { id: spyKillRefresh; interval: 450; repeat: false; onTriggered: root.refreshSpyWatchdog() }

                    // --- PRIVACY SHIELD PILL (Left-click: Go Dark kill-switch | Right-click: Privacy Panel) ---
                    Rectangle {
                        Layout.preferredHeight: 28
                        Layout.preferredWidth: root.privacyDark ? 76 : 32
                        radius: 14
                        color: root.privacyDark ? "#CCFF3C3C" : (shMa.containsMouse ? "#3278FF78" : "#1878FF78")
                        border.color: root.privacyDark ? "#FF9A9A" : "#6678FF78"; border.width: 1.2
                        Text {
                            anchors.centerIn: parent
                            text: root.privacyDark ? "󰗹 DARK" : "󰒃"
                            color: root.privacyDark ? "#FFFFFF" : root.colGreen
                            font.family: root.monoFont; font.pixelSize: root.privacyDark ? 10 : 13; font.bold: true
                        }
                        MouseArea {
                            id: shMa; anchors.fill: parent; hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                            onClicked: (mouse) => {
                                if (mouse.button === Qt.RightButton) root.openQuickSettings();
                                else root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "privacy", "toggle"]);
                            }
                        }
                    }

                    // --- [?] Gesture Guide & Calibration Button ---
                    Rectangle {
                        Layout.preferredHeight: 28; Layout.preferredWidth: 30; radius: 14
                        color: root.guideOpen ? root.colAmber : (guideTopMa.containsMouse ? "#35FFBE00" : "#18FFBE00")
                        border.color: root.guideOpen ? root.colAmber : "#66FFBE00"; border.width: 1
                        Text { anchors.centerIn: parent; text: "?"; color: root.guideOpen ? "#04101B" : root.colAmber; font.family: root.monoFont; font.pixelSize: 13; font.bold: true }
                        MouseArea { id: guideTopMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openGestureGuide() }
                    }

                    // --- Region Screenshot Crop ---
                    Rectangle {
                        Layout.preferredHeight: 28; Layout.preferredWidth: 30; radius: 14
                        color: cropTopMa.containsMouse ? "#3578FF78" : "#1678FF78"; border.color: "#5578FF78"; border.width: 1
                        Text { anchors.centerIn: parent; text: "󰩭"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 13 }
                        MouseArea { id: cropTopMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.triggerRegionCrop() }
                    }

                    // --- Clipboard History ---
                    Rectangle {
                        Layout.preferredHeight: 28; Layout.preferredWidth: 30; radius: 14
                        color: root.clipOpen ? root.colCyan : (clipTopMa.containsMouse ? "#3000DCFF" : "#1600DCFF")
                        border.color: root.clipOpen ? root.colCyan : "#5000DCFF"; border.width: 1
                        Text { anchors.centerIn: parent; text: "󰅌"; color: root.clipOpen ? "#04101B" : root.colCyan; font.family: root.monoFont; font.pixelSize: 13 }
                        MouseArea { id: clipTopMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openClipboardDrawer() }
                    }

                    // --- Battery Pill ---
                    Rectangle {
                        visible: root.hasBattery
                        Layout.preferredHeight: 28; Layout.preferredWidth: batRow.implicitWidth + 16; radius: 14
                        color: root.batPct <= 20 && root.batStatus !== "Charging" ? "#35FF3C3C" : "#1600DCFF"
                        border.color: root.batPct <= 20 && root.batStatus !== "Charging" ? root.colRed : (root.batStatus === "Charging" ? root.colGreen : "#4500DCFF")
                        Row {
                            id: batRow; anchors.centerIn: parent; spacing: 4
                            Text { text: root.batStatus === "Charging" ? "󰂄" : (root.batPct <= 20 ? "󰁻" : "󰁹"); color: root.batStatus === "Charging" ? root.colGreen : (root.batPct <= 20 ? root.colRed : root.colCyan); font.family: root.monoFont; font.pixelSize: 12 }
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
                            Text { text: root.netKind === "Offline" ? "󰤭" : (root.netKind === "Wi-Fi" ? "󰖩" : "󰈀"); color: root.settingsOpen ? "#04101B" : (root.netKind === "Offline" ? root.colRed : root.colCyan); font.family: root.monoFont; font.pixelSize: 12 }
                            Text { visible: root.nightLightOn; text: "󰖔"; color: root.settingsOpen ? "#04101B" : root.colAmber; font.family: root.monoFont; font.pixelSize: 12 }
                            Text { text: root.volMuted ? "󰖁" : ("󰕾 " + root.volPct + "%"); color: root.settingsOpen ? "#04101B" : (root.volMuted ? root.colRed : root.colText); font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                            Text { text: "󰒓"; color: root.settingsOpen ? "#04101B" : root.colAmber; font.family: root.monoFont; font.pixelSize: 12 }
                        }
                        MouseArea { id: qsTopMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openQuickSettings() }
                    }

                    // --- Active Window Controls: [─] [⧉] [▢] [✕ Close] ---
                    Row {
                        spacing: 4; visible: root.activeWin.length > 0
                        Rectangle {
                            width: 26; height: 26; radius: 13; color: minMa.containsMouse ? "#38FFBE00" : "#18FFBE00"; border.color: "#66FFBE00"
                            Text { anchors.centerIn: parent; text: "─"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                            MouseArea { id: minMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-windows", "minimize"]) }
                        }
                        Rectangle {
                            width: 26; height: 26; radius: 13; color: floatMa.containsMouse ? "#3500DCFF" : "#1400DCFF"; border.color: "#4500DCFF"
                            Text { anchors.centerIn: parent; text: "⧉"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                            MouseArea { id: floatMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "floating", "toggle"]) }
                        }
                        Rectangle {
                            width: 26; height: 26; radius: 13; color: fullMa.containsMouse ? "#3500DCFF" : "#1400DCFF"; border.color: "#4500DCFF"
                            Text { anchors.centerIn: parent; text: "▢"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                            MouseArea { id: fullMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "fullscreen", "toggle"]) }
                        }
                        Rectangle {
                            width: 64; height: 26; radius: 13; color: closeMa.containsMouse ? "#DDFF3C3C" : "#45FF3C3C"; border.color: root.colRed; border.width: 1.2
                            Text { anchors.centerIn: parent; text: "✕ Close"; color: closeMa.containsMouse ? "#FFFFFF" : "#FFB4B4"; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                            MouseArea { id: closeMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "kill"]) }
                        }
                    }

                    // --- Lock ---
                    Rectangle {
                        Layout.preferredHeight: 26; Layout.preferredWidth: 30; radius: 13; color: "#18FFBE00"; border.color: "#80FFBE00"
                        Text { anchors.centerIn: parent; text: "󰌾"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaylock"]) }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 3) VISUAL RUNNING-APPS DOCK WITH MINIMIZE / RESTORE (WlrLayer.Top)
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
                anchors.fill: parent; radius: 27; color: root.colBg; border.color: "#5500DCFF"; border.width: 1

                Row {
                    id: dockRow; anchors.centerIn: parent; spacing: 8

                    Rectangle {
                        width: 90; height: 38; radius: 19
                        color: root.launcherOpen ? root.colCyan : (appsMa.containsMouse ? "#4500DCFF" : "#2400DCFF")
                        border.color: root.colCyan; border.width: 1.5
                        Text { anchors.centerIn: parent; text: root.launcherOpen ? "✕ CLOSE" : "◉ APPS"; color: root.launcherOpen ? "#04101B" : "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                        MouseArea { id: appsMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openAppsHub() }
                    }

                    Rectangle { width: 1; height: 24; anchors.verticalCenter: parent.verticalCenter; color: "#3500DCFF" }

                    Row {
                        visible: root.openWindows.length === 0; spacing: 8
                        Repeater {
                            model: [
                                { label: "󰈹 Web",   col: "#FF8A3D", cmd: ["firefox"] },
                                { label: "󰉋 Files", col: "#00DCFF", cmd: ["dolphin"] },
                                { label: "󰏖 Store", col: "#78FF78", cmd: ["plasma-discover"] },
                                { label: "󰎚 Notes", col: "#5CE1FF", cmd: ["kate"] },
                                { label: "󰋖 Guide", col: "#FFBE00", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-guide"] }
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

                    Row {
                        visible: root.openWindows.length > 0; spacing: 7
                        Repeater {
                            model: root.openWindows
                            Rectangle {
                                required property var modelData
                                width: Math.min(126, Math.max(82, winLbl.implicitWidth + 24)); height: 36; radius: 18
                                color: modelData.minimized
                                    ? (winMa.containsMouse ? "#38FFBE00" : "#1A221A0A")
                                    : (modelData.focused ? "#3800DCFF" : (winMa.containsMouse ? "#2800DCFF" : "#1200DCFF"))
                                border.color: modelData.minimized ? root.colAmber : (modelData.focused ? root.colCyan : "#3800DCFF")
                                border.width: modelData.focused ? 1.6 : 1

                                Text {
                                    id: winLbl; anchors.centerIn: parent; width: parent.width - 14
                                    horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                                    text: (modelData.minimized ? "↓ " : "") + modelData.label
                                    color: modelData.minimized ? root.colAmber : (modelData.focused ? "#FFFFFF" : root.colText)
                                    font.family: root.monoFont; font.pixelSize: 10; font.bold: modelData.focused || modelData.minimized
                                }
                                Rectangle {
                                    width: modelData.focused ? 16 : 6; height: 3; radius: 1.5
                                    anchors.bottom: parent.bottom; anchors.bottomMargin: 3; anchors.horizontalCenter: parent.horizontalCenter
                                    color: modelData.minimized ? root.colAmber : (modelData.focused ? root.colGreen : root.colCyan)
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
                            width: 36; height: 36; radius: 18
                            color: tabMa.containsMouse ? "#32FFBE00" : "#14FFBE00"; border.color: "#50FFBE00"
                            Text { anchors.centerIn: parent; text: "󰕰"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 14 }
                            MouseArea { id: tabMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["swaymsg", "layout", "toggle", "tabbed", "split"]) }
                        }
                    }

                    Rectangle { width: 1; height: 24; anchors.verticalCenter: parent.verticalCenter; color: "#3500DCFF" }

                    Rectangle {
                        width: 90; height: 38; radius: 19
                        color: root.settingsOpen ? root.colAmber : (qsDockMa.containsMouse ? "#40FFBE00" : "#1EFFBE00")
                        border.color: root.colAmber; border.width: 1.4
                        Text { anchors.centerIn: parent; text: root.settingsOpen ? "✕ DONE" : "󰒓 QUICK"; color: root.settingsOpen ? "#04101B" : root.colAmber; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                        MouseArea { id: qsDockMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.openQuickSettings() }
                    }
                }
            }
        }
    }

    // ========================================================================
    // 4) DYNAMIC SMARTWATCH RADIAL APP HUB (INTACT + RIGHT-CLICK PIN TO DESKTOP)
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
                    anchors.fill: parent; color: "#CF030912"
                    MouseArea { anchors.fill: parent; onClicked: { if (root.confirmTitle.length > 0) root.confirmTitle = ""; else root.launcherOpen = false; } }
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter; anchors.top: parent.top; anchors.topMargin: 24; spacing: 10; z: 30

                    Rectangle {
                        width: 340; height: 38; radius: 19; color: "#EE071626"
                        border.color: searchInput.activeFocus ? root.colCyan : "#5500DCFF"; border.width: 1.4
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 10; spacing: 8
                            Text { text: "󰍉"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 15 }
                            TextInput {
                                id: searchInput; Layout.fillWidth: true; text: root.appSearch; color: "#FFFFFF"
                                selectionColor: root.colCyan; selectedTextColor: "#04101B"
                                font.family: root.monoFont; font.pixelSize: 12; clip: true
                                onTextChanged: { root.appSearch = text; root.outerPage = 0; }
                                onAccepted: { if (root.activeInnerApps.length > 0) root.launchItem(root.activeInnerApps[0]); }
                                Text { visible: searchInput.text.length === 0; text: "Search all installed apps..."; color: "#5E8CA0"; font.family: root.monoFont; font.pixelSize: 11; anchors.verticalCenter: parent.verticalCenter }
                            }
                            Rectangle {
                                visible: root.appSearch.length > 0; Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 11; color: "#35FF3C3C"
                                Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.appSearch = ""; searchInput.text = ""; } }
                            }
                        }
                    }

                    Row {
                        visible: root.appSearch.length === 0 && root.outerPageCount > 1; spacing: 6; anchors.verticalCenter: parent.verticalCenter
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

                Item {
                    id: radialField; width: 630; height: 630; anchors.centerIn: parent; anchors.verticalCenterOffset: 2
                    scale: root.launcherOpen ? 1.0 : 0.80; opacity: root.launcherOpen ? 1.0 : 0.0
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutBack } }
                    Behavior on opacity { NumberAnimation { duration: 150 } }

                    Canvas {
                        anchors.fill: parent
                        onPaint: {
                            const ctx = getContext("2d"); const cx = width / 2, cy = height / 2; ctx.reset();
                            ctx.strokeStyle = "rgba(0, 220, 255, 0.22)"; ctx.lineWidth = 1.5; ctx.beginPath(); ctx.arc(cx, cy, 134, 0, Math.PI * 2); ctx.stroke();
                            ctx.strokeStyle = "rgba(0, 220, 255, 0.14)"; ctx.beginPath(); ctx.arc(cx, cy, 242, 0, Math.PI * 2); ctx.stroke();
                            ctx.strokeStyle = "rgba(255, 190, 0, 0.20)"; ctx.setLineDash([6, 10]); ctx.beginPath(); ctx.arc(cx, cy, 290, 0, Math.PI * 2); ctx.stroke();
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
                            required property var modelData; required property int index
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
                                id: innerMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                                onEntered: {
                                    root.hoveredTitle = String(modelData.fullName || modelData.name).toUpperCase().slice(0, 12);
                                    root.hoveredDesc = modelData.desc + (root.isPinnedOnDesktop(modelData.id) ? "  [Right-click: Unpin Desktop]" : "  [Right-click: Pin to Desktop]");
                                    root.hoveredColor = modelData.col;
                                }
                                onExited: { root.hoveredTitle = "APPS"; root.hoveredDesc = "Click to launch  ·  Right-click to pin/unpin on Desktop"; root.hoveredColor = root.colCyan; }
                                onClicked: (mouse) => {
                                    if (mouse.button === Qt.RightButton) root.togglePinDesktop(modelData);
                                    else root.launchItem(modelData);
                                }
                            }
                        }
                    }

                    Repeater {
                        model: root.activeOuterApps
                        Rectangle {
                            required property var modelData; required property int index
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
                                id: outerMa; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton; cursorShape: Qt.PointingHandCursor
                                onEntered: {
                                    root.hoveredTitle = String(modelData.fullName || modelData.name).toUpperCase().slice(0, 12);
                                    root.hoveredDesc = modelData.desc + (root.isPinnedOnDesktop(modelData.id) ? "  [Right-click: Unpin Desktop]" : "  [Right-click: Pin to Desktop]");
                                    root.hoveredColor = modelData.col;
                                }
                                onExited: { root.hoveredTitle = "APPS"; root.hoveredDesc = "Click to launch  ·  Right-click to pin/unpin on Desktop"; root.hoveredColor = root.colCyan; }
                                onClicked: (mouse) => {
                                    if (mouse.button === Qt.RightButton) root.togglePinDesktop(modelData);
                                    else root.launchItem(modelData);
                                }
                            }
                        }
                    }
                }

                Column {
                    anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 24; spacing: 10
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter; width: Math.min(620, descText.implicitWidth + 34); height: 32; radius: 16
                        color: "#E8071626"; border.color: root.hoveredColor; border.width: 1.2
                        Text { id: descText; anchors.centerIn: parent; width: parent.width - 24; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight; text: root.hoveredTitle + "  —  " + root.hoveredDesc; color: root.colText; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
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
                                color: pwrMa.containsMouse ? "#38FF3C3C" : "#D8071524"; border.color: pwrMa.containsMouse ? modelData.col : "#4000DCFF"
                                Text { anchors.centerIn: parent; text: modelData.label; color: modelData.col; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                MouseArea {
                                    id: pwrMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { if (modelData.ask) root.askConfirm(modelData.title, modelData.body, modelData.col, modelData.cmd); else { root.launcherOpen = false; root.runCmd(modelData.cmd); } }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    visible: root.confirmTitle.length > 0; anchors.fill: parent; color: "#B802070E"; z: 60
                    MouseArea { anchors.fill: parent; onClicked: root.confirmTitle = "" }
                    Rectangle {
                        width: 380; height: 176; radius: 24; anchors.centerIn: parent; color: "#F5061221"; border.color: root.confirmCol; border.width: 2
                        MouseArea { anchors.fill: parent }
                        Column {
                            anchors.fill: parent; anchors.margins: 22; spacing: 12
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.confirmTitle; color: root.confirmCol; font.family: root.monoFont; font.pixelSize: 16; font.bold: true }
                            Text { width: parent.width; wrapMode: Text.WordWrap; horizontalAlignment: Text.AlignHCenter; text: root.confirmBody; color: root.colText; font.family: root.monoFont; font.pixelSize: 11 }
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter; spacing: 14
                                Rectangle {
                                    width: 128; height: 38; radius: 19; color: cancelMa.containsMouse ? "#3000DCFF" : "#1400DCFF"; border.color: "#5500DCFF"
                                    Text { anchors.centerIn: parent; text: "Cancel"; color: root.colText; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                    MouseArea { id: cancelMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.confirmTitle = "" }
                                }
                                Rectangle {
                                    width: 128; height: 38; radius: 19; color: okMa.containsMouse ? root.confirmCol : "#44FF3C3C"; border.color: root.confirmCol; border.width: 1.5
                                    Text { anchors.centerIn: parent; text: "Yes, Continue"; color: okMa.containsMouse ? "#04101B" : "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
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
    // 5) SMARTWATCH QUICK SETTINGS (Desktop Bubbles + Friendly Cameras + All Controls)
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

                Rectangle { anchors.fill: parent; color: "#77020810"; MouseArea { anchors.fill: parent; onClicked: root.settingsOpen = false } }

                Rectangle {
                    width: 428; height: Math.min(parent.height - 82, qsCol.implicitHeight + 36)
                    anchors.top: parent.top; anchors.right: parent.right; anchors.topMargin: 58; anchors.rightMargin: 16
                    radius: 26; color: "#F2050F1D"; border.color: root.colCyan; border.width: 1.5; clip: true
                    MouseArea { anchors.fill: parent }

                    Flickable {
                        anchors.fill: parent; anchors.margins: 18; contentHeight: qsCol.implicitHeight; contentWidth: width; boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: qsCol; width: parent.width; spacing: 12

                            RowLayout {
                                width: parent.width
                                Text { text: "◉ QUICK SETTINGS"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 13; font.bold: true; font.letterSpacing: 1.4 }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    Layout.preferredWidth: 88; Layout.preferredHeight: 26; radius: 13; color: "#22FFBE00"; border.color: "#66FFBE00"
                                    Text { anchors.centerIn: parent; text: "? Gestures"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openGestureGuide() }
                                }
                                Rectangle {
                                    width: 28; height: 28; radius: 14; color: qsCloseMa.containsMouse ? "#CCFF3C3C" : "#35FF3C3C"; border.color: root.colRed
                                    Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                    MouseArea { id: qsCloseMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.settingsOpen = false }
                                }
                            }

                            // ---- 6 Smartwatch Circular Quick-Toggles (2x3) ----
                            Grid {
                                columns: 3; rowSpacing: 10; columnSpacing: 26; anchors.horizontalCenter: parent.horizontalCenter

                                // 1) Hands
                                Column {
                                    spacing: 4
                                    Rectangle {
                                        width: 66; height: 66; radius: 33; scale: t1Ma.containsMouse ? 1.10 : 1.0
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
                                        width: 66; height: 66; radius: 33; scale: t2Ma.containsMouse ? 1.10 : 1.0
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
                                        width: 66; height: 66; radius: 33; scale: tBtMa.containsMouse ? 1.10 : 1.0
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
                                        width: 66; height: 66; radius: 33; scale: tNlMa.containsMouse ? 1.10 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.nightLightOn ? "#38FFBE00" : "#181C2E40"
                                        border.color: root.nightLightOn ? root.colAmber : "#4400DCFF"; border.width: 2
                                        Text { anchors.centerIn: parent; text: "󰖔"; color: root.nightLightOn ? root.colAmber : root.colSub; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea {
                                            id: tNlMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: { root.nightLightOn = !root.nightLightOn; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-display-helper", "night", root.nightLightOn ? "on" : "off"]); dispRefreshDelay.restart(); }
                                        }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.nightLightOn ? "Night On" : "Night Off"; color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                }

                                // 5) Desktop Smartwatch Apps Toggle
                                Column {
                                    spacing: 4
                                    Rectangle {
                                        width: 66; height: 66; radius: 33; scale: tDeskMa.containsMouse ? 1.10 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.showDesktopApps ? "#3000DCFF" : "#181C2E40"
                                        border.color: root.showDesktopApps ? root.colCyan : "#4400DCFF"; border.width: 2
                                        Text { anchors.centerIn: parent; text: "󰀻"; color: root.showDesktopApps ? root.colCyan : root.colSub; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: tDeskMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.showDesktopApps = !root.showDesktopApps }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.showDesktopApps ? "Desktop On" : "Clean Desk"; color: root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                }

                                // 6) GO DARK Hardware Camera & Mic Kill-Switch
                                Column {
                                    spacing: 4
                                    Rectangle {
                                        width: 66; height: 66; radius: 33; scale: t4Ma.containsMouse ? 1.10 : 1.0
                                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                        color: root.privacyDark ? "#CCFF3C3C" : "#28FF3C3C"
                                        border.color: root.colRed; border.width: 2
                                        Text { anchors.centerIn: parent; text: "󰗹"; color: root.privacyDark ? "#FFFFFF" : root.colRed; font.family: root.monoFont; font.pixelSize: 22 }
                                        MouseArea { id: t4Ma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "privacy", "toggle"]) }
                                    }
                                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.privacyDark ? "DARK ON" : "Go Dark"; color: "#FFB4B4"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                }
                            }

                            Timer { id: netRefreshDelay;   interval: 800; repeat: false; onTriggered: root.refreshNetwork() }
                            Timer { id: btRefreshDelay;    interval: 800; repeat: false; onTriggered: root.refreshBluetooth() }
                            Timer { id: audioRefreshDelay; interval: 450; repeat: false; onTriggered: root.refreshAudioSinks() }
                            Timer { id: dispRefreshDelay;  interval: 450; repeat: false; onTriggered: root.refreshDisplay() }

                            // ---- PRIVACY FORTRESS & LIVE SPY WATCHDOG CARD ----
                            Rectangle {
                                width: parent.width; height: privCol.implicitHeight + 20; radius: 16
                                color: root.spyAlert ? "#2EFF2424" : (root.privacyDark ? "#24FF3C3C" : "#1478FF78")
                                border.color: root.spyAlert ? root.colRed : (root.privacyDark ? root.colRed : "#5578FF78"); border.width: 1.2

                                Column {
                                    id: privCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10; spacing: 8

                                    RowLayout {
                                        width: parent.width
                                        Text {
                                            text: root.spyAlert ? ("󰛐 SPY ALERT: " + root.spyAlertText) : (root.privacyDark ? "󰗹 GO DARK ACTIVE" : "󰒃 PRIVACY FORTRESS")
                                            color: root.spyAlert || root.privacyDark ? "#FFB4B4" : root.colGreen
                                            font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                                        }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            Layout.preferredWidth: 74; Layout.preferredHeight: 22; radius: 11
                                            color: root.secMicMuted ? "#40FF3C3C" : "#2200DCFF"
                                            border.color: root.secMicMuted ? root.colRed : "#4500DCFF"
                                            Text { anchors.centerIn: parent; text: root.secMicMuted ? "󰍭 Mic Off" : "󰍬 Mic On"; color: root.secMicMuted ? "#FFB4B4" : root.colText; font.family: root.monoFont; font.pixelSize: 8; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "toggle"]); spyKillRefresh.restart(); } }
                                        }
                                    }

                                    // 4 Live Hardening Posture Badges
                                    Row {
                                        spacing: 5
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        Repeater {
                                            model: [
                                                { label: "Firewall",    ok: root.secFirewall },
                                                { label: "Zero-Keylog", ok: root.secZeroKeylog },
                                                { label: "DoT DNS",     ok: root.secDotDns },
                                                { label: "MAC Rand",    ok: root.secMacRand }
                                            ]
                                            Rectangle {
                                                required property var modelData
                                                width: 88; height: 22; radius: 11
                                                color: modelData.ok ? "#2478FF78" : "#24FFBE00"
                                                border.color: modelData.ok ? "#6678FF78" : "#66FFBE00"
                                                Text {
                                                    anchors.centerIn: parent
                                                    text: (modelData.ok ? "✓ " : "○ ") + modelData.label
                                                    color: modelData.ok ? root.colGreen : root.colAmber
                                                    font.family: root.monoFont; font.pixelSize: 8; font.bold: true
                                                }
                                            }
                                        }
                                    }

                                    // Active Unauthorized Camera/Mic Accessors with 1-Click KILL
                                    Column {
                                        width: parent.width; spacing: 4
                                        visible: root.spyAlert
                                        Repeater {
                                            model: root.spyForeignCams.concat(root.spyMicApps)
                                            Rectangle {
                                                required property var modelData
                                                width: parent.width; height: 26; radius: 13
                                                color: "#44FF2424"; border.color: root.colRed
                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 6
                                                    Text { text: "ACTIVE: " + modelData.name + " (PID " + modelData.pid + ")"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true; Layout.fillWidth: true; elide: Text.ElideRight }
                                                    Rectangle {
                                                        visible: modelData.pid > 0
                                                        Layout.preferredWidth: 48; Layout.preferredHeight: 20; radius: 10; color: "#CCFF3C3C"
                                                        Text { anchors.centerIn: parent; text: "KILL"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 8; font.bold: true }
                                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-spy-watchdog", "kill", String(modelData.pid)]); spyKillRefresh.restart(); } }
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Recent Hardware Access Audit Log
                                    Column {
                                        width: parent.width; spacing: 2
                                        visible: root.spyRecentLog.length > 0
                                        Text { text: "Recent Camera/Mic Access Log:"; color: root.colSub; font.family: root.monoFont; font.pixelSize: 8; font.bold: true }
                                        Repeater {
                                            model: root.spyRecentLog.slice(0, 3)
                                            Text { required property var modelData; width: parent.width; elide: Text.ElideRight; text: "  " + modelData; color: root.colText; font.family: root.monoFont; font.pixelSize: 8 }
                                        }
                                    }
                                }
                            }

                            // ---- SOUND VOLUME + AUDIO OUTPUT PICKER ----
                            Rectangle {
                                width: parent.width; height: sndCol.implicitHeight + 20; radius: 16; color: "#1400DCFF"; border.color: "#3500DCFF"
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
                                            Layout.preferredWidth: 30; Layout.preferredHeight: 30; radius: 15; color: root.volMuted ? "#45FF3C3C" : "#2200DCFF"; border.color: root.volMuted ? root.colRed : root.colCyan
                                            Text { anchors.centerIn: parent; text: root.volMuted ? "󰖁" : "󰕾"; color: root.volMuted ? root.colRed : root.colCyan; font.family: root.monoFont; font.pixelSize: 13 }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"]) }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 26; radius: 13; color: "#091829"; border.color: "#4500DCFF"
                                            Rectangle { width: Math.max(26, parent.width * (root.volPct / 100.0)); height: parent.height; radius: 13; color: root.volMuted ? "#55FF3C3C" : "#AA00DCFF" }
                                            Rectangle { width: 22; height: 22; radius: 11; y: 2; x: Math.max(2, Math.min(parent.width - 24, parent.width * (root.volPct / 100.0) - 11)); color: "#FFFFFF"; border.color: root.colCyan; border.width: 2 }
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
                                                required property var modelData; width: parent.width; height: 26; radius: 13
                                                color: modelData.active ? "#2C00DCFF" : (skMa.containsMouse ? "#1E00DCFF" : "#081626")
                                                border.color: modelData.active ? root.colCyan : "#2E00DCFF"
                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                                                    Text { text: (modelData.active ? "● " : "○ ") + modelData.name; color: modelData.active ? "#FFFFFF" : root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: modelData.active; elide: Text.ElideRight; Layout.fillWidth: true }
                                                    Text { visible: modelData.active; text: "Active"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 8; font.bold: true }
                                                }
                                                MouseArea { id: skMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-audio-helper", "set", String(modelData.id)]); audioRefreshDelay.restart(); } }
                                            }
                                        }
                                    }
                                }
                            }

                            // ---- DISPLAY BRIGHTNESS ----
                            Rectangle {
                                visible: root.hasBacklight
                                width: parent.width; height: 74; radius: 16; color: "#145CE1FF"; border.color: "#355CE1FF"
                                Column {
                                    anchors.fill: parent; anchors.margins: 10; spacing: 7
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "󰃟 DISPLAY BRIGHTNESS"; color: "#5CE1FF"; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                        Item { Layout.fillWidth: true }
                                        Text { text: root.brightnessPct + "%"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                    }
                                    RowLayout {
                                        width: parent.width; spacing: 10
                                        Text { text: "󰃞"; color: root.colSub; font.family: root.monoFont; font.pixelSize: 14 }
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 26; radius: 13; color: "#091829"; border.color: "#455CE1FF"
                                            Rectangle { width: Math.max(26, parent.width * (root.brightnessPct / 100.0)); height: parent.height; radius: 13; color: "#AA5CE1FF" }
                                            Rectangle { width: 22; height: 22; radius: 11; y: 2; x: Math.max(2, Math.min(parent.width - 24, parent.width * (root.brightnessPct / 100.0) - 11)); color: "#FFFFFF"; border.color: "#5CE1FF"; border.width: 2 }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                function setX(mx) { root.setBrightnessPct(5 + Math.round(Math.max(0, Math.min(1, mx / width)) * 95)); }
                                                onPressed: (m) => setX(m.x); onPositionChanged: (m) => { if (pressed) setX(m.x); }
                                            }
                                        }
                                        Text { text: "󰃠"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 14 }
                                    }
                                }
                            }

                            // ---- HAND SPEED + BEGINNER MODE TOGGLE ----
                            Rectangle {
                                width: parent.width; height: 108; radius: 16; color: "#14FFBE00"; border.color: "#40FFBE00"
                                Column {
                                    anchors.fill: parent; anchors.margins: 10; spacing: 8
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
                                            Layout.fillWidth: true; Layout.preferredHeight: 26; radius: 13; color: "#091829"; border.color: "#55FFBE00"
                                            readonly property real norm: Math.max(0.0, Math.min(1.0, (root.jarvisSens - 0.4) / 2.0))
                                            Rectangle { width: Math.max(26, parent.width * parent.norm); height: parent.height; radius: 13; color: "#AAFFBE00" }
                                            Rectangle { width: 22; height: 22; radius: 11; y: 2; x: Math.max(2, Math.min(parent.width - 24, parent.width * parent.norm - 11)); color: "#FFFFFF"; border.color: root.colAmber; border.width: 2 }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                function setX(mx) { root.setSensitivity(0.4 + Math.max(0, Math.min(1, mx / width)) * 2.0); }
                                                onPressed: (m) => setX(m.x); onPositionChanged: (m) => { if (pressed) setX(m.x); }
                                            }
                                        }
                                        Rectangle {
                                            Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14; color: "#2278FF78"; border.color: root.colGreen
                                            Text { anchors.centerIn: parent; text: "+"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 14; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.setSensitivity(root.jarvisSens + 0.15) }
                                        }
                                    }
                                    RowLayout {
                                        width: parent.width; spacing: 8
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 26; radius: 13
                                            color: root.cmdGesturesOn ? "#2500DCFF" : "#2578FF78"
                                            border.color: root.cmdGesturesOn ? root.colCyan : root.colGreen
                                            Text {
                                                anchors.centerIn: parent
                                                text: root.cmdGesturesOn ? "Advanced Gestures: ON" : "Beginner Mode (Simple)"
                                                color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true
                                            }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "gestures", "toggle"]) }
                                        }
                                        Rectangle {
                                            Layout.preferredWidth: 108; Layout.preferredHeight: 26; radius: 13
                                            color: "#24FFBE00"; border.color: root.colAmber
                                            Text { anchors.centerIn: parent; text: "Calibrate Hand"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openGestureGuide() }
                                        }
                                    }
                                }
                            }

                            // ---- FRIENDLY CAMERA SWITCHER + SMART DROIDCAM IP ----
                            Rectangle {
                                width: parent.width; height: 114; radius: 16; color: "#1400DCFF"; border.color: "#3500DCFF"
                                Column {
                                    anchors.fill: parent; anchors.margins: 10; spacing: 7
                                    RowLayout {
                                        width: parent.width
                                        Text { text: "󰄀 CAMERA SOURCE"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            Layout.preferredWidth: 64; Layout.preferredHeight: 20; radius: 10; color: "#22FFBE00"; border.color: "#55FFBE00"
                                            Text { anchors.centerIn: parent; text: "Preview"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 8; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "preview"]) }
                                        }
                                        Text { text: root.jarvisCamOk ? (" " + root.jarvisFps.toFixed(0) + " FPS") : " OFF"; color: root.jarvisCamOk ? root.colGreen : root.colRed; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                    }
                                    Row {
                                        spacing: 7; anchors.horizontalCenter: parent.horizontalCenter
                                        Repeater {
                                            model: root.detectedCameras
                                            Rectangle {
                                                required property var modelData
                                                readonly property bool isCur: root.jarvisCamera === String(modelData.src)
                                                width: Math.min(132, Math.max(92, camLbl.implicitWidth + 18)); height: 28; radius: 14
                                                color: isCur ? root.colCyan : (cbMa.containsMouse ? "#3000DCFF" : "#0A1B2E")
                                                border.color: isCur ? root.colCyan : "#4500DCFF"
                                                Text { id: camLbl; anchors.centerIn: parent; text: modelData.label; color: isCur ? "#04101B" : root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                                MouseArea { id: cbMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.switchCamera(modelData.src) }
                                            }
                                        }
                                        Rectangle {
                                            readonly property bool isCur: root.jarvisCamera.indexOf("http") === 0 && root.jarvisCamera.indexOf("127.0.0.1") === -1
                                            width: 84; height: 28; radius: 14
                                            color: isCur ? root.colCyan : (dcMa.containsMouse ? "#3000DCFF" : "#0A1B2E")
                                            border.color: isCur ? root.colCyan : "#4500DCFF"
                                            Text { anchors.centerIn: parent; text: "Wi-Fi Cam"; color: isCur ? "#04101B" : root.colText; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            MouseArea { id: dcMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.switchCamera(droidInput.text.trim() || root.savedDroidcam) }
                                        }
                                        Rectangle {
                                            readonly property bool isCur: root.jarvisCamera.indexOf("127.0.0.1:4747") !== -1
                                            width: 90; height: 28; radius: 14
                                            color: isCur ? root.colGreen : (usbMa.containsMouse ? "#3578FF78" : "#1878FF78")
                                            border.color: root.colGreen
                                            Text { anchors.centerIn: parent; text: "󰕓 USB Cam"; color: isCur ? "#04101B" : root.colGreen; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            MouseArea { id: usbMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-droidcam-usb"]) }
                                        }
                                    }
                                    RowLayout {
                                        width: parent.width; spacing: 6
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 14; color: "#06111E"; border.color: droidInput.activeFocus ? root.colCyan : "#4000DCFF"
                                            TextInput {
                                                id: droidInput; anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; verticalAlignment: TextInput.AlignVCenter; clip: true
                                                text: root.savedDroidcam; color: root.colText; selectionColor: root.colCyan; selectedTextColor: "#04101B"
                                                font.family: root.monoFont; font.pixelSize: 9
                                                onAccepted: root.switchCamera(text)
                                                Text { visible: droidInput.text.length === 0; text: "Phone IP (e.g. 192.168.1.5) or full URL"; color: "#567F92"; font.family: root.monoFont; font.pixelSize: 9; anchors.verticalCenter: parent.verticalCenter }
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

                            // ---- WI-FI & INLINE PASSWORD ----
                            Rectangle {
                                width: parent.width; height: netCol.implicitHeight + 20; radius: 16; color: "#1400DCFF"; border.color: "#3500DCFF"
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
                                        visible: root.wifiPromptSsid.length > 0; width: parent.width; height: 76; radius: 12; color: "#E8071626"; border.color: root.colAmber; border.width: 1.2
                                        Column {
                                            anchors.fill: parent; anchors.margins: 8; spacing: 6
                                            Text { text: "Password for " + root.wifiPromptSsid; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            RowLayout {
                                                width: parent.width; spacing: 5
                                                Rectangle {
                                                    Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 14; color: "#050D17"; border.color: wifiPassInput.activeFocus ? root.colCyan : "#4500DCFF"
                                                    TextInput { id: wifiPassInput; anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10; verticalAlignment: TextInput.AlignVCenter; clip: true; echoMode: root.wifiShowPass ? TextInput.Normal : TextInput.Password; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 10; onAccepted: root.connectWifi(root.wifiPromptSsid, wifiPassInput.text) }
                                                }
                                                Rectangle { Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14; color: "#2200DCFF"; border.color: "#4500DCFF"; Text { anchors.centerIn: parent; text: root.wifiShowPass ? "󰈉" : "󰈈"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 12 } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.wifiShowPass = !root.wifiShowPass } }
                                                Rectangle { Layout.preferredWidth: 56; Layout.preferredHeight: 28; radius: 14; color: "#3278FF78"; border.color: root.colGreen; Text { anchors.centerIn: parent; text: "Join"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 9; font.bold: true } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.connectWifi(root.wifiPromptSsid, wifiPassInput.text) } }
                                                Rectangle { Layout.preferredWidth: 26; Layout.preferredHeight: 28; radius: 13; color: "#32FF3C3C"; border.color: root.colRed; Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true } MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.wifiPromptSsid = "" } }
                                            }
                                        }
                                    }

                                    Column {
                                        width: parent.width; spacing: 4; visible: root.wifiList.length > 0
                                        Repeater {
                                            model: root.wifiList
                                            Rectangle {
                                                required property var modelData; width: parent.width; height: 28; radius: 14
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

                            // ---- BLUETOOTH ----
                            Rectangle {
                                width: parent.width; height: btCol.implicitHeight + 20; radius: 16; color: "#145CE1FF"; border.color: "#355CE1FF"
                                Column {
                                    id: btCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10; spacing: 7
                                    RowLayout {
                                        width: parent.width
                                        Text { text: root.btPowered ? "󰂯 BLUETOOTH" : "󰂲 BLUETOOTH (OFF)"; color: root.btPowered ? "#5CE1FF" : root.colSub; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            visible: root.btAvailable && root.btPowered; Layout.preferredWidth: 56; Layout.preferredHeight: 22; radius: 11; color: "#1C5CE1FF"; border.color: "#455CE1FF"
                                            Text { anchors.centerIn: parent; text: root.btScanning ? "..." : "Scan"; color: "#5CE1FF"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.btScanning = true; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-bt-helper", "scan"]); btScanDone.restart(); } }
                                        }
                                    }
                                    Timer { id: btScanDone; interval: 4500; repeat: false; onTriggered: root.refreshBluetooth() }
                                    Text { visible: !root.btAvailable || !root.btPowered || root.btDevices.length === 0; text: !root.btAvailable ? "No Bluetooth adapter detected" : (!root.btPowered ? "Tap Bluetooth circle above to turn on" : "No paired devices yet — click Scan"); width: parent.width; wrapMode: Text.WordWrap; color: root.colSub; font.family: root.monoFont; font.pixelSize: 9 }
                                    Column {
                                        width: parent.width; spacing: 4; visible: root.btAvailable && root.btPowered && root.btDevices.length > 0
                                        Repeater {
                                            model: root.btDevices
                                            Rectangle {
                                                required property var modelData; width: parent.width; height: 28; radius: 14
                                                color: modelData.connected ? "#2E78FF78" : (btdMa.containsMouse ? "#205CE1FF" : "#081626"); border.color: modelData.connected ? root.colGreen : "#305CE1FF"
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

                            // ---- SYSTEM AUDIO CHIMES, E-STOP & 1-CLICK REPAIR ----
                            Rectangle {
                                width: parent.width; height: 78; radius: 16
                                color: "#1400DCFF"; border.color: "#3500DCFF"
                                Column {
                                    anchors.fill: parent; anchors.margins: 10; spacing: 8
                                    Text { text: "󰒓 SYSTEM & RECOVERY"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                                    RowLayout {
                                        width: parent.width; spacing: 7
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 32; radius: 16
                                            color: root.chimesEnabled ? "#2678FF78" : "#181C2E40"
                                            border.color: root.chimesEnabled ? root.colGreen : "#4400DCFF"
                                            Text { anchors.centerIn: parent; text: root.chimesEnabled ? "󰕾 Chimes" : "󰖁 Muted"; color: root.chimesEnabled ? root.colGreen : root.colSub; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    root.chimesEnabled = !root.chimesEnabled;
                                                    root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", root.chimesEnabled ? "on" : "off"]);
                                                    if (root.chimesEnabled) root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "click"]);
                                                }
                                            }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 32; radius: 16
                                            color: "#26FF3C3C"; border.color: root.colRed
                                            Text { anchors.centerIn: parent; text: "󰚦 E-Stop"; color: "#FFB4B4"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "stop"]) }
                                        }
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 32; radius: 16
                                            color: repMa.containsMouse ? "#45FFBE00" : "#22FFBE00"; border.color: root.colAmber; border.width: 1.2
                                            Text { anchors.centerIn: parent; text: "󰁪 Repair"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            MouseArea {
                                                id: repMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: { root.settingsOpen = false; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-repair"]); }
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
    // 6) VISUAL GESTURE CHEAT-SHEET & 30-SECOND CALIBRATION ARENA (Super+H / ?)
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

                Rectangle { anchors.fill: parent; color: "#C8020810"; MouseArea { anchors.fill: parent; onClicked: root.guideOpen = false } }

                Rectangle {
                    width: Math.min(parent.width - 48, 700)
                    height: Math.min(parent.height - 72, guideCol.implicitHeight + 40)
                    anchors.centerIn: parent
                    radius: 28; color: "#F405101E"; border.color: root.colCyan; border.width: 1.8; clip: true
                    MouseArea { anchors.fill: parent }

                    Flickable {
                        anchors.fill: parent; anchors.margins: 20; contentHeight: guideCol.implicitHeight; contentWidth: width; boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: guideCol; width: parent.width; spacing: 14

                            // Header
                            RowLayout {
                                width: parent.width
                                Text { text: "◉ HAND GESTURE GUIDE & CALIBRATION"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 14; font.bold: true; font.letterSpacing: 1.2 }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    width: 30; height: 30; radius: 15; color: gCloseMa.containsMouse ? "#CCFF3C3C" : "#35FF3C3C"; border.color: root.colRed
                                    Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 12; font.bold: true }
                                    MouseArea { id: gCloseMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.guideOpen = false }
                                }
                            }

                            // 6 Plain-English Core Gesture Cards (2x3 Grid)
                            Grid {
                                columns: 3; rowSpacing: 10; columnSpacing: 10; width: parent.width
                                Repeater {
                                    model: [
                                        { badge: "OPEN HAND",     title: "Move Cursor",  desc: "Glide your palm naturally to steer the pointer.",     col: "#00DCFF" },
                                        { badge: "THUMB + INDEX", title: "Click / Drag", desc: "Pinch gently to click; hold & move to drag.",         col: "#78FF78" },
                                        { badge: "THUMB + MIDDLE",title: "Right-Click",  desc: "Single-hand right-click (keep index finger raised).", col: "#C084FC" },
                                        { badge: "TWO FINGERS",   title: "Scroll Page",  desc: "Index + middle up, move hand up or down.",            col: "#FFBE00" },
                                        { badge: "CLOSED FIST",   title: "Pause / Sleep",desc: "Freeze cursor; hold fist 2.5s to put hands to sleep.",col: "#FF8A3D" },
                                        { badge: "TWO PALMS",     title: "Safety Stop",  desc: "Show both open palms 1.5s to release everything.",    col: "#FF3C3C" }
                                    ]
                                    Rectangle {
                                        required property var modelData
                                        width: (guideCol.width - 20) / 3; height: 86; radius: 16
                                        color: "#1200DCFF"; border.color: modelData.col; border.width: 1
                                        Column {
                                            anchors.fill: parent; anchors.margins: 10; spacing: 4
                                            Text { text: modelData.badge; color: modelData.col; font.family: root.monoFont; font.pixelSize: 8; font.bold: true }
                                            Text { text: modelData.title; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                            Text { width: parent.width; wrapMode: Text.WordWrap; text: modelData.desc; color: root.colSub; font.family: root.monoFont; font.pixelSize: 9 }
                                        }
                                    }
                                }
                            }

                            // Interactive Calibration & Smartwatch Practice Bubbles
                            Rectangle {
                                width: parent.width; height: calCol.implicitHeight + 24; radius: 18
                                color: "#14FFBE00"; border.color: "#55FFBE00"; border.width: 1.2

                                Column {
                                    id: calCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 10

                                    RowLayout {
                                        width: parent.width
                                        Text { text: "30-SECOND CALIBRATION & PRACTICE"; color: root.colAmber; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            Layout.preferredWidth: 150; Layout.preferredHeight: 30; radius: 15
                                            color: root.cmdGesturesOn ? "#2600DCFF" : "#2678FF78"
                                            border.color: root.cmdGesturesOn ? root.colCyan : root.colGreen
                                            Text { anchors.centerIn: parent; text: root.cmdGesturesOn ? "Swipes: Advanced" : "Mode: Beginner"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "gestures", "toggle"]) }
                                        }
                                    }

                                    Text { width: parent.width; wrapMode: Text.WordWrap; text: root.calibMsg; color: root.colText; font.family: root.monoFont; font.pixelSize: 10 }

                                    RowLayout {
                                        width: parent.width; spacing: 14

                                        Rectangle {
                                            Layout.preferredWidth: 186; Layout.preferredHeight: 42; radius: 21
                                            color: calBtnMa.containsMouse ? root.colAmber : "#30FFBE00"; border.color: root.colAmber; border.width: 1.5
                                            Text { anchors.centerIn: parent; text: "◎ Auto-Calibrate"; color: calBtnMa.containsMouse ? "#04101B" : "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                            MouseArea {
                                                id: calBtnMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: { if (!calibProc.running) calibProc.running = true; }
                                            }
                                        }

                                        Item { Layout.fillWidth: true }

                                        // 3 Glowing Smartwatch Target Bubbles to Practice Pinching!
                                        Row {
                                            spacing: 16
                                            Repeater {
                                                model: [
                                                    { idx: 1, col: "#00DCFF", popped: root.t1Popped },
                                                    { idx: 2, col: "#78FF78", popped: root.t2Popped },
                                                    { idx: 3, col: "#C084FC", popped: root.t3Popped }
                                                ]
                                                Rectangle {
                                                    required property var modelData
                                                    width: 64; height: 64; radius: 32
                                                    scale: ptMa.containsMouse ? 1.18 : 1.0
                                                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }
                                                    color: modelData.popped ? "#3578FF78" : (ptMa.containsMouse ? "#3500DCFF" : "#180A1F33")
                                                    border.color: modelData.popped ? root.colGreen : modelData.col; border.width: 2
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: modelData.popped ? "✓" : ("Pop " + modelData.idx)
                                                        color: modelData.popped ? root.colGreen : "#FFFFFF"
                                                        font.family: root.monoFont; font.pixelSize: modelData.popped ? 20 : 10; font.bold: true
                                                    }
                                                    MouseArea {
                                                        id: ptMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                        onClicked: {
                                                            if (modelData.idx === 1) root.t1Popped = !root.t1Popped;
                                                            else if (modelData.idx === 2) root.t2Popped = !root.t2Popped;
                                                            else root.t3Popped = !root.t3Popped;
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
    }

    // ========================================================================
    // 7) CLIPBOARD HISTORY DRAWER (WlrLayer.Overlay — Super+V or Top Bar 󰅌)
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
                Rectangle { anchors.fill: parent; color: "#77020810"; MouseArea { anchors.fill: parent; onClicked: root.clipOpen = false } }

                Rectangle {
                    width: 400; height: Math.min(parent.height - 96, Math.max(180, clipCol.implicitHeight + 36))
                    anchors.top: parent.top; anchors.right: parent.right; anchors.topMargin: 58; anchors.rightMargin: 16
                    radius: 26; color: "#F2050F1D"; border.color: root.colCyan; border.width: 1.5; clip: true
                    MouseArea { anchors.fill: parent }

                    Flickable {
                        anchors.fill: parent; anchors.margins: 18; contentHeight: clipCol.implicitHeight; contentWidth: width; boundsBehavior: Flickable.StopAtBounds
                        Column {
                            id: clipCol; width: parent.width; spacing: 10
                            RowLayout {
                                width: parent.width
                                Text { text: "󰅌 CLIPBOARD HISTORY"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 12; font.bold: true; font.letterSpacing: 1.2 }
                                Item { Layout.fillWidth: true }
                                Rectangle {
                                    visible: root.clipItems.length > 0; Layout.preferredWidth: 74; Layout.preferredHeight: 26; radius: 13; color: "#28FF3C3C"; border.color: "#77FF3C3C"
                                    Text { anchors.centerIn: parent; text: "Clear All"; color: "#FFB4B4"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-clip-helper", "wipe"]); root.clipItems = []; } }
                                }
                                Rectangle {
                                    Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14; color: "#35FF3C3C"; border.color: root.colRed
                                    Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.clipOpen = false }
                                }
                            }
                            Text { visible: root.clipItems.length === 0; width: parent.width; wrapMode: Text.WordWrap; text: "No copied items yet. Copy any text or screenshot and it will appear here for 1-click reuse."; color: root.colSub; font.family: root.monoFont; font.pixelSize: 10 }
                            Repeater {
                                model: root.clipItems
                                Rectangle {
                                    required property var modelData; width: parent.width; height: 36; radius: 14
                                    color: clMa.containsMouse ? "#2800DCFF" : "#1200DCFF"; border.color: clMa.containsMouse ? root.colCyan : "#3500DCFF"
                                    RowLayout {
                                        anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 8; spacing: 8
                                        Text { text: modelData.is_image ? "󰋩" : "󰆏"; color: modelData.is_image ? "#C084FC" : root.colCyan; font.family: root.monoFont; font.pixelSize: 13 }
                                        Text { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.preview; color: root.colText; font.family: root.monoFont; font.pixelSize: 10 }
                                        Rectangle {
                                            Layout.preferredWidth: 22; Layout.preferredHeight: 22; radius: 11; color: delClMa.containsMouse ? "#AAFF3C3C" : "#25FF3C3C"
                                            Text { anchors.centerIn: parent; text: "✕"; color: "#FFB4B4"; font.family: root.monoFont; font.pixelSize: 9; font.bold: true }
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
    // 8) LIVE GESTURE CALLOUT PILL
    // ========================================================================
    Variants {
        model: Quickshell.screens

        PanelWindow {
            required property var modelData
            screen: modelData
            anchors { bottom: true }
            margins { bottom: 72 }
            implicitWidth: 320; implicitHeight: 34
            visible: !root.launcherOpen && !root.settingsOpen && !root.clipOpen && !root.guideOpen && (
                  root.jarvisState === "STOPPED"
                  || (root.jarvisState === "AWAKE" && (root.jarvisMode === "PINCH" || root.jarvisMode === "RPINCH" || root.jarvisMode === "SCROLL" || root.jarvisMode === "PAUSED" || root.jarvisMsg.length > 0))
            )
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"

            Rectangle {
                anchors.fill: parent; radius: 17; color: "#E8071525"; border.color: root.accentColor; border.width: 1.5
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

# Add Super+Shift+D global Go Dark kill-switch shortcut to Sway config
if [[ -f "$HOME/.config/sway/config" ]]; then
  if ! grep -q "jarvisctl privacy" "$HOME/.config/sway/config"; then
    sed -i '/^bindsym \$mod+e exec/a bindsym $mod+Shift+d exec '"$HOME"'/.local/bin/jarvisctl privacy toggle' "$HOME/.config/sway/config"
  fi
fi

# Restart daemon & reload Sway live
systemctl --user restart jarvisd.service || true
if [[ -n "${SWAYSOCK:-}" ]]; then
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v5.2 // PHASE 5A PRIVACY FORTRESS INSTALLED!"
echo ""
echo "  Active Protections:"
echo "   * Zero-Keylogger Isolation: removed from 'input' group"
echo "     (reboot once to drop 'input' from your active login session)"
echo "   * Kernel Air-Gap (nftables): jarvisd blocked from public internet"
echo "   * Default-Deny Firewall: all unsolicited inbound traffic dropped"
echo "   * Hardware 'Go Dark' Kill-Switch: Top-Bar Shield or Super+Shift+D"
echo "   * Live Spy Detector: alerts in Top Bar if any app opens Cam/Mic"
echo "   * USB DroidCam Tunnel: click [USB Cam] in Quick Settings"
echo "   * Private IPC: moved to $RT_DIR (chmod 700)"
echo "   * Kernel sysctl hardening + No Core Dumps + DoT DNS + MAC Rand"
echo "=============================================================="
