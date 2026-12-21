# iso/

Bootable ISO images are **build artifacts** and are not committed to git.

- Build locally: `make iso` → `build/system360.iso`
- The ISO contains: kernel `bzImage`, live initramfs, squashfs rootfs
  (XFCE + Firefox + isokotrakk2), BIOS (isolinux) and UEFI (GRUB) boot.
- For distribution, attach the ISO to a **GitHub Release** instead of
  committing it (it is ~1.9 GB, larger than GitHub's file limit).
