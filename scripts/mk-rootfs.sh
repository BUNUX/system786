#!/bin/bash
# Build the system786 userland (Ubuntu noble + Pop!_OS COSMIC packages)
# without sudo, using user namespaces, then configure it: COSMIC Wayland
# desktop with greeter (root/live accounts), PipeWire audio, Firefox AppImage,
# DHCP networking.
set -euo pipefail
S360="$(cd "$(dirname "$0")/.." && pwd)"
source "$S360/scripts/kernel-env.sh"
# Single-id user namespace: non-root groups (e.g. root:staff) are not mapped,
# so let tar extract without trying to apply archive ownership.
export TAR_OPTIONS="--no-same-owner"
# Edition/profile: "full" (system786 vista desktop) or "ter" (terminal-only
# system786 ter).  Each variant has its own generated rootfs tree.
VARIANT="${1:-${VARIANT:-full}}"
case "$VARIANT" in
  full)
    VARIANT_NAME="system786"
    VARIANT_HOST="system786"
    ;;
  ter)
    VARIANT_NAME="system786 ter"
    VARIANT_HOST="system786-ter"
    ;;
  *)
    echo "XƏTA: naməlum variant: $VARIANT (full|ter)" >&2
    exit 1
    ;;
esac
TARGET="$S360/rootfs/$VARIANT"

# Run a command inside the target with /proc mounted in a private
# user+mount+PID namespace.  Package postinst scripts (notably OpenJDK) check
# for a mounted /proc, which the unprivileged chroot alone cannot provide.
chroot_cmd() {
  unshare -Ur -m -p -f --mount-proc="$TARGET/proc" chroot "$TARGET" "$@"
}

# chown() shim: dpkg must not abort on unmapped groups (shadow, mail, ...).
gcc -shared -fPIC -O2 -o "$S360/build/chown-shim.so" "$S360/scripts/chown-shim.c"

if [ ! -d "$TARGET/etc" ]; then
  mmdebstrap --mode=unshare --variant=standard \
    --components=main,universe \
    --keyring=/usr/share/keyrings/ubuntu-archive-keyring.gpg \
    --setup-hook="mkdir -p \"\$1\"/usr/lib \"\$1\"/etc && install -m 0644 $S360/build/chown-shim.so \"\$1\"/usr/lib/chown-shim.so && echo /usr/lib/chown-shim.so > \"\$1\"/etc/ld.so.preload" \
    --include="fuse3 libfuse2t64 fonts-dejavu-core fonts-liberation \
      libgtk-3-0t64 libdbus-glib-1-2 libdbus-1-3 libasound2t64 libpulse0 \
      libxtst6 libxcomposite1 libxdamage1 libxfixes3 libxrandr2 libgbm1 \
      libxcb-shm0 libx11-xcb1 libxcursor1 libxi6 libxt6t64 libegl1 libgl1 \
      libglx-mesa0 libgl1-mesa-dri libegl-mesa0 \
      ca-certificates iproute2 isc-dhcp-client curl wget nano" \
    noble "$TARGET" http://apt.pop-os.org/ubuntu
fi

# Single-id user namespaces cannot represent groups such as shadow(42),
# messagebus or adm, so dpkg/apt chown calls would fail with EINVAL.  Keep the
# chown shim preloaded during every chroot apt/dpkg run and remove it at the
# end.  policy-rc.d stops postinst scripts from starting services in chroot.
install -Dm0644 "$S360/build/chown-shim.so" "$TARGET/usr/lib/chown-shim.so"
echo /usr/lib/chown-shim.so > "$TARGET/etc/ld.so.preload"
printf '#!/bin/sh\nexit 101\n' > "$TARGET/usr/sbin/policy-rc.d"
chmod 0755 "$TARGET/usr/sbin/policy-rc.d"

# Ubuntu sources: updates/security + multiverse (firmware, games, 32-bit
# libraries).  Rewrite deterministically so previously built rootfs trees
# also pick up the multiverse pocket.
cat > "$TARGET/etc/apt/sources.list" <<'EOF'
deb http://apt.pop-os.org/ubuntu noble main universe multiverse
deb http://apt.pop-os.org/ubuntu noble-updates main universe multiverse
deb http://apt.pop-os.org/ubuntu noble-security main universe multiverse
EOF

# --- Pop!_OS release repository (COSMIC desktop packages) ------------------
if [ ! -f "$TARGET/etc/apt/sources.list.d/pop-os-release.list" ]; then
  install -Dm644 "$S360/scripts/pop-archive-keyring.gpg" \
    "$TARGET/usr/share/keyrings/pop-archive-keyring.gpg"
  cat > "$TARGET/etc/apt/sources.list.d/pop-os-release.list" <<'EOF'
deb [signed-by=/usr/share/keyrings/pop-archive-keyring.gpg] http://apt.pop-os.org/release noble main
EOF
fi

# --- desktop + applications (inside the user namespace) --------------------
if [ ! -x "$TARGET/usr/bin/cosmic-session" ]; then
  cp --remove-destination /etc/resolv.conf "$TARGET/etc/resolv.conf"
  chroot_cmd /bin/bash -c '
    set -e
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o APT::Sandbox::User=root update
    apt-get -o APT::Sandbox::User=root -y --no-install-recommends install \
      cosmic-session cosmic-term cosmic-edit cosmic-player cosmic-store \
      cosmic-viewer cosmic-wallpapers cosmic-monitor cosmic-reader \
      xterm x11-utils \
      mesa-vulkan-drivers libvulkan1 libgl1-mesa-dri libglx-mesa0 libegl-mesa0 \
      libgbm1 libllvm20 \
      bluez blueman network-manager network-manager-gnome wpasupplicant iw \
      rustc cargo lua5.4 openjdk-21-jdk \
      libreoffice-writer libreoffice-calc libreoffice-impress libreoffice-gtk3 \
      cryptsetup zenity 7zip
    # network-manager-openvpn postinst tries to create a user/group; single-id
    # user namespaces cannot chown to those ids, so neutralise that script.
    if [ -f /var/lib/dpkg/info/network-manager-openvpn.postinst ]; then
      printf "#!/bin/sh\nexit 0\n" > /var/lib/dpkg/info/network-manager-openvpn.postinst
      chmod 0755 /var/lib/dpkg/info/network-manager-openvpn.postinst
    fi
    dpkg --configure -a
    apt-get -o APT::Sandbox::User=root clean
  '
