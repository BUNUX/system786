# kernel/

Upstream Linux source is **not** committed here (`kernel/src/` is git-ignored).

- Version: Linux **7.4**
- Config: [`config-7.4-system786`](config-7.4-system786)
  (`LOCALVERSION=-system786`, `make kernelrelease` = `7.4.0-system786`)
- Patches: [`patches/`](patches/) — applied automatically and idempotently
  by `scripts/kernel-patch.sh` before every `make kernel` build.
- Build: `make kernel` → `kernel/src/arch/x86/boot/bzImage` **and**
  `build/kernel-modules/lib/modules/7.4.0-system786/` (stripped loadable
  modules, copied into the rootfs by `make rootfs`).

The config enables (among others): GPU drivers as modules — AMD `amdgpu`
(SI/CIK, Display Core, `amdkfd`), `radeon`, NVIDIA `nouveau`, Intel `i915`
and `xe`, plus built-in/VM framebuffer (`bochs`, `simpledrm`,
`virtio-gpu`, `vmwgfx`, `qxl`, `cirrus`); HDA/USB audio modules
(`snd-hda-intel`, `snd-usb-audio`); UVC webcams (`MEDIA_SUPPORT=m`,
`VIDEO_DEV=m`, `USB_VIDEO_CLASS=m`); WiFi/Bluetooth modules for Intel,
Realtek, MediaTek, Atheros and Broadcom (`btusb`, `btintel`, ...);
Xbox/PlayStation/Nintendo/Steam/Logitech controller support (`xpad`,
`hid-playstation`, `hid-steam`, ...), `UHID`, `FUSE_FS`, `USER_NS`, NVMe,
xFAT/NTFS3 and USB storage. Boot-critical storage, USB, ISO9660, SquashFS,
OverlayFS and loop drivers stay built-in (`=y`). Firmware comes from the
rootfs (`/lib/firmware`, `linux-firmware`, `nouveau-firmware` and
`wireless-regdb`).

To fetch the source again:

```bash
cd kernel
curl -LO https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.4.tar.xz
tar xf linux-7.4.tar.xz && mv linux-7.4 src
cp config-7.4-system786 src/.config
bash scripts/kernel-patch.sh
```

## Patches

- `0001-ca0132-optional-alternate-firmware.patch`: Creative Sound Core3D
  (`snd-hda-codec-ca0132`) requests `ctefx-desktop.bin`/`ctefx-r3di.bin` as
  optional alternates and falls back to `ctefx.bin`. `linux-firmware` does
  not ship those two alternates, so their `MODULE_FIRMWARE()` declarations
  made initramfs-tools print false "Possible missing firmware" warnings on
  every kernel update. The patch keeps only `ctefx.bin` in module metadata
  and uses `firmware_request_nowarn()` for the alternates.
