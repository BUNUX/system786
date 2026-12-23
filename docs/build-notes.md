# system786 quruluş qeydləri

Bu sənəd rootfs-in **sudo olmadan** necə qurulduğunu izah edir.

## Problemlər və həllər

| Problem | Səbəb | Həll |
| --- | --- | --- |
| `flex`/`bison`/`m4` yoxdur | host-da quraşdırılmayıb | `apt-get download` + `dpkg-deb -x` → `toolchain/root` |
| `bison` m4 tapa bilmir | `/usr/bin/m4` yoluna bərk kodlanıb | `M4=toolchain/root/usr/bin/m4` |
| `bison` data faylları | `/usr/share/bison` | `BISON_PKGDATADIR=.../usr/share/bison` |
| `mmdebstrap` `newuidmap` istəyir | setuid köməkçi tələb olunur | `toolchain/bin/newuidmap` sadə skript: yalnız `0 → $UID` xəritələməsi |
| `tar` `root:staff` sahibliyində dayanır | tək ID xəritələməsində yalnız gid 0 mövcuddur | `TAR_OPTIONS=--no-same-owner` |
| `devpts` mount olunmur | `uid=5` xəritələnməyib, yeni instance lazımdır | `toolchain/bin/mount` wrapper (`newinstance`, `uid=5` silinir) |
| `dpkg` `shadow`/`mail` qruplarına chown edə bilmir | qeyri-0 gidləri xəritələnməyib | `chown-shim.so` + `/etc/ld.so.preload` (yalnız quruluş zamanı) |
| `network-manager-openvpn` postinst xəta verir | `adduser` qeyri-0 gid-ə `chown` edir | postinst neytrallaşdırılır (`exit 0`), sonra `dpkg --configure -a` |

Quruluşdan sonra `ld.so.preload` və shim rootfs-dən silinir.

## COSMIC, Mesa və qrafika backend-i

- COSMIC paketləri Ubuntu arxivində deyil: `scripts/mk-rootfs.sh`
  `apt.pop-os.org/release` reposunu və `scripts/pop-archive-keyring.gpg`
  açarını rootfs-ə əlavə edir. Ubuntu `noble-updates` və `noble-security`
  cibləri də əlavə olunur.
- Pop!_OS Mesa 26.1.6 (llvmpipe/EGL) və `libvulkan1` 1.3.280 (`mesa-vulkan-drivers`,
  `libllvm20` ilə) quraşdırılır.
- `/etc/environment`-də `WGPU_BACKEND=gl` verilir. Səbəb: VM/llvmpipe Vulkan
  `shaderFloat16` dəstəkləmir və COSMIC-in iced/wgpu tətbiqləri
  `SHADER_FLOAT16_IN_FLOAT32` şader xətası ilə çökür. `pam_env` bu dəyəri login
  shell-inə, `start-cosmic` isə systemd user mühitinə ötürür; buna görə bütün
  COSMIC tətbiqləri OpenGL backend ilə işləyir.
- Kernel-də `DRM_BOCHS`, `DRM_SIMPLEDRM`, `FB_EFI`, `DRM_QXL`, `DRM_CIRRUS_QEMU`
  də əlavə edilib. QEMU-nun default `std` VGA-sı (`bochs-drm`) əvvəl `/dev/dri`
  yaratmırdı və `cosmic-greeter` sessiya yarada bilmədən çıxırdı; indi həm
  `-vga std`, həm də `-vga virtio` ilə işləyir.
- `scripts/run-qemu.sh` `/dev/kvm` əlçatandırsa avtomatik KVM istifadə edir.
  KVM-siz TCG rejimində pəncərə ölçüsü 1024x768-ə endirilir və xəbərdarlıq
  çap olunur; llvmpipe render yenə də çox yavaşdır, `live` girişindən sonra
  qara ekran bir neçə dəqiqə davam edə bilər.
