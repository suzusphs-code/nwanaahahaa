#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v5.3 // PHASE 5B: DEEP DEFENSE (AppArmor + USBGuard + Encrypted Vault)
#
# Completes the JARVIS OS Privacy Fortress:
#   1. AppArmor Mandatory Access Control:
#        - Installs `apparmor`, enables `apparmor.service` + profile caching
#        - Adds `lsm=landlock,lockdown,yama,integrity,apparmor,bpf` cleanly to
#          systemd-boot (/etc/kernel/cmdline + reinstall-kernels) OR GRUB
#        - Installs 1-command rollback: sudo /usr/local/bin/jarvis-disable-apparmor
#   2. USBGuard BadUSB Protection (Zero-Lockout Safe Setup):
#        - Generates initial allowlist from all currently connected USB devices
#          BEFORE enabling `usbguard.service` (protects VM tablet/keyboard/BT!)
#        - Sets PresentDevicePolicy=allow, InsertedDevicePolicy=apply-policy,
#          IPCAllowedUsers=root $USER, IPCAllowedGroups=wheel
#        - Installs ~/.local/bin/jarvis-lock: auto-locks ~/Vault AND switches
#          USBGuard to strict `block` whenever screen locks, restoring on unlock
#        - Installs 1-command rollback: sudo /usr/local/bin/jarvis-disable-usbguard
#   3. Encrypted Personal ~/Vault (gocryptfs + fuse3):
#        - AES-256-GCM encrypted storage (~/.jarvis-vault-encrypted -> ~/Vault)
#        - Native Quickshell Smartwatch Vault Modal (stdin-only passphrase!)
#        - Pins [Vault] circle onto Desktop Smartwatch Honeycomb & Radial Hub
#   4. Upgrades Quickshell HUD v5.3 + Spy Watchdog with live 6-shield posture
#      (Firewall, Zero-Keylog, AppArmor, USBGuard, DoT DNS, MAC Rand) + USB card
# ==============================================================================
set -euo pipefail

JARVIS_CFG="$HOME/.config/jarvis"
QS_DIR="$HOME/.config/quickshell/jarvis"
BIN_DIR="$HOME/.local/bin"
RT_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/jarvis"

echo ""
echo "=============================================================="
echo "   J.A.R.V.I.S  O S  v5.3  //  PHASE 5B DEEP DEFENSE          "
echo "=============================================================="
echo ""

mkdir -p "$JARVIS_CFG" "$QS_DIR" "$BIN_DIR"
mkdir -p -m 700 "$RT_DIR"

echo "[1/7] Installing AppArmor, USBGuard, gocryptfs & fuse3..."
sudo pacman -S --noconfirm --needed apparmor usbguard gocryptfs fuse3 jq

echo "[2/7] Configuring AppArmor Mandatory Access Control & kernel boot parameter..."
# Enable AppArmor profile caching for faster boots
if [[ -f /etc/apparmor/parser.conf ]]; then
  sudo sed -i 's/^#write-cache/write-cache/' /etc/apparmor/parser.conf || true
fi
sudo systemctl enable apparmor.service

LSM_PARAM="lsm=landlock,lockdown,yama,integrity,apparmor,bpf"
if [[ -f /etc/kernel/cmdline ]]; then
  if ! grep -q "apparmor" /etc/kernel/cmdline; then
    sudo sed -i "s|$| ${LSM_PARAM}|" /etc/kernel/cmdline
    if command -v reinstall-kernels >/dev/null 2>&1; then
      echo "      Rebuilding systemd-boot kernel entries with AppArmor LSM..."
      sudo reinstall-kernels
    fi
  else
    echo "      (AppArmor kernel parameter already present in /etc/kernel/cmdline)"
  fi
elif [[ -f /etc/default/grub ]]; then
  if ! grep -q "apparmor" /etc/default/grub; then
    sudo sed -i "s|GRUB_CMDLINE_LINUX_DEFAULT=\"|GRUB_CMDLINE_LINUX_DEFAULT=\"${LSM_PARAM} |" /etc/default/grub
    if command -v grub-mkconfig >/dev/null 2>&1; then
      echo "      Regenerating GRUB config with AppArmor LSM..."
      sudo grub-mkconfig -o /boot/grub/grub.cfg
    fi
  else
    echo "      (AppArmor kernel parameter already present in /etc/default/grub)"
  fi
fi

# 1-command AppArmor emergency rollback script
cat <<'AA_ROLLBACK_EOF' | sudo tee /usr/local/bin/jarvis-disable-apparmor >/dev/null
#!/usr/bin/env bash
set -euo pipefail
sudo systemctl disable --now apparmor.service 2>/dev/null || true
if [[ -f /etc/kernel/cmdline ]]; then
  sudo sed -i 's| lsm=landlock,lockdown,yama,integrity,apparmor,bpf||g' /etc/kernel/cmdline
  command -v reinstall-kernels >/dev/null 2>&1 && sudo reinstall-kernels
