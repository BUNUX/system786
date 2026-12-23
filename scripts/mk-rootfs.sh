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
TARGET="$S360/rootfs/full"

# chown() shim: dpkg must not abort on unmapped groups (shadow, mail, ...).
gcc -shared -fPIC -O2 -o "$S360/build/chown-shim.so" "$S360/scripts/chown-shim.c"

if [ ! -d "$TARGET/etc" ]; then
  mmdebstrap --mode=unshare --variant=standard \
    --components=main,universe \
    --keyring=/usr/share/keyrings/ubuntu-archive-keyring.gpg \
    --setup-hook="mkdir -p \"\$1\"/usr/lib \"\$1\"/etc && install -m 0644 $S360/build/chown-shim.so \"\$1\"/usr/lib/chown-shim.so && echo /usr/lib/chown-shim.so > \"\$1\"/etc/ld.so.preload" \
    --include="fuse libfuse2t64 fonts-dejavu-core fonts-liberation \
      libgtk-3-0t64 libdbus-glib-1-2 libdbus-1-3 libasound2t64 libpulse0 \
      libxtst6 libxcomposite1 libxdamage1 libxfixes3 libxrandr2 libgbm1 \
      libxcb-shm0 libx11-xcb1 libxcursor1 libxi6 libxt6t64 libegl1 libgl1 \
      libglx-mesa0 libgl1-mesa-dri libegl-mesa0 \
      ca-certificates iproute2 isc-dhcp-client curl wget nano" \
    noble "$TARGET" http://apt.pop-os.org/ubuntu
fi

# The shim was only needed while packages were being installed.
rm -f "$TARGET/etc/ld.so.preload" "$TARGET/usr/lib/chown-shim.so" "$TARGET/usr/sbin/policy-rc.d"

# Make sure the Ubuntu update/security pockets are present (libllvm20 for the
# Pop!_OS Mesa build comes from noble-updates).
if ! grep -q 'noble-updates' "$TARGET/etc/apt/sources.list"; then
  cat >> "$TARGET/etc/apt/sources.list" <<'EOF'
deb http://apt.pop-os.org/ubuntu noble-updates main universe
deb http://apt.pop-os.org/ubuntu noble-security main universe
EOF
fi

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
  cp /etc/resolv.conf "$TARGET/etc/resolv.conf"
  unshare -Ur chroot "$TARGET" /bin/bash -c '
    set -e
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o APT::Sandbox::User=root update
    apt-get -o APT::Sandbox::User=root -y --no-install-recommends install \
      cosmic-session cosmic-term cosmic-edit cosmic-player cosmic-store \
      cosmic-viewer cosmic-wallpapers cosmic-monitor cosmic-reader \
      mesa-vulkan-drivers libvulkan1 libgl1-mesa-dri libglx-mesa0 libegl-mesa0 \
      libgbm1 libllvm20 \
      bluez blueman network-manager network-manager-gnome wpasupplicant iw \
      rustc cargo lua5.4 openjdk-21-jdk \
      libreoffice-writer libreoffice-calc libreoffice-impress libreoffice-gtk3 \
      cryptsetup zenity 7zip || true
    # network-manager-openvpn postinst tries to create a user/group; single-id
    # user namespaces cannot chown to those ids, so neutralise that script.
    if [ -f /var/lib/dpkg/info/network-manager-openvpn.postinst ]; then
      printf "#!/bin/sh\nexit 0\n" > /var/lib/dpkg/info/network-manager-openvpn.postinst
      chmod +x /var/lib/dpkg/info/network-manager-openvpn.postinst
    fi
    dpkg --configure -a
    apt-get -o APT::Sandbox::User=root clean
  '
fi

# --- WGPU: force GL backend (Mesa llvmpipe Vulkan lacks shaderFloat16) ------
# In VMs (and any software-rendered system) COSMIC iced apps crash with
# "Shader requires capability SHADER_FLOAT16_IN_FLOAT32" on lavapipe.
# Forcing wgpu onto OpenGL works everywhere; persisted in PAM's environment.
if grep -q '^WGPU_BACKEND=' "$TARGET/etc/environment"; then
  sed -i 's/^WGPU_BACKEND=.*/WGPU_BACKEND=gl/' "$TARGET/etc/environment"
else
  echo 'WGPU_BACKEND=gl' >> "$TARGET/etc/environment"
fi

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
  unshare -Ur chroot "$TARGET" /usr/sbin/useradd -M -u 1000 -U \
    -d /home/live -s /bin/bash -c "Live User" live
