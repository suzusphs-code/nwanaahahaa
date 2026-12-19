#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS - EndeavourOS / Arch Linux Full OS Transformation Installer
#
# Turns a fresh EndeavourOS install into a custom Wayland gesture-first OS:
#   * Custom "JARVIS OS" Wayland session (Sway + Waybar + Wofi + Mako + Foot)
#   * Kernel /dev/uinput virtual mouse & keyboard permissions (no sudo needed)
#   * Native jarvisd_linux.py + jarvisctl CLI + systemd user service
#   * Procedural Stark/JARVIS HUD wallpaper + dark cyan holographic theme
#
# Run AFTER installing EndeavourOS to disk (not inside the Live ISO!):
#   chmod +x install_jarvis_os.sh
#   ./install_jarvis_os.sh
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
JARVIS_HOME="$HOME/.jarvis-os"
JARVIS_DATA="$HOME/.local/share/jarvis"
JARVIS_CFG="$HOME/.config/jarvis"
BIN_DIR="$HOME/.local/bin"

echo ""
echo "=========================================================="
echo "   J.A.R.V.I.S  O S  //  LINUX TRANSFORMATION INSTALLER   "
echo "=========================================================="
echo ""

# Warn if running inside the EndeavourOS Live ISO
if [[ "$USER" == "liveuser" ]] || mount | grep -q "airootfs"; then
  echo "[!] WARNING: You appear to be inside the EndeavourOS Live ISO!"
  echo "    Changes made here will be wiped when you reboot."
  echo "    Click the purple 'Install System' icon first, install to disk,"
  echo "    remove the ISO, reboot into your installed user, and run this again."
  read -rp "Continue anyway for testing? (y/N): " yn
  [[ "${yn,,}" == "y" ]] || exit 1
fi

if [[ ! -f "$SCRIPT_DIR/jarvisd_linux.py" || ! -f "$SCRIPT_DIR/jarvisctl.py" ]]; then
  echo "[!] Put install_jarvis_os.sh, jarvisd_linux.py, and jarvisctl.py in the SAME folder first."
  exit 1
fi

echo "[1/7] Installing JARVIS OS Wayland shell & system packages..."
sudo pacman -Syu --noconfirm --needed \
  sway swaybg waybar wofi mako foot grim slurp wl-clipboard \
  brightnessctl playerctl libnotify jq curl git \
  python python-pip ttf-jetbrains-mono-nerd fastfetch \
  pipewire wireplumber

echo "[2/7] Configuring Linux kernel /dev/uinput & hardware permissions..."
sudo modprobe uinput || true
echo "uinput" | sudo tee /etc/modules-load.d/jarvis-uinput.conf >/dev/null
cat <<'EOF' | sudo tee /etc/udev/rules.d/99-jarvis-uinput.rules >/dev/null
KERNEL=="uinput", MODE="0660", GROUP="input", OPTIONS+="static_node=uinput"
EOF
sudo usermod -aG input,video "$USER"
sudo udevadm control --reload-rules && sudo udevadm trigger

echo "[3/7] Creating Python venv & installing MediaPipe + OpenCV + evdev..."
mkdir -p "$JARVIS_HOME" "$JARVIS_DATA" "$JARVIS_CFG" "$BIN_DIR"
if [[ ! -d "$JARVIS_HOME/venv" ]]; then
  python3 -m venv "$JARVIS_HOME/venv"
fi
"$JARVIS_HOME/venv/bin/pip" install --upgrade pip wheel
"$JARVIS_HOME/venv/bin/pip" install opencv-python numpy mediapipe evdev

MODEL_FILE="$JARVIS_DATA/hand_landmarker.task"
if [[ ! -f "$MODEL_FILE" ]]; then
  echo "      Downloading MediaPipe hand_landmarker.task (~8 MB)..."
  curl -fsSL "https://storage.googleapis.com/mediapipe-models/hand_landmarker/hand_landmarker/float16/latest/hand_landmarker.task" \
    -o "$MODEL_FILE"
fi

echo "[4/7] Installing jarvisd_linux.py, jarvisctl, and procedural HUD wallpaper..."
cp "$SCRIPT_DIR/jarvisd_linux.py" "$JARVIS_HOME/jarvisd_linux.py"
cp "$SCRIPT_DIR/jarvisctl.py" "$JARVIS_HOME/jarvisctl.py"
chmod +x "$JARVIS_HOME/jarvisd_linux.py" "$JARVIS_HOME/jarvisctl.py"

cat <<EOF > "$BIN_DIR/jarvisd"
#!/usr/bin/env bash
exec "$JARVIS_HOME/venv/bin/python" "$JARVIS_HOME/jarvisd_linux.py" "\$@"
EOF
cat <<EOF > "$BIN_DIR/jarvisctl"
#!/usr/bin/env bash
exec "$JARVIS_HOME/venv/bin/python" "$JARVIS_HOME/jarvisctl.py" "\$@"
EOF
chmod +x "$BIN_DIR/jarvisd" "$BIN_DIR/jarvisctl"

