#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v8.0 // FIRST-BOOT OOBE, MULTI-MONITOR, POWER PROFILES & GPU AUTO-DETECT
#
# Prepares JARVIS OS for everyday users on both VMs and real bare-metal hardware:
#   1. Installs `power-profiles-daemon`, `python-gobject`, `pciutils` (Arch extra)
#      and enables `power-profiles-daemon.service` cleanly (no TLP conflict)
#   2. Installs 4 clean hardware/OOBE helpers:
#        - `~/.local/bin/jarvis-oobe` (First-boot Setup Wizard controller)
#        - `~/.local/bin/jarvis-outputs-helper` (Multi-Monitor + HiDPI + outputs.conf)
#        - `~/.local/bin/jarvis-power-helper` (Saver / Balanced / Performance bridge)
#        - `~/.local/bin/jarvis-gpu-info` (VM / NVIDIA / Intel-AMD runtime detector)
#   3. Upgrades `/usr/local/bin/jarvis-os-session` & `/usr/local/bin/jarvis-greeter-session`
#      with smart 3-tier GPU auto-detection:
#        - Virtual Machine -> pixman software renderer (VirtualBox/QEMU safe)
#        - Bare-Metal NVIDIA -> GBM_BACKEND=nvidia-drm + WLR_NO_HARDWARE_CURSORS=1
#          + `sway --unsupported-gpu`
#        - Bare-Metal Intel/AMD -> Native hardware-accelerated Sway
#   4. Adds `include ~/.config/sway/outputs.conf` so multi-monitor scaling & layout
#      persist across reboots
#   5. Patches Quickshell v7/v7.4 HUD with:
#        - 4-Step Spatial Luxury First-Boot Setup Wizard (OOBE) with explicit
#          Camera Privacy Consent, Layout Picker, Camera Selector & Calibration
#        - Power Profiles card & Displays / Multi-Monitor Scaling card in Control Center
#        - Primary-monitor-only desktop widgets (clean aurora on secondary monitors)
# ==============================================================================
set -euo pipefail

JARVIS_CFG="$HOME/.config/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"
BIN_DIR="$HOME/.local/bin"
RT_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/jarvis"

echo ""
echo "=============================================================="
echo "   J.A.R.V.I.S  O S  v8.0  //  OOBE, DISPLAYS, POWER & GPU    "
echo "=============================================================="
echo ""

mkdir -p "$JARVIS_CFG" "$QS_DIR" "$BIN_DIR" "$HOME/.config/sway"
mkdir -p -m 700 "$RT_DIR"

echo "[1/6] Installing power-profiles-daemon, python-gobject & pciutils..."
sudo pacman -S --noconfirm --needed power-profiles-daemon python-gobject pciutils

# Disable conflicting TLP daemon if present before enabling power-profiles-daemon
sudo systemctl disable --now tlp.service 2>/dev/null || true
sudo systemctl enable --now power-profiles-daemon.service || true

echo "[2/6] Installing OOBE, Multi-Monitor, Power Profile & GPU helpers..."
cat <<'OUT_H_EOF' > "$BIN_DIR/jarvis-outputs-helper"
#!/usr/bin/env python3
"""
JARVIS OS v8.0 - Display & Multi-Monitor Helper (Sway IPC + ~/.config/sway/outputs.conf)
Lists connected displays, applies scale/mode/enable/disable, auto-arranges
monitors left-to-right starting at 0,0 (avoiding negative XWayland coords),
and persists output rules across reboots.
"""
import json
import os
import shutil
import subprocess
import sys

OUT_CONF = os.path.expanduser("~/.config/sway/outputs.conf")


def sway_json(args):
    if not shutil.which("swaymsg"):
        return []
    try:
        out = subprocess.check_output(["swaymsg", "-t", *args], stderr=subprocess.DEVNULL, text=True, timeout=2.0)
        return json.loads(out)
    except Exception:
        return []


def sway_cmd(cmd):
    if not shutil.which("swaymsg"):
        return False
    try:
        r = subprocess.run(["swaymsg", cmd], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=2.0)
        return r.returncode == 0
    except Exception:
        return False


def get_outputs():
    raw = sway_json(["get_outputs"])
    if not isinstance(raw, list):
        return []
    outs = []
    for o in raw:
        name = str(o.get("name") or "").strip()
        if not name:
            continue
        cur = o.get("current_mode") or {}
        cw = int(cur.get("width") or 0)
        ch = int(cur.get("height") or 0)
        crefresh = round((cur.get("refresh") or 60000) / 1000.0, 1)
        scale = round(float(o.get("scale") or 1.0), 2)
        rect = o.get("rect") or {}
        px = int(rect.get("x") or 0)
        py = int(rect.get("y") or 0)
        active = bool(o.get("active", True))
        focused = bool(o.get("focused", False))
        make = str(o.get("make") or "").strip()
        model = str(o.get("model") or "").strip()
        friendly = f"{make} {model}".strip()
        if not friendly or friendly.lower() == "unknown unknown":
            friendly = name

        modes_by_res = {}
        for m in o.get("modes") or []:
            mw = int(m.get("width") or 0)
            mh = int(m.get("height") or 0)
            mr = int(m.get("refresh") or 60000)
            if mw < 800 or mh < 600:
                continue
            key = f"{mw}x{mh}"
            if key not in modes_by_res or mr > modes_by_res[key]:
                modes_by_res[key] = mr
        modes_sorted = sorted(
            modes_by_res.items(),
            key=lambda kv: (int(kv[0].split("x")[0]) * int(kv[0].split("x")[1]), kv[1]),
            reverse=True,
        )[:6]
        modes_list = [k for k, _ in modes_sorted]
        cur_res = f"{cw}x{ch}" if (cw and ch) else (modes_list[0] if modes_list else "Auto")

        outs.append({
            "name": name,
            "friendly": friendly[:26],
            "active": active,
            "focused": focused,
            "res": cur_res,
            "refresh": crefresh,
            "scale": scale,
            "x": px,
            "y": py,
            "modes": modes_list,
        })
    return outs


