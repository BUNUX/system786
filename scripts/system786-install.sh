#!/bin/bash
# system786 installer: format a disk and install system786 onto it so the
# computer boots from the SSD/HDD without the live USB/ISO.
#
# Partition layout (GPT, works for BIOS and UEFI):
#   1: 1 MiB BIOS boot (bios_grub)   - GRUB core for legacy BIOS
#   2: 512 MiB EFI System (FAT32)    - GRUB x86_64-efi + fallback BOOTX64.EFI
#   3: rest ext4 (label system786)   - the installed OS
#
# Source: when booted from the live ISO, /opt/system786-live/cdrom contains the
# ISO tree (moved there by live-init) and rootfs.squashfs is extracted directly
# to the target.  When run from an installed system, the running root is
# cloned with rsync instead.
set -euo pipefail
# Make sure sbin tools are found even when started from a desktop session
# (GUI autostart may only have /usr/bin:/bin in PATH).
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

KERNEL_VERSION="7.3.10-system786"
LIVE_CD="/opt/system786-live/cdrom"
MOUNT_BASE="/run/system786-install"
TARGET="$MOUNT_BASE/target"
ESP_MOUNT="$TARGET/boot/efi"
LOG_DIR="/tmp"

ASSUME_YES=0
LIST_ONLY=0
REBOOT_ONLY=0
DISK=""
SOURCE_SQ=""
SOURCE_CD=""
SOURCE_KERNEL=""
SOURCE_MNT=""

say()  { printf '\n\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mXƏBƏRDARLIQ:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31mXƏTA:\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'EOF'
İstifadə: system786-install [--disk /dev/sdX] [--yes] [--list] [--reboot]

  --disk DEV   Hədəf disk (məs. /dev/nvme0n1, /dev/sda). Göstərilməzsə
               interaktiv siyahıdan seçmək olar.
  --yes        Təsdiq soruşmadan formatla (GUI bunu istifadə edir).
  --list       Yalnız uyğun hədəf diskləri göstər.
  --reboot     Sistemi yenidən başlat (quraşdırma bitdikdən sonra GUI üçün).

DİQQƏT: hədəf diskdəki bütün bölmələr və məlumatlar SİLİNİR!
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --disk) [ $# -ge 2 ] || die "--disk dəyəri tələb olunur"; DISK="$2"; shift 2 ;;
    --disk=*) DISK="${1#--disk=}"; shift ;;
    --yes|-y) ASSUME_YES=1; shift ;;
    --list) LIST_ONLY=1; shift ;;
    --reboot) REBOOT_ONLY=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Naməlum arqument: $1 (--help bax)" ;;
  esac
done

# Root is required both for disk writes and for GUI's "Reboot" helper.
if [ "$REBOOT_ONLY" -eq 0 ] && [ "$LIST_ONLY" -eq 0 ] && [ "$(id -u)" -ne 0 ]; then
  die "Bu əməliyyat root icazəsi tələb edir: sudo system786-install ..."
fi
if [ "$REBOOT_ONLY" -eq 1 ]; then
  [ "$(id -u)" -eq 0 ] || die "Reboot üçün root icazəsi tələb olunur"
  exec systemctl reboot
fi

# Resolve a partition/device to its parent whole disk.
resolve_disk() {
  local dev="$1" pk
  while [ -n "$dev" ] && [ -b "$dev" ]; do
    pk="$(lsblk -no PKNAME "$dev" 2>/dev/null | head -n1 | tr -d '[:space:]')"
    [ -n "$pk" ] || break
    dev="/dev/$pk"
  done
  printf '%s\n' "$dev"
}

