#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v1.0 // PUBLIC RELEASE PACKAGING KIT
# (Arch PKGBUILDs + Qt ABI ALPM Guard + Btrfs/Snapper Rollbacks + Calamares ISO)
#
# Transforms your tested JARVIS OS VM into a reproducible, distributable Arch OS:
#   1. Immediately installs `/usr/share/libalpm/hooks/95-jarvis-quickshell-qt-guard.hook`
#      so future `qt6-base` upgrades warn & flag Quickshell rebuilds automatically
#   2. Scaffolds `~/jarvis-release/` with 5 native Arch PKGBUILDs:
#        - `jarvis-daemon`   (Double Air-Gapped jarvisd@.service + jarvisd_linux.py + Polkit + udev)
#        - `jarvis-shell`    (Quickshell v8.0 HUD, helpers, Sway skel, GPU auto-detect session)
#        - `jarvis-theme`    (Silk wallpaper, bloom core PNGs, 21 holo SVGs, Jarvis-Spatial icons, Kvantum)
#        - `jarvis-security` (Production nftables w/ NO VM SSH hole, DoT DNS, MAC rand, sysctl, USBGuard)
#        - `jarvis-os-meta`  (Meta-package pulling the entire JARVIS OS stack)
#   3. Creates `scripts/enable-btrfs-rollbacks.sh` (Snapper + snap-pac + grub-btrfs + /boot hook)
#   4. Creates `scripts/build-packages.sh` (builds all 5 PKGBUILDs + local `jarvis-os` repo)
#   5. Creates `calamares-config/` (Btrfs + LUKS2 + subvolumes + Spatial Luxury branding)
#   6. Creates `scripts/build-iso.sh` (`archiso` releng + local repo + Calamares live ISO)
# ==============================================================================
set -euo pipefail

REL_DIR="$HOME/jarvis-release"
PKG_DIR="$REL_DIR/pkgbuilds"
SCR_DIR="$REL_DIR/scripts"
CAL_DIR="$REL_DIR/calamares-config"
REPO_DIR="$REL_DIR/repo/x86_64"

echo ""
echo "=============================================================="
echo "   J.A.R.V.I.S  O S  v1.0  //  PUBLIC RELEASE PACKAGING KIT   "
echo "=============================================================="
echo ""

mkdir -p "$PKG_DIR"/{jarvis-daemon,jarvis-shell,jarvis-theme,jarvis-security,jarvis-os-meta} \
         "$SCR_DIR" "$CAL_DIR"/{modules,branding/jarvis-os} "$REPO_DIR"

# ==============================================================================
# [1/6] Install Pacman ALPM Guard Hook on LIVE System (Qt6 ABI -> Quickshell)
# ==============================================================================
echo "[1/6] Installing Pacman ALPM Qt6-to-Quickshell ABI guard hook..."
sudo mkdir -p /usr/share/libalpm/hooks /usr/local/bin

cat <<'QT_GUARD_SH' | sudo tee /usr/local/bin/jarvis-qt-abi-check >/dev/null
#!/usr/bin/env bash
# Runs after qt6-base upgrades via ALPM hook to warn when Quickshell needs a rebuild
QT_VER="$(pacman -Q qt6-base 2>/dev/null | awk '{print $2}' | cut -d- -f1 || echo unknown)"
QS_PKG="$(pacman -Qq 2>/dev/null | grep -E '^quickshell(-git)?$' | head -n1 || true)"
if [[ -n "$QS_PKG" ]]; then
  echo ""
  echo "=================================================================="
  echo " [JARVIS OS GUARD] qt6-base updated to ${QT_VER}!"
  echo " If ${QS_PKG} was installed from AUR, rebuild it against Qt ${QT_VER}:"
  echo "   yay -S --rebuild --answerclean All ${QS_PKG}"
  echo "=================================================================="
  echo ""
  if command -v notify-send >/dev/null 2>&1; then
    for udir in /run/user/[0-9]*; do
      uid="$(basename "$udir")"
      uname="$(getent passwd "$uid" | cut -d: -f1 || true)"
      [[ -n "$uname" && -S "$udir/bus" ]] && \
        sudo -u "$uname" DBUS_SESSION_BUS_ADDRESS="unix:path=$udir/bus" \
        notify-send -u normal -t 8000 -a "JARVIS Update Guard" \
        "Qt updated to ${QT_VER}" "Rebuild ${QS_PKG} to prevent shell crashes." 2>/dev/null || true
    done
  fi
fi
QT_GUARD_SH
sudo chmod 755 /usr/local/bin/jarvis-qt-abi-check

cat <<'QT_HOOK_EOF' | sudo tee /usr/share/libalpm/hooks/95-jarvis-quickshell-qt-guard.hook >/dev/null
[Trigger]
Operation = Upgrade
Type = Package
Target = qt6-base

[Action]
Description = [JARVIS OS] Checking Quickshell ABI compatibility against updated qt6-base...
When = PostTransaction
Exec = /usr/local/bin/jarvis-qt-abi-check
QT_HOOK_EOF

# ==============================================================================
# [2/6] Generate 5 Clean Native Arch PKGBUILDs in ~/jarvis-release/pkgbuilds/
# ==============================================================================
echo "[2/6] Generating 5 native Arch PKGBUILDs in $PKG_DIR..."

# --- 2A) jarvis-daemon ---
cat <<'DAEMON_INST_EOF' > "$PKG_DIR/jarvis-daemon/jarvis-daemon.install"
post_install() {
  getent group jarvis-uinput >/dev/null || groupadd -r jarvis-uinput
  udevadm control --reload-rules 2>/dev/null || true
  udevadm trigger /dev/uinput 2>/dev/null || true
  systemctl daemon-reload 2>/dev/null || true
  echo "==> Add desktop users to jarvis-uinput & video groups, then enable:"
  echo "    sudo usermod -aG jarvis-uinput,video <user>"
  echo "    sudo systemctl enable --now jarvisd@<uid>.service"
}
post_upgrade() {
  post_install
}
DAEMON_INST_EOF

