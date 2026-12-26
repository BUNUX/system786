#!/bin/bash
# LUKS konteyner köməkçisi (cryptsetup).
#   luks-helper.sh create <fayl> [MB]   - yeni şifrəli konteyner yarat
#   luks-helper.sh open   <fayl> [ad]   - aç  (default ad: luksdata)
#   luks-helper.sh close  [ad]          - bağla
#   luks-helper.sh status [ad]          - vəziyyət
set -e
case "${1:-}" in
    create)
        f="${2:?fayl adı lazımdır}"; mb="${3:-2048}"
        [ -e "$f" ] && { echo "artıq mövcuddur: $f"; exit 1; }
        dd if=/dev/zero of="$f" bs=1M count="$mb" status=progress
        cryptsetup luksFormat "$f"
        cryptsetup open "$f" luksdata
        mkfs.ext4 /dev/mapper/luksdata
        echo "Hazır. Açmaq üçün: $0 open $f"
        ;;
    open)
        f="${2:?fayl adı lazımdır}"; name="${3:-luksdata}"
        cryptsetup open "$f" "$name"
        echo "/dev/mapper/$name açıldı"
        ;;
    close)  cryptsetup close "${2:-luksdata}";;
    status) cryptsetup status "${2:-luksdata}";;
    *) echo "istifadə: $0 {create <fayl> [MB]|open <fayl> [ad]|close [ad]|status [ad]}"; exit 1;;
esac
