# iso/

Bootable ISO images are **build artifacts** and are not committed to git.

- Build locally: `make iso` → `build/system786.iso`
- The ISO contains: kernel `bzImage`, live initramfs (busybox), squashfs
  rootfs (Ubuntu noble + Pop!_OS COSMIC, PipeWire audio, AMD/Intel/NVIDIA
  drivers + firmware, Steam/Wine/Lutris + games, QR scanner, Firefox +
  isokotrakk2), BIOS (isolinux, auto-boots) and UEFI (GRUB) boot.
- The live init locates the ISO on `/dev/sr0`, Ventoy, or a USB stick written
  with `dd`, mounts an overlay, and boots to `cosmic-greeter`: `live` / `live`
  (admin) or *Enter name manually...* → `root` / `root`.
- **İnstall:** live sistem açılanda **system786 Quraşdırıcı** avtomatik gəlir
  (tətbiq menyusunda da var; CLI: `sudo system786-install --disk /dev/sdX`).
  Hədəf SSD/HDD formatlanır (GPT: BIOS boot + EFI + ext4), rootfs, kernel,
  initramfs və GRUB (BIOS + UEFI + fallback `BOOTX64.EFI`) yazılır; sonra
  USB/ISO olmadan SSD-dən boot mümkündür. Live ISO-da `live-init` CD mount-unu
  `/opt/system786-live/cdrom` altına köçürür ki, quraşdırıcı squashfs və
  `vmlinuz`-a çıxış əldə etsin.
- Persistence (live rejim üçün): if an ext4 partition labeled `system786-persist` is present
  (for example on the same USB stick or another disk), it is mounted as the
  overlay's upper layer, so installed games, Steam downloads and settings
  survive reboot. Without it, changes live in a 3 GB RAM tmpfs and are lost
  on shutdown.
- For distribution, attach the ISO to a **GitHub Release** instead of
  committing it (it is larger than GitHub's file limit; use `make iso-split`,
  which produces `system786-v0.30.0.z*` parts and a `.sha256` file).
