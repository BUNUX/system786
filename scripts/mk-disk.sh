#!/bin/bash
# Pack rootfs/full into a bootable ext4 disk image, without root.
# Runs inside a user namespace so files owned by our uid become uid 0
# (= root) inside the image.
set -euo pipefail
S360="$(cd "$(dirname "$0")/.." && pwd)"
ROOTFS="$S360/rootfs/full"
IMG="$S360/build/system786.img"
SIZE="${SIZE:-20G}"

[ -d "$ROOTFS/etc" ] || { echo "rootfs yoxdur: $ROOTFS (make rootfs)"; exit 1; }

# Firefox AppImage-in rootfs-də olduğuna əmin ol
[ -x "$ROOTFS/opt/firefox/Firefox.AppImage" ] || \
  echo "XƏBƏRDARLIQ: /opt/firefox/Firefox.AppImage rootfs-də yoxdur"

rm -f "$IMG"
truncate -s "$SIZE" "$IMG"
unshare -Ur mke2fs -q -F -t ext4 -m 1 -L system786 -d "$ROOTFS" "$IMG"

# The build namespace maps only one id, so mke2fs sees every file as root.
# Give the live user's home back to uid/gid 1000 inside the image.
if [ -d "$ROOTFS/home/live" ]; then
  CMDS="$S360/build/chown-live.debugfs"
  : > "$CMDS"
  while IFS= read -r rel; do
    if [ -n "$rel" ]; then path="/home/live/$rel"; else path="/home/live"; fi
    printf 'set_inode_field "%s" uid 1000\nset_inode_field "%s" gid 1000\n' \
      "$path" "$path" >> "$CMDS"
  done < <(find "$ROOTFS/home/live" -printf '%P\n')
  debugfs -w -f "$CMDS" "$IMG" >/dev/null 2>&1
  rm -f "$CMDS"
  e2fsck -fy "$IMG" >/dev/null 2>&1 || true
fi

echo "disk image: $IMG ($(du -h "$IMG" | cut -f1) faktiki, $SIZE nominal)"