fi
unshare -Ur chroot "$TARGET" /usr/sbin/usermod -aG \
  adm,dialout,cdrom,floppy,sudo,audio,dip,video,plugdev,netdev,bluetooth,render,input \
  live
mkdir -p "$TARGET/home/live"
for f in .bashrc .profile .bash_logout; do
  [ -e "$TARGET/home/live/$f" ] || \
    install -m 0644 "$TARGET/etc/skel/$f" "$TARGET/home/live/$f"
done
# Default credentials (documented in README.md): root/root and live/live.
printf 'root:root\nlive:live\n' | \
  unshare -Ur chroot "$TARGET" /usr/sbin/chpasswd -c SHA512

# --- branding / identity ---------------------------------------------------
echo system786 > "$TARGET/etc/hostname"
cat > "$TARGET/etc/issue" <<'EOF'
system786 \n \l
EOF

# --- hosts ------------------------------------------------------------------
cat > "$TARGET/etc/hosts" <<'EOF'
127.0.0.1 localhost
127.0.1.1 system786
::1 localhost ip6-localhost ip6-loopback
EOF

# --- networking (QEMU user-mode NAT: DHCP + DNS 10.0.2.3) -------------------
mkdir -p "$TARGET/etc/systemd/network"
cat > "$TARGET/etc/systemd/network/20-wired.network" <<'EOF'
[Match]
Name=en*

[Network]
DHCP=yes
EOF
rm -f "$TARGET/etc/resolv.conf"
echo "nameserver 10.0.2.3" > "$TARGET/etc/resolv.conf"
mkdir -p "$TARGET/etc/systemd/system/multi-user.target.wants"
ln -sf /usr/lib/systemd/system/systemd-networkd.service \
      "$TARGET/etc/systemd/system/multi-user.target.wants/systemd-networkd.service"

# --- serial console getty (debug shell) ------------------------------------
mkdir -p "$TARGET/etc/systemd/system/getty.target.wants"
ln -sf /usr/lib/systemd/system/serial-getty@.service \
      "$TARGET/etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service"
mkdir -p "$TARGET/etc/systemd/system/serial-getty@ttyS0.service.d"
cat > "$TARGET/etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf" <<'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin root --noclear %I $TERM
EOF

# --- COSMIC greeter: login screen / root <-> live account switching --------
# Get text logins off tty1 so cosmic-greeter (greetd) owns it and is the
# default display manager.  PAM no longer rejects root, so root can log in
# from the greeter by choosing "Enter name manually" and typing "root".
rm -rf "$TARGET/etc/systemd/system/getty@tty1.service.d"
rm -f  "$TARGET/etc/systemd/system/getty.target.wants/getty@tty1.service"
sed -i '/pam_succeed_if\.so user != root/d' "$TARGET/etc/pam.d/cosmic-greeter"
ln -sf /usr/lib/systemd/system/cosmic-greeter.service \
       "$TARGET/etc/systemd/system/display-manager.service"
ln -sf /usr/lib/systemd/system/cosmic-greeter-daemon.service \
       "$TARGET/etc/systemd/system/multi-user.target.wants/cosmic-greeter-daemon.service"
rm -f "$TARGET/root/.bash_profile"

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
done

# Drop leftovers from the previous XFCE setup.
rm -rf "$TARGET/root/.config/xfce4" "$TARGET/root/.xinitrc" "$TARGET/root/Desktop"
rm -f  "$TARGET/etc/X11/xorg.conf.d/20-system786-swcursor.conf" \
       "$TARGET/root/.config/autostart/blueman-applet.desktop" \
       "$TARGET/root/.config/autostart/nm-applet.desktop"

# Firefox starts with the COSMIC session for every user (system XDG autostart).
# Delay it a little so cosmic-comp/panel/dock (software GL in VMs) render first;
# starting Firefox immediately makes login look frozen on a black screen.
install -d "$TARGET/usr/local/bin"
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
rm -f "$TARGET/root/.config/autostart/firefox-appimage.desktop"

# --- Firefox AppImage (MPL-2.0 license is inside the image) ----------------
mkdir -p "$TARGET/opt/firefox"
cp "$S360/appimage/Firefox.AppImage" "$TARGET/opt/firefox/Firefox.AppImage"
cp "$S360/appimage/MPL-2.0.txt"      "$TARGET/opt/firefox/MPL-2.0.txt"
chmod +x "$TARGET/opt/firefox/Firefox.AppImage"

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

echo "rootfs hazırdır: $TARGET"
