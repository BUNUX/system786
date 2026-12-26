#!/bin/bash
# Build the minimal initramfs for system786.
set -euo pipefail
S360="$(cd "$(dirname "$0")/.." && pwd)"
R="$S360/build/minimal-rootfs"
OUT="$S360/build/initramfs.cpio.gz"

rm -rf "$R"
mkdir -p "$R"/{bin,sbin,dev,proc,sys,tmp,run,etc,root,opt/firefox,usr/bin,usr/sbin}

cp /usr/bin/busybox "$R/bin/busybox"
chmod 0755 "$R/bin/busybox"
for app in sh ls cat echo mount umount mkdir mknod ln rm cp mv vi clear uname dmesg ps kill sleep setsid chmod chown grep sed awk find tar gzip gunzip; do
  ln -sf /bin/busybox "$R/bin/$app"
done
ln -sf /bin/busybox "$R/sbin/init"

cp "$S360/src/init/minimal-init.sh" "$R/init"
chmod 0755 "$R/init"

cd "$R"
find . -print0 | cpio --null -o -H newc 2>/dev/null | gzip -9 > "$OUT"
echo "initramfs: $OUT ($(du -h "$OUT" | cut -f1))"