# Generate procedural Stark/JARVIS HUD wallpaper (1920x1080)
"$JARVIS_HOME/venv/bin/python" - <<PYEOF
import math, os
import cv2
import numpy as np

W, H = 1920, 1080
img = np.zeros((H, W, 3), dtype=np.uint8)
# Deep space-navy radial gradient
yy, xx = np.mgrid[0:H, 0:W]
cx, cy = W // 2, H // 2
dist = np.sqrt(((xx - cx) / 960.0) ** 2 + ((yy - cy) / 540.0) ** 2)
glow = np.clip(1.0 - dist * 0.72, 0.0, 1.0)
img[:, :, 0] = (14 + 34 * glow).astype(np.uint8)   # B
img[:, :, 1] = (10 + 18 * glow).astype(np.uint8)   # G
img[:, :, 2] = (6 + 8 * glow).astype(np.uint8)     # R

# Subtle tactical grid
for x in range(0, W, 60):
    cv2.line(img, (x, 0), (x, H), (28, 22, 10), 1)
for y in range(0, H, 60):
    cv2.line(img, (0, y), (W, y), (28, 22, 10), 1)

# Arc HUD rings
cyan = (255, 220, 0)
dim = (110, 90, 10)
amber = (0, 175, 255)
cv2.circle(img, (cx, cy), 270, dim, 1, cv2.LINE_AA)
cv2.circle(img, (cx, cy), 220, cyan, 2, cv2.LINE_AA)
cv2.circle(img, (cx, cy), 175, dim, 1, cv2.LINE_AA)
cv2.circle(img, (cx, cy), 120, amber, 1, cv2.LINE_AA)
for deg in range(0, 360, 15):
    rad = math.radians(deg)
    r1 = 228 if deg % 45 == 0 else 238
    r2 = 258
    cv2.line(img, (int(cx + r1 * math.cos(rad)), int(cy + r1 * math.sin(rad))),
             (int(cx + r2 * math.cos(rad)), int(cy + r2 * math.sin(rad))),
             cyan if deg % 45 == 0 else dim, 2 if deg % 45 == 0 else 1, cv2.LINE_AA)
for start_a, end_a, r, col, th in ((20, 110, 295, cyan, 3), (160, 250, 295, amber, 2), (285, 345, 295, cyan, 3)):
    cv2.ellipse(img, (cx, cy), (r, r), 0, start_a, end_a, col, th, cv2.LINE_AA)

cv2.putText(img, "J . A . R . V . I . S   O S", (cx - 195, cy + 8),
            cv2.FONT_HERSHEY_SIMPLEX, 0.95, cyan, 2, cv2.LINE_AA)
cv2.putText(img, "SPATIAL GESTURE KERNEL  //  READY", (cx - 165, cy + 42),
            cv2.FONT_HERSHEY_SIMPLEX, 0.48, amber, 1, cv2.LINE_AA)

out = os.path.expanduser("~/.local/share/jarvis/wallpaper.png")
cv2.imwrite(out, img)
print("      Saved HUD wallpaper:", out)
PYEOF

echo "[5/7] Writing JARVIS OS shell configs (Sway, Waybar, Wofi, Mako, Foot)..."
mkdir -p "$HOME/.config/sway" "$HOME/.config/waybar" "$HOME/.config/wofi" \
         "$HOME/.config/mako" "$HOME/.config/foot" "$HOME/.config/systemd/user"

# --- Sway Compositor Config ---
cat <<'EOF' > "$HOME/.config/sway/config"
# ==================== JARVIS OS // SWAY COMPOSITOR ====================
set $mod Mod4
set $term foot
set $menu wofi --show drun --prompt "JARVIS LAUNCH //"

# Stark HUD Appearance (zero clunky titlebars, neon cyan active border)
default_border pixel 2
default_floating_border pixel 2
gaps inner 10
gaps outer 6
smart_gaps off

# class                 border    bg        text      indicator child_border
client.focused          #00dcff   #081421   #e6fbff   #ffbe00   #00dcff
client.focused_inactive #15364a   #060d16   #7fa8b8   #15364a   #15364a
client.unfocused        #0e2433   #050a12   #5a7d8c   #0e2433   #0e2433
client.urgent           #ff3c3c   #2a0a0a   #ffffff   #ff3c3c   #ff3c3c

output * bg ~/.local/share/jarvis/wallpaper.png fill

