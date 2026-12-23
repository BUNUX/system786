# system786 v0.30.0

Linux əsaslı hobbî əməliyyat sistemi: **özümüzün qurduğumuz Linux kernel** +
Ubuntu noble userland + **COSMIC** masaüstü (Wayland) + **Firefox AppImage** (MPL-2.0).

![COSMIC desktop in system786](docs/cosmic-in-vm.png)

## Xüsusiyyətlər

- **Kernel:** Linux `7.3.10-system786`, mənbədən qurulur (x86_64); AMD
  (`amdgpu`, SI/CIK, Display Core, `radeon`), NVIDIA (`nouveau` + GSP/legacy
  firmware), Intel (`i915`, `xe`) və VM (`virtio-gpu`, `bochs`, `qxl`,
  `cirrus`, `vmwgfx`, `simpledrm`) GPU drayverləri; HDA/analog/HDMI/USB/SOF
  audio; UVC veb-kamera (`uvcvideo`/V4L2)
- **Userland:** Ubuntu noble (amd64) + Pop!_OS `release` repo (COSMIC) — systemd,
  glibc, Wayland; Pop!_OS Mesa 26.1.6 (OpenGL/Vulkan RADV/NVK/ANV/llvmpipe)
  və `libvulkan1`, 32-bit (i386) Mesa/Vulkan kitabxanaları
- **Oyun:** Steam (`steam-installer` + 32-bit kitabxanalar), Lutris, Wine
  (`wine64` + `wine32`), winetricks, GameMode, MangoHud, `vulkan-tools`,
  `mesa-utils`; idarəedicilər (Xbox `xpad`, PlayStation, Nintendo, Steam,
  Logitech, Microsoft, UHID); NTFS3/exFAT + `ntfs-3g`/`exfatprogs`; hazır
  pulsuz oyunlar **SuperTuxKart** və **OpenArena**
- **Kamera / QR:** UVC kameralar üçün `uvcvideo`; **system786 QR Kod Oxuyucu**
  tətbiqi (`/usr/local/bin/system786-qr-scanner`) — veb-kamera preview-u,
  QR/barkod oxunması, URL/fayl açmaq, nəticəni kopyalamaq və şəkildən oxumaq;
  həmçinin `guvcview`, `zbar-tools` (`zbarcam`/`zbarimg`), `qrencode`
- **Multimedia:** FFmpeg + əlavə kodeklər, VA-API (`va-driver-all`,
  `mesa-va-drivers`, Intel VA sürücüləri, `vainfo`), GStreamer libav/VA-API —
  Firefox və COSMIC Player-də video sürətləndirməsi
- **Masaüstü:** COSMIC 1.12 (Wayland, `cosmic-comp`), COSMIC Term/Edit/Files/Store/Player/Viewer/Monitor/Reader, `cosmic-greeter` giriş ekranı, Firefox AppImage, isokotrakk2 mətn redaktoru, system786 wallpaper
- **Səs:** PipeWire + WirePlumber + `pipewire-pulse` (ALSA sink/source), həm `live`, həm də `root` sessiyasında işləyir
- **İstifadəçilər:** `live` (UID 1000, admin/`sudo`, parol `live`) və `root`
  (parol `root`); hesablar arasında çıxış/giriş və COSMIC Settings-də parol dəyişmə
- **Şəbəkə:** NetworkManager + WiFi (`wpa_supplicant`, firmware) və Ethernet
  (e1000, e1000e, r8169, igb/igc, virtio-net, pcnet32); Geniş WiFi drayver
  dəstəyi (Intel, Realtek, MediaTek, Atheros, Broadcom)
- **Bluetooth:** `bluez` + `blueman` (kernel `BT`, `BT_HCIBTUSB`, `BT_HCIUART`, `BT_HCIVHCI`)
- **Proqramlaşdırma:** Rust (`rustc`, `cargo`), Lua 5.4, Java (OpenJDK 21), GCC/G++
- **Ofis:** LibreOffice (Writer, Calc, Impress)
- **Digər:** 7zip, LUKS (`cryptsetup`), Ventoy, cargoz GUI
- **Kernel panic ekranı:** ortada `786` loqosu, üstündə **"786 crashed!"**
- **Boot:** BIOS (isolinux, avtomatik) və **UEFI** (GRUB) üçün bootable ISO;
  live init ISO-nu CD (`/dev/sr0`), Ventoy və ya USB-yə `dd` ilə yazılmış
  disks daxil olmaqla avtomatik tapır; həmçinin 20G ext4 disk image
  (`SIZE=32G make disk` ilə böyütmək olar)
- **Persistence:** əlavə ext4 bölmə `system786-persist` etiketi ilə varsa live
  overlay onu upper layer kimi işlədir — quraşdırılan oyunlar, Steam
  yükləmələri və parametrlər rebootdan sonra qalır. Bölmə yoxdursa 3 GB
  RAM tmpfs overlay istifadə olunur
- **SSD-yə quraşdırma:** live sistemdə **system786 Quraşdırıcı** tətbiqi
  (`/usr/local/bin/system786-installer-gui` / `system786-install`) SSD/HDD-ni
  formatlayır (GPT: BIOS boot + EFI + ext4), rootfs-i və kernel-i köçürür,
  initramfs və GRUB-u (BIOS + UEFI, fallback `BOOTX64.EFI` daxil) quraşdırır.
  Növbəti açılışlar USB/ISO olmadan birbaşa SSD-dən edilir
- **Sudo tələb etmir (quruluş):** bütün quruluş user namespace (`unshare -Ur`) ilə gedir;
  işləyən sistemdə `live` hesabı `sudo` üçün `sudo` qrupundadır
