# iso/

Bootable ISO images are **build artifacts** and are not committed to git.

- Build locally (full desktop **system786 vista**): `make iso` →
  `build/system786.iso`
- Build locally (terminal-only **system786 ter**): `make iso-ter` →
  `build/system786-ter.iso`. It uses the separate `rootfs/ter` tree and
  `build/ter-*` intermediate files; its live ISO still stores the rootfs at
  `/system786/rootfs.squashfs`, so the same init/installer code works. After
  greeter login it starts a fullscreen, unclosable COSMIC Terminal via
  `cosmic-comp` kiosk mode (no dock, panels, wallpaper, desktop icons, Firefox
  autostart or auto-opening installer); Firefox is launched with the `firefox`
  command, Xwayland is enabled (`xterm` is installed), and other apps are
  command-launched from the terminal. See the main README for details.
- The ISO contains: kernel `bzImage`, live initramfs (busybox), squashfs
  rootfs (Ubuntu noble + Pop!_OS COSMIC, PipeWire audio, AMD/Intel/NVIDIA
  drivers + firmware, Steam/Wine/Lutris + games, QR scanner, Firefox +
  isokotrakk2), BIOS (isolinux, auto-boots) and UEFI (GRUB) boot.
- The live init locates the ISO on `/dev/sr0`, Ventoy, or a USB stick written
  with `dd`, mounts an overlay, and boots to `cosmic-greeter`: `live` / `live`
  (admin). `root` is locked and rejected by greeter PAM; use `sudo`.
- **İnstall:** live sistem açılanda **system786 Quraşdırıcı** avtomatik gəlir
  (tətbiq menyusunda da var; CLI: `sudo system786-install --disk /dev/sdX`).
  Hədəf SSD/HDD formatlanır (GPT: BIOS boot + EFI + ext4 + `/swapfile`), rootfs,
  kernel, initramfs və GRUB (BIOS + UEFI + fallback `BOOTX64.EFI`) yazılır;
  `live` üçün yeni/təsadüfi parol təyin edilir, `root` kilidli qalır. `--encrypt`
  LUKS2 (ayrıca `/boot`) dəstəklənir. Sonra USB/ISO olmadan SSD-dən boot
  mümkündür. Live ISO-da `live-init` CD mount-unu
  `/opt/system786-live/cdrom` altına köçürür ki, quraşdırıcı squashfs və
  `vmlinuz`-a çıxış əldə etsin.
- Persistence (live rejim üçün): if an ext4 partition labeled `sys786-persist`
  (or the label passed via the `system786_persist=LABEL` kernel parameter) is
  present (for example on the same USB stick or another disk), it is mounted
  as the overlay's upper layer, so installed games, Steam downloads and
  settings survive reboot. Without it, changes live in a 50% RAM tmpfs and
  are lost on shutdown.
- For distribution, attach the ISO to a **GitHub Release** instead of
  committing it (it is larger than GitHub's file limit; use `make iso-split`,
  which produces `system786-v0.40.0.z*` parts and a `.sha256` file). For the
  terminal-only ISO use e.g.
  `make iso-split ISO_FILE=system786-ter.iso ISO_NAME=system786-ter.iso
  ISO_BASE=system786-ter-v0.40.2`, which produces
  `system786-ter-v0.40.2.z*`, `.zip` and `.sha256`; join with
  `./join-iso.sh system786-ter-v0.40.2 <dir> system786-ter.iso`.