def save_outputs_conf():
    outs = get_outputs()
    if not outs:
        return
    os.makedirs(os.path.dirname(OUT_CONF), exist_ok=True)
    lines = ["# Managed by JARVIS OS v8.0 Display Settings"]
    for o in outs:
        if not o["active"]:
            lines.append(f'output "{o["name"]}" disable')
        else:
            mode_part = f' mode {o["res"]}' if "x" in o["res"] else ""
            lines.append(
                f'output "{o["name"]}" enable{mode_part} pos {o["x"]} {o["y"]} scale {o["scale"]}'
            )
    with open(OUT_CONF, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


def auto_arrange():
    outs = get_outputs()
    active_outs = [o for o in outs if o["active"]]
    if not active_outs:
        return
    active_outs.sort(key=lambda o: (o["x"], o["name"]))
    cur_x = 0
    for o in active_outs:
        sway_cmd(f'output "{o["name"]}" pos {cur_x} 0')
        if "x" in o["res"]:
            w = int(o["res"].split("x")[0])
            sc = max(0.5, float(o["scale"] or 1.0))
            cur_x += int(round(w / sc))
        else:
            cur_x += 1920
    save_outputs_conf()


def notify(title, body):
    if shutil.which("notify-send"):
        subprocess.Popen(["notify-send", "-t", "2000", "-a", "JARVIS Display", title, body],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    op = sys.argv[1] if len(sys.argv) > 1 else "list"
    if op == "list":
        print(json.dumps({"outputs": get_outputs()}))
    elif op == "scale" and len(sys.argv) >= 4:
        name, val = sys.argv[2], sys.argv[3]
        try:
            fval = max(0.75, min(3.0, float(val)))
        except ValueError:
            return
        if sway_cmd(f'output "{name}" scale {fval}'):
            auto_arrange()
            notify("Display Scale", f"{name} set to {fval:g}x")
    elif op == "mode" and len(sys.argv) >= 4:
        name, mode = sys.argv[2], sys.argv[3]
        if "x" in mode and sway_cmd(f'output "{name}" mode {mode}'):
            auto_arrange()
            notify("Display Resolution", f"{name} set to {mode}")
    elif op == "cycle-mode" and len(sys.argv) >= 3:
        name = sys.argv[2]
        outs = get_outputs()
        for o in outs:
            if o["name"] == name and len(o["modes"]) > 1:
                idx = o["modes"].index(o["res"]) if o["res"] in o["modes"] else -1
                nxt = o["modes"][(idx + 1) % len(o["modes"])]
                if sway_cmd(f'output "{name}" mode {nxt}'):
                    auto_arrange()
                    notify("Display Resolution", f"{name} switched to {nxt}")
                break
    elif op == "toggle" and len(sys.argv) >= 3:
        name = sys.argv[2]
        outs = get_outputs()
        active_cnt = sum(1 for o in outs if o["active"])
        for o in outs:
            if o["name"] == name:
                if o["active"] and active_cnt <= 1:
                    notify("Display Guard", "Cannot disable your only active display.")
                    return
                act = "disable" if o["active"] else "enable"
                sway_cmd(f'output "{name}" {act}')
                auto_arrange()
                notify("Display Updated", f"{name} {act}d")
                break
    elif op == "arrange":
        auto_arrange()
        notify("Multi-Monitor", "Displays aligned side-by-side (0,0 origin).")


if __name__ == "__main__":
    main()
OUT_H_EOF
chmod +x "$BIN_DIR/jarvis-outputs-helper"

cat <<'PWR_H_EOF' > "$BIN_DIR/jarvis-power-helper"
#!/usr/bin/env python3
"""JARVIS OS v8.0 - Power Profiles Helper (power-profiles-daemon / powerprofilesctl)."""
import json
import re
import shutil
import subprocess
import sys


def get_status():
    if not shutil.which("powerprofilesctl"):
        return {"available": False, "active": "balanced", "profiles": []}
    try:
        r_active = subprocess.run(["powerprofilesctl", "get"], capture_output=True, text=True, timeout=2.0)
        if r_active.returncode != 0:
            return {"available": False, "active": "balanced", "profiles": []}
        active = r_active.stdout.strip() or "balanced"

        r_list = subprocess.run(["powerprofilesctl", "list"], capture_output=True, text=True, timeout=2.0)
        profiles = []
        for ln in (r_list.stdout or "").splitlines():
            m = re.match(r"^\s*\*?\s*(power-saver|balanced|performance):\s*$", ln)
            if m:
                p = m.group(1)
                if p not in profiles:
                    profiles.append(p)
        if not profiles:
            profiles = ["power-saver", "balanced"]
        return {"available": True, "active": active, "profiles": profiles}
    except Exception:
        return {"available": False, "active": "balanced", "profiles": []}


def set_profile(name):
    if name not in ("power-saver", "balanced", "performance"):
        return False
    if not shutil.which("powerprofilesctl"):
        return False
    r = subprocess.run(["powerprofilesctl", "set", name], capture_output=True, text=True, timeout=2.0)
    if r.returncode == 0 and shutil.which("notify-send"):
        labels = {"power-saver": "Power Saver", "balanced": "Balanced", "performance": "Performance"}
        subprocess.Popen(["notify-send", "-t", "1800", "-a", "JARVIS Power", "Power Profile", labels[name]],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return r.returncode == 0


def main():
    op = sys.argv[1] if len(sys.argv) > 1 else "status"
    if op == "status":
        print(json.dumps(get_status()))
    elif op == "set" and len(sys.argv) >= 3:
        ok = set_profile(sys.argv[2].strip())
        st = get_status()
        st["ok"] = ok
        print(json.dumps(st))


if __name__ == "__main__":
    main()
PWR_H_EOF
chmod +x "$BIN_DIR/jarvis-power-helper"

cat <<'GPU_H_EOF' > "$BIN_DIR/jarvis-gpu-info"
#!/usr/bin/env python3
"""Detects JARVIS OS graphics runtime mode (VM Software / NVIDIA Wayland / Native Intel-AMD)."""
import json
import os
import shutil
import subprocess


def detect():
    virt = "none"
    if shutil.which("systemd-detect-virt"):
        try:
            r = subprocess.run(["systemd-detect-virt"], capture_output=True, text=True, timeout=1.5)
            virt = (r.stdout or "").strip() or "none"
        except Exception:
            pass
    if virt != "none":
        return {"mode": "vm", "label": f"VM ({virt}) · Software", "nvidia": False}

    has_nv = os.path.isdir("/sys/module/nvidia")
    if not has_nv and shutil.which("lspci"):
        try:
            out = subprocess.check_output(["lspci", "-nn"], stderr=subprocess.DEVNULL, text=True, timeout=1.5).lower()
            if "nvidia" in out and ("vga" in out or "3d" in out):
                has_nv = True
        except Exception:
            pass

    if has_nv:
        return {"mode": "nvidia", "label": "NVIDIA Wayland GPU", "nvidia": True}
    return {"mode": "native", "label": "Native Hardware GPU", "nvidia": False}


if __name__ == "__main__":
    print(json.dumps(detect()))
GPU_H_EOF
chmod +x "$BIN_DIR/jarvis-gpu-info"

cat <<'OOBE_H_EOF' > "$BIN_DIR/jarvis-oobe"
#!/usr/bin/env bash
# JARVIS OS v8.0 - First-Boot Setup Wizard (OOBE) Controller
set -euo pipefail
CFG_DIR="$HOME/.config/jarvis"
DONE_FILE="$CFG_DIR/oobe_done"
RT="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/jarvis"
mkdir -p "$CFG_DIR"
mkdir -p -m 700 "$RT"

OP="${1:-open}"
case "$OP" in
  status)
    if [[ -f "$DONE_FILE" ]]; then echo '{"done":true}'; else echo '{"done":false}'; fi
    ;;
  complete)
    date -Is > "$DONE_FILE"
    echo '{"done":true}'
    ;;
  reset)
    rm -f "$DONE_FILE"
    date +%s%N > "$RT/oobe_toggle"
    ;;
  open|toggle)
    date +%s%N > "$RT/oobe_toggle"
    ;;