elif [[ -f /etc/default/grub ]]; then
  sudo sed -i 's|lsm=landlock,lockdown,yama,integrity,apparmor,bpf ||g' /etc/default/grub
  command -v grub-mkconfig >/dev/null 2>&1 && sudo grub-mkconfig -o /boot/grub/grub.cfg
fi
echo "AppArmor disabled. Reboot to finish."
AA_ROLLBACK_EOF
sudo chmod +x /usr/local/bin/jarvis-disable-apparmor

echo "[3/7] Generating safe USBGuard allowlist (zero lockout) & enabling USBGuard..."
sudo mkdir -p /etc/usbguard
# ALWAYS generate policy from all currently attached devices BEFORE starting daemon!
if [[ ! -s /etc/usbguard/rules.conf ]]; then
  sudo usbguard generate-policy | sudo tee /etc/usbguard/rules.conf >/dev/null
fi
sudo chmod 0600 /etc/usbguard/rules.conf

# Configure safe defaults + wheel/$USER IPC access so Quick Settings works smoothly
if [[ -f /etc/usbguard/usbguard-daemon.conf ]]; then
  sudo sed -i 's|^PresentDevicePolicy=.*|PresentDevicePolicy=allow|' /etc/usbguard/usbguard-daemon.conf
  sudo sed -i 's|^InsertedDevicePolicy=.*|InsertedDevicePolicy=apply-policy|' /etc/usbguard/usbguard-daemon.conf
  sudo sed -i 's|^ImplicitPolicyTarget=.*|ImplicitPolicyTarget=block|' /etc/usbguard/usbguard-daemon.conf
  sudo sed -i "s|^IPCAllowedUsers=.*|IPCAllowedUsers=root ${USER}|" /etc/usbguard/usbguard-daemon.conf
  sudo sed -i 's|^IPCAllowedGroups=.*|IPCAllowedGroups=wheel|' /etc/usbguard/usbguard-daemon.conf
fi
sudo systemctl enable --now usbguard.service

