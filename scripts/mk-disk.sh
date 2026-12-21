#!/bin/bash
# Pack rootfs/full into a bootable ext4 disk image, without root.
# Runs inside a user namespace so files owned by our uid become uid 0
# (= root) inside the image.
set -euo pipefail
S360="$(cd "$(dirname "$0")/.." && pwd)"
ROOTFS="$S360/rootfs/full"
IMG="$S360/build/system786.img"
SIZE="${SIZE:-6G}"

[ -d "$ROOTFS/etc" ] || { echo "rootfs yoxdur: $ROOTFS (make rootfs)"; exit 1; }

# Firefox AppImage-in rootfs-də olduğuna əmin ol
[ -x "$ROOTFS/opt/firefox/Firefox.AppImage" ] || \
  echo "XƏBƏRDARLIQ: /opt/firefox/Firefox.AppImage rootfs-də yoxdur"

rm -f "$IMG"
truncate -s "$SIZE" "$IMG"
unshare -Ur mke2fs -q -F -t ext4 -L system786 -d "$ROOTFS" "$IMG"
echo "disk image: $IMG ($(du -h "$IMG" | cut -f1) faktiki, $SIZE nominal)"