esac
OOBE_H_EOF
chmod +x "$BIN_DIR/jarvis-oobe"
date +%s%N > "$RT_DIR/oobe_toggle"

echo "[3/6] Upgrading session & greeter launchers with VM / NVIDIA / Native GPU auto-detection..."
cat <<'SESSION_V8_EOF' | sudo tee /usr/local/bin/jarvis-os-session >/dev/null
#!/usr/bin/env bash
export XDG_CURRENT_DESKTOP=sway
export XDG_SESSION_TYPE=wayland
export MOZ_ENABLE_WAYLAND=1
export QT_QPA_PLATFORM=wayland
export QT_QPA_PLATFORMTHEME=qt6ct
export QT_STYLE_OVERRIDE=kvantum
export GTK_THEME=adw-gtk3-dark
export XDG_DATA_DIRS="$HOME/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"

SWAY_ARGS=()
VIRT_TYPE="$(systemd-detect-virt 2>/dev/null || echo none)"

if [[ "$VIRT_TYPE" != "none" && -n "$VIRT_TYPE" ]]; then
  # VirtualBox / QEMU / VMware safe software rendering
  export WLR_RENDERER=pixman
  export WLR_RENDERER_ALLOW_SOFTWARE=1
  export WLR_NO_HARDWARE_CURSORS=1
  export WLR_DRM_NO_ATOMIC=1
  export LIBGL_ALWAYS_SOFTWARE=1
elif [[ -d /sys/module/nvidia ]] || (command -v lspci >/dev/null 2>&1 && lspci -nn | grep -qiE '(VGA|3D).*NVIDIA'); then
  # Bare-metal proprietary NVIDIA GPU support on Sway
  export WLR_NO_HARDWARE_CURSORS=1
  export GBM_BACKEND=nvidia-drm
  export __GLX_VENDOR_LIBRARY_NAME=nvidia
  export LIBVA_DRIVER_NAME=nvidia
  SWAY_ARGS+=(--unsupported-gpu)
fi

exec sway "${SWAY_ARGS[@]}" -d > /tmp/jarvis-sway.log 2>&1
SESSION_V8_EOF
sudo chmod +x /usr/local/bin/jarvis-os-session

if [[ -f /usr/local/bin/jarvis-greeter-session ]]; then
cat <<'GREET_V8_EOF' | sudo tee /usr/local/bin/jarvis-greeter-session >/dev/null
#!/usr/bin/env bash
export XDG_CURRENT_DESKTOP=sway
export XDG_SESSION_TYPE=wayland
export GTK_THEME=adw-gtk3-dark

SWAY_ARGS=()
VIRT_TYPE="$(systemd-detect-virt 2>/dev/null || echo none)"

if [[ "$VIRT_TYPE" != "none" && -n "$VIRT_TYPE" ]]; then
  export WLR_RENDERER=pixman
  export WLR_RENDERER_ALLOW_SOFTWARE=1
  export WLR_NO_HARDWARE_CURSORS=1
  export WLR_DRM_NO_ATOMIC=1
  export LIBGL_ALWAYS_SOFTWARE=1
elif [[ -d /sys/module/nvidia ]] || (command -v lspci >/dev/null 2>&1 && lspci -nn | grep -qiE '(VGA|3D).*NVIDIA'); then
  export WLR_NO_HARDWARE_CURSORS=1
  export GBM_BACKEND=nvidia-drm
  export __GLX_VENDOR_LIBRARY_NAME=nvidia
  SWAY_ARGS+=(--unsupported-gpu)
fi

exec sway "${SWAY_ARGS[@]}" --config /etc/greetd/sway-greeter.conf
GREET_V8_EOF
sudo chmod +x /usr/local/bin/jarvis-greeter-session
fi

echo "[4/6] Enabling persistent multi-monitor config (~/.config/sway/outputs.conf)..."
touch "$HOME/.config/sway/outputs.conf"
if [[ -f "$HOME/.config/sway/config" ]]; then
  if ! grep -q "outputs.conf" "$HOME/.config/sway/config"; then
    printf '
# Persistent Display & Multi-Monitor Layout (JARVIS OS v8.0)
include ~/.config/sway/outputs.conf
' >> "$HOME/.config/sway/config"
  fi
fi

echo "[5/6] Patching Quickshell HUD with First-Boot OOBE Wizard, Displays & Power Profiles..."
if [[ -f "$QS_DIR/shell.qml" ]]; then
  cp "$QS_DIR/shell.qml" "$QS_DIR/shell.qml.bak-pre-v80"
  python3 - <<'QML_V80_EOF'
import os, re

qml_path = os.path.expanduser('~/.config/quickshell/jarvis/shell.qml')
src = open(qml_path, 'r', encoding='utf-8').read()