cat <<'DAEMON_PKG_EOF' > "$PKG_DIR/jarvis-daemon/PKGBUILD"
# Maintainer: JARVIS OS Project
pkgname=jarvis-daemon
pkgver=1.0.0
pkgrel=1
pkgdesc="JARVIS OS double air-gapped hand-gesture daemon (MediaPipe + /dev/uinput + IPC)"
arch=('any')
url="https://jarvis-os.local"
license=('MIT')
depends=('python' 'python-numpy' 'python-evdev' 'opencv' 'systemd' 'polkit' 'libnotify')
optdepends=(
  'android-tools: Zero-Wi-Fi USB DroidCam tunneling'
  'pipewire-pulse: PipeWire volume/mic integration'
  'brightnessctl: Hardware backlight gesture control'
  'playerctl: Media gesture control'
)
install=jarvis-daemon.install
source=('jarvis-daemon-src.tar.gz')
sha256sums=('SKIP')

package() {
  cd "$srcdir/jarvis-daemon-src"
  install -Dm755 jarvisd_linux.py "$pkgdir/usr/lib/jarvis/jarvisd_linux.py"
  install -Dm755 jarvisctl "$pkgdir/usr/bin/jarvisctl"
  install -Dm755 jarvisd-launch "$pkgdir/usr/bin/jarvisd-launch"
  install -Dm644 jarvisd@.service "$pkgdir/usr/lib/systemd/system/jarvisd@.service"
  install -Dm644 60-jarvisd-service.rules "$pkgdir/usr/share/polkit-1/rules.d/60-jarvisd-service.rules"
  install -Dm644 99-jarvis-uinput.rules "$pkgdir/usr/lib/udev/rules.d/99-jarvis-uinput.rules"
}
DAEMON_PKG_EOF

# --- 2B) jarvis-shell ---
cat <<'SHELL_PKG_EOF' > "$PKG_DIR/jarvis-shell/PKGBUILD"
# Maintainer: JARVIS OS Project
pkgname=jarvis-shell
pkgver=1.0.0
pkgrel=1
pkgdesc="JARVIS OS Spatial Luxury Quickshell HUD, OOBE Setup Wizard, Sway config & helpers"
arch=('any')
url="https://jarvis-os.local"
license=('MIT')
depends=(
  'sway' 'swaylock' 'swayidle' 'mako' 'foot' 'jq' 'grim' 'slurp' 'swappy'
  'wl-clipboard' 'cliphist' 'python' 'python-gobject' 'power-profiles-daemon'
  'pciutils' 'qt6-svg' 'networkmanager' 'bluez-utils' 'gocryptfs' 'fuse3'
)
optdepends=(
  'quickshell: Spatial Luxury QtQuick Wayland HUD'
  'greetd-regreet: Spatial Luxury graphical login greeter'
)
source=('jarvis-shell-src.tar.gz')
sha256sums=('SKIP')

