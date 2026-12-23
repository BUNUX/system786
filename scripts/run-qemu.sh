#!/bin/bash
# Boot system786 in QEMU.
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

DISK="$S360/build/system786.img"
[ -f "$DISK" ] || { echo "disk image yoxdur: $DISK (make disk)"; exit 1; }

# Emulated Intel HDA so the guest always has a sound card. Use the host
# PulseAudio/PipeWire server when available; otherwise attach a dummy backend.
AUDIO_OPTS=(-audiodev none,id=snd0)
RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
if command -v qemu-system-x86_64 >/dev/null 2>&1 && [ -S "$RUNTIME_DIR/pulse/native" ]; then
  AUDIO_OPTS=(-audiodev pa,id=snd0)
fi

# GUI: std VGA (Bochs VBE) + PS/2 klaviatura/siçan. Monitor unix socket
# vasitəsilə ekran görüntüsü (screendump) də götürmək olar.
exec qemu-system-x86_64 "${QEMU_ARGS[@]}" \
  -drive "file=$DISK,format=raw,if=virtio" \
  -append "root=/dev/vda rw console=ttyS0 console=tty0 loglevel=4" \
  -vga virtio -display gtk \
  "${AUDIO_OPTS[@]}" -device intel-hda -device hda-duplex,audiodev=snd0 \
  -serial mon:stdio -no-reboot
