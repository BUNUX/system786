# rootfs/

Both userlands are **generated** by
[`scripts/mk-rootfs.sh`](../scripts/mk-rootfs.sh) and are git-ignored:

- `rootfs/full/` (`make rootfs`, `scripts/mk-rootfs.sh full`) — full
  `system786 vista` desktop.
- `rootfs/ter/` (`make rootfs-ter`, `scripts/mk-rootfs.sh ter`) — terminal-only
  `system786 ter` variant. Same base packages, drivers, firmware, Firefox
  AppImage, greeter and installer CLI/GUI as the full desktop, but without the
  dock/shortcut daemon, wallpaper configs, Firefox/installer autostart or
  `cosmic-session` desktop. Its wayland session launches `cosmic-comp` in kiosk
  mode with `/usr/local/bin/system786-ter-supervisor`: a fullscreen, headerbar-less
  `cosmic-term` whose close shortcuts are disabled and which is respawned if it
  exits or is killed. Firefox is only started from the `firefox` wrapper command
  (never auto-started); Xwayland is enabled and `xterm`/`x11-utils` plus the
  `wtype` virtual-keyboard helper are installed. The supervisor taps a harmless
  `Shift_L` after each terminal start so cosmic-comp presents the first tiled
  frame immediately after a respawn. Separate `build/ter-*` artifacts and
  `build/system786-ter.iso` keep the full vista build untouched.

- Base: Ubuntu noble (amd64) + Pop!_OS `release` repo (COSMIC packages),
  built with `mmdebstrap` in a user namespace (no sudo required).
- Graphics: Pop!_OS Mesa 26.1.6 (OpenGL, RADV/Vulkan, NVK/Vulkan, ANV/Intel)
  and `libvulkan1`. `WGPU_BACKEND=gl` is applied automatically only on VMs /
  software rendering (`system786-wgpu-detect` + greeter wrapper +
  `/etc/profile.d`, because llvmpipe Vulkan lacks `shaderFloat16`); hardware
  AMD/Intel/NVIDIA (nouveau) GPUs keep the Vulkan backend. VA-API drivers
  (`va-driver-all`, `mesa-va-drivers`,
  `intel-media-va-driver`, `i965-va-driver`, `vainfo`) are installed and
  FFmpeg/extra codecs + GStreamer VA-API/libav plugins enable hardware video
  decoding in Firefox/COSMIC Player. The 32-bit i386 userspace drivers
  (`libgl1-mesa-dri:i386`, `mesa-vulkan-drivers:i386`, ...) are installed for
  Steam/Wine games.
- Kernel drivers: `amdgpu` (including SI/CIK and Display Core), `radeon`,
  `nouveau`, Intel `i915`/`xe`, and VM display drivers (`virtio-gpu`, `bochs`,
  `qxl`, `cirrus`, `vmwgfx`, `simpledrm`/`efifb`) are built and their modules
  are copied from `build/kernel-modules` into `/lib/modules/` (plus
  `/boot/config-7.4.0-system786`, `/usr/src/linux-headers-7.4.0-system786`
  and DKMS/build-essential for out-of-tree modules). Firmware covers
  AMD (`amdgpu`), NVIDIA (`nvidia/<chip>` GSP/GR/ACR and legacy
  `nouveau-firmware`), Intel, WiFi/Bluetooth and `wireless-regdb`
  (`regulatory.db`).
- Camera / QR: UVC webcam support (`uvcvideo` + V4L2) with `zbar-tools`,
  `guvcview`, `qrencode`, and the system786 QR scanner
  (`/usr/local/bin/system786-qr-scanner`, desktop entry *system786 QR Kod
  Oxuyucu*) which previews a webcam and decodes QR/barcodes from the camera or
  image files.
- Gaming: Steam (`steam-installer` + 32-bit libs), Lutris, Wine
  (`wine64` + `wine32:i386`), winetricks, GameMode, MangoHud, Vulkan tools,
  controller drivers (Xbox `xpad`, PlayStation, Nintendo, Steam, Logitech,
  Microsoft) and free games SuperTuxKart + OpenArena. NTFS3/exFAT kernel
  support and `ntfs-3g`/`exfatprogs` let you use game libraries on external
  drives.
- Desktop: COSMIC (Wayland) with `cosmic-greeter` login screen; runtime
  account `live` (UID 1000, admin, video/render/input/bluetooth groups;
  password `live` on the live ISO, installer sets a chosen/random password on
  installed systems). The `root` account is locked and rejected by greeter
  PAM; use `sudo` from `live`. Serial `ttyS0` getty has no root autologin.
- Maintenance/security: `unattended-upgrades`, `flatpak` with the Flathub
  remote (COSMIC Store), CUPS + printer drivers, `tlp`, `thermald`, `dkms`,
  `build-essential` and kernel headers.
- Audio: PipeWire + WirePlumber + `pipewire-pulse`, enabled for both `live`
  and `root` sessions; kernel HDA/HDMI and USB audio drivers.
- Networking: NetworkManager (Ethernet + WiFi) with systemd-resolved; WiFi
  firmware for Intel, Realtek, MediaTek, Atheros, Broadcom.
- Firefox AppImage starts from system XDG autostart after a short delay (so
  the COSMIC panel/dock render first); system786 wallpaper (`system786.png`)
  is applied to system, `root` and `live` COSMIC background configs.
- SSD/HDD quraşdırıcısı: **system786 Quraşdırıcı** (GTK4 GUI,
  `/usr/local/bin/system786-installer-gui`) və CLI
  `/usr/local/bin/system786-install`. GPT (BIOS boot + EFI + ext4 + swapfile,
  optional `--encrypt` LUKS2 with separate `/boot`) yaradır, rootfs-i açır,
  `live` password (chosen/random, root locked) təyin edir, kernel/initramfs/
  GRUB-u BIOS + UEFI üçün quraşdırır;
  `grub-pc-bin`, `grub-efi-amd64-bin`, `gdisk`, `parted`, `dosfstools`,
  `rsync`, `efibootmgr`, `squashfs-tools`, `initramfs-tools` paketləri daxildir.
  Live ISO-da avtomatik açılır, `live` üçün parolsuz sudo qaydası var.
- The disk image `build/system786.img` is created from it with
  `scripts/mk-disk.sh` (default 20G nominal size; override with `SIZE=32G`),
  which fixes `/home/live` ownership to uid/gid 1000.

Init scripts that belong to this project live in `src/init/`.