v80_props = '    // ---- v8.0 First-Boot OOBE, Power Profiles & Multi-Monitor State ----\n    property bool oobeOpen: false\n    property int oobeStep: 0\n    property string lastOobeToken: ""\n    property bool powerAvailable: false\n    property string powerProfile: "balanced"\n    property var powerProfiles: []\n    property var displayOutputs: []\n    property string gpuModeLabel: "Detecting..."'
if 'property bool oobeOpen' not in src:
    anchor_p = '    property string savedDroidcam:'
    idx_p = src.find(anchor_p)
    assert idx_p != -1, 'Expected savedDroidcam property anchor'
    eol = src.find('\n', idx_p)
    src = src[:eol+1] + '\n' + v80_props + '\n' + src[eol+1:]

v80_funcs = '    function openOobeWizard() {\n        closeAllOverlays();\n        root.oobeStep = 0;\n        root.t1Popped = false; root.t2Popped = false; root.t3Popped = false;\n        root.oobeOpen = true;\n        refreshNetwork();\n        refreshCameras();\n        refreshOutputs();\n        refreshPower();\n        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "click"]);\n    }\n\n    function finishOobeWizard() {\n        root.oobeOpen = false;\n        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-oobe", "complete"]);\n        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-sound", "wake"]);\n    }\n\n    function setPowerProfile(prof) {\n        root.powerProfile = prof;\n        root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-power-helper", "set", prof]);\n        powerRefreshDelay.restart();\n    }'
if 'function openOobeWizard()' not in src:
    src = src.replace('        root.vaultOpen = false;', '        root.vaultOpen = false;\n        root.oobeOpen = false;', 1)
    src = src.replace('    function openVaultModal() {', v80_funcs + '\n\n    function openVaultModal() {', 1)

if 'refreshOutputs();' not in src:
    src = src.replace('            refreshVault();\n            droidcamFile.reload();', '            refreshVault();\n            refreshPower();\n            refreshOutputs();\n            droidcamFile.reload();', 1)

v80_procs = '    // ---- v8.0 OOBE Auto-Launch Check, Power Profiles, Multi-Monitor & GPU Info ----\n    FileView {\n        id: oobeToggleFile; path: root.runtimeDir + "/oobe_toggle"\n        onLoaded: {\n            const tok = oobeToggleFile.text().trim();\n            if (!tok) return;\n            if (root.lastOobeToken === "") root.lastOobeToken = tok;\n            else if (tok !== root.lastOobeToken) { root.lastOobeToken = tok; root.openOobeWizard(); }\n        }\n    }\n\n    Process {\n        id: oobeInitProc\n        running: true\n        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-oobe", "status"]\n        stdout: StdioCollector {\n            onStreamFinished: {\n                try {\n                    const d = JSON.parse(this.text.trim());\n                    if (d.done === false) {\n                        root.openOobeWizard();\n                    }\n                } catch (err) {}\n            }\n        }\n    }\n\n    Process {\n        id: powerProc\n        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-power-helper", "status"]\n        stdout: StdioCollector {\n            onStreamFinished: {\n                try {\n                    const d = JSON.parse(this.text.trim());\n                    root.powerAvailable = Boolean(d.available);\n                    if (d.active) root.powerProfile = String(d.active);\n                    if (Array.isArray(d.profiles)) root.powerProfiles = d.profiles;\n                } catch (err) {}\n            }\n        }\n    }\n    function refreshPower() { if (!powerProc.running) powerProc.running = true; }\n    Timer { id: powerRefreshDelay; interval: 450; repeat: false; onTriggered: root.refreshPower() }\n\n    Process {\n        id: outputsProc\n        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-outputs-helper", "list"]\n        stdout: StdioCollector {\n            onStreamFinished: {\n                try {\n                    const d = JSON.parse(this.text.trim());\n                    if (Array.isArray(d.outputs)) root.displayOutputs = d.outputs;\n                } catch (err) {}\n            }\n        }\n    }\n    function refreshOutputs() { if (!outputsProc.running) outputsProc.running = true; }\n    Timer { id: outputsRefreshDelay; interval: 450; repeat: false; onTriggered: root.refreshOutputs() }\n\n    Process {\n        id: gpuProc\n        running: true\n        command: [Quickshell.env("HOME") + "/.local/bin/jarvis-gpu-info"]\n        stdout: StdioCollector {\n            onStreamFinished: {\n                try {\n                    const d = JSON.parse(this.text.trim());\n                    if (d.label) root.gpuModeLabel = String(d.label);\n                } catch (err) {}\n            }\n        }\n    }'
if 'id: oobeToggleFile' not in src:
    anchor_bt = '    Process {\n        id: btProc;'
    if anchor_bt not in src:
        anchor_bt = '    Process {\n        id: btProc\n'
    assert anchor_bt in src, 'Expected btProc anchor'
    src = src.replace(anchor_bt, v80_procs + '\n\n' + anchor_bt, 1)
if 'oobeToggleFile.reload();' not in src:
    src = src.replace('            vaultToggleFile.reload();', '            vaultToggleFile.reload();\n            oobeToggleFile.reload();', 1)

old_desk_hdr = '        PanelWindow {\n            id: desktopWin\n            required property var modelData'
new_desk_hdr = '        PanelWindow {\n            id: desktopWin\n            required property var modelData\n            required property int index'
if old_desk_hdr in src and 'id: desktopWin\n            required property var modelData\n            required property int index' not in src:
    src = src.replace(old_desk_hdr, new_desk_hdr, 1)
src = src.replace('                id: coreDiskBox\n                visible: root.showCoreDisk', '                id: coreDiskBox\n                visible: root.showCoreDisk && desktopWin.index === 0', 1)
old_desk_row = '            // --- Balanced Two-Zone Spatial Desktop Workspace ---\n            RowLayout {'
new_desk_row = '            // --- Balanced Two-Zone Spatial Desktop Workspace (Primary Monitor Only) ---\n            RowLayout {\n                visible: desktopWin.index === 0'
if old_desk_row in src:
    src = src.replace(old_desk_row, new_desk_row, 1)
src = src.replace('!root.vaultOpen\n', '!root.vaultOpen && !root.oobeOpen\n')
src = src.replace('!root.vaultOpen && (', '!root.vaultOpen && !root.oobeOpen && (')

old_cc_hdr = '                                Rectangle {\n                                    Layout.preferredWidth: 80; Layout.preferredHeight: 26; radius: 13; color: "#12FFFFFF"; border.color: root.colRim\n                                    Text { anchors.centerIn: parent; text: "Gestures";'
new_cc_hdr = '                                Rectangle {\n                                    Layout.preferredWidth: 66; Layout.preferredHeight: 26; radius: 13; color: "#12FFFFFF"; border.color: root.colRim\n                                    Text { anchors.centerIn: parent; text: "Setup"; color: root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.Medium }\n                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openOobeWizard() }\n                                }\n' + old_cc_hdr
if 'text: "Setup"' not in src and old_cc_hdr in src:
    src = src.replace(old_cc_hdr, new_cc_hdr, 1)