# 1-command USBGuard emergency rollback script
cat <<'UG_ROLLBACK_EOF' | sudo tee /usr/local/bin/jarvis-disable-usbguard >/dev/null
#!/usr/bin/env bash
set -euo pipefail
sudo systemctl disable --now usbguard.service 2>/dev/null || true
for f in /sys/bus/usb/devices/*/authorized_default; do
  [[ -w "$f" ]] && echo 1 | sudo tee "$f" >/dev/null || true
done
echo "USBGuard disabled and USB ports restored to open."
UG_ROLLBACK_EOF
sudo chmod +x /usr/local/bin/jarvis-disable-usbguard

echo "[4/7] Installing USBGuard, Encrypted ~/Vault & Hardened Screen-Lock helpers..."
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

    return {
        "firewall": fw_on,
        "dot_dns": dot_on,
        "mac_rand": mac_on,
        "zero_keylog": (not in_input_grp),
        "apparmor": aa_on,
        "usbguard": ug_on,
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

cat <<'USB_H_EOF' > "$BIN_DIR/jarvis-usb-helper"
#!/usr/bin/env python3
"""USBGuard JSON bridge for JARVIS OS Quick Settings (lists devices, toggles lock-all, allows/blocks)."""
import json
import re
import shutil
import subprocess
import sys


def run_ug(*args, timeout=3.0):
    if not shutil.which("usbguard"):
        return False, ""
    try:
        p = subprocess.run(["usbguard", *args], capture_output=True, text=True, timeout=timeout)
        return p.returncode == 0, (p.stdout or "") + (p.stderr or "")
    except Exception as err:
        return False, str(err)


def parse_devices(raw):
    devs = []
    for line in raw.splitlines():
        line = line.strip()
        if not line:
            continue
        m = re.match(r"^(\d+):\s+(allow|block|reject)\s+id\s+([0-9a-fA-F:]+)(.*)$", line)
        if not m:
            continue
        did, state, usbid, rest = m.group(1), m.group(2), m.group(3), m.group(4)
        nm_m = re.search(r'name\s+"([^"]*)"', rest)
        name = (nm_m.group(1).strip() if nm_m else "") or f"USB {usbid}"
        if state == "allow" and ("root hub" in name.lower() or "host controller" in name.lower()):
            continue
        devs.append({
            "id": did,
            "state": state,
            "usbid": usbid,
            "name": name[:28],
            "blocked": (state != "allow"),
        })
    devs.sort(key=lambda d: (not d["blocked"], d["name"].lower()))
    return devs[:8]


def get_status():
    active = False
    try:
        r = subprocess.run(["systemctl", "is-active", "usbguard.service"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        active = (r.returncode == 0)
    except Exception:
        pass
    if not active or not shutil.which("usbguard"):
        return {"active": False, "strict_lock": False, "blocked_count": 0, "devices": []}

    ok_p, p_out = run_ug("get-parameter", "InsertedDevicePolicy")
    strict = (ok_p and ("block" in p_out.lower() or "reject" in p_out.lower()))

    ok_d, d_out = run_ug("list-devices")
    devs = parse_devices(d_out) if ok_d else []
    blocked_cnt = sum(1 for d in devs if d["blocked"])
    return {
        "active": True,
        "strict_lock": strict,
        "blocked_count": blocked_cnt,
        "devices": devs,
    }


def notify(title, body, urg="normal"):
    if shutil.which("notify-send"):
        subprocess.Popen(["notify-send", "-u", urg, "-t", "2200", "-a", "JARVIS USB Shield", title, body],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    op = sys.argv[1] if len(sys.argv) > 1 else "status"
    if op == "status":
        print(json.dumps(get_status()))
    elif op == "lock":
        ok, _ = run_ug("set-parameter", "InsertedDevicePolicy", "block")
        if ok:
            notify("USB Ports Locked", "All newly plugged USB devices will be blocked.")
    elif op == "unlock":
        ok, _ = run_ug("set-parameter", "InsertedDevicePolicy", "apply-policy")
        if ok:
            notify("USB Policy Active", "Trusted USB devices allowed; unknown devices blocked.")
    elif op == "toggle-lock":
        st = get_status()
        if st["strict_lock"]:
            run_ug("set-parameter", "InsertedDevicePolicy", "apply-policy")
            notify("USB Policy Active", "Trusted USB devices allowed; unknown devices still blocked.")
        else:
            run_ug("set-parameter", "InsertedDevicePolicy", "block")
            notify("USB Lockdown ON", "Blocking ALL newly inserted USB devices!", "critical")
    elif op == "allow" and len(sys.argv) > 2:
        did = str(sys.argv[2]).strip()
        if did.isdigit():
            ok, _ = run_ug("allow-device", did)
            if ok:
                notify("USB Allowed (Once)", f"Authorized USB device #{did} for this session.")
    elif op == "trust" and len(sys.argv) > 2:
        did = str(sys.argv[2]).strip()
        if did.isdigit():
            ok, _ = run_ug("allow-device", "-p", did)
            if ok:
                notify("USB Trusted Permanently", f"Added USB device #{did} to permanent allowlist.")
    elif op == "block" and len(sys.argv) > 2:
        did = str(sys.argv[2]).strip()
        if did.isdigit():
            ok, _ = run_ug("block-device", did)
            if ok:
                notify("USB Blocked", f"Blocked USB device #{did}.", "critical")


if __name__ == "__main__":
    main()
USB_H_EOF
chmod +x "$BIN_DIR/jarvis-usb-helper"

cat <<'VAULT_H_EOF' > "$BIN_DIR/jarvis-vault-helper"
#!/usr/bin/env python3
"""
JARVIS OS Encrypted Personal Vault Helper (gocryptfs)
- Ciphertext dir: ~/.jarvis-vault-encrypted (chmod 700, AES-256-GCM)
- Plaintext mount: ~/Vault (auto-locks on screen lock / idle)
- Passphrases travel strictly over stdin pipe — NEVER CLI arguments or disk!
"""
import json
import os
import shutil
import subprocess
import sys

CIPHER_DIR = os.path.expanduser("~/.jarvis-vault-encrypted")
MOUNT_DIR = os.path.expanduser("~/Vault")


def is_initialized():
    return os.path.isfile(os.path.join(CIPHER_DIR, "gocryptfs.conf"))


def is_mounted():
    try:
        mounts = open("/proc/mounts", "r", encoding="utf-8", errors="ignore").read()
        target = os.path.realpath(MOUNT_DIR)
        for line in mounts.splitlines():
            parts = line.split()
            if len(parts) >= 3 and parts[1] == target and "fuse" in parts[2]:
                return True
    except Exception:
        pass
    return False


def notify(title, body, urg="normal"):
    if shutil.which("notify-send"):
        subprocess.Popen(["notify-send", "-u", urg, "-t", "2200", "-a", "JARVIS Vault", title, body],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def cmd_init(pw):
    if not shutil.which("gocryptfs"):
        return {"ok": False, "message": "gocryptfs is not installed"}
    if len(pw) < 6:
        return {"ok": False, "message": "Use a passphrase of at least 6 characters"}
    if is_initialized():
        return {"ok": False, "message": "Vault already exists — enter your passphrase to unlock"}
    os.makedirs(CIPHER_DIR, mode=0o700, exist_ok=True)
    os.chmod(CIPHER_DIR, 0o700)
    os.makedirs(MOUNT_DIR, mode=0o700, exist_ok=True)
    p = subprocess.run(
        ["gocryptfs", "-init", "-q", "-passfile", "/dev/stdin", CIPHER_DIR],
        input=(pw + "\n").encode("utf-8"),
        capture_output=True,
    )
    if p.returncode != 0:
        err = (p.stderr or p.stdout).decode("utf-8", "ignore").strip()
        return {"ok": False, "message": err or "Could not initialize encrypted vault"}
    res = cmd_unlock(pw)
    if res["ok"]:
        res["message"] = "Encrypted ~/Vault created & unlocked!"
    return res


def cmd_unlock(pw):
    if not shutil.which("gocryptfs"):
        return {"ok": False, "message": "gocryptfs is not installed"}
    if not is_initialized():
        return {"ok": False, "message": "Vault not created yet"}
    if is_mounted():
        return {"ok": True, "message": "Vault is already unlocked"}
    os.makedirs(MOUNT_DIR, mode=0o700, exist_ok=True)
    os.chmod(MOUNT_DIR, 0o700)
    p = subprocess.run(
        ["gocryptfs", "-q", "-passfile", "/dev/stdin", CIPHER_DIR, MOUNT_DIR],
        input=(pw + "\n").encode("utf-8"),
        capture_output=True,
    )
    if p.returncode != 0:
        return {"ok": False, "message": "Wrong passphrase — vault stays locked"}
    notify("Vault Unlocked", "Encrypted ~/Vault is open. Auto-locks when you lock your screen.")
    return {"ok": True, "message": "Vault unlocked!"}


def cmd_lock():
    if not is_mounted():
        return {"ok": True, "message": "Vault is already locked"}
    unmount_bin = shutil.which("fusermount3") or shutil.which("fusermount")
    if unmount_bin:
        p = subprocess.run([unmount_bin, "-u", MOUNT_DIR], capture_output=True)
        if p.returncode != 0:
            subprocess.run([unmount_bin, "-uz", MOUNT_DIR], capture_output=True)
    else:
        subprocess.run(["umount", MOUNT_DIR], capture_output=True)
    if not is_mounted():
        notify("Vault Locked", "Encrypted ~/Vault unmounted and secured.")
        return {"ok": True, "message": "Vault locked"}
    return {"ok": False, "message": "Close open files inside ~/Vault, then lock again"}


def main():
    op = sys.argv[1] if len(sys.argv) > 1 else "status"
    if op == "status":
        print(json.dumps({
            "available": bool(shutil.which("gocryptfs")),
            "initialized": is_initialized(),
            "mounted": is_mounted(),
            "mount_dir": MOUNT_DIR,
        }))
    elif op == "init":
        pw = sys.stdin.readline().rstrip("\r\n")
        print(json.dumps(cmd_init(pw)))
    elif op == "unlock":
        pw = sys.stdin.readline().rstrip("\r\n")
        print(json.dumps(cmd_unlock(pw)))
    elif op == "lock":
        print(json.dumps(cmd_lock()))
    elif op == "open":
        if is_mounted():
            if shutil.which("dolphin"):
                subprocess.Popen(["dolphin", MOUNT_DIR], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            elif shutil.which("xdg-open"):
                subprocess.Popen(["xdg-open", MOUNT_DIR], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


if __name__ == "__main__":
    main()
VAULT_H_EOF
chmod +x "$BIN_DIR/jarvis-vault-helper"

cat <<'LOCK_H_EOF' > "$BIN_DIR/jarvis-lock"
#!/usr/bin/env bash
# JARVIS OS Hardened Screen Lock:
#   1. Auto-locks encrypted ~/Vault immediately
#   2. Switches USBGuard to strict `block` (blocks BadUSB keyboards while locked)
#   3. Runs swaylock (blocking until unlocked)
#   4. Restores normal USBGuard `apply-policy` after successful unlock
set -u

if pgrep -x swaylock >/dev/null 2>&1; then
  exit 0
fi

# 1) Auto-lock encrypted ~/Vault
if [[ -x "$HOME/.local/bin/jarvis-vault-helper" ]]; then
  "$HOME/.local/bin/jarvis-vault-helper" lock >/dev/null 2>&1 || true
fi

# 2) Engage strict BadUSB lockdown while screen is locked
PREV_USB_POLICY="apply-policy"
USB_WAS_ACTIVE=0
if command -v usbguard >/dev/null 2>&1 && systemctl is-active usbguard.service >/dev/null 2>&1; then
  USB_WAS_ACTIVE=1
  CUR="$(usbguard get-parameter InsertedDevicePolicy 2>/dev/null | awk '{print $NF}' || echo apply-policy)"
  [[ -n "$CUR" ]] && PREV_USB_POLICY="$CUR"
  usbguard set-parameter InsertedDevicePolicy block >/dev/null 2>&1 || true
fi

# 3) Lock screen
swaylock

# 4) Restore USBGuard policy on unlock
if [[ "$USB_WAS_ACTIVE" -eq 1 ]]; then
  usbguard set-parameter InsertedDevicePolicy "$PREV_USB_POLICY" >/dev/null 2>&1 || true
fi
LOCK_H_EOF
chmod +x "$BIN_DIR/jarvis-lock"

cat <<'EOF' > "$BIN_DIR/jarvis-vault"
#!/usr/bin/env bash
RT="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/jarvis"
mkdir -p -m 700 "$RT"
date +%s%N > "$RT/vault_toggle"
EOF
chmod +x "$BIN_DIR/jarvis-vault"
date +%s%N > "$RT_DIR/vault_toggle"

echo "[5/7] Adding Encrypted [Vault] circle to Desktop Smartwatch Honeycomb..."
python3 - <<'DESK_VAULT_EOF'
import json
import os

cfg = os.path.expanduser("~/.config/jarvis/desktop_apps.json")
if os.path.isfile(cfg):
    try:
        apps = json.load(open(cfg, "r", encoding="utf-8"))
        if isinstance(apps, list) and not any(str(a.get("id", "")).lower() == "vault" for a in apps):
            vault_item = {
                "id": "vault",
                "name": "Vault",
                "icon": "󰌾",
                "iconName": "",
                "desc": "AES-256 encrypted ~/Vault folder",
                "col": "#78FF78",
                "cmd": [os.path.expanduser("~/.local/bin/jarvis-vault")],
            }
            # Replace "kcalc" slot if all 12 desktop bubbles are full (Calc stays in Radial Hub)
            if len(apps) >= 12:
                replaced = False
                for i, a in enumerate(apps):
                    if str(a.get("id", "")).lower() in ("kcalc", "crop"):
                        apps[i] = vault_item
                        replaced = True
                        break
                if not replaced:
                    apps[-1] = vault_item
            else:
                apps.append(vault_item)
            with open(cfg, "w", encoding="utf-8") as f:
                json.dump(apps[:12], f, indent=2)
            print("      Pinned Encrypted [Vault] bubble onto Desktop Smartwatch Honeycomb.")
    except Exception as err:
        print("      Note: could not update desktop_apps.json:", err)
DESK_VAULT_EOF

echo "[6/7] Deploying Quickshell HUD v5.3 (6-Shield Posture + USBGuard Card + Vault Modal)..."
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
    property bool secAppArmor: false
    property bool secUsbGuard: false
    property bool secMicMuted: false

    // ---- USBGuard Live State ----
    property bool usbStrictLock: false
    property int usbBlockedCount: 0
    property var usbDevices: []

    // ---- Encrypted ~/Vault (gocryptfs) State ----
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
            { id: "vault",    name: "Vault",     fullName: "Encrypted Vault", icon: "󰌾", iconName: "", desc: "AES-256 encrypted ~/Vault folder", col: "#78FF78", entry: null, cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-vault"] },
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
                        root.secAppArmor = Boolean(d.posture.apparmor);
                        root.secUsbGuard = Boolean(d.posture.usbguard);
                        root.secMicMuted = Boolean(d.posture.mic_muted);
                    }
                } catch (err) {}
            }
        }
    }
    function refreshSpyWatchdog() { if (!spyProc.running) spyProc.running = true; }

    // ---- USBGuard Live Poller ----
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

    // ---- Encrypted Vault Status & Stdin Action Runner (zero passphrases in argv/disk!) ----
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
                    running: !root.hasVisibleWindows && !root.launcherOpen && !root.settingsOpen && !root.clipOpen && !root.guideOpen && !root.vaultOpen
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

                    // --- BLOCKED USB ALERT PILL (appears if USBGuard blocked an unknown USB device) ---
                    Rectangle {
                        visible: root.usbBlockedCount > 0
                        Layout.preferredHeight: 28
                        Layout.preferredWidth: usbBlkTxt.implicitWidth + 20
                        radius: 14
                        color: "#CCFF8A00"; border.color: "#FFE08A"; border.width: 1.2
                        Text { id: usbBlkTxt; anchors.centerIn: parent; text: "󰕓 " + root.usbBlockedCount + " USB Blocked"; color: "#04101B"; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openQuickSettings() }
                    }

                    // --- ENCRYPTED VAULT PILL (shows unlocked green icon when ~/Vault is mounted) ---
                    Rectangle {
                        visible: root.vaultMounted
                        Layout.preferredHeight: 28; Layout.preferredWidth: 74; radius: 14
                        color: "#3278FF78"; border.color: root.colGreen; border.width: 1.2
                        Text { anchors.centerIn: parent; text: "󰌿 Vault"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 10; font.bold: true }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openVaultModal() }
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
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-lock"]) }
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
                                { label: "󰌾 Lock",    col: "#FFBE00", ask: false, title: "",                body: "", cmd: [Quickshell.env("HOME") + "/.local/bin/jarvis-lock"] },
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

                                    // 6 Live Deep-Defense Posture Badges (2x3 Grid)
                                    Grid {
                                        columns: 3; rowSpacing: 5; columnSpacing: 6
                                        anchors.horizontalCenter: parent.horizontalCenter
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
                                                width: 116; height: 22; radius: 11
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

                                    // Encrypted ~/Vault Quick Action Row
                                    RowLayout {
                                        width: parent.width; spacing: 8
                                        Rectangle {
                                            Layout.fillWidth: true; Layout.preferredHeight: 28; radius: 14
                                            color: root.vaultMounted ? "#2E78FF78" : "#2200DCFF"
                                            border.color: root.vaultMounted ? root.colGreen : root.colCyan
                                            Text {
                                                anchors.centerIn: parent
                                                text: root.vaultMounted ? "󰌿 ~/Vault UNLOCKED — Open / Lock" : (root.vaultInitialized ? "󰌾 Unlock Encrypted ~/Vault" : "󰌾 Create Encrypted ~/Vault")
                                                color: root.vaultMounted ? root.colGreen : root.colText
                                                font.family: root.monoFont; font.pixelSize: 9; font.bold: true
                                            }
                                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.openVaultModal() }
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

                            // ---- USBGUARD BADUSB SHIELD CARD ----
                            Rectangle {
                                width: parent.width; height: ugCol.implicitHeight + 20; radius: 16
                                color: root.usbBlockedCount > 0 ? "#24FF8A00" : "#14FFBE00"
                                border.color: root.usbBlockedCount > 0 ? "#FF8A3D" : "#40FFBE00"; border.width: 1

                                Column {
                                    id: ugCol; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10; spacing: 7
                                    RowLayout {
                                        width: parent.width
                                        Text {
                                            text: root.usbStrictLock ? "󰕓 USB LOCKDOWN (BLOCK ALL)" : "󰕓 USBGUARD SHIELD"
                                            color: root.usbStrictLock ? root.colRed : root.colAmber
                                            font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                                        }
                                        Item { Layout.fillWidth: true }
                                        Rectangle {
                                            visible: root.secUsbGuard
                                            Layout.preferredWidth: 92; Layout.preferredHeight: 22; radius: 11
                                            color: root.usbStrictLock ? "#45FF3C3C" : "#24FFBE00"
                                            border.color: root.usbStrictLock ? root.colRed : root.colAmber
                                            Text {
                                                anchors.centerIn: parent
                                                text: root.usbStrictLock ? "Unlock USB" : "Lock Ports"
                                                color: root.usbStrictLock ? "#FFB4B4" : root.colAmber
                                                font.family: root.monoFont; font.pixelSize: 8; font.bold: true
                                            }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "toggle-lock"]); usbRefreshDelay.restart(); }
                                            }
                                        }
                                    }
                                    Timer { id: usbRefreshDelay; interval: 450; repeat: false; onTriggered: root.refreshUsbGuard() }

                                    Text {
                                        visible: !root.secUsbGuard || root.usbDevices.length === 0
                                        width: parent.width; wrapMode: Text.WordWrap
                                        text: !root.secUsbGuard
                                            ? "USBGuard inactive (reboot or run Phase 5B installer)"
                                            : "All attached USB devices authorized. Unknown keyboards/drives are blocked automatically."
                                        color: root.colSub; font.family: root.monoFont; font.pixelSize: 9
                                    }

                                    Column {
                                        width: parent.width; spacing: 4
                                        visible: root.secUsbGuard && root.usbDevices.length > 0
                                        Repeater {
                                            model: root.usbDevices
                                            Rectangle {
                                                required property var modelData
                                                width: parent.width; height: 28; radius: 14
                                                color: modelData.blocked ? "#36FF5252" : "#081626"
                                                border.color: modelData.blocked ? root.colRed : "#35FFBE00"
                                                RowLayout {
                                                    anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 6; spacing: 5
                                                    Text {
                                                        text: (modelData.blocked ? "✕ " : "✓ ") + modelData.name
                                                        color: modelData.blocked ? "#FFFFFF" : root.colText
                                                        font.family: root.monoFont; font.pixelSize: 9; font.bold: modelData.blocked
                                                        elide: Text.ElideRight; Layout.fillWidth: true
                                                    }
                                                    Rectangle {
                                                        visible: modelData.blocked
                                                        Layout.preferredWidth: 44; Layout.preferredHeight: 20; radius: 10
                                                        color: "#2800DCFF"; border.color: root.colCyan
                                                        Text { anchors.centerIn: parent; text: "Once"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 8; font.bold: true }
                                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "allow", String(modelData.id)]); usbRefreshDelay.restart(); } }
                                                    }
                                                    Rectangle {
                                                        visible: modelData.blocked
                                                        Layout.preferredWidth: 48; Layout.preferredHeight: 20; radius: 10
                                                        color: "#2878FF78"; border.color: root.colGreen
                                                        Text { anchors.centerIn: parent; text: "Trust"; color: root.colGreen; font.family: root.monoFont; font.pixelSize: 8; font.bold: true }
                                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "trust", String(modelData.id)]); usbRefreshDelay.restart(); } }
                                                    }
                                                    Rectangle {
                                                        visible: !modelData.blocked
                                                        Layout.preferredWidth: 48; Layout.preferredHeight: 20; radius: 10
                                                        color: "#24FF3C3C"; border.color: "#77FF3C3C"
                                                        Text { anchors.centerIn: parent; text: "Block"; color: "#FFB4B4"; font.family: root.monoFont; font.pixelSize: 8; font.bold: true }
                                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-usb-helper", "block", String(modelData.id)]); usbRefreshDelay.restart(); } }
                                                    }
                                                }
                                            }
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
    // 7B) ENCRYPTED PERSONAL VAULT MODAL (gocryptfs — Super+Shift+V or Bubble)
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

                Rectangle { anchors.fill: parent; color: "#C2020810"; MouseArea { anchors.fill: parent; onClicked: root.vaultOpen = false } }

                Rectangle {
                    width: 440
                    height: vCol.implicitHeight + 44
                    anchors.centerIn: parent
                    radius: 28
                    color: "#F505111F"
                    border.color: root.vaultMounted ? root.colGreen : root.colCyan
                    border.width: 2
                    MouseArea { anchors.fill: parent }

                    Column {
                        id: vCol
                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 22
                        spacing: 14

                        RowLayout {
                            width: parent.width
                            Text {
                                text: root.vaultMounted ? "󰌿 ENCRYPTED VAULT (OPEN)" : (root.vaultInitialized ? "󰌾 UNLOCK ENCRYPTED VAULT" : "󰌾 CREATE ENCRYPTED VAULT")
                                color: root.vaultMounted ? root.colGreen : root.colCyan
                                font.family: root.monoFont; font.pixelSize: 13; font.bold: true; font.letterSpacing: 1.0
                            }
                            Item { Layout.fillWidth: true }
                            Rectangle {
                                width: 28; height: 28; radius: 14; color: "#35FF3C3C"; border.color: root.colRed
                                Text { anchors.centerIn: parent; text: "✕"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.vaultOpen = false }
                            }
                        }

                        Text {
                            width: parent.width; wrapMode: Text.WordWrap
                            text: root.vaultMounted
                                ? "Your AES-256-GCM encrypted ~/Vault is currently unlocked. Files saved inside ~/Vault are encrypted on disk and auto-lock whenever you lock your screen."
                                : (root.vaultInitialized
                                    ? "Enter your vault passphrase to decrypt and open ~/Vault."
                                    : "Choose a strong passphrase (6+ chars) to create your AES-256 encrypted ~/Vault folder. Never forget it — nobody can recover lost passphrases.")
                            color: root.colSub; font.family: root.monoFont; font.pixelSize: 10
                        }

                        // Status / Error Banner
                        Text {
                            visible: root.vaultStatusMsg.length > 0
                            width: parent.width; wrapMode: Text.WordWrap
                            text: root.vaultStatusMsg
                            color: (root.vaultStatusMsg.toLowerCase().indexOf("wrong") !== -1 || root.vaultStatusMsg.toLowerCase().indexOf("fail") !== -1 || root.vaultStatusMsg.toLowerCase().indexOf("at least") !== -1 || root.vaultStatusMsg.toLowerCase().indexOf("match") !== -1) ? root.colRed : root.colGreen
                            font.family: root.monoFont; font.pixelSize: 10; font.bold: true
                        }

                        // --- UNLOCKED CONTROLS ---
                        RowLayout {
                            visible: root.vaultMounted
                            width: parent.width; spacing: 10

                            Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 40; radius: 20
                                color: vOpenMa.containsMouse ? root.colCyan : "#2800DCFF"; border.color: root.colCyan; border.width: 1.4
                                Text { anchors.centerIn: parent; text: "󰉋 Open ~/Vault"; color: vOpenMa.containsMouse ? "#04101B" : "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                MouseArea {
                                    id: vOpenMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: { root.vaultOpen = false; root.runCmd([Quickshell.env("HOME") + "/.local/bin/jarvis-vault-helper", "open"]); }
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true; Layout.preferredHeight: 40; radius: 20
                                color: vLockMa.containsMouse ? root.colRed : "#35FF3C3C"; border.color: root.colRed; border.width: 1.4
                                Text { anchors.centerIn: parent; text: "󰌾 Lock Now"; color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11; font.bold: true }
                                MouseArea {
                                    id: vLockMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: root.lockVaultNow()
                                }
                            }
                        }

                        // --- LOCKED / FIRST-TIME CREATE PASSPHRASE INPUT ---
                        Column {
                            visible: !root.vaultMounted
                            width: parent.width; spacing: 10

                            RowLayout {
                                width: parent.width; spacing: 6
                                Rectangle {
                                    Layout.fillWidth: true; Layout.preferredHeight: 38; radius: 19
                                    color: "#06111E"; border.color: vPass1.activeFocus ? root.colCyan : "#4500DCFF"; border.width: 1.2
                                    TextInput {
                                        id: vPass1; anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14
                                        verticalAlignment: TextInput.AlignVCenter; clip: true
                                        echoMode: root.vaultShowPass ? TextInput.Normal : TextInput.Password
                                        color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11
                                        onAccepted: {
                                            if (!root.vaultInitialized) vPass2.forceActiveFocus();
                                            else {
                                                const p = vPass1.text; vPass1.text = "";
                                                root.runVaultWithPass("unlock", p);
                                            }
                                        }
                                        Text { visible: vPass1.text.length === 0; text: root.vaultInitialized ? "Vault passphrase..." : "New passphrase (6+ chars)..."; color: "#588296"; font.family: root.monoFont; font.pixelSize: 10; anchors.verticalCenter: parent.verticalCenter }
                                    }
                                }
                                Rectangle {
                                    Layout.preferredWidth: 38; Layout.preferredHeight: 38; radius: 19
                                    color: "#2200DCFF"; border.color: "#4500DCFF"
                                    Text { anchors.centerIn: parent; text: root.vaultShowPass ? "󰈉" : "󰈈"; color: root.colCyan; font.family: root.monoFont; font.pixelSize: 14 }
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.vaultShowPass = !root.vaultShowPass }
                                }
                            }

                            Rectangle {
                                visible: !root.vaultInitialized
                                width: parent.width; height: 38; radius: 19
                                color: "#06111E"; border.color: vPass2.activeFocus ? root.colCyan : "#4500DCFF"; border.width: 1.2
                                TextInput {
                                    id: vPass2; anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14
                                    verticalAlignment: TextInput.AlignVCenter; clip: true
                                    echoMode: root.vaultShowPass ? TextInput.Normal : TextInput.Password
                                    color: "#FFFFFF"; font.family: root.monoFont; font.pixelSize: 11
                                    onAccepted: {
                                        if (vPass1.text !== vPass2.text) { root.vaultStatusMsg = "Passphrases do not match"; return; }
                                        const p = vPass1.text; vPass1.text = ""; vPass2.text = "";
                                        root.runVaultWithPass("init", p);
                                    }
                                    Text { visible: vPass2.text.length === 0; text: "Confirm new passphrase..."; color: "#588296"; font.family: root.monoFont; font.pixelSize: 10; anchors.verticalCenter: parent.verticalCenter }
                                }
                            }

                            Rectangle {
                                width: parent.width; height: 40; radius: 20
                                color: vGoMa.containsMouse ? root.colGreen : "#3078FF78"
                                border.color: root.colGreen; border.width: 1.5
                                Text {
                                    anchors.centerIn: parent
                                    text: root.vaultInitialized ? "󰌿 Unlock & Open ~/Vault" : "󰌾 Encrypt & Create ~/Vault"
                                    color: vGoMa.containsMouse ? "#04101B" : "#FFFFFF"
                                    font.family: root.monoFont; font.pixelSize: 11; font.bold: true
                                }
                                MouseArea {
                                    id: vGoMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!root.vaultInitialized) {
                                            if (vPass1.text.length < 6) { root.vaultStatusMsg = "Use at least 6 characters"; return; }
                                            if (vPass1.text !== vPass2.text) { root.vaultStatusMsg = "Passphrases do not match"; return; }
                                            const p = vPass1.text; vPass1.text = ""; vPass2.text = "";
                                            root.runVaultWithPass("init", p);
                                        } else {
                                            const p = vPass1.text; vPass1.text = "";
                                            root.runVaultWithPass("unlock", p);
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
            visible: !root.launcherOpen && !root.settingsOpen && !root.clipOpen && !root.guideOpen && !root.vaultOpen && (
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

echo "[7/7] Updating Sway config (Super+L -> jarvis-lock, Super+Shift+V -> Vault, swayidle auto-lock)..."
if [[ -f "$HOME/.config/sway/config" ]]; then
  sed -i "s|bindsym \$mod+l exec swaylock|bindsym \$mod+l exec $HOME/.local/bin/jarvis-lock|g" "$HOME/.config/sway/config"
  sed -i "s|'swaylock -f'|'$HOME/.local/bin/jarvis-lock'|g" "$HOME/.config/sway/config"
  if ! grep -q "jarvis-vault" "$HOME/.config/sway/config"; then
    sed -i '/^bindsym \$mod+v exec/a bindsym $mod+Shift+v exec '"$HOME"'/.local/bin/jarvis-vault' "$HOME/.config/sway/config"
  fi
fi

# Reload Sway live if running
if [[ -n "${SWAYSOCK:-}" ]]; then
  swaymsg reload || true
fi

echo ""
echo "=============================================================="
echo "  JARVIS OS v5.3 // PHASE 5B DEEP DEFENSE INSTALLED!"
echo ""
echo "  * AppArmor: enabled in kernel cmdline (reboot once to activate)"
echo "    Rollback if ever needed: sudo /usr/local/bin/jarvis-disable-apparmor"
echo "  * USBGuard: ACTIVE now — current devices whitelisted, unknown USB"
echo "    devices blocked & all USB ports auto-lock on Super+L!"
echo "    Rollback if ever needed: sudo /usr/local/bin/jarvis-disable-usbguard"
echo "  * Encrypted ~/Vault: click the green [Vault] bubble on your desktop"
echo "    or press Super+Shift+V to create/unlock your AES-256 folder."
echo "=============================================================="