package() {
  cd "$srcdir/jarvis-shell-src"
  # Quickshell HUD installed to /etc/skel AND /usr/share/jarvis/shell
  install -Dm644 shell.qml "$pkgdir/usr/share/jarvis/shell/shell.qml"
  install -Dm644 shell.qml "$pkgdir/etc/skel/.config/quickshell/jarvis/shell.qml"

  # Session & greeter GPU auto-detect launchers
  install -Dm755 jarvis-os-session "$pkgdir/usr/bin/jarvis-os-session"
  if [[ -f jarvis-greeter-session ]]; then
    install -Dm755 jarvis-greeter-session "$pkgdir/usr/bin/jarvis-greeter-session"
  fi

  # Wayland desktop session entry for display managers
  install -Dm644 jarvis-os.desktop "$pkgdir/usr/share/wayland-sessions/jarvis-os.desktop"

  # All JARVIS CLI & HUD helper tools -> /usr/bin + symlink compat in /etc/skel/.local/bin
  install -dm755 "$pkgdir/usr/bin" "$pkgdir/etc/skel/.local/bin"
  for binf in helpers/*; do
    [[ -f "$binf" ]] || continue
    bn="$(basename "$binf")"
    install -Dm755 "$binf" "$pkgdir/usr/bin/$bn"
    ln -sf "/usr/bin/$bn" "$pkgdir/etc/skel/.local/bin/$bn"
  done

  # Clean public Sway skel config + outputs.conf placeholder
  install -Dm644 sway-config "$pkgdir/etc/skel/.config/sway/config"
  install -Dm644 outputs.conf "$pkgdir/etc/skel/.config/sway/outputs.conf"
  install -Dm644 ui.json "$pkgdir/etc/skel/.config/jarvis/ui.json"

  # Pacman ALPM Qt6 ABI guard hook
  install -Dm755 jarvis-qt-abi-check "$pkgdir/usr/bin/jarvis-qt-abi-check"
  install -Dm644 95-jarvis-quickshell-qt-guard.hook "$pkgdir/usr/share/libalpm/hooks/95-jarvis-quickshell-qt-guard.hook"
}
SHELL_PKG_EOF

# --- 2C) jarvis-theme ---
cat <<'THEME_PKG_EOF' > "$PKG_DIR/jarvis-theme/PKGBUILD"
# Maintainer: JARVIS OS Project
pkgname=jarvis-theme
pkgver=1.0.0
pkgrel=1
pkgdesc="JARVIS OS Spatial Luxury dark-obsidian theme, silk wallpaper, holo icons & Kvantum SVG style"
arch=('any')
url="https://jarvis-os.local"
license=('MIT')
depends=('kvantum' 'kvantum-qt5' 'adw-gtk-theme' 'breeze-icons' 'papirus-icon-theme' 'inter-font' 'ttf-jetbrains-mono-nerd')
source=('jarvis-theme-src.tar.gz')
sha256sums=('SKIP')

package() {
  cd "$srcdir/jarvis-theme-src"

  # Wallpapers & pre-rendered bloom core rings
  install -dm755 "$pkgdir/usr/share/jarvis-os" "$pkgdir/etc/skel/.local/share/jarvis/holo-icons"
  for img in assets/*.png; do
    [[ -f "$img" ]] || continue
    install -Dm644 "$img" "$pkgdir/usr/share/jarvis-os/$(basename "$img")"
    install -Dm644 "$img" "$pkgdir/etc/skel/.local/share/jarvis/$(basename "$img")"
  done

  # 21 Glowing Ice-Cyan Holographic SVG app icons
  for svg in holo-icons/*.svg; do
    [[ -f "$svg" ]] || continue
    install -Dm644 "$svg" "$pkgdir/etc/skel/.local/share/jarvis/holo-icons/$(basename "$svg")"
  done

  # Jarvis-Spatial system icon theme (folders & mimetypes) -> system-wide /usr/share/icons
  if [[ -d Jarvis-Spatial ]]; then
    install -dm755 "$pkgdir/usr/share/icons/Jarvis-Spatial"
    cp -a Jarvis-Spatial/. "$pkgdir/usr/share/icons/Jarvis-Spatial/"
  fi

  # Kvantum JarvisSpatial theme -> system-wide /usr/share/Kvantum
  if [[ -d Kvantum-JarvisSpatial ]]; then
    install -dm755 "$pkgdir/usr/share/Kvantum/JarvisSpatial"
    cp -a Kvantum-JarvisSpatial/. "$pkgdir/usr/share/Kvantum/JarvisSpatial/"
    install -Dm644 kvantum.kvconfig "$pkgdir/etc/skel/.config/Kvantum/kvantum.kvconfig"
  fi

  # KDE color scheme + GTK3/GTK4/qt6ct/app skel configs
  [[ -f JarvisSpatial.colors ]] && install -Dm644 JarvisSpatial.colors "$pkgdir/usr/share/color-schemes/JarvisSpatial.colors"
  if [[ -d skel-config ]]; then
    install -dm755 "$pkgdir/etc/skel/.config"
    cp -a skel-config/. "$pkgdir/etc/skel/.config/"
  fi
}
THEME_PKG_EOF

# --- 2D) jarvis-security ---
cat <<'SEC_INST_EOF' > "$PKG_DIR/jarvis-security/jarvis-security.install"
post_install() {
  echo "==> Enabling JARVIS OS Privacy Fortress system services..."
  systemctl daemon-reload 2>/dev/null || true
  systemctl disable --now sshd.service firewalld.service ufw.service 2>/dev/null || true
  systemctl enable nftables.service usbguard.service apparmor.service 2>/dev/null || true
  if [[ ! -s /etc/usbguard/rules.conf ]] && command -v usbguard >/dev/null 2>&1; then
    usbguard generate-policy > /etc/usbguard/rules.conf 2>/dev/null || true
    chmod 600 /etc/usbguard/rules.conf 2>/dev/null || true
  fi
}
post_upgrade() {
  systemctl daemon-reload 2>/dev/null || true
}
SEC_INST_EOF

cat <<'SEC_PKG_EOF' > "$PKG_DIR/jarvis-security/PKGBUILD"
# Maintainer: JARVIS OS Project
pkgname=jarvis-security
pkgver=1.0.0
pkgrel=1
pkgdesc="JARVIS OS Privacy Fortress production defaults (nftables, DoT DNS, MAC rand, sysctl, USBGuard)"
arch=('any')
url="https://jarvis-os.local"
license=('MIT')
depends=('nftables' 'usbguard' 'apparmor' 'systemd' 'networkmanager')
backup=(
  'etc/nftables.conf'
  'etc/usbguard/usbguard-daemon.conf'
)
install=jarvis-security.install
source=('jarvis-security-src.tar.gz')
sha256sums=('SKIP')

package() {
  cd "$srcdir/jarvis-security-src"
  install -Dm644 nftables.conf "$pkgdir/etc/nftables.conf"
  install -Dm644 nftables-override.conf "$pkgdir/etc/systemd/system/nftables.service.d/override.conf"
  install -Dm644 99-jarvis-dot.conf "$pkgdir/etc/systemd/resolved.conf.d/99-jarvis-dot.conf"
  install -Dm644 99-jarvis-mac-privacy.conf "$pkgdir/etc/NetworkManager/conf.d/99-jarvis-mac-privacy.conf"
  install -Dm644 99-jarvis-hardening.conf "$pkgdir/etc/sysctl.d/99-jarvis-hardening.conf"
  install -Dm644 usbguard-daemon.conf "$pkgdir/etc/usbguard/usbguard-daemon.conf"
}
SEC_PKG_EOF

# --- 2E) jarvis-os-meta ---
cat <<'META_PKG_EOF' > "$PKG_DIR/jarvis-os-meta/PKGBUILD"
# Maintainer: JARVIS OS Project
pkgname=jarvis-os-meta
pkgver=1.0.0
pkgrel=1
pkgdesc="Complete JARVIS OS v1.0 Spatial Luxury desktop & Privacy Fortress meta-package"
arch=('any')
url="https://jarvis-os.local"
license=('MIT')
depends=(
  'jarvis-daemon'
  'jarvis-shell'
  'jarvis-theme'
  'jarvis-security'
  'firefox'
  'dolphin'
  'kate'
  'gwenview'
  'kcalc'
  'pavucontrol'
  'discover'
  'flatpak'
  'vlc'
  'ark'
  'p7zip'
  'btrfs-progs'
  'snapper'
  'snap-pac'
  'pipewire'
  'pipewire-pulse'
  'wireplumber'
)

package() {
  install -dm755 "$pkgdir/usr/share/jarvis-os"
  printf 'JARVIS OS v1.0.0\n' > "$pkgdir/usr/share/jarvis-os/release"
}
META_PKG_EOF

# ==============================================================================
# [3/6] Generate Btrfs + Snapper + snap-pac + grub-btrfs Rollback Enabler
# ==============================================================================
echo "[3/6] Creating Btrfs + Snapper automatic update rollback script..."
cat <<'BTRFS_ROLLBACK_EOF' > "$SCR_DIR/enable-btrfs-rollbacks.sh"
#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v1.0 // BTRFS + SNAPPER + SNAP-PAC AUTOMATIC UPDATE ROLLBACKS
#
# Configures automatic pre/post Btrfs snapshots on every `pacman` upgrade,
# automatic timeline cleanup, `/boot` ESP backup hook on kernel updates, and
# bootable GRUB snapshot menu entries (when GRUB is installed).
# ==============================================================================
set -euo pipefail

ROOT_FS="$(findmnt -n -o FSTYPE / 2>/dev/null || echo unknown)"
echo "Root filesystem detected: ${ROOT_FS}"

if [[ "$ROOT_FS" != "btrfs" ]]; then
  echo ""
  echo "NOTE: Your current VM root '/' is formatted as '${ROOT_FS}', not 'btrfs'."
  echo "      Snapper Btrfs rollbacks require a Btrfs root filesystem."
  echo "      When you install JARVIS OS from the v1.0 Calamares ISO, it formats"
  echo "      the target disk as Btrfs (@, @home, @snapshots, @cache, @log)"
  echo "      and runs this script automatically during installation!"
  exit 0
fi

echo "[1/5] Installing snapper, snap-pac, and boot snapshot tools..."
PKGS=(btrfs-progs snapper snap-pac inotify-tools rsync)
if command -v grub-mkconfig >/dev/null 2>&1; then
  PKGS+=(grub-btrfs)
fi
sudo pacman -S --noconfirm --needed "${PKGS[@]}"

echo "[2/5] Configuring Snapper 'root' profile cleanly..."
if ! sudo snapper -c root list >/dev/null 2>&1; then
  if mountpoint -q /.snapshots 2>/dev/null; then
    sudo umount /.snapshots
    sudo rmdir /.snapshots
    sudo snapper -c root create-config /
    sudo btrfs subvolume delete /.snapshots
    sudo mkdir -p /.snapshots
    sudo mount -a
  else
    sudo snapper -c root create-config /
  fi
fi

# Tune retention limits (clean, lean defaults for everyday laptops)
sudo snapper -c root set-config \
  ALLOW_GROUPS="wheel" \
  SYNC_ACL="yes" \
  TIMELINE_CREATE="yes" \
  TIMELINE_CLEANUP="yes" \
  TIMELINE_LIMIT_HOURLY="5" \
  TIMELINE_LIMIT_DAILY="7" \
  TIMELINE_LIMIT_WEEKLY="2" \
  TIMELINE_LIMIT_MONTHLY="1" \
  TIMELINE_LIMIT_YEARLY="0" \
  NUMBER_CLEANUP="yes" \
  NUMBER_LIMIT="15" \
  NUMBER_LIMIT_IMPORTANT="10"

sudo chmod 750 /.snapshots
sudo chgrp wheel /.snapshots

echo "[3/5] Installing /boot backup hook (protects non-Btrfs ESP kernels during rollbacks)..."
sudo mkdir -p /usr/share/libalpm/hooks
cat <<'BOOT_HOOK_EOF' | sudo tee /usr/share/libalpm/hooks/50-jarvis-bootbackup.hook >/dev/null
[Trigger]
Operation = Upgrade
Operation = Install
Operation = Remove
Type = Path
Target = usr/lib/modules/*/vmlinuz

[Action]
Depends = rsync
Description = [JARVIS OS] Backing up /boot to /.bootbackup before kernel update...
When = PreTransaction
Exec = /usr/bin/rsync -a --delete /boot/ /.bootbackup/
BOOT_HOOK_EOF

echo "[4/5] Enabling Snapper timers & GRUB snapshot daemon..."
sudo systemctl enable --now snapper-timeline.timer snapper-cleanup.timer
if systemctl list-unit-files grub-btrfsd.service >/dev/null 2>&1; then
  sudo systemctl enable --now grub-btrfsd.service || true
  if [[ -f /boot/grub/grub.cfg ]]; then
    sudo grub-mkconfig -o /boot/grub/grub.cfg || true
  fi
fi

echo "[5/5] Taking baseline JARVIS OS v1.0 snapshot..."
sudo snapper -c root create -d "JARVIS OS v1.0 Baseline"
sudo snapper -c root list | tail -n 5
echo "Done! Every future 'pacman' update now creates automatic pre/post rollback snapshots."
BTRFS_ROLLBACK_EOF
chmod +x "$SCR_DIR/enable-btrfs-rollbacks.sh"

# ==============================================================================
# [4/6] Generate Package + Local Repo Builder (scripts/build-packages.sh)
# ==============================================================================
echo "[4/6] Creating local Arch package & repo builder ($SCR_DIR/build-packages.sh)..."
cat <<'BUILD_PKGS_EOF' > "$SCR_DIR/build-packages.sh"
#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v1.0 // BUILD ALL 5 NATIVE ARCH PACKAGES & LOCAL PACMAN REPO
#
# Harvests your live, tested JARVIS OS v8.0 files into clean source tarballs,
# builds *.pkg.tar.zst packages with `makepkg`, pulls in your compiled
# `quickshell` package if present in pacman cache, and indexes
# ~/jarvis-release/repo/x86_64/jarvis-os.db.tar.zst via `repo-add`.
# ==============================================================================
set -euo pipefail

REL_DIR="$HOME/jarvis-release"
PKG_DIR="$REL_DIR/pkgbuilds"
REPO_DIR="$REL_DIR/repo/x86_64"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

mkdir -p "$REPO_DIR"
sudo pacman -S --noconfirm --needed base-devel pacman-contrib >/dev/null

echo "[1/6] Staging jarvis-daemon source tarball..."
D_SRC="$STAGE/jarvis-daemon-src"
mkdir -p "$D_SRC"
cp "$HOME/.jarvis-os/jarvisd_linux.py" "$D_SRC/jarvisd_linux.py"
cp "$HOME/.local/bin/jarvisctl" "$D_SRC/jarvisctl"
cat <<'EOF' > "$D_SRC/jarvisd-launch"
#!/usr/bin/env bash
set -euo pipefail
UID_NOW="$(id -u)"
HOME_DIR="$(getent passwd "$UID_NOW" | cut -d: -f6)"
export HOME="$HOME_DIR"
export XDG_RUNTIME_DIR="/run/user/$UID_NOW"
[[ -S "$XDG_RUNTIME_DIR/bus" ]] && export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
mkdir -p -m 700 "$XDG_RUNTIME_DIR/jarvis"
PY_BIN="$HOME_DIR/.jarvis-os/venv/bin/python"
[[ -x "$PY_BIN" ]] || PY_BIN="/usr/bin/python3"
exec "$PY_BIN" /usr/lib/jarvis/jarvisd_linux.py
EOF
cat <<'EOF' > "$D_SRC/jarvisd@.service"
[Unit]
Description=JARVIS OS Double Air-Gapped Spatial Gesture Daemon (UID %i)
BindsTo=user@%i.service
After=user@%i.service nftables.service

[Service]
Type=simple
User=%i
Group=jarvis-uinput
SupplementaryGroups=video audio
ExecStart=/usr/bin/jarvisd-launch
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
EOF
cat <<'EOF' > "$D_SRC/60-jarvisd-service.rules"
polkit.addRule(function(action, subject) {
    if (action.id == "org.freedesktop.systemd1.manage-units" &&
        /^jarvisd@[0-9]+\.service$/.test(action.lookup("unit")) &&
        subject.isInGroup("wheel")) {
        return polkit.Result.YES;
    }
});
EOF
cat <<'EOF' > "$D_SRC/99-jarvis-uinput.rules"
KERNEL=="uinput", MODE="0660", GROUP="jarvis-uinput", OPTIONS+="static_node=uinput"
EOF
tar -czf "$PKG_DIR/jarvis-daemon/jarvis-daemon-src.tar.gz" -C "$STAGE" jarvis-daemon-src

echo "[2/6] Staging jarvis-shell source tarball..."
S_SRC="$STAGE/jarvis-shell-src"
mkdir -p "$S_SRC/helpers"
cp "$HOME/.config/quickshell/jarvis/shell.qml" "$S_SRC/shell.qml"
cp /usr/local/bin/jarvis-os-session "$S_SRC/jarvis-os-session"
[[ -f /usr/local/bin/jarvis-greeter-session ]] && cp /usr/local/bin/jarvis-greeter-session "$S_SRC/jarvis-greeter-session"
cp /usr/local/bin/jarvis-qt-abi-check "$S_SRC/jarvis-qt-abi-check"
cp /usr/share/libalpm/hooks/95-jarvis-quickshell-qt-guard.hook "$S_SRC/95-jarvis-quickshell-qt-guard.hook"

for hf in "$HOME/.local/bin"/jarvis-*; do
  [[ -f "$hf" ]] || continue
  cp "$hf" "$S_SRC/helpers/$(basename "$hf")"
done

# Sanitize hardcoded /home/<user> -> $HOME in skel Sway config!
sed "s|$HOME|\$HOME|g" "$HOME/.config/sway/config" > "$S_SRC/sway-config"
printf '# Managed by JARVIS OS Display Settings\n' > "$S_SRC/outputs.conf"
printf '{\n  "showDesktopApps": true,\n  "showCoreDisk": true,\n  "useHoloIcons": true,\n  "chimesEnabled": true\n}\n' > "$S_SRC/ui.json"
cat <<'EOF' > "$S_SRC/jarvis-os.desktop"
[Desktop Entry]
Name=JARVIS OS (Spatial Luxury)
Comment=Hardened Wayland Spatial Desktop powered by Sway & Quickshell
Exec=/usr/bin/jarvis-os-session
Type=Application
DesktopNames=sway
EOF
tar -czf "$PKG_DIR/jarvis-shell/jarvis-shell-src.tar.gz" -C "$STAGE" jarvis-shell-src

echo "[3/6] Staging jarvis-theme source tarball..."
T_SRC="$STAGE/jarvis-theme-src"
mkdir -p "$T_SRC/assets" "$T_SRC/holo-icons" "$T_SRC/skel-config"/{gtk-3.0,gtk-4.0,qt6ct/colors,qt5ct/colors,environment.d}
for img in wallpaper_v7.png wallpaper.png core_outer.png core_inner.png; do
  [[ -f "$HOME/.local/share/jarvis/$img" ]] && cp "$HOME/.local/share/jarvis/$img" "$T_SRC/assets/$img"
done
cp "$HOME/.local/share/jarvis/holo-icons"/*.svg "$T_SRC/holo-icons/" 2>/dev/null || true
[[ -d "$HOME/.local/share/icons/Jarvis-Spatial" ]] && cp -a "$HOME/.local/share/icons/Jarvis-Spatial" "$T_SRC/Jarvis-Spatial"
[[ -d "$HOME/.config/Kvantum/JarvisSpatial" ]] && cp -a "$HOME/.config/Kvantum/JarvisSpatial" "$T_SRC/Kvantum-JarvisSpatial"
printf '[General]\ntheme=JarvisSpatial\n' > "$T_SRC/kvantum.kvconfig"
[[ -f "$HOME/.local/share/color-schemes/JarvisSpatial.colors" ]] && cp "$HOME/.local/share/color-schemes/JarvisSpatial.colors" "$T_SRC/JarvisSpatial.colors"

for f in kdeglobals dolphinrc katerc gwenviewrc kcalcrc; do
  [[ -f "$HOME/.config/$f" ]] && cp "$HOME/.config/$f" "$T_SRC/skel-config/$f"
done
cp "$HOME/.config/gtk-3.0"/* "$T_SRC/skel-config/gtk-3.0/" 2>/dev/null || true
cp "$HOME/.config/gtk-4.0"/* "$T_SRC/skel-config/gtk-4.0/" 2>/dev/null || true
cp "$HOME/.config/qt6ct/colors/jarvis.conf" "$T_SRC/skel-config/qt6ct/colors/jarvis.conf" 2>/dev/null || true
cp "$HOME/.config/qt5ct/colors/jarvis.conf" "$T_SRC/skel-config/qt5ct/colors/jarvis.conf" 2>/dev/null || true
cat <<'EOF' > "$T_SRC/skel-config/qt6ct/qt6ct.conf"
[Appearance]
custom_palette=true
icon_theme=Jarvis-Spatial
style=kvantum

[Fonts]
fixed="JetBrainsMono Nerd Font,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
general="Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
EOF
cp "$T_SRC/skel-config/qt6ct/qt6ct.conf" "$T_SRC/skel-config/qt5ct/qt5ct.conf"
cp "$HOME/.config/environment.d/99-jarvis-theme.conf" "$T_SRC/skel-config/environment.d/99-jarvis-theme.conf" 2>/dev/null || true
tar -czf "$PKG_DIR/jarvis-theme/jarvis-theme-src.tar.gz" -C "$STAGE" jarvis-theme-src

echo "[4/6] Staging jarvis-security (PRODUCTION — Zero VM SSH hole, Multi-user USBGuard)..."
SEC_SRC="$STAGE/jarvis-security-src"
mkdir -p "$SEC_SRC"
cat <<'EOF' > "$SEC_SRC/nftables.conf"
#!/usr/sbin/nft -f
# JARVIS OS v1.0 Production Firewall (Default-Deny Inbound, No SSH Hole)
flush ruleset

table inet jarvis_fortress {
  chain input {
    type filter hook input priority 0; policy drop;
    iif "lo" accept
    ct state invalid drop
    ct state established,related accept
    ip6 nexthdr icmpv6 icmpv6 type { destination-unreachable, packet-too-big, time-exceeded, parameter-problem, nd-router-advert, nd-neighbor-solicit, nd-neighbor-advert } accept
    ip protocol icmp icmp type { destination-unreachable, time-exceeded, parameter-problem } accept
  }
  chain forward {
    type filter hook forward priority 0; policy drop;
  }
  chain output {
    type filter hook output priority 0; policy accept;
    # Double Air-Gap backup layer alongside systemd jarvisd@.service cgroup eBPF
    meta skgid "jarvis-uinput" ip daddr != { 127.0.0.0/8, 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16 } counter drop
    meta skgid "jarvis-uinput" ip6 daddr != ::1 counter drop
  }
}
EOF
printf '[Service]\nRemainAfterExit=yes\n' > "$SEC_SRC/nftables-override.conf"
printf '[Resolve]\nDNS=1.1.1.1#cloudflare-dns.com 9.9.9.9#dns.quad9.net\nDNSOverTLS=opportunistic\n' > "$SEC_SRC/99-jarvis-dot.conf"
printf '[device]\nwifi.scan-rand-mac-address=yes\n[connection]\nwifi.cloned-mac-address=random\nethernet.cloned-mac-address=preserve\n' > "$SEC_SRC/99-jarvis-mac-privacy.conf"
cat <<'EOF' > "$SEC_SRC/99-jarvis-hardening.conf"
kernel.kptr_restrict = 2
kernel.dmesg_restrict = 1
kernel.yama.ptrace_scope = 2
kernel.unprivileged_bpf_disabled = 1
fs.suid_dumpable = 0
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
net.ipv4.icmp_echo_ignore_broadcasts = 1
net.ipv4.conf.all.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
EOF
# Multi-user USBGuard config (uses wheel group instead of hardcoded username!)
cat <<'EOF' > "$SEC_SRC/usbguard-daemon.conf"
RuleFile=/etc/usbguard/rules.conf
ImplicitPolicyTarget=block
PresentDevicePolicy=apply-policy
PresentControllerPolicy=keep
InsertedDevicePolicy=apply-policy
RestoreControllerDeviceState=false
DeviceManagerBackend=uevent
IPCAllowedUsers=root
IPCAllowedGroups=wheel
IPCAccessControlFiles=/etc/usbguard/IPCAccessControl.d/
DeviceRulesWithPort=false
AuditBackend=FileAudit
AuditFilePath=/var/log/usbguard/usbguard-audit.log
EOF
tar -czf "$PKG_DIR/jarvis-security/jarvis-security-src.tar.gz" -C "$STAGE" jarvis-security-src

echo "[5/6] Building all 5 Arch packages with makepkg..."
rm -f "$REPO_DIR"/jarvis-*.pkg.tar.zst "$REPO_DIR"/jarvis-os.db* "$REPO_DIR"/jarvis-os.files*
for pkg in jarvis-daemon jarvis-shell jarvis-theme jarvis-security jarvis-os-meta; do
  echo "  --> Building $pkg..."
  (
    cd "$PKG_DIR/$pkg"
    rm -rf src pkg *.pkg.tar.zst
    makepkg -f --nodeps --noconfirm
    cp -f *.pkg.tar.zst "$REPO_DIR/"
  )
done

# Pull compiled quickshell package from yay/paru/pacman cache into local repo if available!
for qcache in "$HOME/.cache/yay/quickshell"*/*.pkg.tar.zst "$HOME/.cache/paru/clone/quickshell"*/*.pkg.tar.zst /var/cache/pacman/pkg/quickshell*.pkg.tar.zst; do
  if [[ -f "$qcache" ]]; then
    cp -f "$qcache" "$REPO_DIR/"
    echo "  --> Bundled compiled $(basename "$qcache") into local repo!"
  fi
done

echo "[6/6] Indexing local Arch repository -> $REPO_DIR/jarvis-os.db.tar.zst..."
repo-add "$REPO_DIR/jarvis-os.db.tar.zst" "$REPO_DIR"/*.pkg.tar.zst

echo ""
echo "=============================================================="
echo "  ALL JARVIS OS v1.0 PACKAGES BUILT & INDEXED!"
ls -lh "$REPO_DIR"/*.pkg.tar.zst
echo "=============================================================="
BUILD_PKGS_EOF
chmod +x "$SCR_DIR/build-packages.sh"

# ==============================================================================
# [5/6] Generate Complete Calamares Installer Configuration Tree
# ==============================================================================
echo "[5/6] Writing Calamares Spatial Luxury installer configs ($CAL_DIR)..."

cat <<'CAL_SET_EOF' > "$CAL_DIR/settings.conf"
# JARVIS OS v1.0 - Calamares Installer Sequence
modules-search: [ local, /usr/lib/calamares/modules ]

sequence:
- show:
  - welcome
  - locale
  - keyboard
  - partition
  - users
  - summary
- exec:
  - partition
  - mount
  - unpackfs
  - machineid
  - fstab
  - locale
  - keyboard
  - localecfg
  - luksbootkeyfile
  - initcpiocfg
  - initcpio
  - users
  - displaymanager
  - networkcfg
  - hwclock
  - services-systemd
  - bootloader
  - shellprocess@jarvis
  - umount
- show:
  - finished

branding: jarvis-os
prompt-install: true
dont-chroot: false
oem-setup: false
disable-cancel: false
disable-cancel-during-exec: true
quit-at-end: false
CAL_SET_EOF

cat <<'CAL_BRAND_EOF' > "$CAL_DIR/branding/jarvis-os/branding.desc"
---
componentName: jarvis-os
welcomeStyleCalamares: false
welcomeExpandingLogo: true
windowExpanding: normal
windowSize: 1024px,640px
windowPlacement: center

strings:
    productName:         "JARVIS OS"
    shortProductName:    "JARVIS OS"
    version:             "1.0 Spatial Luxury"
    shortVersion:        "1.0"
    versionedName:       "JARVIS OS 1.0 Spatial Luxury"
    shortVersionedName:  "JARVIS OS 1.0"
    bootloaderEntryName: "JARVIS OS"
    productUrl:          "https://jarvis-os.local"
    supportUrl:          "https://jarvis-os.local"

images:
    productLogo:         "logo.png"
    productIcon:         "logo.png"
    productWelcome:      "welcome.png"

style:
    SidebarBackground:        "#070b13"
    SidebarText:              "#cbdcef"
    SidebarTextCurrent:       "#040a12"
    SidebarBackgroundCurrent: "#38e8ff"
CAL_BRAND_EOF

cat <<'CAL_PART_EOF' > "$CAL_DIR/modules/partition.conf"
---
efiSystemPartition:     "/boot/efi"
efiSystemPartitionSize: 512M
userSwapChoices:
    - none
    - small
    - suspend
    - file
drawNestedPartitions:   false
alwaysShowPartitionLabels: true
allowManualPartitioning: true
initialPartitioningChoice: erase
initialSwapChoice: small
defaultFileSystemType:  "btrfs"
availableFileSystemTypes:  ["btrfs", "ext4"]
enableLuksAutomatedPartitioning: true
luksGeneration: luks2
CAL_PART_EOF

cat <<'CAL_MNT_EOF' > "$CAL_DIR/modules/mount.conf"
---
extraMounts:
    - device: proc
      fs: proc
      mountPoint: /proc
    - device: sys
      fs: sysfs
      mountPoint: /sys
    - device: /dev
      mountPoint: /dev
      options: [ bind ]
    - device: tmpfs
      fs: tmpfs
      mountPoint: /run
    - device: /run/udev
      mountPoint: /run/udev
      options: [ bind ]
    - device: efivarfs
      fs: efivarfs
      mountPoint: /sys/firmware/efi/efivars
      efi: true

btrfsSubvolumes:
    - mountPoint: /
      subvolume: /@
    - mountPoint: /home
      subvolume: /@home
    - mountPoint: /.snapshots
      subvolume: /@snapshots
    - mountPoint: /var/cache
      subvolume: /@cache
    - mountPoint: /var/log
      subvolume: /@log

mountOptions:
    - filesystem: default
      options: [ defaults, noatime ]
    - filesystem: btrfs
      options: [ defaults, noatime, compress=zstd:1, space_cache=v2 ]
CAL_MNT_EOF

cat <<'CAL_USERS_EOF' > "$CAL_DIR/modules/users.conf"
---
defaultGroups:
    - name: users
      must_exist: true
      system: true
    - name: wheel
      must_exist: true
      system: true
    - name: video
      must_exist: true
      system: true
    - name: audio
      must_exist: true
      system: true
    - name: jarvis-uinput
      must_exist: false
      system: true
autologinGroup: autologin
doAutologin: false
sudoersGroup: wheel
setRootPassword: false
doReusePassword: true
allowWeakPasswords: false
userShell: /bin/bash
CAL_USERS_EOF

cat <<'CAL_SHELL_EOF' > "$CAL_DIR/modules/shellprocess-jarvis.conf"
---
dontChroot: false
timeout: 300
script:
    - command: "systemctl enable NetworkManager.service greetd.service nftables.service usbguard.service apparmor.service power-profiles-daemon.service bluetooth.service"
    - command: "systemctl disable sshd.service firewalld.service ufw.service || true"
    - command: "for u in /home/*; do uid=$(id -u $(basename $u) 2>/dev/null || true); [ -n \"$uid\" ] && systemctl enable jarvisd@${uid}.service || true; done"
    - command: "/usr/bin/jarvis-enable-btrfs-rollbacks || true"
CAL_SHELL_EOF

# ==============================================================================
# [6/6] Generate Bootable Archiso + Calamares ISO Builder (scripts/build-iso.sh)
# ==============================================================================
echo "[6/6] Creating bootable archiso + Calamares ISO pipeline ($SCR_DIR/build-iso.sh)..."
cat <<'BUILD_ISO_EOF' > "$SCR_DIR/build-iso.sh"
#!/usr/bin/env bash
# ==============================================================================
# JARVIS OS v1.0 // BOOTABLE ARCHISO + CALAMARES LIVE ISO BUILDER
#
# Builds a hybrid UEFI + BIOS bootable ISO (`~/jarvis-release/out/jarvis-os-*.iso`)
# using official Arch `archiso` releng profile + your local `jarvis-os` repo.
# ==============================================================================
set -euo pipefail

REL_DIR="$HOME/jarvis-release"
REPO_DIR="$REL_DIR/repo/x86_64"
PROF_DIR="$REL_DIR/archiso-profile"
WORK_DIR="/tmp/jarvis-archiso-work"
OUT_DIR="$REL_DIR/out"
TMP_REPO="/tmp/jarvis-local-repo"

if [[ ! -f "$REPO_DIR/jarvis-os.db.tar.zst" ]]; then
  echo "Local repo not built yet — running build-packages.sh first..."
  "$REL_DIR/scripts/build-packages.sh"
fi

echo "[1/5] Installing archiso & copying official Arch releng profile..."
sudo pacman -S --noconfirm --needed archiso squashfs-tools libisoburn dosfstools mtools edk2-ovmf >/dev/null

rm -rf "$PROF_DIR"
cp -a /usr/share/archiso/configs/releng "$PROF_DIR"

echo "[2/5] Configuring profiledef.sh & pacman.conf (top-priority [jarvis-os] local repo)..."
cat <<'PROFDEF_EOF' > "$PROF_DIR/profiledef.sh"
#!/usr/bin/env bash
iso_name="jarvis-os"
iso_label="JARVIS_OS_1_0"
iso_publisher="JARVIS OS Project"
iso_application="JARVIS OS 1.0 Spatial Luxury Live/Install Media"
iso_version="1.0.0"
install_dir="arch"
buildmodes=('iso')
bootmodes=('bios.syslinux.mbr' 'bios.syslinux.eltorito' 'uefi-ia32.systemd-boot.esp' 'uefi-x64.systemd-boot.esp' 'uefi-ia32.systemd-boot.eltorito' 'uefi-x64.systemd-boot.eltorito')
arch="x86_64"
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'xz' '-Xbcj' 'x86' '-b' '1M' '-Xdict-size' '1M')
bootstrap_tarball_compression=('zstd' '-c' '-T0' '--auto-threads=logical' '--long' '-19')
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/root"]="0:0:750"
  ["/usr/bin/jarvis-enable-btrfs-rollbacks"]="0:0:755"
  ["/usr/bin/jarvis-install"]="0:0:755"
)
PROFDEF_EOF

# Stage local repo inside /tmp so mkarchiso's chroot can read it reliably (per ArchWiki!)
rm -rf "$TMP_REPO"
mkdir -p "$TMP_REPO"
cp -a "$REPO_DIR"/. "$TMP_REPO/"

# Prepend [jarvis-os] above [core]/[extra] in archiso pacman.conf
python3 - "$PROF_DIR/pacman.conf" "$TMP_REPO" <<'PY_PAC_EOF'
import sys
pconf, trepo = sys.argv[1], sys.argv[2]
txt = open(pconf, "r", encoding="utf-8").read()
repo_block = (
    "\n[jarvis-os]\n"
    "SigLevel = Optional TrustAll\n"
    f"Server = file://{trepo}\n\n"
)
if "[jarvis-os]" not in txt:
    txt = txt.replace("[core]", repo_block + "[core]", 1)
open(pconf, "w", encoding="utf-8").write(txt)
PY_PAC_EOF

echo "[3/5] Adding JARVIS OS v1.0 packages to packages.x86_64..."
cat <<'PKGS_EOF' >> "$PROF_DIR/packages.x86_64"

# === JARVIS OS v1.0 Spatial Luxury + Privacy Fortress ===
jarvis-os-meta
greetd
greetd-regreet
grub
grub-btrfs
efibootmgr
inotify-tools
rsync
archinstall
PKGS_EOF

# Include quickshell automatically if bundled into the local repo
if ls "$TMP_REPO"/quickshell*.pkg.tar.zst >/dev/null 2>&1; then
  QNAME="$(pacman -Qp --query "$TMP_REPO"/quickshell*.pkg.tar.zst 2>/dev/null | awk '{print $1}' | head -n1 || true)"
  [[ -n "$QNAME" ]] && echo "$QNAME" >> "$PROF_DIR/packages.x86_64"
fi
# Include calamares automatically if the user added a calamares pkg.tar.zst to the local repo
if ls "$TMP_REPO"/calamares*.pkg.tar.zst >/dev/null 2>&1; then
  echo "calamares" >> "$PROF_DIR/packages.x86_64"
fi

echo "[4/5] Injecting Calamares configs, Btrfs rollback helper & live user into airootfs..."
mkdir -p "$PROF_DIR/airootfs/etc/calamares" "$PROF_DIR/airootfs/usr/bin" "$PROF_DIR/airootfs/etc/greetd"
cp -a "$REL_DIR/calamares-config"/. "$PROF_DIR/airootfs/etc/calamares/"
cp "$REL_DIR/scripts/enable-btrfs-rollbacks.sh" "$PROF_DIR/airootfs/usr/bin/jarvis-enable-btrfs-rollbacks"
chmod 755 "$PROF_DIR/airootfs/usr/bin/jarvis-enable-btrfs-rollbacks"

# Universal installer launcher (runs Calamares GUI if installed, or guided Btrfs archinstall fallback!)
cat <<'INST_WRAP_EOF' > "$PROF_DIR/airootfs/usr/bin/jarvis-install"
#!/usr/bin/env bash
set -euo pipefail
if command -v calamares >/dev/null 2>&1; then
  exec sudo -E calamares
else
  echo "Launching JARVIS OS guided Btrfs + LUKS2 installer (archinstall)..."
  exec sudo archinstall
fi
INST_WRAP_EOF
chmod 755 "$PROF_DIR/airootfs/usr/bin/jarvis-install"

# Copy branding wallpaper into Calamares branding folder if present
if [[ -f "$HOME/.local/share/jarvis/wallpaper_v7.png" ]]; then
  cp "$HOME/.local/share/jarvis/wallpaper_v7.png" "$PROF_DIR/airootfs/etc/calamares/branding/jarvis-os/welcome.png"
  cp "$HOME/.local/share/jarvis/wallpaper_v7.png" "$PROF_DIR/airootfs/etc/calamares/branding/jarvis-os/logo.png"
fi

echo "[5/5] Building bootable JARVIS OS v1.0 ISO with mkarchiso..."
sudo rm -rf "$WORK_DIR"
mkdir -p "$OUT_DIR"
sudo mkarchiso -v -w "$WORK_DIR" -o "$OUT_DIR" "$PROF_DIR"

echo ""
echo "=============================================================="
echo "  BOOTABLE JARVIS OS v1.0 ISO BUILT SUCCESSFULLY!"
ls -lh "$OUT_DIR"/jarvis-os-*.iso
echo "  Test in VirtualBox or QEMU/KVM directly from $OUT_DIR"
echo "=============================================================="
BUILD_ISO_EOF
chmod +x "$SCR_DIR/build-iso.sh"

echo ""
echo "=============================================================="
echo "  JARVIS OS v1.0 // PUBLIC RELEASE PACKAGING KIT READY!"
echo "  * Live Qt6-to-Quickshell ALPM Guard Hook installed right now."
echo "  * Release workspace created at: $REL_DIR"
echo "    - pkgbuilds/         (5 native Arch PKGBUILDs)"
echo "    - calamares-config/  (Btrfs + LUKS2 + Spatial Luxury branding)"
echo "    - scripts/enable-btrfs-rollbacks.sh"
echo "    - scripts/build-packages.sh"
echo "    - scripts/build-iso.sh"
echo "=============================================================="