# Disk that holds the live medium / currently running root; never target it.
LIVE_DISK=""
for src in "$LIVE_CD" /cdrom /; do
  mnt_src="$(findmnt -n -o SOURCE --target "$src" 2>/dev/null || true)"
  case "$mnt_src" in
    /dev/*)
      cand="$(resolve_disk "$mnt_src")"
      if [ -b "$cand" ]; then LIVE_DISK="$cand"; break; fi
      ;;
  esac
done

list_disks() {
  printf '%-18s %-10s %s\n' "CİHAZ" "ÖLÇÜ" "MODEL"
  local name size type model
  while read -r name size type model; do
    [ "$type" = "disk" ] || continue
    case "$name" in
      /dev/loop*|/dev/ram*|/dev/zram*|/dev/sr*|/dev/fd*|/dev/md*) continue ;;
    esac
    [ "$name" != "$LIVE_DISK" ] || continue
    [ -b "$name" ] || continue
    printf '%-18s %-10s %s\n' "$name" "$size" "${model:-—}"
  done < <(lsblk -nrpo NAME,SIZE,TYPE,MODEL 2>/dev/null || true)
}

if [ "$LIST_ONLY" -eq 1 ]; then
  list_disks
  exit 0
fi

if [ -z "$DISK" ]; then
  list_disks
  [ -t 0 ] || die "Qeyri-interaktiv rejimdə --disk göstərilməlidir"
  echo
  read -rp "Hədəf disk yolunu yazın (məs. /dev/nvme0n1): " DISK
fi
[ -n "$DISK" ] || die "Hədəf disk göstərilmədi"
[ -b "$DISK" ] || die "Blok cihazı tapılmadı: $DISK"
DISK="$(readlink -f "$DISK")"

disk_type="$(lsblk -dn -o TYPE "$DISK" 2>/dev/null | head -n1 | tr -d '[:space:]')"
[ "$disk_type" = "disk" ] || die "$DISK tam disk deyil (tip: ${disk_type:-naməlum})"
case "$DISK" in
  /dev/loop*|/dev/ram*|/dev/zram*|/dev/sr*|/dev/fd*|/dev/md*)
    die "Bu cihaz hədəf disk ola bilməz: $DISK" ;;
esac
if [ -n "$LIVE_DISK" ] && [ "$DISK" = "$LIVE_DISK" ]; then
  die "Live USB/ISO mediası olan disk formatlana bilməz: $DISK"
fi

disk_bytes="$(lsblk -bdn -o SIZE "$DISK" 2>/dev/null | head -n1 | tr -d '[:space:]')"
if [ -n "$disk_bytes" ] && [ "$disk_bytes" -lt $((8 * 1024 * 1024 * 1024)) ]; then
  die "$DISK çox kiçikdir ($(numfmt --to=iec "$disk_bytes" 2>/dev/null || echo "$disk_bytes")); ən azı 8 GiB lazımdır"
fi

if [ "$ASSUME_YES" -ne 1 ]; then
  if [ -t 0 ]; then
    echo
    echo "DİQQƏT: $DISK diski TAM FORMATLANACAQ və bütün məlumatlar SİLİNƏCƏK!"
    lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS "$DISK" 2>/dev/null || true
    echo
    read -rp "Davam etmək üçün 'BƏLİ' yazın: " answer
    case "${answer,,}" in
      bəli|beli|yes|y) ;;
      *) die "Ləğv edildi." ;;
    esac
  else
    die "Qeyri-interaktiv rejimdə --yes tələb olunur"
  fi
fi

# Locate installation source.  Live ISO boot exposes the ISO under
# /opt/system786-live/cdrom; older/other environments may need a mount.
if [ -f "$LIVE_CD/system786/rootfs.squashfs" ]; then
  SOURCE_SQ="$LIVE_CD/system786/rootfs.squashfs"
  SOURCE_CD="$LIVE_CD"
else
  mkdir -p "$MOUNT_BASE/source"
  for cand in /dev/sr0 /dev/sr1 /dev/cdrom; do
    [ -b "$cand" ] || continue
    if mount -t iso9660 -o ro "$cand" "$MOUNT_BASE/source" 2>/dev/null; then
      if [ -f "$MOUNT_BASE/source/system786/rootfs.squashfs" ]; then
        SOURCE_SQ="$MOUNT_BASE/source/system786/rootfs.squashfs"
        SOURCE_CD="$MOUNT_BASE/source"
        SOURCE_MNT="$MOUNT_BASE/source"
        break
      fi
      umount "$MOUNT_BASE/source" 2>/dev/null || true
    fi
  done
fi

if [ -n "$SOURCE_SQ" ]; then
  for cmd in unsquashfs mkfs.fat mkfs.ext4 sgdisk partprobe mount umount chroot grub-install blkid wipefs; do
    command -v "$cmd" >/dev/null 2>&1 || die "Lazımi alət tapılmadı: $cmd (rootfs-i yeniləyin)"
  done
  if [ -f "$SOURCE_CD/boot/vmlinuz" ]; then
    SOURCE_KERNEL="$SOURCE_CD/boot/vmlinuz"
  else
    die "Kernel tapılmadı: $SOURCE_CD/boot/vmlinuz"
  fi
else
  # Running from an already installed system: clone the running root.
  for cmd in rsync mkfs.fat mkfs.ext4 sgdisk partprobe mount umount chroot grub-install blkid wipefs; do
    command -v "$cmd" >/dev/null 2>&1 || die "Lazımi alət tapılmadı: $cmd (rootfs-i yeniləyin)"
  done
  if [ -f "/boot/vmlinuz-$KERNEL_VERSION" ]; then
    SOURCE_KERNEL="/boot/vmlinuz-$KERNEL_VERSION"
  else
    first_kernel="$(ls -1 /boot/vmlinuz-* 2>/dev/null | head -n1 || true)"
    [ -n "$first_kernel" ] || die "Mənbə kernel tapılmadı (/boot/vmlinuz-*)"
    SOURCE_KERNEL="$first_kernel"
    KERNEL_VERSION="${first_kernel##*/vmlinuz-}"
  fi