# Core App & OS Keybinds
bindsym $mod+Return exec $term
bindsym $mod+space exec $menu
bindsym $mod+q kill
bindsym $mod+f fullscreen toggle
bindsym $mod+Shift+space floating toggle
bindsym $mod+Shift+r reload
bindsym $mod+Shift+e exec swaynag -t warning -m 'Exit JARVIS OS session?' -B 'Yes, exit' 'swaymsg exit'

# Direct JARVIS Gesture Daemon Controls
bindsym $mod+j exec ~/.local/bin/jarvisctl toggle
bindsym $mod+p exec ~/.local/bin/jarvisctl preview
bindsym $mod+e exec ~/.local/bin/jarvisctl stop
bindsym $mod+g exec ~/.local/bin/jarvisctl profile
bindsym $mod+equal exec ~/.local/bin/jarvisctl faster
bindsym $mod+minus exec ~/.local/bin/jarvisctl slower

# Focus & Workspaces
bindsym $mod+Left focus left
bindsym $mod+Right focus right
bindsym $mod+Up focus up
bindsym $mod+Down focus down
bindsym $mod+Shift+Left move left
bindsym $mod+Shift+Right move right
bindsym $mod+Shift+Up move up
bindsym $mod+Shift+Down move down

bindsym $mod+1 workspace number 1
bindsym $mod+2 workspace number 2
bindsym $mod+3 workspace number 3
bindsym $mod+4 workspace number 4
bindsym $mod+5 workspace number 5
bindsym $mod+Shift+1 move container to workspace number 1
bindsym $mod+Shift+2 move container to workspace number 2
bindsym $mod+Shift+3 move container to workspace number 3
bindsym $mod+Shift+4 move container to workspace number 4
bindsym $mod+Shift+5 move container to workspace number 5

floating_modifier $mod normal

# Auto-start JARVIS OS Shell Components
exec_always pkill waybar; waybar
exec_always pkill mako; mako
exec systemctl --user import-environment WAYLAND_DISPLAY SWAYSOCK DISPLAY XDG_CURRENT_DESKTOP
exec systemctl --user restart jarvisd.service
EOF

# --- Waybar HUD Top Bar ---
cat <<'EOF' > "$HOME/.config/waybar/config.jsonc"
{
  "layer": "top",
  "position": "top",
  "height": 34,
  "margin-top": 6,
  "margin-left": 10,
  "margin-right": 10,
  "modules-left": ["custom/jarvis", "sway/workspaces"],
  "modules-center": ["clock"],
  "modules-right": ["cpu", "memory", "wireplumber", "network"],
  "custom/jarvis": {
    "exec": "cat /tmp/jarvis_status.json 2>/dev/null || echo '{\"text\":\"○ JARVIS // BOOTING\",\"class\":\"asleep\"}'",
    "return-type": "json",
    "interval": 1,
    "on-click": "~/.local/bin/jarvisctl toggle",
    "on-click-right": "~/.local/bin/jarvisctl preview"
  },
  "sway/workspaces": {
    "disable-scroll": false,
    "format": " {name} "
  },
  "clock": {
    "format": "  {:%H:%M:%S  //  %a %d %b}  ",
    "interval": 1
  },
  "cpu": {
    "format": "CPU {usage}%"
  },
  "memory": {
    "format": "RAM {percentage}%"
  },
  "wireplumber": {
    "format": "VOL {volume}%",
    "format-muted": "MUTED",
    "on-click": "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"
  },
  "network": {
    "format-wifi": "NET {essid}",
    "format-ethernet": "ETH ONLINE",
    "format-disconnected": "OFFLINE"
  }
}
EOF

cat <<'EOF' > "$HOME/.config/waybar/style.css"
* {
  font-family: "JetBrainsMono Nerd Font", monospace;
  font-size: 12px;
  font-weight: bold;
  border: none;
  border-radius: 6px;
}
window#waybar {
  background: rgba(6, 15, 26, 0.88);
  border: 1px solid rgba(0, 220, 255, 0.45);
  color: #cff7ff;
}
#custom-jarvis {
  padding: 0 14px;
  margin: 4px 6px;
  background: rgba(0, 220, 255, 0.14);
  border: 1px solid #00dcff;
  color: #00dcff;
}
#custom-jarvis.awake {
  background: rgba(0, 220, 255, 0.28);
  color: #ffffff;
  border: 1px solid #78ff78;
}
#custom-jarvis.stopped, #custom-jarvis.nocam {
  background: rgba(255, 60, 60, 0.25);
  border: 1px solid #ff3c3c;
  color: #ff9c9c;
}
#workspaces button {
  padding: 0 8px;
  margin: 4px 2px;
  color: #6c9db0;
  background: transparent;
}
#workspaces button.focused {
  color: #050c14;
  background: #00dcff;
}
#clock {
  color: #00dcff;
  letter-spacing: 1px;
}
#cpu, #memory, #wireplumber, #network {
  padding: 0 10px;
  margin: 4px 4px;
  background: rgba(0, 220, 255, 0.08);
  border: 1px solid rgba(0, 220, 255, 0.25);
  color: #9beeff;
}
EOF

