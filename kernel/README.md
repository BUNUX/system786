# kernel/

Upstream Linux source is **not** committed here (`kernel/src/` is git-ignored).

- Version: Linux **7.3.10**
- Config: [`config-7.3.10-system360`](config-7.3.10-system360)
  (`LOCALVERSION=-system360`)
- Build: `make kernel` → `kernel/src/arch/x86/boot/bzImage`

The config enables (among others): virtio-gpu, VirtualBox (`vboxvideo`,
`vmwgfx`), framebuffer console, e1000/e1000e/r8169, USB HID, NVMe and
common WiFi drivers. Firmware comes from `linux-firmware` inside the rootfs.

To fetch the source again:

```bash
cd kernel
curl -LO https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.3.10.tar.xz
tar xf linux-7.3.10.tar.xz && mv linux-7.3.10 src
cp config-7.3.10-system360 src/.config
```
