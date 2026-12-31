#!/bin/bash
# Build the bootable system786 ISO:
#   isolinux (BIOS) -> kernel + live initramfs -> squashfs rootfs on CD
#   -> overlay -> full COSMIC + Firefox system (variant "full") or
#   terminal-only system786 ter (variant "ter").
set -euo pipefail
S360="$(cd "$(dirname "$0")/.." && pwd)"
source "$S360/scripts/kernel-env.sh"
BUILD="$S360/build"
VARIANT="${1:-${VARIANT:-full}}"
case "$VARIANT" in
  full)
    VARIANT_LABEL="system786"
    ROOTFS="$S360/rootfs/full"
    SQUASH="$BUILD/rootfs.squashfs"
    INITRD="$BUILD/live-initramfs.cpio.gz"
    LIVE="$BUILD/live-initramfs"
    TREE="$BUILD/iso-tree"
    ISO="$BUILD/system786.iso"
    ;;
  ter)
    VARIANT_LABEL="system786 ter"
    ROOTFS="$S360/rootfs/ter"
    SQUASH="$BUILD/ter-rootfs.squashfs"
    INITRD="$BUILD/ter-live-initramfs.cpio.gz"
    LIVE="$BUILD/live-initramfs-ter"
    TREE="$BUILD/ter-iso-tree"
    ISO="$BUILD/system786-ter.iso"
    ;;
  *)
    echo "XƏTA: naməlum variant: $VARIANT (full|ter)" >&2
    exit 1
    ;;
esac
KERNEL="$S360/kernel/src/arch/x86/boot/bzImage"
ISOLINUX="$S360/toolchain/root/usr/lib/ISOLINUX"

[ -f "$KERNEL" ] || { echo "kernel yoxdur (make kernel)"; exit 1; }
if [ ! -d "$ROOTFS/etc" ] && [ ! -f "$SQUASH" ]; then
  echo "rootfs yoxdur (make rootfs${VARIANT:+/$VARIANT})" >&2; exit 1
fi

# 1. squashfs rootfs (kernel has zlib squashfs support)
# Build inside a user namespace so files are recorded as uid/gid 0 (root).
# Rebuild whenever the rootfs is newer than the existing image.  If the
# rootfs tree was already removed after squashing, reuse build/rootfs.squashfs.
if [ -d "$ROOTFS/etc" ]; then
  if [ ! -f "$SQUASH" ] || [ -n "$(find "$ROOTFS" -newer "$SQUASH" -print -quit 2>/dev/null)" ]; then
    rm -f "$SQUASH"
    unshare -Ur mksquashfs "$ROOTFS" "$SQUASH" -comp gzip -noappend -processors "$(nproc)"
  fi
elif [ -f "$SQUASH" ]; then
  echo "mövcud squashfs istifadə olunur: $SQUASH"
fi

# 2. live initramfs (busybox + init)
rm -rf "$LIVE"
mkdir -p "$LIVE"/{bin,dev,proc,sys,tmp,etc}
cp /usr/bin/busybox "$LIVE/bin/busybox"
chmod 0755 "$LIVE/bin/busybox"
for app in sh mount umount mkdir sleep switch_root echo cat ls losetup setsid chown touch findfs rm mknod df head; do
  ln -sf /bin/busybox "$LIVE/bin/$app"
done
cp "$S360/src/init/live-init.sh" "$LIVE/init"
chmod 0755 "$LIVE/init"
(cd "$LIVE" && find . -print0 | cpio --null -o -H newc 2>/dev/null | gzip -9 > "$INITRD")

# 3. ISO tree
rm -rf "$TREE"
mkdir -p "$TREE"/{boot,isolinux,system786}
cp "$KERNEL" "$TREE/boot/vmlinuz"
cp "$INITRD" "$TREE/boot/initrd.img"
ln "$SQUASH" "$TREE/system786/rootfs.squashfs"
cp "$ISOLINUX/isolinux.bin" "$TREE/isolinux/"
cp "$S360/toolchain/root/usr/lib/syslinux/modules/bios/ldlinux.c32" "$TREE/isolinux/" 2>/dev/null || \
  cp "$S360/toolchain/root/usr/lib/ISOLINUX/ldlinux.c32" "$TREE/isolinux/" 2>/dev/null || true

cat > "$TREE/isolinux/isolinux.cfg" <<EOF
DEFAULT system786
PROMPT 0
TIMEOUT 30

LABEL system786
  LINUX /boot/vmlinuz
  INITRD /boot/initrd.img
  APPEND console=ttyS0 console=tty0 rdinit=/init
EOF

# 4. UEFI boot image (GRUB standalone inside a FAT El Torito image)
EFI_IMG="$BUILD/efi.img"
GRUB_CFG="$BUILD/grub.cfg"
GRUB_MODDIR="$S360/toolchain/root/usr/lib/grub/x86_64-efi"
cat > "$GRUB_CFG" <<'EOF'
# Boot directly - no menu, no timeout.
search --file --set=root /boot/vmlinuz
linux /boot/vmlinuz console=tty0 rdinit=/init
initrd /boot/initrd.img
boot
EOF
rm -f "$EFI_IMG" "$BUILD/BOOTX64.EFI"
mkfs.vfat -C -n EFI "$EFI_IMG" 8192 >/dev/null
mmd -i "$EFI_IMG" ::/EFI ::/EFI/BOOT
grub-mkstandalone -O x86_64-efi -o "$BUILD/BOOTX64.EFI" \
  --directory="$GRUB_MODDIR" \
  --modules="linux normal part_gpt part_msdos iso9660 fat search configfile" \
  "boot/grub/grub.cfg=$GRUB_CFG"
mcopy -i "$EFI_IMG" "$BUILD/BOOTX64.EFI" ::/EFI/BOOT/BOOTX64.EFI
cp "$EFI_IMG" "$TREE/efi.img"

# 5. build the ISO (BIOS via isolinux + UEFI via efi.img)
xorriso -as mkisofs \
  -o "$ISO" \
  -b isolinux/isolinux.bin \
  -c isolinux/boot.cat \
  -no-emul-boot -boot-load-size 4 -boot-info-table \
  -isohybrid-mbr "$ISOLINUX/isohdpfx.bin" \
  -eltorito-alt-boot -e efi.img -no-emul-boot -isohybrid-gpt-basdat \
  -iso-level 3 -J -R -V "$VARIANT_LABEL" "$TREE"

echo "ISO hazırdır: $ISO ($(du -h "$ISO" | cut -f1))"
rm -rf "$TREE"
