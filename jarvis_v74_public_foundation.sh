#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v7.4 // PUBLIC FOUNDATION (Air-Gap Fix + Event-Driven HUD + UX)
#
# Closes the critical architecture, security & usability gaps:
#   1. Restores & Doubles Kernel Air-Gap for `jarvisd`:
#        - Migrates `jarvisd` to a hardened systemd system template unit
#          `/etc/systemd/system/jarvisd@.service` keyed by UID (`jarvisd@1000.service`)
#        - Enforces BOTH kernel cgroup BPF (`IPAddressDeny=any` + LAN/loopback
#          allowlist) AND `Group=jarvis-uinput` (`nftables` `meta skgid`), with
#          `NoNewPrivileges=yes`, `PrivateTmp=yes`, `Nice=5` & Polkit restart rule
#        - Upgrades `jarvisd_linux.py` (v5) with dynamic Sway/Wayland/DBus socket
#          discovery, 320px/20FPS Turbo vision, and Beginner Mode default
#   2. Event-Driven Zero-CPU Sway Subscriptions (`jarvis-sway-events`):
#        - Streams Sway window/workspace changes into Quickshell via `SplitParser`
#          (0 ms latency, 0% idle CPU) & shrinks telemetry to a 4s lightweight pass
#   3. Persistent UI Settings (`~/.config/jarvis/ui.json` + `jarvis-ui-prefs`):
#        - Saves Desktop Orbs, Core Disk, Holo Icons & Chimes across reloads/reboots
#   4. Live USBGuard Authorization Popups (`jarvis-usb-watcher` + HUD Toast):
#        - Slides in a Spatial Luxury popup whenever an unknown USB device is
#          blocked with 1-click [Allow Once] [Trust Forever] [Block] buttons
#   5. Laptop Touchpad & Hardware Media/Brightness Keys (`~/.config/sway/config`):
#        - Tap-to-click, natural scroll, disable-while-typing, XF86Audio*,
#          XF86MonBrightness*, and PrintScreen bindings out of the box
# ==============================================================================
set -euo pipefail

JARVIS_HOME="$HOME/.jarvis-os"
JARVIS_CFG="$HOME/.config/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"
BIN_DIR="$HOME/.local/bin"
MY_UID="$(id -u)"

echo ""
echo "=============================================================="
echo "   J.A.R.V.I.S  O S  v7.4  //  PUBLIC FOUNDATION UPGRADE      "
echo "=============================================================="
echo ""

mkdir -p "$JARVIS_HOME" "$JARVIS_CFG" "$QS_DIR" "$BIN_DIR"

echo "[1/7] Upgrading jarvisd_linux.py (v5: Dynamic Session Discovery + Turbo + Beginner Default)..."
cat <<'JARVISD_V5_EOF' > "$JARVIS_HOME/jarvisd_linux.py"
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

WIDTH, HEIGHT = 480, 360
PROC_WIDTH = 320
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
ASLEEP_FPS_IDLE = 4
ASLEEP_FPS_ACTIVE = 10

# Command gestures
COMMAND_GESTURES = False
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
    check("Beginner Mode (COMMAND_GESTURES=False) is the safe public default", S.cmd_gestures is False)
    env_d = discover_session_env({"XDG_RUNTIME_DIR": RUNTIME_DIR})
    check("discover_session_env sets XDG_RUNTIME_DIR and QT_QPA_PLATFORM", env_d.get("XDG_RUNTIME_DIR") == RUNTIME_DIR and "wayland" in env_d.get("QT_QPA_PLATFORM", ""))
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
JARVISD_V5_EOF
chmod +x "$JARVIS_HOME/jarvisd_linux.py"

if [[ -x "$JARVIS_HOME/venv/bin/python" ]]; then
  echo "      Running jarvisd v5 offline self-test..."
  "$JARVIS_HOME/venv/bin/python" "$JARVIS_HOME/jarvisd_linux.py" --selftest
fi

echo "[2/7] Fixing Kernel Air-Gap Regression (Hardened System Unit jarvisd@${MY_UID}.service)..."
# Disable old unprivileged user unit so two daemons never fight over the camera
systemctl --user disable --now jarvisd.service 2>/dev/null || true