v80_cards = '                            // ---- POWER PROFILES (power-profiles-daemon) ----\n                            Rectangle {\n                                visible: root.powerAvailable\n                                width: parent.width; height: 78; radius: 18; color: root.colCardInner; border.color: root.colRimSoft\n                                Column {\n                                    anchors.fill: parent; anchors.margins: 12; spacing: 8\n                                    RowLayout {\n                                        width: parent.width\n                                        Text { text: "Power Profile"; color: root.colText; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }\n                                        Item { Layout.fillWidth: true }\n                                        Text {\n                                            text: root.powerProfile === "power-saver" ? "Saver" : (root.powerProfile === "performance" ? "Performance" : "Balanced")\n                                            color: root.powerProfile === "power-saver" ? root.colGreen : (root.powerProfile === "performance" ? root.colGold : root.colCyan)\n                                            font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold\n                                        }\n                                    }\n                                    RowLayout {\n                                        width: parent.width; spacing: 6\n                                        Repeater {\n                                            model: [\n                                                { id: "power-saver", label: "\U000f032a Saver", col: "#34D399" },\n                                                { id: "balanced",    label: "\U000f0f85 Balanced", col: "#38E8FF" },\n                                                { id: "performance", label: "\U000f04c5 Perf", col: "#F5B942" }\n                                            ]\n                                            Rectangle {\n                                                required property var modelData\n                                                readonly property bool supported: root.powerProfiles.indexOf(modelData.id) !== -1\n                                                readonly property bool isAct: root.powerProfile === modelData.id\n                                                Layout.fillWidth: true; Layout.preferredHeight: 30; radius: 15\n                                                opacity: supported ? 1.0 : 0.35\n                                                color: isAct ? modelData.col : "#12FFFFFF"\n                                                Text {\n                                                    anchors.centerIn: parent; text: modelData.label\n                                                    color: isAct ? "#040A12" : root.colText\n                                                    font.family: root.uiFont; font.pixelSize: 10; font.weight: isAct ? Font.Bold : Font.Medium\n                                                }\n                                                MouseArea {\n                                                    anchors.fill: parent; enabled: parent.supported; cursorShape: Qt.PointingHandCursor\n                                                    onClicked: root.setPowerProfile(modelData.id)\n                                                }\n                                            }\n                                        }\n                                    }\n                                }\n                            }\n\n                            // ---- DISPLAYS & MULTI-MONITOR SETTINGS ----\n                            Rectangle {\n                                width: parent.width; height: dispMonCol.implicitHeight + 24; radius: 18; color: root.colCardInner; border.color: root.colRimSoft\n                                Column {\n                                    id: dispMonCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 8\n                                    RowLayout {\n                                        width: parent.width\n                                        Text { text: "Displays & Scaling"; color: root.colText; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }\n                                        Item { Layout.fillWidth: true }\n                                        Text { text: root.gpuModeLabel; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 9 }\n                                        Rectangle {\n                                            visible: root.displayOutputs.length > 1\n                                            Layout.preferredWidth: 60; Layout.preferredHeight: 22; radius: 11; color: "#2038E8FF"\n                                            Text { anchors.centerIn: parent; text: "Align"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 9; font.weight: Font.DemiBold }\n                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-outputs-helper", "arrange"]); outputsRefreshDelay.restart(); } }\n                                        }\n                                    }\n                                    Text {\n                                        visible: root.displayOutputs.length === 0\n                                        text: "Detecting connected displays..."\n                                        color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10\n                                    }\n                                    Repeater {\n                                        model: root.displayOutputs\n                                        Rectangle {\n                                            required property var modelData\n                                            width: parent.width; height: 68; radius: 14\n                                            color: "#0DFFFFFF"; border.color: modelData.focused ? "#4438E8FF" : "transparent"\n                                            Column {\n                                                anchors.fill: parent; anchors.margins: 9; spacing: 6\n                                                RowLayout {\n                                                    width: parent.width; spacing: 6\n                                                    Text {\n                                                        text: modelData.name + "  ·  " + modelData.res + " (" + modelData.refresh + " Hz)"\n                                                        color: modelData.active ? "#FFFFFF" : root.colMuted\n                                                        font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold\n                                                        elide: Text.ElideRight; Layout.fillWidth: true\n                                                    }\n                                                    Rectangle {\n                                                        visible: modelData.modes && modelData.modes.length > 1\n                                                        Layout.preferredWidth: 50; Layout.preferredHeight: 20; radius: 10; color: "#18FFFFFF"\n                                                        Text { anchors.centerIn: parent; text: "Res ↻"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 8; font.weight: Font.DemiBold }\n                                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-outputs-helper", "cycle-mode", modelData.name]); outputsRefreshDelay.restart(); } }\n                                                    }\n                                                    Rectangle {\n                                                        visible: root.displayOutputs.length > 1\n                                                        Layout.preferredWidth: 44; Layout.preferredHeight: 20; radius: 10\n                                                        color: modelData.active ? "#2434D399" : "#24F43F5E"\n                                                        Text { anchors.centerIn: parent; text: modelData.active ? "On" : "Off"; color: modelData.active ? root.colGreen : "#FDA4AF"; font.family: root.uiFont; font.pixelSize: 8; font.weight: Font.Bold }\n                                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-outputs-helper", "toggle", modelData.name]); outputsRefreshDelay.restart(); } }\n                                                    }\n                                                }\n                                                RowLayout {\n                                                    width: parent.width; spacing: 5\n                                                    Text { text: "Scale:"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 9 }\n                                                    Repeater {\n                                                        model: ["1", "1.25", "1.5", "2"]\n                                                        Rectangle {\n                                                            required property var modelData\n                                                            readonly property var outObj: parent.parent.parent.modelData\n                                                            readonly property bool isCur: Math.abs(Number(outObj.scale) - Number(modelData)) < 0.05\n                                                            Layout.fillWidth: true; Layout.preferredHeight: 22; radius: 11\n                                                            color: isCur ? root.colCyan : "#12FFFFFF"\n                                                            Text { anchors.centerIn: parent; text: modelData + "x"; color: isCur ? "#040A12" : root.colText; font.family: root.uiFont; font.pixelSize: 9; font.weight: isCur ? Font.Bold : Font.Medium }\n                                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-outputs-helper", "scale", outObj.name, modelData]); outputsRefreshDelay.restart(); } }\n                                                        }\n                                                    }\n                                                }\n                                            }\n                                        }\n                                    }\n                                }\n                            }'
old_hand_card = '                            // ---- HAND SPEED & MODE ----'
if 'Displays & Scaling' not in src and old_hand_card in src:
    src = src.replace(old_hand_card, v80_cards + '\n\n' + old_hand_card, 1)

