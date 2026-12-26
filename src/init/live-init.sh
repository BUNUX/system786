#!/bin/sh
# system786 live init: find the system786 boot media (CD/DVD, USB stick or
# hybrid ISO written to a disk), mount the squashfs rootfs and an overlay,
# then switch_root into the full system.
#
# Optional persistence: format a partition (on the same USB stick or another
# disk) as ext4 with label sys786-persist.  It is used as the overlay's
# upper layer so installed games, Steam downloads and settings survive reboot.
# Without it a RAM-backed tmpfs overlay is used (changes are lost on reboot).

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

mkdir -p /cdrom /lower /overlay /newroot /persist

# Locate a block device containing our ISO (CD-ROM /dev/sr0, Ventoy, a USB
# stick written with dd, or any other disk/partition exposed by devtmpfs).
MOUNTED_MEDIA=""
find_media() {
    i=0
    while [ "$i" -lt 300 ]; do
        # First the common CD-ROM/optical names, then every block device in
        # sysfs (covers sda/sdb/nvme/mmcblk and their partitions).
        for dev in /dev/sr0 /dev/sr1 \
                   $(for p in /sys/class/block/*/dev; do
                        [ -e "$p" ] || continue
                        name="${p%/dev}"; name="${name##*/}"
                        case "$name" in
                            loop*|ram*|zram*) continue ;;
                        esac
                        echo "/dev/$name"
                     done); do
            [ -b "$dev" ] || continue
            if mount -t iso9660 -o ro "$dev" /cdrom 2>/dev/null; then
                if [ -f /cdrom/system786/rootfs.squashfs ]; then
                    MOUNTED_MEDIA="$dev"
                    echo "system786: boot media $dev"
                    return 0
                fi
                umount /cdrom 2>/dev/null
            fi
        done
        sleep 0.2
        i=$((i + 1))
    done
    return 1
}

find_media || rescue "sistem786 ISO/rootfs media tapılmadı (/dev/sr0, USB, disk)"

if ! losetup /dev/loop0 /cdrom/system786/rootfs.squashfs; then
    rescue "losetup alınmadı"
fi

if ! mount -t squashfs -o ro /dev/loop0 /lower; then
    rescue "rootfs.squashfs mount edilə bilmədi"
fi

PERSISTENT=0
PERSIST_DEV=""
PERSIST_LABEL="sys786-persist"
# Allow `system786_persist=MYLABEL` on the kernel command line.
if [ -r /proc/cmdline ]; then
    IFS= read -r cmdline < /proc/cmdline || true
    set -f
    for arg in $cmdline; do
        case "$arg" in
            system786_persist=*) PERSIST_LABEL="${arg#system786_persist=}" ;;
        esac
    done
    set +f
fi
if command -v findfs >/dev/null 2>&1; then
    PERSIST_DEV="$(findfs "LABEL=$PERSIST_LABEL" 2>/dev/null || true)"
fi
if [ -n "$PERSIST_DEV" ] && [ -b "$PERSIST_DEV" ]; then
    # Use the persistent partition as the writable overlay layer.  The
    # workdir must be clean after an unclean shutdown, otherwise overlayfs
    # refuses to mount; upper (user changes) is preserved.
    if mount -t ext4 -o rw,noatime "$PERSIST_DEV" /persist; then
        rm -rf /persist/work
        mkdir -p /persist/upper /persist/work
        if mount -t overlay -o lowerdir=/lower,upperdir=/persist/upper,workdir=/persist/work overlay /newroot; then
            PERSISTENT=1
            echo "system786: persistent overlay on $PERSIST_DEV"
        else
            echo "system786: persistence overlay mount failed, using tmpfs"
            umount /persist 2>/dev/null
        fi
    else
        echo "system786: could not mount $PERSIST_DEV, using tmpfs"
    fi
fi

if [ "$PERSISTENT" -ne 1 ]; then
    mount -t tmpfs -o size=50%,mode=0755 tmpfs /overlay || rescue "tmpfs mount edilə bilmədi"
    mkdir -p /overlay/upper /overlay/work
    if ! mount -t overlay -o lowerdir=/lower,upperdir=/overlay/upper,workdir=/overlay/work overlay /newroot; then
        rescue "overlay mount edilə bilmədi"
    fi
fi

# The squashfs is built in a single-id user namespace, so /home/live is
# recorded as root:root. Give it back to the live user (uid/gid 1000).
# On a persistent overlay this copy-up only needs to happen once.
if [ "$PERSISTENT" = 1 ] && [ -e /persist/.system786-home-ready ]; then
    :
else
    chown -R 1000:1000 /newroot/home/live 2>/dev/null || true
    if [ "$PERSISTENT" = 1 ]; then
        touch /persist/.system786-home-ready 2>/dev/null || true
    fi
fi

# Expose the live ISO tree to the running system so system786-install can
# extract rootfs.squashfs and copy vmlinuz when installing to an SSD/HDD.
mkdir -p /newroot/opt/system786-live/cdrom
mount --move /cdrom /newroot/opt/system786-live/cdrom || \
    echo "system786: warning: could not expose /cdrom under /opt/system786-live"

mount --move /proc /newroot/proc
mount --move /sys  /newroot/sys
mount --move /dev  /newroot/dev

exec switch_root /newroot /sbin/init
