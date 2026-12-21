#!/bin/bash
# Boot system360 in QEMU.
#   run-qemu.sh minimal  -> kernel + busybox initramfs (serial console)
#   run-qemu.sh full     -> kernel + Ubuntu rootfs disk + Firefox (GUI)
set -euo pipefail
S360="$(cd "$(dirname "$0")/.." && pwd)"
MODE="${1:-minimal}"
KERNEL="$S360/kernel/src/arch/x86/boot/bzImage"

[ -f "$KERNEL" ] || { echo "kernel yoxdur: $KERNEL (əvvəlcə: make kernel)"; exit 1; }

QEMU_ARGS=(
  -m 2G
  -smp 4
  -kernel "$KERNEL"
  -netdev user,id=n0
  -device e1000,netdev=n0
  -device virtio-rng-pci
)

if [ "$MODE" = "minimal" ]; then
  INITRD="$S360/build/initramfs.cpio.gz"
  [ -f "$INITRD" ] || { echo "initramfs yoxdur (make initramfs)"; exit 1; }
  exec qemu-system-x86_64 "${QEMU_ARGS[@]}" \
    -initrd "$INITRD" \
    -append "console=ttyS0 rdinit=/init panic=5" \
    -display none -serial stdio -no-reboot
fi

DISK="$S360/build/system360.img"
[ -f "$DISK" ] || { echo "disk image yoxdur: $DISK (make disk)"; exit 1; }

# GUI: std VGA (Bochs VBE) + PS/2 klaviatura/siçan. Monitor unix socket
# vasitəsilə ekran görüntüsü (screendump) də götürmək olar.
exec qemu-system-x86_64 "${QEMU_ARGS[@]}" \
  -drive "file=$DISK,format=raw,if=virtio" \
  -append "root=/dev/vda rw console=ttyS0 console=tty0 loglevel=4" \
  -vga virtio -display gtk \
  -serial mon:stdio -no-reboot
