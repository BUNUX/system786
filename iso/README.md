# iso/

Bootable ISO images are **build artifacts** and are not committed to git.

- Build locally: `make iso` → `build/system786.iso`
- The ISO contains: kernel `bzImage`, live initramfs, squashfs rootfs
  (Ubuntu noble + Pop!_OS COSMIC, PipeWire audio, Firefox + isokotrakk2),
  BIOS (isolinux) and UEFI (GRUB) boot.
- It boots to `cosmic-greeter`: `live` / `live` (admin) or *Enter name
  manually...* → `root` / `root`.
- For distribution, attach the ISO to a **GitHub Release** instead of
  committing it (it is ~2.6 GB, larger than GitHub's file limit).