fi

# --- terminal-only variant: Wayland virtual keyboard helper ---------------
# system786 ter's supervisor uses wtype to send a harmless modifier tap after
# cosmic-term starts, waking its event loop so the first tiled frame is
# presented consistently after a respawn.
if [ "$VARIANT" = "ter" ] && ! chroot_cmd dpkg-query -W -f='${Status}\n' wtype 2>/dev/null | grep -qx 'install ok installed'; then
  cp --remove-destination /etc/resolv.conf "$TARGET/etc/resolv.conf"
  chroot_cmd /bin/bash -c '
    set -e
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o APT::Sandbox::User=root update
    apt-get -o APT::Sandbox::User=root -y --no-install-recommends install wtype
    apt-get -o APT::Sandbox::User=root clean
  '
fi

# --- gaming + multimedia stack ---------------------------------------------
# Runs on existing rootfs trees too, so upgrading a v0.20 rootfs with
# `make rootfs` adds the 32-bit userspace, Vulkan/OpenGL drivers, Wine/Lutris,
# Steam, GameMode/MangoHud, VA-API video acceleration and a few free games.
if ! chroot_cmd dpkg --print-foreign-architectures | grep -qx i386; then
  chroot_cmd dpkg --add-architecture i386
fi

if [ ! -f "$TARGET/etc/system786-gaming-stack" ]; then
  cp --remove-destination /etc/resolv.conf "$TARGET/etc/resolv.conf"
  chroot_cmd /bin/bash -c '
    set -e
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o APT::Sandbox::User=root update
    apt-get -o APT::Sandbox::User=root -y -f install
    # linux-firmware is installed and verified later by the dedicated
    # firmware block (dpkg-tracked, not copied by hand).
    apt-get -o APT::Sandbox::User=root -y --no-install-recommends install \
      lutris wine wine64 wine32:i386 winetricks \
      gamemode mangohud \
      libgl1-mesa-dri:i386 libglx-mesa0:i386 libegl-mesa0:i386 libegl1:i386 \
      libgbm1:i386 mesa-vulkan-drivers:i386 libvulkan1:i386 libgl1:i386 \
      libasound2-plugins libasound2-plugins:i386 \
      vulkan-tools mesa-utils vainfo va-driver-all mesa-va-drivers \
      i965-va-driver intel-media-va-driver \
      ffmpeg libavcodec-extra60 \
      gstreamer1.0-libav gstreamer1.0-vaapi \
      gstreamer1.0-plugins-good gstreamer1.0-plugins-bad \
      xdg-desktop-portal xdg-desktop-portal-gtk \
      supertuxkart openarena \
      ntfs-3g exfatprogs nouveau-firmware
    # Steam pulls its 32-bit dependencies via recommends (steam-libs:i386).
    apt-get -o APT::Sandbox::User=root -y install \
      steam-installer steam-devices
    apt-get -o APT::Sandbox::User=root clean
  '
  touch "$TARGET/etc/system786-gaming-stack"
fi

# --- camera / QR scanner stack --------------------------------------------
# Webcam preview + QR/barcode decoding (system786 QR Kod Oxuyucu), GStreamer
# V4L2 capture plugins, zbar, guvcview and qrencode.
if [ ! -f "$TARGET/etc/system786-camera-stack" ]; then
  cp --remove-destination /etc/resolv.conf "$TARGET/etc/resolv.conf"
  chroot_cmd /bin/bash -c '
    set -e
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o APT::Sandbox::User=root update
    apt-get -o APT::Sandbox::User=root -y --no-install-recommends install \
      zbar-tools guvcview v4l-utils qrencode \
      python3-gi python3-gi-cairo python3-pil \
      gir1.2-gtk-4.0 gir1.2-gdkpixbuf-2.0 \
      gir1.2-gstreamer-1.0 gir1.2-gst-plugins-base-1.0 \
      gstreamer1.0-tools gstreamer1.0-plugins-base \
      gstreamer1.0-plugins-base-apps gstreamer1.0-plugins-good \
      gstreamer1.0-libav
    apt-get -o APT::Sandbox::User=root clean
  '
  touch "$TARGET/etc/system786-camera-stack"
fi

# --- left dock + global shortcuts UI stack --------------------------------
# GTK3 + Wayland layer-shell for the Ubuntu-style left dock and the
# system786 shortcut settings window (unlimited shortcuts).
if [ "$VARIANT" = "full" ] && [ ! -f "$TARGET/etc/system786-dock-stack" ]; then
  cp --remove-destination /etc/resolv.conf "$TARGET/etc/resolv.conf"
  chroot_cmd /bin/bash -c '
    set -e
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o APT::Sandbox::User=root update
    apt-get -o APT::Sandbox::User=root -y --no-install-recommends install \
      gir1.2-gtk-3.0 gir1.2-gtklayershell-0.1 libgtk-layer-shell0 \
      libgtk-3-0t64 gir1.2-gdkpixbuf-2.0 python3-gi python3-gi-cairo
    apt-get -o APT::Sandbox::User=root clean
  '
  touch "$TARGET/etc/system786-dock-stack"
fi

# --- disk installer stack (format SSD/HDD, install system786, GRUB) --------
if [ ! -f "$TARGET/etc/system786-installer-stack" ]; then
  cp --remove-destination /etc/resolv.conf "$TARGET/etc/resolv.conf"
  chroot_cmd /bin/bash -c '
    set -e
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o APT::Sandbox::User=root update
    apt-get -o APT::Sandbox::User=root -y --no-install-recommends install \
      initramfs-tools busybox-initramfs \
      grub-common grub2-common grub-pc-bin grub-efi-amd64-bin \
      gdisk parted dosfstools rsync efibootmgr squashfs-tools \
      cryptsetup cryptsetup-initramfs
    apt-get -o APT::Sandbox::User=root clean
  '
  touch "$TARGET/etc/system786-installer-stack"
