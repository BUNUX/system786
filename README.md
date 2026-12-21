# system786

Linux əsaslı hobbî əməliyyat sistemi: **özümüzün qurduğumuz Linux kernel** +
Ubuntu noble userland + **XFCE** masaüstü + **Firefox AppImage** (MPL-2.0).

![Firefox in system786](docs/firefox-in-vm.png)

## Xüsusiyyətlər

- **Kernel:** Linux `7.3.10-system786`, mənbədən qurulur (x86_64)
- **Userland:** Ubuntu noble (amd64) — systemd, glibc, Xorg
- **Masaüstü:** XFCE, Firefox, isokotrakk2 mətn redaktoru, system786 wallpaper
- **Şəbəkə:** NetworkManager + WiFi (`wpa_supplicant`, firmware) və Ethernet
  (e1000, e1000e, r8169, virtio-net, pcnet32)
- **Bluetooth:** `bluez` + `blueman` (kernel `BT`, `BT_HCIBTUSB`, `BT_HCIUART`, `BT_HCIVHCI`)
- **Proqramlaşdırma:** Rust (`rustc`, `cargo`), Lua 5.4, Java (OpenJDK 21), GCC/G++
- **Ofis:** LibreOffice (Writer, Calc, Impress)
- **Digər:** 7zip, LUKS (`cryptsetup`), Ventoy, cargoz GUI
- **Kernel panic ekranı:** ortada `786` loqosu, üstündə **"786 crashed!"**
- **Boot:** BIOS (isolinux) və **UEFI** (GRUB) üçün bootable ISO; həmçinin
  ext4 disk image
- **Sudo tələb etmir:** bütün quruluş user namespace (`unshare -Ur`) ilə gedir

## Repozitoriya strukturu

```
system786/
├── src/init/          live və minimal init skriptləri
├── scripts/           quruluş skriptləri (kernel, rootfs, disk, ISO, QEMU)
├── docs/              qeydlər və ekran görüntüləri
├── kernel/            kernel konfiqi + izahat (mənbə git-ignored)
├── rootfs/            userland izahatı (rootfs/full git-ignored)
├── appimage/          AppImage reseptləri + MPL-2.0 lisenziyası
├── iso/               ISO buraxılışları üçün izahat
├── Makefile
└── LICENSE
```

## Tələblər

`gcc`, `g++`, `make`, `nasm`, `python3`, `qemu-system-x86_64`, `mksquashfs`,
`cpio`, `xorriso`, `mtools`, `grub-efi-amd64-bin` (bəziləri `toolchain/`-ə
sudo-suz açıla bilər).

## Quruluş

```bash
make kernel      # Linux kernel → kernel/src/arch/x86/boot/bzImage
make initramfs   # busybox initramfs → build/initramfs.cpio.gz
make appimage    # Firefox AppImage → appimage/Firefox.AppImage
make rootfs      # Ubuntu noble userland → rootfs/full
make disk        # rootfs/full → build/system786.img (ext4)
make iso         # rootfs/full → build/system786.iso (BIOS + UEFI)
```

## İşə salma

```bash
make run-min   # kernel + initramfs (serial konsol)
make run       # kernel + disk image, XFCE + Firefox (GUI)
```

ISO-dan:

```bash
qemu-system-x86_64 -cdrom build/system786.iso -boot d -m 2G
```

və ya ISO-nu VirtualBox-a CD/DVD kimi qoş (EFI istənilən variantda işləyir),
yaxud USB-yə yazıb real maşından boot et (Secure Boot söndürülməlidir).

## Lisenziya

Layihə kodu [MIT](LICENSE). Daxil edilmiş komponentlər öz lisenziyalarını
saxlayır: Linux kernel (GPL-2.0), Ubuntu paketləri, Firefox (MPL-2.0,
`appimage/MPL-2.0.txt`).