- **Qrafika backend-i:** `/etc/environment`-də `WGPU_BACKEND=gl` təyin olunub — llvmpipe
  Vulkan `shaderFloat16` dəstəkləmədiyi üçün COSMIC (iced/wgpu) tətbiqləri OpenGL
  backend ilə işləyir; real AMD/NVIDIA/Intel GPU-larda da OpenGL işləyir. Kernel
  drayverləri `/lib/modules`-dən systemd/udev tərəfindən yüklənir; `bochs-drm`
  (QEMU std VGA), `simpledrm` (UEFI framebuffer), `virtio-gpu`, `vmwgfx` və
  `vboxvideo` dəstəklənir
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

## Real kompüterdə boot, GPU və oyunlar

1. **ISO-nu yaz:** `build/system786.iso`-nu Ventoy ilə USB-yə at və ya `dd` ilə
   USB-yə yaz (`sudo dd if=build/system786.iso of=/dev/sdX bs=4M status=progress`).
   BIOS və UEFI boot dəstəklənir; UEFI-də **Secure Boot söndürülməlidir**.
2. **SSD-yə quraşdır (tövsiyə olunur):** live sistem açılanda **system786
   Quraşdırıcı** pəncərəsi avtomatik gəlir (tətbiq menyusunda da var). Hədəf
   SSD/HDD-ni seçin, məlumatların silinəcəyini təsdiqləyin və **SSD-yə
   quraşdır** düyməsini basın. Quraşdırıcı diski GPT ilə bölür (1 MiB BIOS boot
   + 512 MiB EFI FAT32 + qalan hissə ext4 `system786`), rootfs-i açıb köçürür,
   kernel + initramfs yaradır, fstab-ı UUID-lərlə yazır və GRUB-u həm BIOS,
   həm də UEFI üçün quraşdırır (`EFI/system786` və fallback
   `EFI/BOOT/BOOTX64.EFI`). Sonra **Yenidən başlat** düyməsini basıb USB-ni
   çıxarın — sistem SSD-dən işləyəcək. Terminaldan da mümkündür:
   `sudo system786-install --disk /dev/nvme0n1` (və ya `--list`). Hədəf disk
   **tam formatlanır**, live USB-nin öz diski qorunur.
3. **Qrafika:** sistem açılışda AMD (`amdgpu`/`radeon`), NVIDIA (`nouveau`) və
   Intel (`i915`/`xe`) üçün uyğun drayveri və firmware-i avtomatik yükləyir.
   NVIDIA üçün açıq mənbə `nouveau` + rəsmi firmware daxildir (proprietary
   `nvidia-driver` paketi quraşdırılmayıb). Monitor/audio ilkin olaraq
   `simpledrm`/`snd_hda_intel` ilə işləyir, sonra GPU drayveri öz üzərinə götürür.
4. **Persistence (yalnız live rejim üçün, istəyə bağlı):** əgər SSD-yə
   quraşdırma etmirsinizsə, USB-də və ya başqa diskdə boş bölmə yaradıb
   `mkfs.ext4 -L system786-persist /dev/sdXn` ilə formatlayın. Live sistem bu
   bölməni overlay upper layer kimi istifadə edəcək; Steam oyunları,
   Lutris/Wine prefix-ləri və parametrlər rebootdan sonra qalır. Belə bölmə
   olmasa 3 GB-lıq RAM overlay işləyir və dəyişikliklər rebootda silinir.
   SSD-yə quraşdırılmış sistemdə bütün dəyişikliklər normal şəkildə qalır.
5. **Oyunlar:** tətbiq menyusunda **Steam**, **Lutris**, **Wine**, oyunlar üçün
   **SuperTuxKart** və **OpenArena** var. Steam ilk açılışda öz klientini
   `repo.steampowered.com`-dan endirir (internet lazımdır), sonra oyunları
   quraşdırmaq olar. Lutris/Wine ilə Windows oyunları, GameMode/MangoHud ilə
   performans monitorinqi mümkündür (`gamemoderun %command%`,
   `mangohud %command%`). Oyun kitabxanalarını NTFS/exFAT xarici disklərdə də
   saxlamaq olar.
6. **QR kod oxuyucu:** tətbiq menyusunda **system786 QR Kod Oxuyucu** və ya
   terminalda `system786-qr-scanner` işə salın. Veb-kamera (`/dev/video*`,
   UVC) preview-u açılır, QR/barkodlar avtomatik oxunur, nəticəni kopyalamaq,
   URL/fayl açmaq və şəkildən oxumaq mümkündür. Digər kamera/QR alətləri:
   `guvcview`, `zbarcam`, `zbarimg`, `qrencode`.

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
make kernel      # Linux kernel + modules → kernel/src/arch/x86/boot/bzImage, build/kernel-modules
make initramfs   # busybox initramfs → build/initramfs.cpio.gz
make appimage    # Firefox AppImage → appimage/Firefox.AppImage
make rootfs      # Ubuntu noble + Pop!_OS COSMIC + GPU/firmware + gaming/QR + installer → rootfs/full
make disk        # rootfs/full → build/system786.img (ext4, default 20G; SIZE=32G make disk)
make iso         # rootfs/full → build/system786.iso (BIOS + UEFI live ISO)
```

`make rootfs` əvvəl `make kernel` tələb edir ki, `build/kernel-modules`
içindəki drayver modulları (amdgpu, radeon, nouveau, xe, uvcvideo, WiFi, ...)
`rootfs/full/lib/modules`-ə köçürülsün. Köhnə rootfs-i yeniləmək üçün sadəcə
`make rootfs` işlətmək kifayətdir: o, əskik oyun/kamera paketlərini və
modulları əlavə edir.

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