fi

# --- GPU / WiFi firmware (AMD, NVIDIA, Intel, Realtek, MediaTek, ...) -------
# Firmware must be tracked by dpkg/apt so unattended-upgrades can update it
# (files copied into /lib/firmware without a package are invisible to updates
# and initramfs firmware checks).  Verify package state, not just directories.
missing_fw=()
fw_installed() {
  chroot_cmd dpkg-query -W -f='${Status}\n' "$1" 2>/dev/null | grep -qx 'install ok installed'
}
fw_installed linux-firmware || missing_fw+=(linux-firmware)
fw_installed wireless-regdb || missing_fw+=(wireless-regdb)
fw_installed nouveau-firmware || missing_fw+=(nouveau-firmware)
if [ ${#missing_fw[@]} -gt 0 ]; then
  cp --remove-destination /etc/resolv.conf "$TARGET/etc/resolv.conf"
  chroot_cmd /bin/bash -c "
    set -e
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o APT::Sandbox::User=root update
    apt-get -o APT::Sandbox::User=root -y --no-install-recommends install ${missing_fw[*]}
    apt-get -o APT::Sandbox::User=root clean
  "
fi
if ! fw_installed linux-firmware; then
  echo "XƏTA: linux-firmware paketi dpkg-də qeydiyyatdan keçmədi" >&2
  exit 1
fi
if [ ! -f "$TARGET/lib/firmware/ctefx.bin" ] || \
   [ ! -d "$TARGET/lib/firmware/amdgpu" ] || \
   [ ! -f "$TARGET/lib/firmware/regulatory.db" ]; then
  echo "XƏTA: əsas firmware faylları yoxdur (linux-firmware/wireless-regdb)" >&2
  exit 1
fi

# --- Flatpak + COSMIC Store ------------------------------------------------
# cosmic-store links libflatpak, but app installation needs the Flatpak CLI,
# system helper, portals and a configured Flathub remote. Use a dedicated
# marker so existing rootfs trees pick this up even if their system-stack
# marker already exists. The Flathub .flatpakrepo shipped with the flatpak
# package is used locally when present, so the remote is configured even if
# flathub.org is unreachable while building.
if [ ! -f "$TARGET/etc/system786-flatpak-stack" ]; then
  cp --remove-destination /etc/resolv.conf "$TARGET/etc/resolv.conf"
  chroot_cmd /bin/bash -c '
    set -e
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o APT::Sandbox::User=root update
    apt-get -o APT::Sandbox::User=root -y --no-install-recommends install \
      flatpak cosmic-store appstream-data-pop \
      xdg-desktop-portal xdg-desktop-portal-cosmic ca-certificates \
      bubblewrap dbus polkitd p11-kit \
      desktop-file-utils hicolor-icon-theme gtk-update-icon-cache \
      shared-mime-info libpam-systemd
    apt-get -o APT::Sandbox::User=root clean
    repo=/usr/share/doc/flatpak/examples/flathub.flatpakrepo
    if [ -f "$repo" ]; then
      install -Dm0644 "$repo" /etc/flatpak/remotes.d/flathub.flatpakrepo
      flatpak remote-add --if-not-exists --system flathub "$repo"
    else
      flatpak remote-add --if-not-exists --system flathub \
        https://flathub.org/repo/flathub.flatpakrepo
    fi
    flatpak remotes --system --columns=name | grep -qx flathub
  '
  touch "$TARGET/etc/system786-flatpak-stack"
fi

# --- maintenance, DKMS, printing, power management -------------------------
if [ ! -f "$TARGET/etc/system786-system-stack" ]; then
  cp --remove-destination /etc/resolv.conf "$TARGET/etc/resolv.conf"
  chroot_cmd /bin/bash -c '
    set -e
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o APT::Sandbox::User=root update
    apt-get -o APT::Sandbox::User=root -y --no-install-recommends install \
      dkms build-essential libelf1t64 \
      unattended-upgrades cups cups-pk-helper printer-driver-all \
      tlp thermald fwupd cryptsetup cryptsetup-initramfs
    apt-get -o APT::Sandbox::User=root clean
  '
  touch "$TARGET/etc/system786-system-stack"
fi
mkdir -p "$TARGET/etc/apt/apt.conf.d"
# In minimal chroot installs debconf may not materialise the default policy;
# make sure Ubuntu's stock Ubuntu/security origins are present before we add
# the Pop!_OS release origin below (apt appends list values across files).
if [ ! -f "$TARGET/etc/apt/apt.conf.d/50unattended-upgrades" ] && \
   [ -f "$TARGET/usr/share/unattended-upgrades/50unattended-upgrades" ]; then
  install -m 0644 "$TARGET/usr/share/unattended-upgrades/50unattended-upgrades" \
    "$TARGET/etc/apt/apt.conf.d/50unattended-upgrades"
fi
cat > "$TARGET/etc/apt/apt.conf.d/20auto-upgrades" <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
EOF
cat > "$TARGET/etc/apt/apt.conf.d/52system786-unattended-upgrades" <<'EOF'
// Also pick up COSMIC / kernel / firmware updates from the Pop!_OS repo.
Unattended-Upgrade::Allowed-Origins {
    "pop-os-release:noble";
};
EOF
mkdir -p "$TARGET/etc/systemd/system/multi-user.target.wants"
for svc in tlp.service thermald.service cups.service fwupd.service \
           unattended-upgrades.service; do
  for unitdir in /usr/lib/systemd/system /lib/systemd/system; do
    if [ -f "$TARGET$unitdir/$svc" ]; then
      ln -sf "$unitdir/$svc" \
        "$TARGET/etc/systemd/system/multi-user.target.wants/$svc"
      break
    fi
  done
done
mkdir -p "$TARGET/etc/systemd/system/timers.target.wants"
for timer in apt-daily.timer apt-daily-upgrade.timer fwupd-refresh.timer; do
  for unitdir in /usr/lib/systemd/system /lib/systemd/system; do
    if [ -f "$TARGET$unitdir/$timer" ]; then
      ln -sf "$unitdir/$timer" \
        "$TARGET/etc/systemd/system/timers.target.wants/$timer"
      break
    fi
  done
done

# --- WGPU: force GL only on VMs / software rendering ----------------------
# Mesa llvmpipe/lavapipe Vulkan lacks shaderFloat16, so COSMIC/iced apps crash
# with "Shader requires capability SHADER_FLOAT16_IN_FLOAT32" on lavapipe.
# Real GPU drivers (amdgpu/radeon/i915/xe/nouveau) keep the Vulkan backend;
# profile.d and the greeter wrapper force GL only when no hardware DRM driver
# is active.  Drop the old unconditional /etc/environment override.
sed -i '/^WGPU_BACKEND=/d' "$TARGET/etc/environment"
install -m 0755 "$S360/scripts/system786-wgpu-detect" \
  "$TARGET/usr/local/bin/system786-wgpu-detect"
install -d "$TARGET/etc/profile.d"
cat > "$TARGET/etc/profile.d/10-system786-wgpu.sh" <<'EOF'
# system786: force wgpu OpenGL only when no hardware GPU driver is active.
if [ -z "${WGPU_BACKEND:-}" ] && command -v system786-wgpu-detect >/dev/null 2>&1; then
    if system786-wgpu-detect; then
        export WGPU_BACKEND=gl
    fi
fi
EOF
install -m 0755 "$S360/scripts/system786-greeter-start" \
  "$TARGET/usr/local/bin/system786-greeter-start"
install -m 0755 "$S360/scripts/system786-start-cosmic" \
  "$TARGET/usr/local/bin/start-cosmic"
mkdir -p "$TARGET/etc/greetd"
cat > "$TARGET/etc/greetd/cosmic-greeter.toml" <<'EOF'
[terminal]
vt = "1"

[general]
service = "cosmic-greeter"

[default_session]
command = "/usr/local/bin/system786-greeter-start"
user = "cosmic-greeter"
EOF

# --- audio: allow PipeWire in root's COSMIC session -------------------------
# Ubuntu's PipeWire user units ship with ConditionUser=!root, so they never
# start when the graphical session belongs to root.  Clear that condition via
# drop-ins (works for both root and regular users).
for unit in pipewire.service pipewire.socket \
            pipewire-pulse.service pipewire-pulse.socket; do
  install -d "$TARGET/etc/systemd/user/$unit.d"
  cat > "$TARGET/etc/systemd/user/$unit.d/10-allow-root.conf" <<'EOF'
[Unit]
ConditionUser=
EOF
done

# --- accounts: live sudo user, default root/live passwords ------------------
if ! grep -q '^live:' "$TARGET/etc/passwd"; then
  chroot_cmd /usr/sbin/useradd -M -u 1000 -U \
    -d /home/live -s /bin/bash -c "Live User" live
fi
chroot_cmd /usr/sbin/usermod -aG \
  adm,dialout,cdrom,floppy,sudo,audio,dip,video,plugdev,netdev,bluetooth,render,input \
  live
mkdir -p "$TARGET/home/live"
for f in .bashrc .profile .bash_logout; do
  [ -e "$TARGET/home/live/$f" ] || \
    install -m 0644 "$TARGET/etc/skel/$f" "$TARGET/home/live/$f"
done
# Live ISO credentials: live / live (admin, can change password in Settings).
# The root account is locked; use `sudo -i` / `sudo -s` from live instead.
printf 'live:live\n' | \
  chroot_cmd /usr/sbin/chpasswd -c SHA512
chroot_cmd /usr/sbin/usermod -L root

# --- branding / identity ---------------------------------------------------
echo "$VARIANT_HOST" > "$TARGET/etc/hostname"
printf '%s \\n \\l\n' "$VARIANT_NAME" > "$TARGET/etc/issue"
printf '%s\n' "$VARIANT" > "$TARGET/etc/system786-variant"

# --- hosts ------------------------------------------------------------------
cat > "$TARGET/etc/hosts" <<EOF
127.0.0.1 localhost
127.0.1.1 $VARIANT_HOST
::1 localhost ip6-localhost ip6-loopback
EOF

# --- networking: NetworkManager (Ethernet + WiFi) + systemd-resolved --------
# DHCP and DNS come from the active network (QEMU user-mode NAT or a real
# router); WiFi credentials are configured in COSMIC Settings / nmcli.
rm -f "$TARGET/etc/systemd/network/20-wired.network"
rm -f "$TARGET/etc/systemd/system/multi-user.target.wants/systemd-networkd.service"
rm -f "$TARGET/etc/systemd/system/multi-user.target.wants/networkd-dispatcher.service"
mkdir -p "$TARGET/etc/systemd/system/multi-user.target.wants"
ln -sf /usr/lib/systemd/system/NetworkManager.service \
      "$TARGET/etc/systemd/system/multi-user.target.wants/NetworkManager.service"
ln -sf /usr/lib/systemd/system/wpa_supplicant.service \
      "$TARGET/etc/systemd/system/multi-user.target.wants/wpa_supplicant.service"
mkdir -p "$TARGET/etc/systemd/system/sysinit.target.wants"
ln -sf /usr/lib/systemd/system/systemd-resolved.service \
      "$TARGET/etc/systemd/system/sysinit.target.wants/systemd-resolved.service"
mkdir -p "$TARGET/etc/NetworkManager/conf.d"
cat > "$TARGET/etc/NetworkManager/conf.d/10-system786-dns.conf" <<'EOF'
[main]
dns=systemd-resolved
EOF
rm -f "$TARGET/etc/resolv.conf"
ln -s ../run/systemd/resolve/stub-resolv.conf "$TARGET/etc/resolv.conf"

# --- serial console getty (normal login prompt, no root autologin) --------
# A serial login prompt remains for debugging, but agetty asks for credentials;
# the old root autologin debug shell is removed.
rm -rf "$TARGET/etc/systemd/system/serial-getty@ttyS0.service.d"
mkdir -p "$TARGET/etc/systemd/system/getty.target.wants"
ln -sf /usr/lib/systemd/system/serial-getty@.service \
      "$TARGET/etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service"

# --- COSMIC greeter: login screen (live account only; root locked) --------
# Get text logins off tty1 so cosmic-greeter (greetd) owns it and is the
# default display manager.  PAM explicitly rejects root at the greeter.
rm -rf "$TARGET/etc/systemd/system/getty@tty1.service.d"
rm -f  "$TARGET/etc/systemd/system/getty.target.wants/getty@tty1.service"
if ! grep -q 'pam_succeed_if\.so user != root' "$TARGET/etc/pam.d/cosmic-greeter"; then
  sed -i '/pam_nologin\.so/a auth    required        pam_succeed_if.so user != root quiet' \
    "$TARGET/etc/pam.d/cosmic-greeter"
fi
ln -sf /usr/lib/systemd/system/cosmic-greeter.service \
       "$TARGET/etc/systemd/system/display-manager.service"
ln -sf /usr/lib/systemd/system/cosmic-greeter-daemon.service \
       "$TARGET/etc/systemd/system/multi-user.target.wants/cosmic-greeter-daemon.service"
rm -f "$TARGET/root/.bash_profile"

if [ "$VARIANT" = "full" ]; then
  # system786 wallpaper for COSMIC (system default and root/live user config,
  # for base as well as the active Dark/Light background config IDs).
  cp "$S360/rootfs/system786.png" "$TARGET/usr/share/backgrounds/system786.png"
  for bgid in com.system76.CosmicBackground \
              com.system76.CosmicBackground.Dark \
              com.system76.CosmicBackground.Light; do
    for cfgdir in "$TARGET/usr/share/cosmic/$bgid/v1" \
                  "$TARGET/root/.config/cosmic/$bgid/v1" \
                  "$TARGET/home/live/.config/cosmic/$bgid/v1"; do
      mkdir -p "$cfgdir"
      cat > "$cfgdir/all" <<'EOF'
(
    output: "all",
    source: Path("/usr/share/backgrounds/system786.png"),
    filter_by_theme: false,
    rotation_frequency: 0,
    transition_duration: 500,
    filter_method: Lanczos,
    scaling_mode: Zoom,
    sampling_method: Alphanumeric,
)
EOF
    done
  done
  for homedir in "$TARGET/root" "$TARGET/home/live"; do
    printf 'true' > "$homedir/.config/cosmic/com.system76.CosmicBackground/v1/same-on-all"
    # The new left-side system786 dock replaces COSMIC's stock bottom Dock panel
    # so there are no duplicate docks. Keep the top COSMIC Panel.
    mkdir -p "$homedir/.config/cosmic/com.system76.CosmicPanel/v1"
    printf '["Panel"]\n' \
      > "$homedir/.config/cosmic/com.system76.CosmicPanel/v1/entries"
  done
else
  # system786 ter: no desktop, wallpaper or panels.
  rm -f "$TARGET/usr/share/backgrounds/system786.png"
  rm -rf "$TARGET/usr/share/cosmic"/com.system76.CosmicBackground*
  for homedir in "$TARGET/root" "$TARGET/home/live"; do
    rm -rf "$homedir/.config/cosmic"/com.system76.CosmicBackground*
    mkdir -p "$homedir/.config/cosmic/com.system76.CosmicPanel/v1"
    printf '[]\n' \
      > "$homedir/.config/cosmic/com.system76.CosmicPanel/v1/entries"
  done
  mkdir -p "$TARGET/usr/share/cosmic/com.system76.CosmicPanel/v1"
  printf '[]\n' \
    > "$TARGET/usr/share/cosmic/com.system76.CosmicPanel/v1/entries"
fi

# Drop leftovers from the previous XFCE setup.
rm -rf "$TARGET/root/.config/xfce4" "$TARGET/root/.xinitrc" "$TARGET/root/Desktop"
rm -f  "$TARGET/etc/X11/xorg.conf.d/20-system786-swcursor.conf" \
       "$TARGET/root/.config/autostart/blueman-applet.desktop" \
       "$TARGET/root/.config/autostart/nm-applet.desktop"

install -d "$TARGET/usr/local/bin"
if [ "$VARIANT" = "full" ]; then
  # Firefox starts with the COSMIC session for every user (system XDG autostart).
  # Delay it a little so cosmic-comp/panel/dock (software GL in VMs) render first;
  # starting Firefox immediately makes login look frozen on a black screen.
  cat > "$TARGET/usr/local/bin/firefox-autostart" <<'EOF'
#!/bin/sh
sleep 10
exec /opt/firefox/Firefox.AppImage "$@"
EOF
  chmod 0755 "$TARGET/usr/local/bin/firefox-autostart"
  mkdir -p "$TARGET/etc/xdg/autostart"
  cat > "$TARGET/etc/xdg/autostart/firefox-appimage.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Firefox
Exec=/usr/local/bin/firefox-autostart
Terminal=false
EOF
else
  # system786 ter: Firefox is available via the `firefox` command, never
  # auto-started.
  rm -f "$TARGET/etc/xdg/autostart/firefox-appimage.desktop" \
        "$TARGET/usr/local/bin/firefox-autostart" \
        "$TARGET/home/live/.config/autostart/firefox-appimage.desktop"
  cat > "$TARGET/usr/local/bin/firefox" <<'EOF'
#!/bin/sh
export MOZ_ENABLE_WAYLAND=1
exec /opt/firefox/Firefox.AppImage "$@"
EOF
  chmod 0755 "$TARGET/usr/local/bin/firefox"
fi
rm -f "$TARGET/root/.config/autostart/firefox-appimage.desktop"

# --- Firefox AppImage (MPL-2.0 license is inside the image) ----------------
mkdir -p "$TARGET/opt/firefox"
cp "$S360/appimage/Firefox.AppImage" "$TARGET/opt/firefox/Firefox.AppImage"
cp "$S360/appimage/MPL-2.0.txt"      "$TARGET/opt/firefox/MPL-2.0.txt"
chmod 0755 "$TARGET/opt/firefox/Firefox.AppImage"
install -Dm0644 "$S360/appimage/Firefox.AppDir/firefox.png" \
  "$TARGET/usr/share/icons/hicolor/128x128/apps/firefox.png"

# --- isokotrakk2 text editor AppImage --------------------------------------
install -Dm0755 "$S360/appimage/isokotrakk2.appimage" \
  "$TARGET/opt/apps/isokotrakk2.appimage"
ln -sfn /opt/apps/isokotrakk2.appimage "$TARGET/usr/local/bin/isokotrakk2"
install -Dm0644 "$S360/appimage/isokotrakk2.AppDir/isokotrakk2.desktop" \
  "$TARGET/usr/share/applications/isokotrakk2.desktop"
install -Dm0644 "$S360/appimage/isokotrakk2.AppDir/isokotrakk2.png" \
  "$TARGET/usr/share/icons/hicolor/128x128/apps/isokotrakk2.png"

# --- desktop entries --------------------------------------------------------
mkdir -p "$TARGET/usr/share/applications"
cat > "$TARGET/usr/share/applications/firefox-appimage.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Firefox
Exec=/opt/firefox/Firefox.AppImage %u
Icon=firefox
Terminal=false
Categories=Network;WebBrowser;
EOF

# The chown shim and policy-rc.d only guard the chroot apt/dpkg runs above.
rm -f "$TARGET/etc/ld.so.preload" "$TARGET/usr/lib/chown-shim.so" \
      "$TARGET/usr/sbin/policy-rc.d"

# --- Firefox autostart / desktop tweaks ------------------------------------
# Custom desktop launchers for the preinstalled games (Steam/Lutris/Wine ship
# their own .desktop entries and icons).
mkdir -p "$TARGET/usr/share/applications"

# Optional extras shipped in v0.30 and preserved: cargoz GUI + LUKS helper.
install -Dm0755 "$S360/extras/cargoz/cargoz" "$TARGET/usr/local/bin/cargoz"
install -Dm0755 "$S360/extras/cargoz/cargoz-gui.sh" \
  "$TARGET/opt/cargoz-gui/cargoz-gui.sh"
install -Dm0755 "$S360/extras/cargoz/uninstall.sh" \
  "$TARGET/opt/cargoz-gui/uninstall.sh"
install -Dm0644 "$S360/extras/cargoz/cargoz-gui.desktop" \
  "$TARGET/usr/share/applications/cargoz-gui.desktop"
install -Dm0755 "$S360/extras/luks/luks-helper.sh" \
  "$TARGET/opt/system786/luks/luks-helper.sh"
install -Dm0644 "$S360/extras/luks/README.md" \
  "$TARGET/opt/system786/luks/README.md"
install -Dm0644 "$S360/extras/system786/README.md" \
  "$TARGET/opt/system786/README.md"

# system786 terminal monitoru (təmiz Python/curses, veb texnologiyası yoxdur).
install -m 0755 "$S360/scripts/system786-monitor.py" \
  "$TARGET/usr/local/bin/system786-monitor"

# system786 QR code reader (webcam preview + zbar decoding, GTK4/GStreamer).
install -m 0755 "$S360/scripts/system786-qr-scanner.py" \
  "$TARGET/usr/local/bin/system786-qr-scanner"
cat > "$TARGET/usr/share/applications/system786-qr-scanner.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=system786 QR Kod Oxuyucu
Name[en]=system786 QR Code Scanner
Comment=Read QR and barcodes with a webcam or image file
Exec=/usr/local/bin/system786-qr-scanner
Icon=camera-web
Terminal=false
Categories=Graphics;Utility;Photography;
Keywords=qr;barcode;kamera;camera;scanner;zbar;
EOF

# system786 disk installer: formats an SSD/HDD, installs system786 and GRUB so
# the machine boots from the internal disk without the live USB/ISO.
install -m 0755 "$S360/scripts/system786-install.sh" \
  "$TARGET/usr/local/bin/system786-install"
install -m 0755 "$S360/scripts/system786-installer.py" \
  "$TARGET/usr/local/bin/system786-installer-gui"
cat > "$TARGET/usr/share/applications/system786-installer.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=system786 Quraşdırıcı
Name[en]=Install system786
Comment=Format an SSD/HDD and install system786 onto it
Exec=/usr/local/bin/system786-installer-gui
Icon=drive-harddisk
Terminal=false
Categories=System;Settings;
Keywords=install;quraşdır;ssd;disk;format;system786;
EOF
mkdir -p "$TARGET/etc/xdg/autostart"
if [ "$VARIANT" = "full" ]; then
  cat > "$TARGET/usr/local/bin/system786-installer-autostart" <<'EOF'
#!/bin/sh
# Only auto-open on the live ISO (not on an installed SSD system).
[ -f /opt/system786-live/cdrom/system786/rootfs.squashfs ] || exit 0
sleep 3
exec /usr/local/bin/system786-installer-gui
EOF
  chmod 0755 "$TARGET/usr/local/bin/system786-installer-autostart"
  cat > "$TARGET/etc/xdg/autostart/system786-installer-live.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=system786 Installer
Exec=/usr/local/bin/system786-installer-autostart
Terminal=false
NoDisplay=true
EOF
else
  # system786 ter: installer stays available as a command, no auto-opening GUI.
  rm -f "$TARGET/etc/xdg/autostart/system786-installer-live.desktop" \
        "$TARGET/usr/local/bin/system786-installer-autostart"
fi
if [ "$VARIANT" = "full" ]; then
  # --- system786 left dock + unlimited global shortcuts ----------------------
  # Shared parser/process helpers live in /usr/local/lib/system786; the user
  # commands are installed in /usr/local/bin.  Both scripts are regular Python
  # files (no shell chmod +x rule involved).
  install -d "$TARGET/usr/local/lib/system786"
  install -m 0644 "$S360/scripts/system786_common.py" \
    "$TARGET/usr/local/lib/system786/system786_common.py"
  install -m 0755 "$S360/scripts/system786-dock.py" \
    "$TARGET/usr/local/bin/system786-dock"
  install -m 0755 "$S360/scripts/system786-shortcuts-daemon.py" \
    "$TARGET/usr/local/bin/system786-shortcuts-daemon"
  install -m 0755 "$S360/scripts/system786-shortcuts.py" \
    "$TARGET/usr/local/bin/system786-shortcuts"

  install -d "$TARGET/etc/system786"
  cat > "$TARGET/etc/system786/dock.conf" <<'EOF'
# system786 dock: bir sətirdə bir tətbiq (sürüşdürmə sırası burada saxlanılır)
apt%firefox
apt%cosmic-files
apt%cosmic-term
apt%cosmic-edit
apt%cosmic-store
apt%cosmic-settings
apt%system786-shortcuts
EOF
  cat > "$TARGET/etc/system786/shortcuts.conf" <<'EOF'
# system786 qlobal qısa yolları (limitsiz sayda sətir əlavə etmək olar)
# Format: düymələr = hədəf
# Nümunələr:
# ctrl, i, o = apt%firefox
# ctrl, i, o = flatpak%firefox
# ctrl, i, o = ~/yol/firefox.AppImage
EOF

  cat > "$TARGET/usr/share/applications/system786-shortcuts.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=system786 Qısa Yollar
Name[en]=system786 Shortcuts
Comment=Configure unlimited global keyboard shortcuts
Comment[az]=Limitsiz qlobal klaviatura qısa yollarını tənzimləyin
Exec=/usr/local/bin/system786-shortcuts
Icon=preferences-desktop-keyboard-shortcuts
Terminal=false
StartupNotify=true
Categories=Settings;Utility;
Keywords=shortcut;shortcuts;keyboard;hotkey;qısa;yol;klaviatura;system786;
EOF

  install -d "$TARGET/etc/xdg/autostart"
  cat > "$TARGET/etc/xdg/autostart/system786-dock.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=system786 Dock
Comment=Left-side dock with running/frozen status indicators
Exec=/usr/local/bin/system786-dock
Terminal=false
NoDisplay=true
X-GNOME-Autostart-enabled=true
EOF
  cat > "$TARGET/etc/xdg/autostart/system786-shortcuts.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=system786 Shortcut Daemon
Comment=Global shortcut listener for system786 shortcuts.conf
Exec=/usr/local/bin/system786-shortcuts-daemon
Terminal=false
NoDisplay=true
X-GNOME-Autostart-enabled=true
EOF

else
  # system786 ter: no dock or global shortcut daemon; clean any leftovers.
  rm -rf "$TARGET/usr/local/lib/system786"
  rm -f "$TARGET/usr/local/bin/system786-dock" \
        "$TARGET/usr/local/bin/system786-shortcuts" \
        "$TARGET/usr/local/bin/system786-shortcuts-daemon" \
        "$TARGET/etc/system786/dock.conf" \
        "$TARGET/etc/system786/shortcuts.conf" \
        "$TARGET/usr/share/applications/system786-shortcuts.desktop" \
        "$TARGET/etc/xdg/autostart/system786-dock.desktop" \
        "$TARGET/etc/xdg/autostart/system786-shortcuts.desktop" \
        "$TARGET/etc/xdg/autostart/blueman.desktop" \
        "$TARGET/etc/xdg/autostart/nm-applet.desktop"
fi

# Allow the live user to start the installer (and its reboot helper) without
# a password prompt; only this fixed helper is allowed.
mkdir -p "$TARGET/etc/sudoers.d"
rm -f "$TARGET/etc/sudoers.d/system786-installer"
cat > "$TARGET/etc/sudoers.d/system786-installer" <<'EOF'
live ALL=(root) NOPASSWD: /usr/local/bin/system786-install
EOF
chmod 0440 "$TARGET/etc/sudoers.d/system786-installer"

# --- system786 ter: terminal-only session -----------------------------------
if [ "$VARIANT" = "ter" ]; then
  install -m 0755 "$S360/scripts/system786-ter-session" \
    "$TARGET/usr/local/bin/system786-ter-session"
  install -m 0755 "$S360/scripts/system786-ter-supervisor" \
    "$TARGET/usr/local/bin/system786-ter-supervisor"

  # The only Wayland session offered by the greeter is terminal-only.
  mkdir -p "$TARGET/usr/share/wayland-sessions"
  cat > "$TARGET/usr/share/wayland-sessions/cosmic.desktop" <<'EOF'
[Desktop Entry]
Name=system786 ter
Comment=Terminal-only system786 session (COSMIC Terminal)
Exec=/usr/local/bin/system786-ter-session
Type=Application
DesktopNames=COSMIC
EOF

  # No titlebar/close button on the persistent terminal; no app menu/dock.
  # Disable cosmic-term's own close-window / close-tab shortcuts as well; the
  # supervisor respawns cosmic-term if it exits by any other means (e.g. the
  # shell running `exit` or a user killing the process).
  for cfgdir in "$TARGET/usr/share/cosmic/com.system76.CosmicTerm/v1" \
                "$TARGET/root/.config/cosmic/com.system76.CosmicTerm/v1" \
                "$TARGET/home/live/.config/cosmic/com.system76.CosmicTerm/v1"; do
    mkdir -p "$cfgdir"
    printf 'false\n' > "$cfgdir/show_headerbar"
    cat > "$cfgdir/shortcuts_custom" <<'EOF'
{
    (modifiers: [Ctrl, Shift], key: "Q"): Disable,
    (modifiers: [Ctrl, Shift], key: "W"): Disable,
}
EOF
  done

  # Single tiled terminal fills the whole output: close gaps to zero, keep
  # autotiling enabled for every workspace/user, and do not draw an active
  # window hint border around the lone terminal.
  for cfgdir in "$TARGET/usr/share/cosmic/com.system76.CosmicComp/v1" \
                "$TARGET/root/.config/cosmic/com.system76.CosmicComp/v1" \
                "$TARGET/home/live/.config/cosmic/com.system76.CosmicComp/v1"; do
    mkdir -p "$cfgdir"
    printf 'true\n' > "$cfgdir/autotile"
    printf 'Global\n' > "$cfgdir/autotile_behavior"
    printf 'false\n' > "$cfgdir/active_hint"
  done
  for theme in Dark Light; do
    for cfgdir in "$TARGET/usr/share/cosmic/com.system76.CosmicTheme.$theme.Builder/v2" \
                  "$TARGET/usr/share/cosmic/com.system76.CosmicTheme.$theme/v2" \
                  "$TARGET/root/.config/cosmic/com.system76.CosmicTheme.$theme.Builder/v2" \
                  "$TARGET/root/.config/cosmic/com.system76.CosmicTheme.$theme/v2" \
                  "$TARGET/home/live/.config/cosmic/com.system76.CosmicTheme.$theme.Builder/v2" \
                  "$TARGET/home/live/.config/cosmic/com.system76.CosmicTheme.$theme/v2"; do
      mkdir -p "$cfgdir"
      printf '(0, 0)\n' > "$cfgdir/gaps"
    done
  done

  # Helpful banner for the interactive shell.
  cat > "$TARGET/etc/motd" <<'EOF'
system786 ter — terminal-only system
  firefox        launch Firefox
  xterm          launch an X11 terminal via Xwayland (DISPLAY is set)
  cosmic-term    open another COSMIC Terminal window
  system786-install --list   disk installer (command line)
EOF
fi

# Drop temporary build/runtime leftovers before the image is squashed.
find "$TARGET/tmp" "$TARGET/var/tmp" -mindepth 1 -maxdepth 1 \
  -exec rm -rf {} + 2>/dev/null || true
chmod 1777 "$TARGET/tmp" "$TARGET/var/tmp"

# --- kernel modules: GPU (amdgpu/radeon/nouveau/i915/xe), audio, WiFi, BT ---
KVER="7.4.0-system786"
KMOD_SRC="$S360/build/kernel-modules/lib/modules/$KVER"
[ -d "$KMOD_SRC" ] || {
  echo "XƏTA: build/kernel-modules/lib/modules/$KVER yoxdur (əvvəlcə: make kernel)" >&2
  exit 1
}
rm -rf "$TARGET/lib/modules"
mkdir -p "$TARGET/lib/modules"
cp -a "$S360/build/kernel-modules/lib/modules/." "$TARGET/lib/modules/"

# Kernel config / System.map / headers in /boot and /usr/src.
[ -f "$S360/kernel/config-7.4-system786" ] || {
  echo "XƏTA: kernel/config-7.4-system786 tapılmadı" >&2
  exit 1
}
[ -f "$S360/kernel/src/System.map" ] && [ -f "$S360/kernel/src/Module.symvers" ] || {
  echo "XƏTA: kernel qurulmayıb (System.map/Module.symvers yoxdur; əvvəlcə: make kernel)" >&2
  exit 1
}
mkdir -p "$TARGET/boot"
install -m 0644 "$S360/kernel/config-7.4-system786" \
  "$TARGET/boot/config-$KVER"
install -m 0644 "$S360/kernel/src/System.map" \
  "$TARGET/boot/System.map-$KVER"
HEADERS="$TARGET/usr/src/linux-headers-$KVER"
rm -rf "$HEADERS"
mkdir -p "$HEADERS"
# Minimal build tree sufficient for out-of-tree / DKMS modules.
for item in Makefile .config Module.symvers System.map \
            modules.order modules.builtin modules.builtin.modinfo; do
  [ -e "$S360/kernel/src/$item" ] && cp -a "$S360/kernel/src/$item" "$HEADERS/"
done
for dir in include scripts arch/x86 tools/objtool tools/build; do
  [ -d "$S360/kernel/src/$dir" ] || continue
  mkdir -p "$HEADERS/$(dirname "$dir")"
  cp -a "$S360/kernel/src/$dir" "$HEADERS/$dir"
done
mkdir -p "$TARGET/lib/modules/$KVER"
ln -sfn "/usr/src/linux-headers-$KVER" "$TARGET/lib/modules/$KVER/build"
ln -sfn "/usr/src/linux-headers-$KVER" "$TARGET/lib/modules/$KVER/source"
# Make sure running `make rootfs` on an existing tree does not leave an old
# kernel's modules behind (we removed /lib/modules above).

COSMIC_VER="$(chroot_cmd dpkg-query -W -f='${Version}' cosmic-session 2>/dev/null || true)"
COSMIC_GREETER_VER="$(chroot_cmd dpkg-query -W -f='${Version}' cosmic-greeter 2>/dev/null || true)"
case "$COSMIC_VER" in
  1.12.*) ;;
  *) echo "XƏTA: COSMIC 1.12 tələb olunur, cosmic-session versiyası: ${COSMIC_VER:-naməlum}" >&2; exit 1 ;;
esac
case "$COSMIC_GREETER_VER" in
  1.12.*) ;;
  *) echo "XƏTA: COSMIC 1.12 tələb olunur, cosmic-greeter versiyası: ${COSMIC_GREETER_VER:-naməlum}" >&2; exit 1 ;;
esac
echo "COSMIC: session $COSMIC_VER, greeter $COSMIC_GREETER_VER"
echo "rootfs hazırdır: $TARGET"
