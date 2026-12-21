#!/bin/bash
# Boot system360 headless and run commands in the serial-console shell.
# Usage: vm-console.sh "command 1" "command 2" ...
set -euo pipefail
S360="$(cd "$(dirname "$0")/.." && pwd)"
SOCK="$S360/build/serial.sock"
KERNEL="$S360/kernel/src/arch/x86/boot/bzImage"
DISK="$S360/build/system360.img"
WAIT="${WAIT:-45}"
BOOT_FROM="${BOOT_FROM:-disk}"
NIC_MODEL="${NIC_MODEL:-e1000}"
ISO="$S360/build/system360.iso"

if [ "$BOOT_FROM" = "iso" ]; then
  [ -f "$ISO" ] && [ -f "$KERNEL" ] || { echo "kernel/ISO yoxdur"; exit 1; }
  BOOT_ARGS=(-cdrom "$ISO" -boot d)
else
  [ -f "$KERNEL" ] && [ -f "$DISK" ] || { echo "kernel/disk yoxdur"; exit 1; }
  BOOT_ARGS=(-kernel "$KERNEL" -drive "file=$DISK,format=raw,if=virtio" \
             -append "root=/dev/vda rw console=ttyS0 console=tty0 loglevel=4")
fi
rm -f "$SOCK"
qemu-system-x86_64 \
  -m 2G -smp 4 \
  "${BOOT_ARGS[@]}" \
  -vga virtio -display none \
  -serial "unix:$SOCK,server,nowait" \
  -monitor none \
  -netdev user,id=n0 -device "$NIC_MODEL",netdev=n0 \
  -daemonize -pidfile "$S360/build/qemu.pid"

trap 'kill "$(cat "$S360/build/qemu.pid")" 2>/dev/null || true' EXIT
echo "boot gözlənilir ($WAIT s)..."
sleep "$WAIT"

python3 - "$SOCK" "$@" <<'PY'
import socket, sys, time, select
sock = socket.socket(socket.AF_UNIX)
sock.connect(sys.argv[1])
sock.setblocking(False)

def read(t=1.0):
    end, out = time.time() + t, b""
    while time.time() < end:
        r, _, _ = select.select([sock], [], [], 0.2)
        if r:
            try:
                out += sock.recv(65536)
            except BlockingIOError:
                pass
    return out.decode(errors="replace")

read(1)
for cmd in sys.argv[2:]:
    sock.sendall(cmd.encode() + b"\n")
    time.sleep(0.5)
    print(">>>", cmd)
    print(read(8).strip())
PY