v80_oobe_win = '    // ========================================================================\n    // 8C) FIRST-BOOT SPATIAL LUXURY SETUP WIZARD (OOBE — ~/.local/bin/jarvis-oobe)\n    // ========================================================================\n    Variants {\n        model: Quickshell.screens\n\n        PanelWindow {\n            required property var modelData\n            required property int index\n            screen: modelData\n            anchors { top: true; bottom: true; left: true; right: true }\n            visible: root.oobeOpen && index === 0\n            WlrLayershell.layer: WlrLayer.Overlay\n            WlrLayershell.keyboardFocus: (root.oobeOpen && index === 0) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None\n            exclusionMode: ExclusionMode.Ignore\n            color: "transparent"\n\n            Item {\n                anchors.fill: parent\n                focus: root.oobeOpen && index === 0\n                Keys.onEscapePressed: { if (root.oobeStep > 0) root.oobeOpen = false; }\n\n                Rectangle { anchors.fill: parent; color: "#D603060C" }\n\n                Rectangle {\n                    width: Math.min(parent.width - 48, 660)\n                    height: Math.min(parent.height - 64, oobeCol.implicitHeight + 52)\n                    anchors.centerIn: parent\n                    radius: 30\n                    color: "#F50B111C"\n                    border.color: "#2EFFFFFF"\n                    border.width: 1.2\n                    clip: true\n\n                    Flickable {\n                        anchors.fill: parent; anchors.margins: 26\n                        contentHeight: oobeCol.implicitHeight; contentWidth: width\n                        boundsBehavior: Flickable.StopAtBounds\n\n                        Column {\n                            id: oobeCol; width: parent.width; spacing: 18\n\n                            // ---- Step Header & Progress Pills ----\n                            RowLayout {\n                                width: parent.width\n                                Column {\n                                    spacing: 2\n                                    Text { text: "J.A.R.V.I.S  OS  v8.0"; color: root.colCyan; font.family: root.displayFont; font.pixelSize: 11; font.bold: true; font.letterSpacing: 2.5 }\n                                    Text {\n                                        text: root.oobeStep === 0 ? "Welcome to Spatial Luxury"\n                                            : (root.oobeStep === 1 ? "Camera & Privacy Consent"\n                                            : (root.oobeStep === 2 ? "Connect Camera & Calibrate"\n                                            : "You\'re All Set"))\n                                        color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 21; font.weight: Font.DemiBold\n                                    }\n                                }\n                                Item { Layout.fillWidth: true }\n                                Row {\n                                    spacing: 6\n                                    Repeater {\n                                        model: 4\n                                        Rectangle {\n                                            required property int index\n                                            width: root.oobeStep === index ? 24 : 8; height: 8; radius: 4\n                                            Behavior on width { NumberAnimation { duration: 150 } }\n                                            color: root.oobeStep === index ? root.colCyan : (index < root.oobeStep ? root.colGreen : "#28FFFFFF")\n                                        }\n                                    }\n                                }\n                            }\n\n                            // ==================================================\n                            // STEP 0: WELCOME, NETWORK & WORKSPACE STYLE\n                            // ==================================================\n                            Column {\n                                visible: root.oobeStep === 0\n                                width: parent.width; spacing: 14\n\n                                Text {\n                                    width: parent.width; wrapMode: Text.WordWrap\n                                    text: "Let\'s tune your workspace, confirm your privacy rules, and optionally calibrate hand tracking. Takes less than 60 seconds."\n                                    color: root.colMuted; font.family: root.uiFont; font.pixelSize: 12\n                                }\n\n                                // Live Hardware & Network Snapshot\n                                Rectangle {\n                                    width: parent.width; height: 58; radius: 16; color: root.colCardInner; border.color: root.colRimSoft\n                                    RowLayout {\n                                        anchors.fill: parent; anchors.margins: 14; spacing: 12\n                                        Column {\n                                            Layout.fillWidth: true; spacing: 2\n                                            Text { text: root.netKind + "  ·  " + root.netName + (root.netIp.length > 0 ? (" (" + root.netIp + ")") : ""); color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }\n                                            Text { text: "Graphics: " + root.gpuModeLabel + "  ·  Privacy Fortress: " + root.activeShieldCount + "/7 Active"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10 }\n                                        }\n                                        Rectangle {\n                                            Layout.preferredWidth: 88; Layout.preferredHeight: 30; radius: 15; color: "#1A38E8FF"\n                                            Text { anchors.centerIn: parent; text: "Wi-Fi"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }\n                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.oobeOpen = false; root.openQuickSettings(); } }\n                                        }\n                                    }\n                                }\n\n                                Text { text: "Choose Your Desktop Style"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }\n\n                                RowLayout {\n                                    width: parent.width; spacing: 12\n                                    Rectangle {\n                                        Layout.fillWidth: true; Layout.preferredHeight: 92; radius: 18\n                                        color: root.showDesktopApps ? "#2038E8FF" : root.colCardInner\n                                        border.color: root.showDesktopApps ? root.colCyan : root.colRimSoft; border.width: root.showDesktopApps ? 1.5 : 1\n                                        Column {\n                                            anchors.fill: parent; anchors.margins: 14; spacing: 4\n                                            Text { text: "◉  Smartwatch Spatial"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }\n                                            Text { width: parent.width; wrapMode: Text.WordWrap; text: "Desktop circular app cluster + rotating holographic Core Disk + live telemetry widgets."; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10 }\n                                        }\n                                        MouseArea {\n                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor\n                                            onClicked: {\n                                                root.showDesktopApps = true; root.showCoreDisk = true;\n                                                root.saveUiPref("showDesktopApps", true); root.saveUiPref("showCoreDisk", true);\n                                            }\n                                        }\n                                    }\n                                    Rectangle {\n                                        Layout.fillWidth: true; Layout.preferredHeight: 92; radius: 18\n                                        color: !root.showDesktopApps ? "#2038E8FF" : root.colCardInner\n                                        border.color: !root.showDesktopApps ? root.colCyan : root.colRimSoft; border.width: !root.showDesktopApps ? 1.5 : 1\n                                        Column {\n                                            anchors.fill: parent; anchors.margins: 14; spacing: 4\n                                            Text { text: "○  Minimal Clean"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }\n                                            Text { width: parent.width; wrapMode: Text.WordWrap; text: "Pure silk-aurora canvas with clock, dock, and on-demand Super+Space radial hub."; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 10 }\n                                        }\n                                        MouseArea {\n                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor\n                                            onClicked: {\n                                                root.showDesktopApps = false; root.showCoreDisk = false;\n                                                root.saveUiPref("showDesktopApps", false); root.saveUiPref("showCoreDisk", false);\n                                            }\n                                        }\n                                    }\n                                }\n                            }\n\n                            // ==================================================\n                            // STEP 1: EXPLICIT CAMERA PRIVACY CONSENT\n                            // ==================================================\n                            Column {\n                                visible: root.oobeStep === 1\n                                width: parent.width; spacing: 14\n\n                                Text {\n                                    width: parent.width; wrapMode: Text.WordWrap\n                                    text: "JARVIS OS can optionally track your hand locally through a webcam or DroidCam. Before accessing any camera, review your hardware privacy guarantees:"\n                                    color: root.colMuted; font.family: root.uiFont; font.pixelSize: 12\n                                }\n\n                                Rectangle {\n                                    width: parent.width; height: pGuarCol.implicitHeight + 24; radius: 18\n                                    color: "#1434D399"; border.color: "#4434D399"\n                                    Column {\n                                        id: pGuarCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 14; spacing: 8\n                                        Text { text: "✓  100% Local AI — Zero frames ever leave your device"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium }\n                                        Text { text: "✓  Double Kernel Air-Gap — systemd eBPF + nftables block jarvisd from the public internet"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium }\n                                        Text { text: "✓  Hardware Go Dark Kill-Switch — Press Super+Shift+D anytime to close the camera & mute mic"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium }\n                                        Text { text: "✓  Live Spy Detector — Instant red alert + 1-click KILL if any other app opens your camera or mic"; color: "#FFFFFF"; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium }\n                                    }\n                                }\n\n                                RowLayout {\n                                    width: parent.width; spacing: 12\n                                    Rectangle {\n                                        Layout.fillWidth: true; Layout.preferredHeight: 46; radius: 23; color: root.colCyan\n                                        Text { anchors.centerIn: parent; text: "Allow Local Hand Tracking →"; color: "#040A12"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.Bold }\n                                        MouseArea {\n                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor\n                                            onClicked: {\n                                                root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "privacy", "off"]);\n                                                root.oobeStep = 2;\n                                            }\n                                        }\n                                    }\n                                    Rectangle {\n                                        Layout.fillWidth: true; Layout.preferredHeight: 46; radius: 23; color: "#22F43F5E"; border.color: "#66F43F5E"\n                                        Text { anchors.centerIn: parent; text: "Stay in Go Dark (No Camera)"; color: "#FDA4AF"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.DemiBold }\n                                        MouseArea {\n                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor\n                                            onClicked: {\n                                                root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvisctl", "privacy", "on"]);\n                                                root.oobeStep = 3;\n                                            }\n                                        }\n                                    }\n                                }\n                            }\n\n                            // ==================================================\n                            // STEP 2: CAMERA SOURCE & 30-SECOND CALIBRATION\n                            // ==================================================\n                            Column {\n                                visible: root.oobeStep === 2\n                                width: parent.width; spacing: 14\n\n                                RowLayout {\n                                    width: parent.width\n                                    Text { text: "Select your camera or enter your DroidCam phone IP:"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11 }\n                                    Item { Layout.fillWidth: true }\n                                    Text { text: root.jarvisCamOk ? ("Live · " + root.jarvisFps.toFixed(0) + " FPS") : "Standby"; color: root.jarvisCamOk ? root.colGreen : root.colGold; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }\n                                }\n\n                                RowLayout {\n                                    width: parent.width; spacing: 8\n                                    Repeater {\n                                        model: root.detectedCameras\n                                        Rectangle {\n                                            required property var modelData\n                                            readonly property bool isCur: root.jarvisCamera === String(modelData.src)\n                                            Layout.preferredWidth: Math.min(140, Math.max(92, oCamLbl.implicitWidth + 20)); Layout.preferredHeight: 32; radius: 16\n                                            color: isCur ? root.colCyan : "#14FFFFFF"\n                                            Text { id: oCamLbl; anchors.centerIn: parent; text: modelData.label; color: isCur ? "#040A12" : root.colText; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }\n                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.switchCamera(modelData.src) }\n                                        }\n                                    }\n                                    Rectangle {\n                                        Layout.preferredWidth: 100; Layout.preferredHeight: 32; radius: 16; color: "#2034D399"\n                                        Text { anchors.centerIn: parent; text: "\U000f0553 USB Tunnel"; color: root.colGreen; font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold }\n                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-droidcam-usb"]) }\n                                    }\n                                    Item { Layout.fillWidth: true }\n                                }\n\n                                RowLayout {\n                                    width: parent.width; spacing: 8\n                                    Rectangle {\n                                        Layout.fillWidth: true; Layout.preferredHeight: 36; radius: 18; color: "#0EFFFFFF"; border.color: oobeCamInput.activeFocus ? root.colCyan : root.colRim\n                                        TextInput {\n                                            id: oobeCamInput; anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; verticalAlignment: TextInput.AlignVCenter; clip: true\n                                            text: root.savedDroidcam; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 10\n                                            onAccepted: root.switchCamera(text)\n                                        }\n                                    }\n                                    Rectangle {\n                                        Layout.preferredWidth: 84; Layout.preferredHeight: 36; radius: 18; color: "#2838E8FF"\n                                        Text { anchors.centerIn: parent; text: "Connect"; color: root.colCyan; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.DemiBold }\n                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.switchCamera(oobeCamInput.text) }\n                                    }\n                                }\n\n                                Rectangle {\n                                    width: parent.width; height: oCalCol.implicitHeight + 24; radius: 18; color: root.colCardInner; border.color: root.colRimSoft\n                                    Column {\n                                        id: oCalCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 10\n                                        Text { width: parent.width; wrapMode: Text.WordWrap; text: root.calibMsg; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11 }\n                                        RowLayout {\n                                            width: parent.width; spacing: 12\n                                            Rectangle {\n                                                Layout.preferredWidth: 164; Layout.preferredHeight: 38; radius: 19; color: root.colCyan\n                                                Text { anchors.centerIn: parent; text: "Auto-Calibrate"; color: "#040A12"; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Bold }\n                                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { if (!calibProc.running) calibProc.running = true; } }\n                                            }\n                                            Item { Layout.fillWidth: true }\n                                            Row {\n                                                spacing: 14\n                                                Repeater {\n                                                    model: [ { idx: 1, popped: root.t1Popped }, { idx: 2, popped: root.t2Popped }, { idx: 3, popped: root.t3Popped } ]\n                                                    Rectangle {\n                                                        required property var modelData\n                                                        width: 54; height: 54; radius: 27\n                                                        color: modelData.popped ? root.colGreen : "#1C38E8FF"\n                                                        border.color: modelData.popped ? root.colGreen : "#5538E8FF"\n                                                        Text { anchors.centerIn: parent; text: modelData.popped ? "✓" : ("Pop " + modelData.idx); color: modelData.popped ? "#040A12" : "#FFFFFF"; font.family: root.uiFont; font.pixelSize: modelData.popped ? 16 : 10; font.weight: Font.Bold }\n                                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { if (modelData.idx === 1) root.t1Popped = !root.t1Popped; else if (modelData.idx === 2) root.t2Popped = !root.t2Popped; else root.t3Popped = !root.t3Popped; } }\n                                                    }\n                                                }\n                                            }\n                                        }\n                                    }\n                                }\n                            }\n\n                            // ==================================================\n                            // STEP 3: READY TO LAUNCH CHEAT SHEET\n                            // ==================================================\n                            Column {\n                                visible: root.oobeStep === 3\n                                width: parent.width; spacing: 14\n\n                                Text {\n                                    width: parent.width; wrapMode: Text.WordWrap\n                                    text: "JARVIS OS v8.0 is configured and protected. Here are the 4 essentials to get around effortlessly:"\n                                    color: root.colMuted; font.family: root.uiFont; font.pixelSize: 12\n                                }\n\n                                Grid {\n                                    columns: 2; rowSpacing: 10; columnSpacing: 10; width: parent.width\n                                    Repeater {\n                                        model: [\n                                            { k: "Super + Space",   v: "Open Radial App Hub & Search" },\n                                            { k: "Super + S",       v: "Control Center, Displays & Power" },\n                                            { k: "Super + Shift + D", v: "Hardware Go Dark Kill-Switch" },\n                                            { k: "Super + H",       v: "Spatial Gesture Guide & Calibrate" }\n                                        ]\n                                        Rectangle {\n                                            required property var modelData\n                                            width: (oobeCol.width - 10) / 2; height: 64; radius: 16; color: root.colCardInner; border.color: root.colRimSoft\n                                            Column {\n                                                anchors.centerIn: parent; spacing: 3\n                                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.k; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }\n                                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: modelData.v; color: root.colText; font.family: root.uiFont; font.pixelSize: 10 }\n                                            }\n                                        }\n                                    }\n                                }\n                            }\n\n                            // ---- Footer Navigation Row ----\n                            RowLayout {\n                                width: parent.width; spacing: 10\n                                Rectangle {\n                                    visible: root.oobeStep > 0\n                                    Layout.preferredWidth: 92; Layout.preferredHeight: 38; radius: 19; color: "#14FFFFFF"\n                                    Text { anchors.centerIn: parent; text: "← Back"; color: root.colText; font.family: root.uiFont; font.pixelSize: 11; font.weight: Font.Medium }\n                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.oobeStep = Math.max(0, root.oobeStep - 1) }\n                                }\n                                Rectangle {\n                                    visible: root.oobeStep === 0\n                                    Layout.preferredWidth: 92; Layout.preferredHeight: 38; radius: 19; color: "#10FFFFFF"\n                                    Text { anchors.centerIn: parent; text: "Skip"; color: root.colMuted; font.family: root.uiFont; font.pixelSize: 11 }\n                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.finishOobeWizard() }\n                                }\n                                Item { Layout.fillWidth: true }\n                                Rectangle {\n                                    visible: root.oobeStep === 0 || root.oobeStep === 2\n                                    Layout.preferredWidth: 136; Layout.preferredHeight: 38; radius: 19; color: root.colCyan\n                                    Text { anchors.centerIn: parent; text: "Continue →"; color: "#040A12"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.Bold }\n                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.oobeStep = Math.min(3, root.oobeStep + 1) }\n                                }\n                                Rectangle {\n                                    visible: root.oobeStep === 3\n                                    Layout.preferredWidth: 190; Layout.preferredHeight: 40; radius: 20; color: root.colGreen\n                                    Text { anchors.centerIn: parent; text: "Start Using JARVIS OS"; color: "#040A12"; font.family: root.uiFont; font.pixelSize: 12; font.weight: Font.Bold }\n                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.finishOobeWizard() }\n                                }\n                            }\n                        }\n                    }\n                }\n            }\n        }\n    }'
if '8C) FIRST-BOOT SPATIAL LUXURY SETUP WIZARD' not in src:
    idx_last = src.rfind('}')
    assert idx_last != -1
    src = src[:idx_last] + '\n' + v80_oobe_win + '\n}\n'

with open(qml_path, 'w', encoding='utf-8') as f:
    f.write(src)
print('      Patched shell.qml cleanly for v8.0 (OOBE Wizard + Power Profiles + Multi-Monitor + Primary Screen).')
QML_V80_EOF
fi

echo "[6/6] Reloading Sway & Quickshell live..."
if [[ -n "${SWAYSOCK:-}" ]]; then
  pkill -x quickshell 2>/dev/null || true
  sleep 0.25
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v8.0 // OOBE, DISPLAYS, POWER & GPU COMPLETE!"
echo "  * First-Boot Setup Wizard (OOBE) opens automatically if not"
echo "    completed yet (or launch anytime via Control Center -> Setup"
echo "    or '~/.local/bin/jarvis-oobe open')."
echo "  * Control Center (Super+S) now includes Power Profiles and"
echo "    Displays & Multi-Monitor Scaling (persisted across reboots)."
echo "  * Session launcher auto-detects VM, NVIDIA & Intel/AMD GPUs."
echo "=============================================================="