# --- Wofi Holographic App Launcher ---
cat <<'EOF' > "$HOME/.config/wofi/style.css"
window {
  margin: 0px;
  border: 2px solid #00dcff;
  border-radius: 10px;
  background-color: rgba(6, 14, 24, 0.94);
  font-family: "JetBrainsMono Nerd Font", monospace;
}
#input {
  margin: 10px;
  padding: 8px 12px;
  border: 1px solid #00dcff;
  border-radius: 6px;
  color: #e8fcff;
  background-color: rgba(0, 220, 255, 0.10);
}
#inner-box { margin: 8px; }
#entry { padding: 8px 10px; border-radius: 6px; color: #9beeff; }
#entry:selected {
  background-color: rgba(0, 220, 255, 0.28);
  border: 1px solid #00dcff;
  color: #ffffff;
}
EOF

# --- Mako Stark HUD Notifications ---
cat <<'EOF' > "$HOME/.config/mako/config"
font=JetBrainsMono Nerd Font 10
background-color=#071322EE
text-color=#DCF9FF
border-color=#00DCFF
border-size=2
border-radius=8
padding=12
margin=14
default-timeout=2600

[urgency=critical]
border-color=#FF3C3C
background-color=#260808F0
text-color=#FFD0D0
EOF

# --- Foot Terminal ---
cat <<'EOF' > "$HOME/.config/foot/foot.ini"
[main]
font=JetBrainsMono Nerd Font:size=11
pad=12x12

[colors]
alpha=0.90
background=060e18
foreground=d6f7ff
regular4=00dcff
regular6=00f0ff
regular3=ffbe00
EOF

echo "[6/7] Installing systemd jarvisd service & JARVIS OS login session..."
cat <<EOF > "$HOME/.config/systemd/user/jarvisd.service"
[Unit]
Description=JARVIS OS Spatial Gesture Daemon
After=graphical-session.target

[Service]
Type=simple
ExecStart=$JARVIS_HOME/venv/bin/python $JARVIS_HOME/jarvisd_linux.py
Restart=on-failure
RestartSec=2

[Install]
WantedBy=default.target
EOF

# Session wrapper (sets VirtualBox-safe Wayland cursor & renderer flags automatically)
cat <<'EOF' | sudo tee /usr/local/bin/jarvis-os-session >/dev/null
#!/usr/bin/env bash
export XDG_CURRENT_DESKTOP=sway
export XDG_SESSION_TYPE=wayland
export WLR_NO_HARDWARE_CURSORS=1
export MOZ_ENABLE_WAYLAND=1
export QT_QPA_PLATFORM=wayland
exec sway
EOF
sudo chmod +x /usr/local/bin/jarvis-os-session

cat <<'EOF' | sudo tee /usr/share/wayland-sessions/jarvis-os.desktop >/dev/null
[Desktop Entry]
Name=JARVIS OS
Comment=Spatial Gesture Operating System (Wayland/Sway + jarvisd)
Exec=/usr/local/bin/jarvis-os-session
Type=Application
EOF

# Add ~/.local/bin to PATH + JARVIS terminal greeting
if ! grep -q "JARVIS OS SHELL" "$HOME/.bashrc" 2>/dev/null; then
  cat <<'EOF' >> "$HOME/.bashrc"

# --- JARVIS OS SHELL ---
export PATH="$HOME/.local/bin:$PATH"
if [[ -t 1 ]]; then
  echo -e "\e[36m[ J.A.R.V.I.S  O S ]\e[0m  Type \e[33mjarvisctl status\e[0m | \e[33mjarvisctl camera <url>\e[0m | \e[33mjarvisctl wake\e[0m"
fi
EOF
fi

systemctl --user daemon-reload || true
systemctl --user enable jarvisd.service || true

echo "[7/7] Running jarvisd offline selftest..."
"$JARVIS_HOME/venv/bin/python" "$JARVIS_HOME/jarvisd_linux.py" --selftest

echo ""
echo "=========================================================="
echo "  JARVIS OS INSTALLED! NEXT STEPS:"
echo "  1. REBOOT now (activates /dev/uinput group permissions)."
echo "  2. On the login screen, pick Session -> 'JARVIS OS'."
echo "  3. Connect DroidCam (replace IP with your phone's IP):"
echo "       jarvisctl camera 'http://192.168.1.5:4747/mjpegfeed?640x480'"
echo "       jarvisctl wake"
echo "  4. Press Super+P anytime to view hand skeleton preview."
echo "=========================================================="
