#!/bin/sh
# system786 live init: mount the CD, the squashfs rootfs and an overlay,
# then switch_root into the full system.

# On failure keep PID 1 alive and, if possible, give a shell on the VGA
# console.  Never let init exit: that would panic the kernel.
rescue() {
    echo "system786: $1"
    if [ -e /dev/tty1 ]; then
        setsid /bin/sh -i </dev/tty1 >/dev/tty1 2>&1 &
    fi
    while true; do sleep 30; done
}

mount -t proc    proc    /proc
mount -t sysfs   sysfs   /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null

# devtmpfs creates loop-control, but no udev here to create /dev/loopN.
for n in 0 1 2 3 4 5 6 7; do
    [ -e "/dev/loop$n" ] || mknod "/dev/loop$n" b 7 "$n" 2>/dev/null
done
[ -e /dev/loop-control ] || mknod /dev/loop-control c 10 237 2>/dev/null

mkdir -p /cdrom /lower /overlay /newroot

# wait for the CD-ROM device
i=0
while [ ! -e /dev/sr0 ] && [ $i -lt 100 ]; do
    sleep 0.1
    i=$((i + 1))
done

if ! mount -t iso9660 -o ro /dev/sr0 /cdrom; then
    rescue "CD-ROM mount edilə bilmədi (/dev/sr0)"
fi

if ! losetup /dev/loop0 /cdrom/system786/rootfs.squashfs; then
    rescue "losetup alınmadı"
fi

if ! mount -t squashfs -o ro /dev/loop0 /lower; then
    rescue "rootfs.squashfs mount edilə bilmədi"
fi

mount -t tmpfs -o size=3G tmpfs /overlay || rescue "tmpfs mount edilə bilmədi"
mkdir -p /overlay/upper /overlay/work

if ! mount -t overlay -o lowerdir=/lower,upperdir=/overlay/upper,workdir=/overlay/work overlay /newroot; then
    rescue "overlay mount edilə bilmədi"
fi

# The squashfs is built in a single-id user namespace, so /home/live is
# recorded as root:root. Give it back to the live user (uid/gid 1000).
chown -R 1000:1000 /newroot/home/live 2>/dev/null || true

mount --move /proc /newroot/proc
mount --move /sys  /newroot/sys
mount --move /dev  /newroot/dev

exec switch_root /newroot /sbin/init
