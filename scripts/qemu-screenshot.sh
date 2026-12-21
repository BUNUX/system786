#!/bin/bash
# Boot system360 headless, wait, take a VGA screenshot (PPM) and quit.
#   qemu-screenshot.sh [wait_seconds] [output.ppm]
set -euo pipefail
S360="$(cd "$(dirname "$0")/.." && pwd)"
WAIT="${1:-60}"
OUT="$(realpath -m "${2:-$S360/build/screen.ppm}")"
MON="$S360/build/qemu-monitor.sock"
SERIAL="$S360/build/serial.log"
KERNEL="$S360/kernel/src/arch/x86/boot/bzImage"
DISK="$S360/build/system360.img"
ISO="$S360/build/system360.iso"
BOOT_FROM="${BOOT_FROM:-disk}"

if [ "$BOOT_FROM" = "iso" ]; then
  [ -f "$ISO" ] || { echo "yoxdur: $ISO"; exit 1; }
  BOOT_ARGS=(-cdrom "$ISO" -boot d)
else
  for f in "$KERNEL" "$DISK"; do
    [ -f "$f" ] || { echo "yoxdur: $f"; exit 1; }
  done
  BOOT_ARGS=(-kernel "$KERNEL" -drive "file=$DISK,format=raw,if=virtio" \
             -append "root=/dev/vda rw console=ttyS0 console=tty0 loglevel=4")
fi
rm -f "$MON" "$OUT" "$SERIAL"

FW_ARGS=()
if [ "${UEFI:-0}" = "1" ]; then
  FW_ARGS=(-bios /usr/share/qemu/OVMF.fd)
fi

qemu-system-x86_64 \
  -m 2G -smp 4 \
  "${FW_ARGS[@]}" \
  "${BOOT_ARGS[@]}" \
  -vga virtio -display none \
  -serial "file:$SERIAL" \
  -monitor "unix:$MON,server,nowait" \
  -netdev user,id=n0 -device e1000,netdev=n0 \
  -daemonize -pidfile "$S360/build/qemu.pid"

echo "QEMU işləyir (pid $(cat "$S360/build/qemu.pid")), $WAIT saniyə gözlənilir..."
sleep "$WAIT"

python3 - "$MON" "$OUT" <<'PY'
import socket, sys, time
mon, out = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_UNIX)
s.connect(mon)
time.sleep(0.3)
s.sendall(("screendump %s\n" % out).encode())
time.sleep(1.5)
s.sendall(b"quit\n")
time.sleep(0.3)
try:
    print(s.recv(8192).decode(errors="replace"))
except Exception:
    pass
PY

for i in $(seq 1 20); do [ -f "$OUT" ] && break; sleep 0.5; done
[ -f "$OUT" ] && echo "screenshot: $OUT" || { echo "screendump alınmadı"; exit 1; }
echo "serial log: $SERIAL"
