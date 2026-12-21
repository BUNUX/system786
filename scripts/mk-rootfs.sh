#!/bin/bash
# Build the system786 userland (Ubuntu noble) without sudo, using user
# namespaces, then configure it: autologin, X11/Openbox, Firefox AppImage,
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
    --include="xserver-xorg xinit xfce4 xfce4-terminal thunar xterm libfuse2t64 \
      fonts-dejavu-core fonts-liberation \
      libgtk-3-0t64 libdbus-glib-1-2 libdbus-1-3 libasound2t64 libpulse0 \
      libxtst6 libxcomposite1 libxdamage1 libxfixes3 libxrandr2 libgbm1 \
      libxcb-shm0 libx11-xcb1 libxcursor1 libxi6 libxt6t64 libegl1 libgl1 \
      libglx-mesa0 ca-certificates iproute2 isc-dhcp-client curl wget nano" \
    noble "$TARGET" http://apt.pop-os.org/ubuntu
fi

# The shim was only needed while packages were being installed.
rm -f "$TARGET/etc/ld.so.preload" "$TARGET/usr/lib/chown-shim.so" "$TARGET/usr/sbin/policy-rc.d"

# --- branding / identity ---------------------------------------------------
echo system786 > "$TARGET/etc/hostname"
cat > "$TARGET/etc/issue" <<'EOF'
system786 \n \l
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

# --- serial console getty (debugging) --------------------------------------
mkdir -p "$TARGET/etc/systemd/system/getty.target.wants"
ln -sf /usr/lib/systemd/system/serial-getty@.service \
      "$TARGET/etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service"
mkdir -p "$TARGET/etc/systemd/system/serial-getty@ttyS0.service.d"
cat > "$TARGET/etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf" <<'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin root --noclear %I $TERM
EOF

# --- autologin on tty1 ------------------------------------------------------
mkdir -p "$TARGET/etc/systemd/system/getty@tty1.service.d"
cat > "$TARGET/etc/systemd/system/getty@tty1.service.d/autologin.conf" <<'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin root --noclear %I $TERM
EOF

# --- X11 session: XFCE + Firefox --------------------------------------------
cat > "$TARGET/root/.xinitrc" <<'EOF'
#!/bin/sh
exec startxfce4
EOF
chmod +x "$TARGET/root/.xinitrc"

# Explicit cursor theme + software cursor (VirtualBox VBoxVGA hardware
# cursor is not visible with the modesetting driver).
mkdir -p "$TARGET/etc/X11/xorg.conf.d" "$TARGET/root/.config/xfce4/xfconf/xfce-perchannel-xml"
cat > "$TARGET/etc/X11/xorg.conf.d/20-system786-swcursor.conf" <<'EOF'
Section "Device"
    Identifier "system786-modeset"
    Driver     "modesetting"
    Option     "SWCursor" "true"
EndSection
EOF
cat > "$TARGET/root/.config/xfce4/xfconf/xfce-perchannel-xml/xsettings.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0">
  <property name="Gtk" type="empty">
    <property name="CursorThemeName" type="string" value="Adwaita"/>
    <property name="CursorThemeSize" type="int" value="24"/>
  </property>
</channel>
EOF

# Firefox starts with the XFCE session.
mkdir -p "$TARGET/root/.config/autostart"
cat > "$TARGET/root/.config/autostart/firefox-appimage.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Firefox
Exec=/opt/firefox/Firefox.AppImage
Terminal=false
EOF

cat > "$TARGET/root/.bash_profile" <<'EOF'
if [ -z "$DISPLAY" ] && [ "$(tty)" = "/dev/tty1" ]; then
    exec startx >/var/log/startx.log 2>&1
fi
EOF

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