- Firefox autostart `firefox-autostart` wrapper-i ilə ~10 saniyə gecikdirilir.
  İlk girişdə `cosmic-comp`/`cosmic-panel`/`cosmic-bg` proqram renderi ilə
  şaderləri qurarkən Firefox CPU-nu tutmasın və panel/dock tez görünsün.

## Giriş ekranı, hesablar və parol

- `cosmic-greeter.service` `display-manager.service` kimi aktivləşdirilir,
  `cosmic-greeter-daemon.service` işə salınır; `tty1` üzərindəki getty/autologin
  və `/root/.bash_profile` silinir. `ttyS0` serial root debug shell olaraq qalır.
- `live` istifadəçisi UID/GID 1000 ilə yaradılır:
  `adm,dialout,cdrom,floppy,sudo,audio,dip,video,plugdev,netdev,bluetooth,render,input`
  qruplarına əlavə olunur. `/home/live` skelet faylları ilə doldurulur.
- Default parollar `/etc/shadow`-da SHA512 ilə yazılır: `root:root` və
  `live:live`. `/etc/hosts`-da `127.0.1.1 system786` saxlanılır ki, `sudo` host
  adını həll edə bilsin.
- `cosmic-greeter` PAM konfiqurasiyasından root-u rədd edən
  `pam_succeed_if.so user != root` sətri silinir. `root` UID 1000-dən aşağı
  olduğu üçün istifadəçi siyahısında görünmür; greeter-in user menyusundakı
  **Enter name manually...** ilə əl ilə daxil edilir.
- Sessiyada **Log Out** edib greeter-dən digər hesabla daxil olmaqla `live` və
  `root` arasında keçid mümkündür.
- `live` öz parolunu COSMIC Settings → System & accounts → Users səhifəsində
  **Change password** ilə dəyişə bilər. AccountsService `SetPassword` çağırışı
  polkit **Authentication Required** pəncərəsi açır; cari `live` parolu ilə
  autentifikasiya olunandan sonra parol yenilənir.

## Səs (audio)

- Ubuntu-nun PipeWire user unit-ləri `ConditionUser=!root` ilə gəlir və root
  sessiyasında işə düşmür. `scripts/mk-rootfs.sh` `pipewire.service`,
  `pipewire.socket`, `pipewire-pulse.service`, `pipewire-pulse.socket` üçün
  `/etc/systemd/user/<unit>.d/10-allow-root.conf` drop-in-ləri yaradır
  (`ConditionUser=` boşaldılır).
- Kernel konfiqində HDA ACPI/kodek (analog, generic, HDMI) və `SND_USB_AUDIO`
  aktivləşdirilib; `kernel/src/arch/x86/boot/bzImage` yenidən qurulub.
- Sınaq: `wpctl status` və `pactl list short sinks/sources` həm `live`, həm də
  `root` sessiyasında `Built-in Audio Analog Stereo` sink/source göstərir.
- `scripts/run-qemu.sh` emulyasiya olunmuş Intel HDA (`intel-hda` + `hda-duplex`)
  əlavə edir; host-da PulseAudio/PipeWire socket varsa `pa` audio backend-i,
  olmadıqda `none` backend-i istifadə olunur.

## Wallpaper və Firefox

- `rootfs/system786.png` `/usr/share/backgrounds/system786.png` kimi quraşdırılır
  və COSMIC Background konfiqi (`all`, `same-on-all=true`) sistem default-u,
  `root` və `live` üçün əsas, `Dark`, `Light` ID-lərinə yazılır.
- Firefox AppImage `/etc/xdg/autostart/firefox-appimage.desktop` vasitəsilə
  bütün istifadəçilərin COSMIC sessiyasında avtomatik başlayır
  (`/usr/local/bin/firefox-autostart` əvvəlcə 10 saniyə gözləyir).

## Real kompüter: GPU drayverləri, firmware və kernel modulları

