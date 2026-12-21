#!/bin/sh
# system786 minimal init (PID 1)
mount -t proc     proc     /proc
mount -t sysfs    sysfs    /sys
mount -t devtmpfs devtmpfs /dev
mkdir -p /dev/pts /run
mount -t devpts   devpts   /dev/pts 2>/dev/null

clear
echo "=================================================="
echo "  system786 - Linux-based OS"
echo "  kernel: $(uname -r)"
echo "=================================================="
echo
echo "Dəstəklənən əmrlər: busybox sh, ls, cat, mount, vi, ..."
echo "Firefox AppImage tam sistemdə: /opt/firefox/Firefox.AppImage"
echo

exec setsid /bin/sh -l </dev/ttyS0 >/dev/ttyS0 2>&1
