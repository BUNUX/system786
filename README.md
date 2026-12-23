# system786

Linux əsaslı hobbî əməliyyat sistemi: **özümüzün qurduğumuz Linux kernel** +
Ubuntu noble userland + **COSMIC** masaüstü (Wayland) + **Firefox AppImage** (MPL-2.0).

![COSMIC desktop in system786](docs/cosmic-in-vm.png)

## Xüsusiyyətlər

- **Kernel:** Linux `7.3.10-system786`, mənbədən qurulur (x86_64); HDA/analog/HDMI
  və USB audio dəstəyi (`SND_HDA_*`, `SND_USB_AUDIO`) aktivdir
- **Userland:** Ubuntu noble (amd64) + Pop!_OS `release` repo (COSMIC) — systemd,
  glibc, Wayland; Pop!_OS Mesa 26.1.6 və `libvulkan1` 1.3.280
- **Masaüstü:** COSMIC 1.12 (Wayland, `cosmic-comp`), COSMIC Term/Edit/Files/Store/Player/Viewer/Monitor/Reader, `cosmic-greeter` giriş ekranı, Firefox, isokotrakk2 mətn redaktoru, system786 wallpaper
- **Səs:** PipeWire + WirePlumber + `pipewire-pulse` (ALSA sink/source), həm `live`, həm də `root` sessiyasında işləyir
- **İstifadəçilər:** `live` (UID 1000, admin/`sudo`, parol `live`) və `root`
  (parol `root`); hesablar arasında çıxış/giriş və COSMIC Settings-də parol dəyişmə
- **Şəbəkə:** NetworkManager + WiFi (`wpa_supplicant`, firmware) və Ethernet
  (e1000, e1000e, r8169, virtio-net, pcnet32)
- **Bluetooth:** `bluez` + `blueman` (kernel `BT`, `BT_HCIBTUSB`, `BT_HCIUART`, `BT_HCIVHCI`)
- **Proqramlaşdırma:** Rust (`rustc`, `cargo`), Lua 5.4, Java (OpenJDK 21), GCC/G++
- **Ofis:** LibreOffice (Writer, Calc, Impress)
- **Digər:** 7zip, LUKS (`cryptsetup`), Ventoy, cargoz GUI
- **Kernel panic ekranı:** ortada `786` loqosu, üstündə **"786 crashed!"**
- **Boot:** BIOS (isolinux) və **UEFI** (GRUB) üçün bootable ISO; həmçinin
  ext4 disk image
- **Sudo tələb etmir (quruluş):** bütün quruluş user namespace (`unshare -Ur`) ilə gedir;
  işləyən sistemdə `live` hesabı `sudo` üçün `sudo` qrupundadır
- **VM qrafikası:** `/etc/environment`-də `WGPU_BACKEND=gl` təyin olunub — llvmpipe
  Vulkan `shaderFloat16` dəstəkləmədiyi üçün COSMIC (iced/wgpu) tətbiqləri OpenGL
  backend ilə işləyir. `bochs-drm` (QEMU std VGA), `simpledrm` (UEFI framebuffer),
  `virtio-gpu`, `vmwgfx` və `vboxvideo` dəstəklənir
- **QEMU sürəti:** `make run` KVM əlçatan olduqda avtomatik `-enable-kvm -cpu host`
  işlədir. KVM olmadan (TCG) COSMIC-in proqram renderi çox yavaşdır və girişdən
  sonra ekran bir neçə dəqiqə boş/qara qala bilər. Firefox sessiya başlayandan
  ~10 saniyə sonra açılır ki, əvvəlcə panel/dock görünsün

## Giriş və hesablar

| İstifadəçi | Parol | Qeyd |
| --- | --- | --- |
| `live` | `live` | `cosmic-greeter`-də **Live User**; UID 1000, admin (`sudo`) |
| `root` | `root` | Greeter-də user menyusu → **Enter name manually...** → `root`; həmçinin `ttyS0` serial debug shell |

- `cosmic-greeter` açılışda işə düşür. `live` istifadəçisi siyahıda görünür; `root`
  UID 1000-dən aşağı olduğu üçün siyahıda görünmür, amma user menyusundakı
  **Enter name manually...** ilə əl ilə daxil edilə bilər.
- Hesab dəyişmək üçün sessiyadan **Log Out** edin və greeter-də digər hesabı seçin.
- Parolu dəyişmək: **COSMIC Settings → System & accounts → Users → Live User →
  Change password**. Tələb olunan polkit **Authentication Required** pəncərəsində
  cari `live` parolunu daxil edin; yeni parol dərhal `sudo` və greeter üçün qüvvəyə minir.
  İlk girişdən sonra default parolları dəyişmək tövsiyə olunur.

![COSMIC Settings Users](docs/cosmic-users-in-vm.png)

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
make rootfs      # Ubuntu noble + Pop!_OS COSMIC userland → rootfs/full
make disk        # rootfs/full → build/system786.img (ext4)
make iso         # rootfs/full → build/system786.iso (BIOS + UEFI)
```

## İşə salma

```bash
make run-min   # kernel + initramfs (serial konsol)
make run       # kernel + disk image, COSMIC + Firefox (GUI, emulyasiya olunmuş HDA audio)
```

ISO-dan:

```bash
qemu-system-x86_64 -enable-kvm -cpu host -cdrom build/system786.iso -boot d -m 2G
```

(KVM olmayan hostda `-enable-kvm -cpu host` hissəsini çıxarın; TCG ilə yavaş işləyəcək.)

və ya ISO-nu VirtualBox-a CD/DVD kimi qoş (EFI istənilən variantda işləyir),
yaxud USB-yə yazıb real maşından boot et (Secure Boot söndürülməlidir).

QEMU-də səsi yoxlamaq üçün `-device intel-hda -device hda-duplex,audiodev=snd0`
və uyğun `-audiodev` (məsələn `pa` və ya `none`) tələb olunur; `make run` bunu
avtomatik əlavə edir.

## Lisenziya

Layihə kodu [MIT](LICENSE). Daxil edilmiş komponentlər öz lisenziyalarını
saxlayır: Linux kernel (GPL-2.0), Ubuntu paketləri, Firefox (MPL-2.0,
`appimage/MPL-2.0.txt`).