- Kernel `7.3.10-system786` əvvəlki kimi x86_64 üçün mənbədən qurulur, lakin
  indi GPU/WiFi/Bluetooth/səs drayverləri **yüklənə bilən modul (`=m`)** kimi
  yığılır: `amdgpu` (AMD GCN/RDNA, SI/CIK, Display Core, `amdkfd`),
  `radeon`, `nouveau` (NVIDIA Turing/Ampere/Ada GSP daxil), Intel `i915` və
  `xe`, səs (`snd-hda-intel`, `snd-usb-audio`), WiFi (Intel `iwlwifi`,
  MediaTek `mt76`, Realtek `rtw89`/`rtw88`/`rtl8xxxu`, Atheros
  `ath10k`/`ath11k`/`ath12k`, Broadcom `brcmfmac`, ...) və Bluetooth
  (`btusb`, `btintel`, ...). Yaddaş, USB, ISO9660, SquashFS, OverlayFS, loop
  və NVMe boot drayverləri `=y` (built-in) saxlanılır ki, initramfs rootfs-i
  hər cihazda aça bilsin.
- `make kernel` həm `bzImage`, həm `modules` qurur, sonra
  `INSTALL_MOD_STRIP=1 modules_install` ilə modulları
  `build/kernel-modules/lib/modules/7.3.10-system786/`-ə yazır.
- `make rootfs` `build/kernel-modules`-i `rootfs/full/lib/modules/`-ə köçürür
  (`depmod` `modules.dep` faylı ilə), `/boot/config-7.3.10-system786` və
  `/boot/System.map-7.3.10-system786` fayllarını da yazır; sistem
  `switch_root`-dan sonra udev modulları rootfs-dəki `/lib/firmware` ilə
  yükləyir.
- Firmware: Rootfs-də Pop!_OS `linux-firmware` ağacı (AMD `amdgpu`, NVIDIA
  `nvidia/<chip>` GSP/ACR/GR blokları, Intel, WiFi, Bluetooth),
  multiverse-dən kiçik `nouveau-firmware` (köhnə NVIDIA `nv40`–`nvac`) və
  WiFi ölkə limitləri üçün `wireless-regdb` (`regulatory.db`) var.
  Xüsusi NVIDIA proprietary drayveri qurulmur; açıq mənbə `nouveau`+NVK
  istifadə olunur. UEFI-də **Secure Boot söndürülməlidir** (imzasız modullar).
- Kernel-də USB veb-kameralar üçün `MEDIA_SUPPORT=m`, `VIDEO_DEV=m`,
  `MEDIA_USB_SUPPORT=y`, `MEDIA_CAMERA_SUPPORT=y`, `USB_VIDEO_CLASS=m`
  (UVC) və `USB_VIDEO_CLASS_INPUT_EVDEV=y` aktivdir.

## Oyun və multimedia stack-i

- `scripts/mk-rootfs.sh` i386 arxitekturasını `dpkg --add-architecture i386`
  ilə əlavə edir və `multiverse` cibini `sources.list`-ə yazır.
- Quraşdırılanlar: Steam (`steam-installer` + tövsiyə olunan 32-bit
  `steam-libs:i386`), Lutris, Wine (`wine`, `wine64`, `wine32:i386`),
  winetricks, GameMode, MangoHud, `vulkan-tools`, `mesa-utils`, `vainfo`;
  i386 Mesa/OpenGL/EGL/GBM/Vulkan kitabxanaları (`libgl1-mesa-dri:i386`,
  `mesa-vulkan-drivers:i386`, `libvulkan1:i386`, ...), VA-API sürücüləri,
  FFmpeg + əlavə kodeklər, GStreamer libav/vaapi/plugins-good/bad,
  `xdg-desktop-portal` + GTK backend, `ntfs-3g`, `exfatprogs` və pulsuz
  oyunlar **SuperTuxKart** + **OpenArena**.