# Clean system launcher (resolves user's HOME & XDG_RUNTIME_DIR from numeric UID)
cat <<'LAUNCH_EOF' | sudo tee /usr/local/bin/jarvisd-launch >/dev/null
#!/usr/bin/env bash
set -euo pipefail
UID_NOW="$(id -u)"
HOME_DIR="$(getent passwd "$UID_NOW" | cut -d: -f6)"
export HOME="$HOME_DIR"
export XDG_RUNTIME_DIR="/run/user/$UID_NOW"
[[ -S "$XDG_RUNTIME_DIR/bus" ]] && export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
mkdir -p -m 700 "$XDG_RUNTIME_DIR/jarvis"
exec "$HOME_DIR/.jarvis-os/venv/bin/python" "$HOME_DIR/.jarvis-os/jarvisd_linux.py"
LAUNCH_EOF
sudo chmod 755 /usr/local/bin/jarvisd-launch

# System template unit: PID 1 enforces BOTH cgroup BPF IPAddressDeny AND Group=jarvis-uinput!
cat <<'UNIT_EOF' | sudo tee /etc/systemd/system/jarvisd@.service >/dev/null
[Unit]
Description=JARVIS OS Double Air-Gapped Spatial Gesture Daemon (UID %i)
BindsTo=user@%i.service
After=user@%i.service nftables.service

[Service]
Type=simple
User=%i
Group=jarvis-uinput
SupplementaryGroups=video audio
ExecStart=/usr/local/bin/jarvisd-launch
Restart=on-failure
RestartSec=2
Nice=5
Environment=OMP_NUM_THREADS=2
Environment=OPENBLAS_NUM_THREADS=1
Environment=OPENCV_LOG_LEVEL=ERROR
IPAccounting=yes
IPAddressDeny=any
IPAddressAllow=localhost 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16
RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6
NoNewPrivileges=yes
LockPersonality=yes
RestrictSUIDSGID=yes
RestrictRealtime=yes
PrivateTmp=yes
UMask=0077

[Install]
WantedBy=user@%i.service
UNIT_EOF

# Polkit rule allowing wheel users to manage their own jarvisd@<uid>.service cleanly
sudo mkdir -p /etc/polkit-1/rules.d
cat <<'POLKIT_EOF' | sudo tee /etc/polkit-1/rules.d/60-jarvisd-service.rules >/dev/null
polkit.addRule(function(action, subject) {
    if (action.id == "org.freedesktop.systemd1.manage-units" &&
        /^jarvisd@[0-9]+\.service$/.test(action.lookup("unit")) &&
        subject.isInGroup("wheel")) {
        return polkit.Result.YES;
    }
});
POLKIT_EOF

# Ensure nftables air-gap rule uses numeric GID of jarvis-uinput
GID_UINPUT="$(getent group jarvis-uinput | cut -d: -f3 || true)"
if [[ -n "$GID_UINPUT" && -f /etc/nftables.conf ]]; then
  sudo sed -i "s|meta skgid \"jarvis-uinput\"|meta skgid ${GID_UINPUT}|g" /etc/nftables.conf
  sudo nft -c -f /etc/nftables.conf && sudo systemctl reload-or-restart nftables.service || true
fi

sudo systemctl daemon-reload
sudo systemctl enable --now "jarvisd@${MY_UID}.service"

echo "[3/7] Installing Event-Driven Sway Streamer, UI Prefs & Live USBGuard Watcher..."
cat <<'SWAY_EV_EOF' > "$BIN_DIR/jarvis-sway-events"
#!/usr/bin/env python3
"""
JARVIS OS v7.4 - Event-Driven Sway State Streamer (Zero-Polling!)
Subscribes to `swaymsg -m -t subscribe '["window","workspace","shutdown"]'`
and prints one compact JSON line immediately on startup and whenever Sway
workspaces or windows change. Zero idle CPU, 0 ms UI update latency.
"""
import json
import os
import select
import shutil
import subprocess
import sys
import time