fi

cleanup() {
  set +e
  sync
  umount "$TARGET/boot/efi" 2>/dev/null
  umount "$TARGET/dev/pts" 2>/dev/null
  umount -R "$TARGET/dev" 2>/dev/null
  umount -R "$TARGET/sys" 2>/dev/null
  umount -R "$TARGET/proc" 2>/dev/null
  umount "$TARGET" 2>/dev/null || umount -R "$TARGET" 2>/dev/null
  [ -n "$SOURCE_MNT" ] && umount "$SOURCE_MNT" 2>/dev/null
  rmdir "$MOUNT_BASE/source" 2>/dev/null
  rmdir "$MOUNT_BASE" 2>/dev/null
  return 0
}
trap cleanup EXIT INT TERM

# Unmount anything currently using the target disk (except live medium, which
# was already rejected above).
if [ -n "$(lsblk -nrpo NAME "$DISK" | sed '1d')" ]; then
  while read -r part; do
    [ -n "$part" ] || continue
    [ "$part" = "$DISK" ] && continue
    if swapon --show=NAME --noheadings 2>/dev/null | grep -qx "$part"; then
      swapoff "$part" || die "Swap söndürülmədi: $part"
    fi
    if findmnt -rn -S "$part" >/dev/null 2>&1; then
      umount "$part" 2>/dev/null || umount -R "$part" 2>/dev/null || \
        die "Bağlı bölmə ayrıla bilmədi: $part"
    fi
  done < <(lsblk -nrpo NAME "$DISK" | sed '1d')
fi

say "Köhnə imzalar silinir və GPT bölmə cədvəli yaradılır: $DISK"
while read -r part; do
  [ -n "$part" ] || continue
  [ "$part" = "$DISK" ] && continue
  wipefs -a "$part" >/dev/null 2>&1 || true
done < <(lsblk -nrpo NAME "$DISK" | sed '1d')
wipefs -a "$DISK" >/dev/null 2>&1 || true
sgdisk --zap-all "$DISK" >/dev/null 2>&1 || true
sgdisk -o "$DISK" >/dev/null
sgdisk \
  -n 1:2048:+1M  -t 1:ef02 -c 1:"system786 BIOS boot" \
  -n 2:0:+512M   -t 2:ef00 -c 2:"system786 EFI System" \
  -n 3:0:0       -t 3:8300 -c 3:"system786 root" \
  "$DISK" >/dev/null
partprobe "$DISK" >/dev/null 2>&1 || true
udevadm settle --timeout=30 >/dev/null 2>&1 || true

case "$DISK" in
  *[0-9]) PART_PREFIX="p" ;;
  *)      PART_PREFIX="" ;;
esac
BOOT_PART="${DISK}${PART_PREFIX}1"
ESP_PART="${DISK}${PART_PREFIX}2"
ROOT_PART="${DISK}${PART_PREFIX}3"

wait_part() {
  local dev="$1" i=0
  while [ ! -b "$dev" ] && [ "$i" -lt 50 ]; do
    sleep 0.2
    i=$((i + 1))
  done
  if [ ! -b "$dev" ]; then
    partprobe "$DISK" >/dev/null 2>&1 || true
    udevadm settle --timeout=10 >/dev/null 2>&1 || true
    sleep 1
  fi
  [ -b "$dev" ] || die "Bölmə cihazı yaranmadı: $dev"
}
wait_part "$BOOT_PART"
wait_part "$ESP_PART"
wait_part "$ROOT_PART"

say "Bölmələr formatlanır: EFI (FAT32) = $ESP_PART, root (ext4) = $ROOT_PART"
mkfs.fat -F 32 -n SYS786EFI "$ESP_PART" >/dev/null
mkfs.ext4 -F -L system786 -m 1 "$ROOT_PART" >/dev/null