- Kernel-də geympley controllerləri: `JOYSTICK_XPAD`, `HID_PLAYSTATION`
  (FF/LED), `HID_SONY`, `HID_STEAM`, `HID_NINTENDO`, `HID_MICROSOFT`,
  `HID_LOGITECH*`, `UHID`, `INPUT_FF_MEMLESS`, `LEDS_CLASS_MULTICOLOR`.
- `CONFIG_USER_NS=y` və `FUSE_FS=y` aktivdir (Steam bubblewrap/AppImage).
- Yeniləmə markerləri: `/etc/system786-gaming-stack` və
  `/etc/system786-camera-stack`. Köhnə rootfs-də `make rootfs` yalnız əskik
  bloku işlədir. Bütün chroot apt/dpkg çağırışları zamanı `chown-shim.so`
  `/etc/ld.so.preload` vasitəsilə aktiv saxlanılır (əks halda `dbus` kimi
  paketlərin `root:messagebus`/`root:adm` chown-u `EINVAL` verir) və sonda
  silinir.

## SSD-yə quraşdırma (live USB olmadan boot)

- Live sistemdə `/usr/local/bin/system786-installer-gui` (GTK4, tətbiq
  menyusunda **system786 Quraşdırıcı**) və `/usr/local/bin/system786-install`
  (CLI) var. Live ISO-da `live-init` `/cdrom` mount-unu
  `/opt/system786-live/cdrom` altına köçürür ki, quraşdırıcı
  `system786/rootfs.squashfs` və `boot/vmlinuz`-a çata bilsin.
- Quraşdırıcı hədəf diski yoxlayır (live media diski, cari root diski, loop/sr
  qadağandır), bağlı bölmələri unmount edir, `wipefs`/`sgdisk` ilə GPT yazır:
  1. 1 MiB BIOS boot (`ef02`) — legacy BIOS GRUB üçün;
  2. 512 MiB EFI System (`ef00`, FAT32) — UEFI GRUB + fallback üçün;
  3. qalan hissə ext4 (`system786`) — root fayl sistemi.
- `unsquashfs` ilə `rootfs.squashfs` birbaşa hədəfə açılır (installed
  sistemdən işlədildikdə isə cari root `rsync` ilə köçürülür), `/home/live`
  yenidən uid/gid 1000 olur, `/etc/fstab` UUID-lərlə yazılır,
  `/boot/vmlinuz-7.3.10-system786` kopyalanır, `update-initramfs -c -k ...`
  ilə initramfs yaradılır və `grub-mkconfig` konfiqurasiya hazırlayır.
- Bootloader: `grub-install --target=i386-pc` (BIOS) və
  `--target=x86_64-efi` (UEFI, NVRAM varsa `efibootmgr` qeydi + hər halda
  `--removable` ilə `EFI/BOOT/BOOTX64.EFI`). UEFI-də Secure Boot söndürülməli,
  çünki imzasız GRUB/kernel istifadə olunur. Sistemin öz root drayverləri
  (`ext4`, `NVMe`, `AHCI/SATA`, `virtio-blk`, `USB storage`, `devtmpfs`)
  kernel-də built-in olduğu üçün initramfs alınmasa belə kernel birbaşa
  `root=UUID=...` ilə açıla bilir.
- Live sessiyada quraşdırıcı avtomatik açılır (yalnız
  `/opt/system786-live/cdrom` mövcud olanda; SSD-dən boot edən sistemdə
  açılmır). `live` istifadəçisi üçün `/etc/sudoers.d/system786-installer`
  yalnız `/usr/local/bin/system786-install` əmrini parolsuz işlətməyə icazə
  verir (quraşdırma və `--reboot`).
- Lazımi rootfs paketləri: `initramfs-tools`, `busybox-initramfs`,
  `grub-common`, `grub2-common`, `grub-pc-bin`, `grub-efi-amd64-bin`,
  `gdisk`, `parted`, `dosfstools`, `rsync`, `efibootmgr`, `squashfs-tools`.
  Marker: `/etc/system786-installer-stack`; köhnə rootfs-də `make rootfs`
  yalnız əskik paketləri və skriptləri əlavə edir.