def friendly_label(app_id, title):
    if title == "JARVIS OS PREVIEW":
        return "Cam HUD"
    short = (app_id.split(".")[-1] if app_id else "").lower().strip()
    mapping = {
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
    if short in mapping:
        return mapping[short]
    if short:
        return short[:1].upper() + short[1:11]
    return (title or "Window")[:11]


def query_json(args):
    try:
        out = subprocess.check_output(["swaymsg", "-t", *args], stderr=subprocess.DEVNULL, text=True, timeout=1.5)
        return json.loads(out)
    except Exception:
        return None


def build_snapshot():
    ws_raw = query_json(["get_workspaces"]) or []
    ws_map = {}
    for w in ws_raw:
        num = w.get("num")
        if isinstance(num, int):
            ws_map[num] = bool(w.get("focused"))
    workspaces = [{"num": n, "focused": bool(ws_map.get(n, False)), "exists": (n in ws_map)} for n in range(1, 6)]

    tree = query_json(["get_tree"]) or {}
    focused_win = ""
    vis_count = 0
    rids = set()
    wins = []

    def walk(node, ws_name=None, ws_focused=False):
        nonlocal focused_win, vis_count
        ntype = node.get("type")
        if ntype == "workspace":
            ws_name = node.get("name") or ""
            ws_focused = bool(node.get("focused"))
        pid = node.get("pid")
        if pid is not None and ntype in ("con", "floating_con"):
            app_raw = node.get("app_id") or (node.get("window_properties") or {}).get("class") or ""
            title = node.get("name") or "Window"
            app_low = str(app_raw).lower().strip()
            if app_low:
                rids.add(app_low)
            is_foc = bool(node.get("focused"))
            if is_foc and not focused_win:
                focused_win = str(app_raw or title)[:18]
            if ws_focused and ws_name != "__i3_scratch":
                vis_count += 1
            wins.append({
                "id": node.get("id", 0),
                "app": app_low,
                "label": friendly_label(app_raw, title),
                "title": str(title)[:32],
                "focused": is_foc,
                "minimized": (ws_name == "__i3_scratch"),
                "ws": ws_name or "",
            })
        for child in node.get("nodes") or []:
            walk(child, ws_name, ws_focused)
        for child in node.get("floating_nodes") or []:
            walk(child, ws_name, ws_focused)

    walk(tree)
    wins.sort(key=lambda w: (w["minimized"], w["id"]))
    return {
        "workspaces": workspaces,
        "win": focused_win,
        "vis": vis_count,
        "rids": sorted(rids),
        "wins": wins[:8],
    }


def emit():
    snap = build_snapshot()
    sys.stdout.write(json.dumps(snap, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def main():
    if "--once" in sys.argv:
        emit()
        return
    if not shutil.which("swaymsg"):
        emit()
        return
    while True:
        emit()
        try:
            proc = subprocess.Popen(
                ["swaymsg", "-m", "-t", "subscribe", '["window","workspace","shutdown"]'],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                bufsize=1,
            )
            fd = proc.stdout.fileno()
            while True:
                line = proc.stdout.readline()
                if not line:
                    break
                deadline = time.monotonic() + 0.045
                while True:
                    rem = deadline - time.monotonic()
                    if rem <= 0:
                        break
                    ready, _, _ = select.select([fd], [], [], rem)
                    if not ready:
                        break
                    extra = proc.stdout.readline()
                    if not extra:
                        break
                emit()
            proc.wait()
        except Exception:
            pass
        time.sleep(1.5)


if __name__ == "__main__":
    main()
SWAY_EV_EOF
chmod +x "$BIN_DIR/jarvis-sway-events"

cat <<'UI_PREFS_EOF' > "$BIN_DIR/jarvis-ui-prefs"
#!/usr/bin/env python3
"""Persists JARVIS OS UI preferences cleanly in ~/.config/jarvis/ui.json."""
import json
import os
import sys

CFG = os.path.expanduser("~/.config/jarvis/ui.json")
DEFAULTS = {
    "showDesktopApps": True,
    "showCoreDisk": True,
    "useHoloIcons": True,
    "chimesEnabled": True,
}


def load_prefs():
    data = dict(DEFAULTS)
    if os.path.isfile(CFG):
        try:
            raw = json.load(open(CFG, "r", encoding="utf-8"))
            if isinstance(raw, dict):
                for k in DEFAULTS:
                    if k in raw:
                        data[k] = bool(raw[k])
        except Exception:
            pass
    return data


def save_prefs(data):
    os.makedirs(os.path.dirname(CFG), exist_ok=True)
    tmp = CFG + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)
    os.replace(tmp, CFG)


def main():
    op = sys.argv[1] if len(sys.argv) > 1 else "get"
    prefs = load_prefs()
    if op == "get":
        if not os.path.isfile(CFG):
            save_prefs(prefs)
        print(json.dumps(prefs))
    elif op == "set" and len(sys.argv) >= 4:
        key = sys.argv[2]
        val = sys.argv[3].strip().lower() in ("1", "true", "yes", "on")
        if key in DEFAULTS:
            prefs[key] = val
            save_prefs(prefs)
        print(json.dumps(prefs))
    elif op == "init":
        if not os.path.isfile(CFG):
            save_prefs(prefs)


if __name__ == "__main__":
    main()
UI_PREFS_EOF
chmod +x "$BIN_DIR/jarvis-ui-prefs"
"$BIN_DIR/jarvis-ui-prefs" init

cat <<'USB_WATCH_EOF' > "$BIN_DIR/jarvis-usb-watcher"
#!/usr/bin/env python3
"""
JARVIS OS v7.4 - Event-Driven Live USBGuard Popup Watcher
Watches `usbguard watch` in real time. Whenever an unknown USB device is
blocked (or rejected), immediately emits a single-line JSON alert on stdout
for Quickshell's Spatial Luxury USB Authorization Popup AND sends a fallback
desktop notification for fullscreen apps.
"""
import json
import re
import shutil
import subprocess
import sys
import time


def parse_watch_line(line):
    s = line.strip()
    if not s or "[device]" not in s:
        return None
    m_id = re.search(r"\bid=(\d+)\b", s)
    m_tgt = re.search(r"\btarget=(allow|block|reject)\b", s, re.IGNORECASE)
    m_ev = re.search(r"\bevent=([A-Za-z]+)\b", s)
    if not m_id or not m_tgt:
        return None
    did = m_id.group(1)
    tgt = m_tgt.group(1).lower()
    ev = m_ev.group(1).lower() if m_ev else ""

    if ev == "remove":
        return {"action": "dismiss", "id": did}
    if tgt in ("block", "reject"):
        nm_m = re.search(r'name\s+"([^"]*)"', s)
        uid_m = re.search(r'\bid\s+([0-9a-fA-F]{4}:[0-9a-fA-F]{4})\b', s)
        usbid = uid_m.group(1) if uid_m else "unknown"
        name = (nm_m.group(1).strip() if nm_m else "") or f"USB Device ({usbid})"
        return {"action": "blocked", "id": did, "usbid": usbid, "name": name[:36]}
    if tgt == "allow":
        return {"action": "dismiss", "id": did}
    return None


def notify_blocked(name, usbid):
    if shutil.which("notify-send"):
        subprocess.Popen(
            ["notify-send", "-u", "critical", "-t", "5000", "-a", "JARVIS USBGuard",
             "Unknown USB Blocked", f"{name} ({usbid}) — Authorize in HUD popup or Control Center."],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )


def main():
    if "--selftest" in sys.argv:
        sample1 = '[device] PresenceChanged: id=14 event=Insert target=block device_rule=block id 0781:5581 serial "123" name "SanDisk Ultra"'
        assert parse_watch_line(sample1) == {"action": "blocked", "id": "14", "usbid": "0781:5581", "name": "SanDisk Ultra"}
        print("USB_WATCHER SELFTEST PASSED")
        return

    if not shutil.which("usbguard"):
        return

    last_alert = {}
    while True:
        try:
            proc = subprocess.Popen(
                ["usbguard", "watch"],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
                text=True,
                bufsize=1,
            )
            for line in proc.stdout:
                evt = parse_watch_line(line)
                if not evt:
                    continue
                now = time.monotonic()
                if evt["action"] == "blocked":
                    if now - last_alert.get(evt["id"], 0.0) < 1.5:
                        continue
                    last_alert[evt["id"]] = now
                    notify_blocked(evt["name"], evt["usbid"])
                sys.stdout.write(json.dumps(evt, separators=(",", ":")) + "\n")
                sys.stdout.flush()
            proc.wait()
        except Exception:
            pass
        time.sleep(3.0)


if __name__ == "__main__":
    main()
USB_WATCH_EOF
chmod +x "$BIN_DIR/jarvis-usb-watcher"

cat <<'SPY_V74_EOF' > "$BIN_DIR/jarvis-spy-watchdog"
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

    aa_on = False
    try:
        lsm = open("/sys/kernel/security/lsm", "r", encoding="utf-8", errors="ignore").read()
        aa_on = ("apparmor" in lsm)
    except Exception:
        pass

    ug_on = False
    try:
        r = subprocess.run(["systemctl", "is-active", "usbguard.service"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        ug_on = (r.returncode == 0)
    except Exception:
        pass

    airgap_on = False
    try:
        unit = f"jarvisd@{os.getuid()}.service"
        r1 = subprocess.run(["systemctl", "is-active", unit], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if r1.returncode == 0:
            props = subprocess.check_output(
                ["systemctl", "show", "-p", "IPAddressDeny,Group", unit],
                stderr=subprocess.DEVNULL, text=True, timeout=1.5
            )
            if "IPAddressDeny=any" in props and "Group=jarvis-uinput" in props:
                airgap_on = True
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
SPY_V74_EOF
chmod +x "$BIN_DIR/jarvis-spy-watchdog"

echo "[4/7] Updating 1-click jarvis-repair to restart jarvisd@${MY_UID}.service..."
if [[ -f "$BIN_DIR/jarvis-repair" ]]; then
  sed -i 's|systemctl --user restart jarvisd\.service|systemctl restart "jarvisd@$(id -u).service"|g' "$BIN_DIR/jarvis-repair"
fi

echo "[5/7] Patching Quickshell v7 HUD (Event-Driven Sway + ui.json + Live USBGuard Popup)..."
if [[ -f "$QS_DIR/shell.qml" ]]; then
  cp "$QS_DIR/shell.qml" "$QS_DIR/shell.qml.bak-pre-v74"
  python3 - <<'QML_V74_EOF'
import os, re

qml_path = os.path.expanduser('~/.config/quickshell/jarvis/shell.qml')
src = open(qml_path, 'r', encoding='utf-8').read()

if 'property bool secAirGap' not in src:
    src = src.replace(
        '    property bool secUsbGuard: false',
        '    property bool secUsbGuard: false\n    property bool secAirGap: false',
        1,
    )
if 'property bool usbPopupVisible' not in src:
    src = src.replace(
        '    property var usbDevices: []',
        '    property var usbDevices: []\n    property bool usbPopupVisible: false\n    property string usbPopupId: ""\n    property string usbPopupName: ""\n    property string usbPopupUsbId: ""',
        1,
    )
if 'property bool showCoreDisk' not in src:
    src = src.replace(
        '    property bool showDesktopApps: true',
        '    property bool showDesktopApps: true\n    property bool showCoreDisk: true',
        1,
    )

src = src.replace(
    '(secUsbGuard ? 1 : 0) + (secDotDns ? 1 : 0) + (secMacRand ? 1 : 0)',
    '(secUsbGuard ? 1 : 0) + (secDotDns ? 1 : 0) + (secMacRand ? 1 : 0) + (secAirGap ? 1 : 0)',
    1,
)
src = src.replace('"/6 Active"', '"/7 Active"')
src = src.replace('root.activeShieldCount >= 5', 'root.activeShieldCount >= 6')

if 'root.secAirGap' not in src:
    src = src.replace(
        'root.secUsbGuard = Boolean(d.posture.usbguard);',
        'root.secUsbGuard = Boolean(d.posture.usbguard);\n                        if (d.posture.airgap !== undefined) root.secAirGap = Boolean(d.posture.airgap);',
        1,
    )

ui_prefs_qml = '    function saveUiPref(key, val) {\n        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-ui-prefs", "set", key, val ? "true" : "false"]);\n    }\n\n    FileView {\n        id: uiPrefsFile\n        path: Quickshell.env("HOME") + "/.config/jarvis/ui.json"\n        onLoaded: {\n            try {\n                const d = JSON.parse(uiPrefsFile.text());\n                if (d.showDesktopApps !== undefined) root.showDesktopApps = Boolean(d.showDesktopApps);\n                if (d.showCoreDisk !== undefined) root.showCoreDisk = Boolean(d.showCoreDisk);\n                if (d.useHoloIcons !== undefined) root.useHoloIcons = Boolean(d.useHoloIcons);\n                if (d.chimesEnabled !== undefined) root.chimesEnabled = Boolean(d.chimesEnabled);\n            } catch (err) {}\n        }\n    }\n'
if 'id: uiPrefsFile' not in src:
    anchor_fv = '    // ---- FileView Pollers ----'
    assert anchor_fv in src, 'Expected FileView Pollers anchor'
    src = src.replace(anchor_fv, ui_prefs_qml + '\n' + anchor_fv, 1)

src = src.replace(
    'onClicked: root.showDesktopApps = !root.showDesktopApps',
    'onClicked: { root.showDesktopApps = !root.showDesktopApps; root.saveUiPref("showDesktopApps", root.showDesktopApps); }',
)
src = src.replace(
    'onClicked: root.showCoreDisk = !root.showCoreDisk',
    'onClicked: { root.showCoreDisk = !root.showCoreDisk; root.saveUiPref("showCoreDisk", root.showCoreDisk); }',
)
src = src.replace(
    'onClicked: root.useHoloIcons = !root.useHoloIcons',
    'onClicked: { root.useHoloIcons = !root.useHoloIcons; root.saveUiPref("useHoloIcons", root.useHoloIcons); }',
)
src = src.replace(
    'root.chimesEnabled = !root.chimesEnabled; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound"',
    'root.chimesEnabled = !root.chimesEnabled; root.saveUiPref("chimesEnabled", root.chimesEnabled); root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound"',
)

old_vault_btn = '                                    Rectangle {\n                                        width: parent.width; height: 32; radius: 16\n                                        color: root.vaultMounted ? "#2434D399" : "#1838E8FF"'
airgap_bar = '                                    Rectangle {\n                                        width: parent.width; height: 24; radius: 12\n                                        color: root.secAirGap ? "#1C34D399" : "#14F5B942"\n                                        Text {\n                                            anchors.centerIn: parent\n                                            text: root.secAirGap ? "✓  Vision Air-Gap: Kernel BPF + nftables Active" : "○  Vision Air-Gap: Inactive (restart jarvisd)"\n                                            color: root.secAirGap ? root.colGreen : root.colGold\n                                            font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.Medium\n                                        }\n                                    }\n\n                                    Rectangle {\n                                        width: parent.width; height: 32; radius: 16\n                                        color: root.vaultMounted ? "#2434D399" : "#1838E8FF"'
if 'Vision Air-Gap:' not in src and old_vault_btn in src:
    src = src.replace(old_vault_btn, airgap_bar, 1)

ev_block = '    // ---- Event-Driven Sway Subscription (Zero Polling, 0 ms Latency!) ----\n    Process {\n        id: swayEventProc\n        running: true\n        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-sway-events"]\n        stdout: SplitParser {\n            onRead: data => {\n                try {\n                    const sw = JSON.parse(data.trim());\n                    if (Array.isArray(sw.workspaces)) root.workspaces = sw.workspaces;\n                    root.activeWin = sw.win ? String(sw.win).slice(0, 18) : "";\n                    root.hasVisibleWindows = (parseInt(sw.vis, 10) || 0) > 0;\n                    if (Array.isArray(sw.rids)) root.runningIds = sw.rids;\n                    if (Array.isArray(sw.wins)) root.openWindows = sw.wins;\n                } catch (err) {}\n            }\n        }\n    }\n\n    // ---- Event-Driven Live USBGuard Authorization Popup Stream ----\n    Process {\n        id: usbWatchProc\n        running: true\n        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-usb-watcher"]\n        stdout: SplitParser {\n            onRead: data => {\n                try {\n                    const ev = JSON.parse(data.trim());\n                    if (ev.action === "blocked") {\n                        root.usbPopupId = String(ev.id || "");\n                        root.usbPopupName = String(ev.name || "Unknown USB Device");\n                        root.usbPopupUsbId = String(ev.usbid || "");\n                        root.usbPopupVisible = true;\n                        root.refreshUsbGuard();\n                        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "estop"]);\n                    } else if (ev.action === "dismiss" && String(ev.id || "") === root.usbPopupId) {\n                        root.usbPopupVisible = false;\n                        root.refreshUsbGuard();\n                    }\n                } catch (err) {}\n            }\n        }\n    }\n\n    // ---- Ultra-Light 4s Telemetry Poller (CPU, RAM, Vol, Battery ONLY — Zero Sway/Python!) ----\n    Process {\n        id: statProc\n        command: [\n            "sh", "-c",\n            "cpu=$(awk \'/^cpu /{u=$2+$4; t=$2+$4+$5; printf \\"%d\\", (t>0 ? u*100/t : 0)}\' /proc/stat 2>/dev/null || echo 0); " +\n            "ram=$(free 2>/dev/null | awk \'/Mem:/{printf \\"%d\\", $3*100/$2}\' || echo 0); " +\n            "vol=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || echo \'Volume: 0.50\'); " +\n            "bat_cap=\'\'; bat_st=\'\'; for b in /sys/class/power_supply/BAT*; do if [ -r \\"$b/capacity\\" ]; then bat_cap=$(cat \\"$b/capacity\\"); bat_st=$(cat \\"$b/status\\" 2>/dev/null); break; fi; done; " +\n            "printf \'%s|%s|%s|%s|%s\' \\"$cpu\\" \\"$ram\\" \\"$vol\\" \\"$bat_cap\\" \\"$bat_st\\""\n        ]\n        stdout: StdioCollector {\n            onStreamFinished: {\n                const parts = this.text.trim().split("|");\n                if (parts.length >= 5) {\n                    const c = parseInt(parts[0], 10);\n                    const rm = parseInt(parts[1], 10);\n                    if (!isNaN(c)) root.cpuPct = Math.max(0, Math.min(100, c));\n                    if (!isNaN(rm)) root.ramPct = Math.max(0, Math.min(100, rm));\n                    if (!volApplyTimer.running) {\n                        const vtxt = parts[2];\n                        root.volMuted = vtxt.indexOf("MUTED") !== -1;\n                        const m = vtxt.match(/([0-9]+\\.[0-9]+)/);\n                        if (m) root.volPct = Math.min(100, Math.round(parseFloat(m[1]) * 100));\n                    }\n                    if (parts[3] && parts[3].length > 0) {\n                        root.hasBattery = true;\n                        root.batPct = Math.max(0, Math.min(100, parseInt(parts[3], 10) || 0));\n                        root.batStatus = parts[4] || "";\n                    } else root.hasBattery = false;\n                }\n            }\n        }\n    }\n    Timer { interval: 4000; running: true; repeat: true; triggeredOnStart: true; onTriggered: { if (!statProc.running) statProc.running = true; } }'
if 'id: swayEventProc' not in src:
    pat_v73 = re.compile(r'    // ---- Turbo Zero-Python System Poller.*?Timer \{ interval: 1600;[^\n]*\}', re.S)
    pat_v70 = re.compile(r'    // ---- System Poller.*?Timer \{ interval: 750;[^\n]*\}', re.S)
    if pat_v73.search(src):
        src = pat_v73.sub(lambda _: ev_block, src, count=1)
    elif pat_v70.search(src):
        src = pat_v70.sub(lambda _: ev_block, src, count=1)
    else:
        raise RuntimeError('Could not locate sysProc block in shell.qml')

usb_win = '    // ========================================================================\n    // 8B) LIVE USBGUARD AUTHORIZATION POPUP (Spatial Luxury BadUSB Toast)\n    // ========================================================================\n    Variants {\n        model: Quickshell.screens\n\n        PanelWindow {\n            required property var modelData\n            screen: modelData\n            anchors { top: true; right: true }\n            margins { top: 58; right: 18 }\n            implicitWidth: 368\n            implicitHeight: usbPopCol.implicitHeight + 36\n            visible: root.usbPopupVisible\n            WlrLayershell.layer: WlrLayer.Overlay\n            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None\n            exclusionMode: ExclusionMode.Ignore\n            color: "transparent"\n\n            Rectangle {\n                anchors.fill: parent\n                radius: 22\n                color: "#F20B111C"\n                border.color: "#99F5B942"\n                border.width: 1.4\n\n                Column {\n                    id: usbPopCol\n                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top\n                    anchors.margins: 18\n                    spacing: 11\n\n                    RowLayout {\n                        width: parent.width\n                        Row {\n                            spacing: 8\n                            Rectangle { width: 8; height: 8; radius: 4; anchors.verticalCenter: parent.verticalCenter; color: root.colGold }\n                            Text { text: "Unknown USB Blocked"; color: root.colGold; font.family: root.uiFont; font.pixelSize: 13; font.weight: Font.DemiBold }\n                        }\n                        Item { Layout.fillWidth: true }\n                        Rectangle {\n                            width: 24; height: 24; radius: 12; color: "#14FFFFFF"\n                            Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 10 }\n                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.usbPopupVisible = false }\n                        }\n                    }\n\n                    Column {\n                        width: parent.width; spacing: 2\n                        Text { width: parent.width; elide: Text.ElideRight; text: root.usbPopupName; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 13; font.weight: Font.DemiBold }\n                        Text { text: "USB ID " + root.usbPopupUsbId + "  ·  Blocked by USBGuard BadUSB Shield"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10 }\n                    }\n\n                    RowLayout {\n                        width: parent.width; spacing: 8\n\n                        Rectangle {\n                            Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 17\n                            color: "#2238E8FF"; border.color: "#5538E8FF"\n                            Text { anchors.centerIn: parent; text: "Allow Once"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }\n                            MouseArea {\n                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor\n                                onClicked: {\n                                    root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "allow", root.usbPopupId]);\n                                    root.usbPopupVisible = false;\n                                }\n                            }\n                        }\n\n                        Rectangle {\n                            Layout.fillWidth: true; Layout.preferredHeight: 34; radius: 17\n                            color: "#2434D399"; border.color: "#5534D399"\n                            Text { anchors.centerIn: parent; text: "Trust Forever"; color: root.colGreen; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }\n                            MouseArea {\n                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor\n                                onClicked: {\n                                    root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "trust", root.usbPopupId]);\n                                    root.usbPopupVisible = false;\n                                }\n                            }\n                        }\n\n                        Rectangle {\n                            Layout.preferredWidth: 74; Layout.preferredHeight: 34; radius: 17\n                            color: "#24F43F5E"\n                            Text { anchors.centerIn: parent; text: "Block"; color: "#FDA4AF"; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }\n                            MouseArea {\n                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor\n                                onClicked: { root.usbPopupVisible = false; }\n                            }\n                        }\n                    }\n                }\n            }\n        }\n    }'
if '8B) LIVE USBGUARD AUTHORIZATION POPUP' not in src:
    idx_last = src.rfind('}')
    assert idx_last != -1
    src = src[:idx_last] + '\n' + usb_win + '\n}\n'

with open(qml_path, 'w', encoding='utf-8') as f:
    f.write(src)
print('      Patched shell.qml cleanly for v7.4 (Event-Driven Sway + ui.json + Live USBGuard Popup + Air-Gap).')
QML_V74_EOF
fi

echo "[6/7] Adding Laptop Touchpad & Hardware Media/Brightness Keys to Sway..."
SWAY_CFG="$HOME/.config/sway/config"
if [[ -f "$SWAY_CFG" ]]; then
  if ! grep -q "JARVIS v7.4 HARDWARE INPUT" "$SWAY_CFG"; then
    cat <<'SWAY_HW_EOF' >> "$SWAY_CFG"

# === JARVIS v7.4 HARDWARE INPUT & MEDIA KEYS ===
input "type:touchpad" {
    tap enabled
    natural_scroll enabled
    dwt enabled
    middle_emulation enabled
    drag_lock enabled
}

bindsym --locked XF86AudioRaiseVolume exec wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+
bindsym --locked XF86AudioLowerVolume exec wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-
bindsym --locked XF86AudioMute exec wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle
bindsym --locked XF86AudioMicMute exec wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle
bindsym --locked XF86AudioPlay exec playerctl play-pause
bindsym --locked XF86AudioNext exec playerctl next
bindsym --locked XF86AudioPrev exec playerctl previous
bindsym --locked XF86MonBrightnessUp exec brightnessctl set +10%
bindsym --locked XF86MonBrightnessDown exec brightnessctl set 10%-
bindsym Print exec $HOME/.local/bin/jarvis-screenshot region
bindsym Shift+Print exec $HOME/.local/bin/jarvis-screenshot full
SWAY_HW_EOF
    echo "      Added laptop touchpad & XF86 media/brightness bindings to Sway."
  else
    echo "      (Laptop touchpad & media key block already present in Sway config)"
  fi
fi

echo "[7/7] Reloading Sway & Quickshell live..."
if [[ -n "${SWAYSOCK:-}" ]]; then
  pkill -x jarvis-sway-events 2>/dev/null || true
  pkill -x jarvis-usb-watcher 2>/dev/null || true
  pkill -x quickshell 2>/dev/null || true
  sleep 0.25
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v7.4 // PUBLIC FOUNDATION APPLIED!"
echo "  * Kernel Air-Gap RESTORED & DOUBLED (cgroup BPF + nftables)"
echo "    running under jarvisd@${MY_UID}.service (Group=jarvis-uinput)"
echo "  * Event-driven Sway subscriptions (0 ms response, 0% idle CPU)"
echo "  * UI toggles now persist in ~/.config/jarvis/ui.json"
echo "  * Live Spatial Luxury USBGuard popup on unknown USB insert"
echo "  * Laptop touchpad (tap, natural scroll, dwt) & XF86 keys active"
echo "=============================================================="