mkdir -p "$TARGET"
mount -t ext4 -o noatime "$ROOT_PART" "$TARGET"

if [ -n "$SOURCE_SQ" ]; then
  say "system786 rootfs köçürülür (rootfs.squashfs → $ROOT_PART)..."
  unsquashfs -f -no-progress -d "$TARGET" "$SOURCE_SQ" >/dev/null
else
  say "Cari sistem rootfs-i köçürülür (rsync → $ROOT_PART)..."
  rsync -aHAX --numeric-ids --one-file-system \
    --exclude='/proc/*' --exclude='/sys/*' --exclude='/dev/*' \
    --exclude='/run/*' --exclude='/tmp/*' --exclude='/var/tmp/*' \
    --exclude='/mnt/*' --exclude='/media/*' --exclude='/lost+found/*' \
    --exclude='/opt/system786-live/*' --exclude='/boot/efi/*' \
    / "$TARGET/"
fi

for d in proc sys dev run tmp var/tmp mnt media boot boot/efi boot/grub home; do
  mkdir -p "$TARGET/$d"
done
chmod 1777 "$TARGET/tmp" "$TARGET/var/tmp" 2>/dev/null || true
if [ -d "$TARGET/home/live" ]; then
  chown -R 1000:1000 "$TARGET/home/live"
fi
mkdir -p "$ESP_MOUNT"
mount -t vfat -o umask=0077 "$ESP_PART" "$ESP_MOUNT"

# Kernel + fstab + GRUB defaults for the installed system.
say "Kernel, fstab və GRUB konfiqurasiyası hazırlanır..."
mkdir -p "$TARGET/boot/grub" "$TARGET/boot/efi"
install -m 0644 "$SOURCE_KERNEL" "$TARGET/boot/vmlinuz-$KERNEL_VERSION"

ROOT_UUID="$(blkid -s UUID -o value "$ROOT_PART" | head -n1)"
ROOT_PARTUUID="$(blkid -s PARTUUID -o value "$ROOT_PART" | head -n1)"
ESP_UUID="$(blkid -s UUID -o value "$ESP_PART" | head -n1)"
[ -n "$ROOT_UUID" ] && [ -n "$ESP_UUID" ] || die "Bölmə UUID-ləri oxunmadı"

cat > "$TARGET/etc/fstab" <<EOF
# /etc/fstab: system786 installed system
UUID=$ROOT_UUID  /           ext4  errors=remount-ro  0  1
UUID=$ESP_UUID   /boot/efi   vfat  umask=0077         0  1
EOF

cat > "$TARGET/etc/default/grub" <<'EOF'
GRUB_DEFAULT=0
GRUB_TIMEOUT=3
GRUB_DISTRIBUTOR="system786"
GRUB_CMDLINE_LINUX_DEFAULT="quiet console=tty0 console=ttyS0,115200n8"
GRUB_CMDLINE_LINUX=""
GRUB_DISABLE_OS_PROBER=true
GRUB_DISABLE_RECOVERY=true
EOF

# Let systemd generate a fresh machine-id on first boot of the target.
rm -f "$TARGET/etc/machine-id"

mount --rbind /dev "$TARGET/dev"
mount --make-rslave "$TARGET/dev"
mount --rbind /sys "$TARGET/sys"
mount --make-rslave "$TARGET/sys"
mount --rbind /proc "$TARGET/proc"
mount --make-rslave "$TARGET/proc"

INITRD="$TARGET/boot/initrd.img-$KERNEL_VERSION"
INITRD_OK=0

if [ -x "$TARGET/usr/sbin/update-initramfs" ]; then
  say "initramfs yaradılır ($KERNEL_VERSION)..."
  if chroot "$TARGET" /usr/sbin/update-initramfs -c -k "$KERNEL_VERSION" \
       >"/tmp/system786-install-initramfs.log" 2>&1 && \
     [ -s "$INITRD" ]; then
    INITRD_OK=1
  else
    warn "initramfs yaradılmadı; kernel birbaşa root=PARTUUID ilə boot edəcək:"
    tail -n 8 "/tmp/system786-install-initramfs.log" >&2 || true
    rm -f "$INITRD"
  fi
else
  warn "update-initramfs tapılmadı; kernel birbaşa root=PARTUUID ilə boot edəcək"
fi