## Kamera və QR kod oxuyucu

- `/usr/local/bin/system786-qr-scanner` (`scripts/system786-qr-scanner.py`)
  GTK4 + GStreamer ilə veb-kamera preview-u göstərir, kadrları `zbarimg` ilə
  QR/barkod kimi oxuyur, nəticəni kopyalamaq, URL/fayl açmaq və şəkildən
  oxumaq imkanı verir. Tətbiq menyusunda adı **system786 QR Kod Oxuyucu**-dur.
- Paketlər: `zbar-tools`, `guvcview`, `v4l-utils`, `qrencode`, `python3-gi`,
  `python3-gi-cairo`, `python3-pil`, `gir1.2-gtk-4.0`,
  `gir1.2-gdkpixbuf-2.0`, `gir1.2-gstreamer-1.0`,
  `gir1.2-gst-plugins-base-1.0`, `gstreamer1.0-tools`,
  `gstreamer1.0-plugins-base(-apps)`, `gstreamer1.0-plugins-good`,
  `gstreamer1.0-libav`.
- `live` istifadəçisi `video` qrupundadır; USB UVC kameralar avtomatik
  `/dev/video*` kimi görünür.

## Live init, media axtarışı və persistence

- `src/init/live-init.sh` `/dev/sr0` ilə yanaşı `/sys/class/block/*`
  siyahısından bütün blok cihazları/partitionları (`sda*`, `nvme*`, `mmcblk*`,
  `dm-*`) yoxlayır və içində `/system786/rootfs.squashfs` olan ISO9660 media-nı
  tapana qədər qısa fasilələrlə gözləyir. Bu, CD/DVD, Ventoy və `dd` ilə
  yazılmış USB/disk boot-u əhatə edir.
- Persistence: əgər `findfs LABEL=system786-persist` ilə ext4 bölmə tapılarsa,
  `/persist`-ə mount edilib overlay-in `upperdir`/`workdir`-i kimi istifadə
  olunur; `Steam` oyunları, Wine/Lutris prefix-ləri və parametrlər rebootdan
  sonra qalır. Bölmə yoxdursa 3 GB tmpfs overlay işləyir (dəyişikliklər
  itir). Persistence bölməsi yaratmaq:
  `sudo mkfs.ext4 -L system786-persist /dev/sdXn`.
- `scripts/mk-disk.sh` default disk ölçüsü 20G-dir (`SIZE=32G make disk` ilə
  böyütmək olar). `scripts/mk-iso.sh` isolinux konfiqində `PROMPT 0` ilə
  BIOS-da avtomatik boot edir; UEFI GRUB da menyusuz boot edir.
- Initramfs-də busybox applet-ləri (`findfs`, `losetup`, `switch_root`,
  `chown`, ...) symlink olunur; `blkid` busybox-da yoxdur, ona görə label
  axtarışı `findfs` ilə edilir.

## Profillər

- **minimal** (`rootfs/minimal`) — busybox initramfs; kernel/serial testi üçün.
- **full** (`rootfs/full`) — Ubuntu noble userland + Pop!_OS COSMIC Wayland
  masaüstü + PipeWire audio + Firefox AppImage + Steam/Wine/Lutris/oyunlar +
  kamera/QR stack + GPU/firmware; `system786.img` ext4 disk image kimi yığılır.

## Disk image sahibliyi

`mke2fs -d rootfs/full` host-da bütün faylları uid 1000 kimi görür.
Ona görə `unshare -Ur` daxilində işlədilir: həmin namespace-də uid 1000
**root** kimi görünür və image-də fayllar düzgün `root:root` olur. Tək ID
xəritələməsi səbəbindən `/home/live` də `root:root` kimi düşə bilər; buna görə
`scripts/mk-disk.sh` `debugfs set_inode_field` ilə `/home/live` altındakı bütün
inode-ların uid/gid-ni 1000 edir.