say "GRUB konfiqurasiyası yaradılır (update-grub)..."
if [ "$INITRD_OK" -ne 1 ] || \
   ! chroot "$TARGET" /usr/sbin/grub-mkconfig -o /boot/grub/grub.cfg \
     >"/tmp/system786-install-grub.log" 2>&1; then
  if [ "$INITRD_OK" -eq 1 ]; then
    warn "grub-mkconfig uğursuz oldu, sadə grub.cfg yazılır:"
    tail -n 8 "/tmp/system786-install-grub.log" >&2 || true
  fi
  {
    echo 'set default=0'
    echo 'set timeout=3'
    echo
    echo 'menuentry "system786" {'
    echo "  search --no-floppy --fs-uuid --set=root $ROOT_UUID"
    if [ "$INITRD_OK" -eq 1 ]; then
      echo "  linux /boot/vmlinuz-$KERNEL_VERSION root=UUID=$ROOT_UUID ro quiet console=tty0 console=ttyS0,115200n8"
      echo "  initrd /boot/initrd.img-$KERNEL_VERSION"
    else
      echo "  linux /boot/vmlinuz-$KERNEL_VERSION root=PARTUUID=$ROOT_PARTUUID ro quiet console=tty0 console=ttyS0,115200n8"
    fi
    echo '}'
  } > "$TARGET/boot/grub/grub.cfg"
fi

bios_ok=0
uefi_ok=0

say "BIOS/legacy GRUB quraşdırılır ($DISK)..."
if chroot "$TARGET" /usr/sbin/grub-install --target=i386-pc --recheck "$DISK" \
     >"/tmp/system786-install-bios.log" 2>&1; then
  bios_ok=1
else
  warn "BIOS GRUB quraşdırılmadı:"
  tail -n 8 "/tmp/system786-install-bios.log" >&2 || true
fi

say "UEFI GRUB quraşdırılır (EFI System Partition)..."
if [ -d /sys/firmware/efi ] && [ ! -d /sys/firmware/efi/efivars ]; then
  modprobe efivarfs 2>/dev/null || true
fi
if [ -d /sys/firmware/efi/efivars ]; then
  if chroot "$TARGET" /usr/sbin/grub-install --target=x86_64-efi \
       --efi-directory=/boot/efi --bootloader-id=system786 --recheck \
       >"/tmp/system786-install-efi.log" 2>&1; then
    uefi_ok=1
  fi
fi
if [ "$uefi_ok" -ne 1 ]; then
  if chroot "$TARGET" /usr/sbin/grub-install --target=x86_64-efi \
       --efi-directory=/boot/efi --bootloader-id=system786 --recheck --no-nvram \
       >"/tmp/system786-install-efi.log" 2>&1; then
    uefi_ok=1
  else
    warn "UEFI GRUB quraşdırılmadı:"
    tail -n 8 "/tmp/system786-install-efi.log" >&2 || true
  fi
fi
# Portable fallback path: firmware can boot /EFI/BOOT/BOOTX64.EFI even without
# an NVRAM entry (e.g. installed while booted in BIOS/CSM mode).
if chroot "$TARGET" /usr/sbin/grub-install --target=x86_64-efi \
     --efi-directory=/boot/efi --recheck --removable \
     >"/tmp/system786-install-efi-removable.log" 2>&1; then
  uefi_ok=1
else
  warn "Removable UEFI bootloader (EFI/BOOT/BOOTX64.EFI) yazılmadı:"
  tail -n 8 "/tmp/system786-install-efi-removable.log" >&2 || true
fi

if [ "$bios_ok" -ne 1 ] && [ "$uefi_ok" -ne 1 ]; then
  die "Heç bir bootloader quraşdırılmadı (BIOS və UEFI alınmadı)"
fi

sync
say "Quraşdırma tamamlandı!"
cat <<EOF

  Disk:        $DISK
  Root ext4:   $ROOT_PART  (UUID $ROOT_UUID)
  EFI FAT32:   $ESP_PART   (UUID $ESP_UUID)
  Kernel:      /boot/vmlinuz-$KERNEL_VERSION
  Bootloader:  BIOS=$([ "$bios_ok" = 1 ] && echo "bəli" || echo "xeyr"), UEFI=$([ "$uefi_ok" = 1 ] && echo "bəli" || echo "xeyr")
  default user: live / live   (admin, parol dəyişilə bilər)
  root user:    root / root

İndi USB/ISO-nu çıxarıb komputeri yenidən başlada bilərsiniz.
Sistem SSD-dən $DISK üzərindən açılacaq (UEFI-də Secure Boot söndürülməlidir).
EOF
