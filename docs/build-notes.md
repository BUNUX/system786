# system786 quruluş qeydləri

Bu sənəd rootfs-in **sudo olmadan** necə qurulduğunu izah edir. İki profil
var: tam masaüstü **system786 vista** (`full`) və terminal-only **system786 ter**
(`ter`); hər ikisi eyni baza paketlərindən qurulur, amma ayrıca
`rootfs/full` və `rootfs/ter` ağaclarına yazılır.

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
- `WGPU_BACKEND=gl` qlobal `/etc/environment`-dən silinir. VM/llvmpipe Vulkan
  `shaderFloat16` dəstəkləmir və COSMIC-in iced/wgpu tətbiqləri
  `SHADER_FLOAT16_IN_FLOAT32` şader xətası ilə çökür; buna görə
  `system786-wgpu-detect` yalnız hardware DRM drayveri (`amdgpu`, `radeon`,
  `i915`, `xe`, `nouveau`, ...) olmayan sistemlərdə `WGPU_BACKEND=gl` qaytarır.
  `/etc/profile.d/10-system786-wgpu.sh` login shell-lərinə, greeter wrapper-i
  (`system786-greeter-start`) isə `cosmic-greeter`-ə tətbiq edir. Real
  AMD/Intel/NVIDIA (nouveau) GPU-larda Vulkan backend qalır.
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
  və `/root/.bash_profile` silinir. `ttyS0` serial getty normal login promptudur;
  köhnə root autologin drop-in-i (`autologin.conf`) silinir.
- `live` istifadəçisi UID/GID 1000 ilə yaradılır:
  `adm,dialout,cdrom,floppy,sudo,audio,dip,video,plugdev,netdev,bluetooth,render,input`
  qruplarına əlavə olunur. `/home/live` skelet faylları ilə doldurulur.
- Live ISO parolu `/etc/shadow`-da SHA512 ilə `live:live` yazılır; `root` hesabı
  `usermod -L root` ilə kilidlənir. `/etc/hosts`-da `127.0.1.1 system786`
  saxlanılır ki, `sudo` host adını həll edə bilsin.
- `cosmic-greeter` PAM-ı root-u `pam_succeed_if.so user != root` ilə rədd edir.
  Quraşdırılmış sistemdə `live` parolu quraşdırıcı tərəfindən verilən və ya
  təsadüfi parolla dəyişdirilir; `root` kilidli qalır.
- Parolu dəyişmək: COSMIC Settings → System & accounts → Users → Live User →
  **Change password** (cari `live` parolu ilə polkit autentifikasiyası).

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

- Kernel `7.4.0-system786` əvvəlki kimi x86_64 üçün mənbədən qurulur, lakin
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
  `build/kernel-modules/lib/modules/7.4.0-system786/`-ə yazır.
- `make rootfs` `build/kernel-modules`-i `rootfs/full/lib/modules/`-ə köçürür
  (`depmod` `modules.dep` faylı ilə), `/boot/config-7.4.0-system786`,
  `/boot/System.map-7.4.0-system786` fayllarını da yazır. DKMS/out-of-tree
  modullar üçün `/usr/src/linux-headers-7.4.0-system786` hazırlanır və
  `/lib/modules/7.4.0-system786/{build,source}` ona symlink edilir; sistem
  `switch_root`-dan sonra udev modulları rootfs-dəki `/lib/firmware` ilə
  yükləyir.
- Firmware: `scripts/mk-rootfs.sh` ayrıca firmware blokunda `linux-firmware`
  (Pop!_OS `release` repo, AMD `amdgpu`, NVIDIA `nvidia/<chip>` GSP/ACR/GR
  blokları, Intel, WiFi, Bluetooth), `wireless-regdb` (`regulatory.db`) və
  multiverse-dən `nouveau-firmware` (köhnə NVIDIA `nv40`–`nvac`) paketlərini
  `dpkg-query` ilə yoxlayıb çatışmayanları apt ilə quraşdırır. Əl ilə kopyalanmış
  `/lib/firmware` faylları qeydiyyatsız qaldığı üçün `unattended-upgrades`
  tərəfindən yenilənmir; buna görə paket statusu və əsas fayllar
  (`ctefx.bin`, `amdgpu/`, `regulatory.db`) ayrıca təsdiqlənir.
  Xüsusi NVIDIA proprietary drayveri qurulmur; açıq mənbə `nouveau`+NVK
  istifadə olunur. UEFI-də **Secure Boot söndürülməlidir** (imzasız modullar).
- Kernel yamaları: `kernel/patches/0001-ca0132-optional-alternate-firmware.patch`
  (`scripts/kernel-patch.sh` hər `make kernel`-dən əvvəl idempotent tətbiq edir)
  `ca0132` səs kodekinin `ctefx-desktop.bin`/`ctefx-r3di.bin` alternativlərini
  yalnız `firmware_request_nowarn()` ilə istəyir və `MODULE_FIRMWARE()`
  siyahısında təkcə `ctefx.bin` saxlayır; beləliklə `initramfs-tools` yalançı
  "Possible missing firmware" xəbərdarlığı vermir.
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
- Yeniləmə markerləri: `/etc/system786-gaming-stack`,
  `/etc/system786-camera-stack`, `/etc/system786-dock-stack`,
  `/etc/system786-installer-stack`, `/etc/system786-flatpak-stack` və
  `/etc/system786-system-stack`. Köhnə rootfs-də `make rootfs` yalnız əskik
  bloku işləyir. `/etc/system786-system-stack` mövcud olsa da `20auto-upgrades`,
  `52system786-unattended-upgrades` və systemd symlink-ləri hər dəfə təzələnir. Bütün chroot apt/dpkg çağırışları zamanı `chown-shim.so`
  `/etc/ld.so.preload` vasitəsilə aktiv saxlanılır (əks halda `dbus` kimi
  paketlərin `root:messagebus`/`root:adm` chown-u `EINVAL` verir), həmçinin
  `chroot_cmd` hər çağırışda xüsusi user+mount+PID namespace-də `/proc`
  mount edir (`openjdk-21-jre-headless` postinst-i mounted `/proc` tələb edir);
  shim sonda silinir.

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
  3. qalan hissə ext4 (`system786`) — root fayl sistemi (içində `/swapfile`).
  `--encrypt` ilə əlavə 1 GiB `ext4 /boot` (3) və LUKS2 konteyner (4) yaranır;
  `/swapfile` LUKS daxilində şifrəli qalır.
- `unsquashfs` ilə `rootfs.squashfs` birbaşa hədəfə açılır (installed
  sistemdən işlədildikdə isə cari root `rsync` ilə köçürülür), `/home/live`
  yenidən uid/gid 1000 olur, `live` üçün yeni/təsadüfi parol təyin edilir,
  `root` kilidlənir, 2–4 GiB `/swapfile` yaradılır, `/etc/fstab` (və LUKS-də
  `/etc/crypttab`) UUID-lərlə yazılır, `/boot/vmlinuz-7.4.0-system786`
  kopyalanır, `update-initramfs -c -k ...` ilə initramfs yaradılır və
  `grub-mkconfig` konfiqurasiya hazırlayır.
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
  `gdisk`, `parted`, `dosfstools`, `rsync`, `efibootmgr`, `squashfs-tools`,
  `cryptsetup`, `cryptsetup-initramfs`. Marker:
  `/etc/system786-installer-stack`; köhnə rootfs-də `make rootfs` yalnız
  əskik paketləri və skriptləri əlavə edir.

## Sol dok və limitsiz qısa yollar (v4.0)

- Stack markeri `/etc/system786-dock-stack`; çatışmayanda `mk-rootfs.sh`
  chroot daxilində `gir1.2-gtk-3.0`, `gir1.2-gtklayershell-0.1`,
  `libgtk-layer-shell0`, `libgtk-3-0t64`, `gir1.2-gdkpixbuf-2.0`,
  `python3-gi`, `python3-gi-cairo` paketlərini quraşdırır.
- Fayllar:
  - `scripts/system786_common.py` → `/usr/local/lib/system786/` (parser,
    `.desktop`/Flatpak/AppImage resolver, proses vəziyyəti, shortcut engine);
  - `scripts/system786-dock.py` → `/usr/local/bin/system786-dock` (GTK3 +
    `GtkLayerShell`, sol kənar, sürüşdürmə ilə sıra, yaşıl/boz/qırmızı top);
  - `scripts/system786-shortcuts.py` → `/usr/local/bin/system786-shortcuts`
    (GTK3 tənzimləmə pəncərəsi, limitsiz siyahı, `--list` CLI);
  - `scripts/system786-shortcuts-daemon.py` →
    `/usr/local/bin/system786-shortcuts-daemon` (`/dev/input/event*`
    passiv oxuyucu, çoxdüyməli kombinasiyalar, config auto-reload).
- Konfiqurasiya: sistem default-ları `/etc/system786/dock.conf` və
  `/etc/system786/shortcuts.conf`; istifadəçi faylları
  `~/.config/system786/dock.conf` və `~/.config/system786/shortcuts.conf`.
  İstifadəçi faylı yoxdursa sistem default-u oxunur.
- Format: `ctrl, i, o = apt%firefox`; dəstəklənən hədəflər `apt%tətbiq`,
  `flatpak%tətbiq`, `~/yol/fayl.AppImage` (və ya mütləq yol). Faylda
  limitsiz sətir ola bilər; təkrar kombinasiya xəta kimi bildirilir.
- Autostart: `/etc/xdg/autostart/system786-dock.desktop` və
  `/etc/xdg/autostart/system786-shortcuts.desktop`; tənzimləmə entry-si
  `/usr/share/applications/system786-shortcuts.desktop`
  (`Categories=Settings;Utility;`, `system786 Qısa Yollar`).
- `dock` üçün `~/.config/cosmic/com.system76.CosmicPanel/v1/entries` faylı
  `["Panel"]` yazılır (`root` və `live`) ki, COSMIC-in standart alt `Dock`
  paneli ilə ikiqat dok yaranmasın.
- Proses vəziyyəti: `T`/`t` (stop/trace) və ya yalnız `D` (kernel blok)
  qırmızı, ən azı bir işləyən proses yaşıl, proses yoxdursa boz. Zombie
  (`Z`/`X`) bağlı sayılır; dock launcher uşaqlarını `waitpid(WNOHANG)` ilə,
  tənzimləmə pəncərəsi və daemon isə hər uşaq üçün qısa `wait` thread-i ilə
  yığır. Proses uyğunluğu yalnız `comm`/`argv[0]` (və script interpreter
  halında script yolu) ilə aparılır ki, başqa prosesin əmr sətrində tətbiq
  adının sadəcə qeyd olunması saxta yaşıl/qırmızı status yaratmasın.
- Qısa yol daemon-u `live` istifadəçisinin `input` qrupunda olmasından
  istifadə edir (`usermod -aG ...,input live` artıq mövcuddur). AppImage
  hədəfi işə salınmazdan əvvəl icra biti yoxdursa `chmod` ilə `+x` edilir
  (Python daxilində; `.sh` qaydasına aid deyil).

## Təhlükəsizlik, xidmətlər və `.sh` qaydası

- `unattended-upgrades` + `/etc/apt/apt.conf.d/20auto-upgrades` aktivdir;
  Pop!_OS COSMIC/kernel/firmware yeniləmələri üçün
  `/etc/apt/apt.conf.d/52system786-unattended-upgrades` faylında
  `pop-os-release:noble` mənbəyi `Allowed-Origins`-ə əlavə olunur.
  `apt-daily.timer`, `apt-daily-upgrade.timer` və `fwupd-refresh.timer`
  aktivləşdirilir; `tlp.service`, `thermald.service`, `cups.service` və
  `fwupd.service` `multi-user.target.wants`-ə symlink olunur.
  Flatpak/COSMIC Store bloku ayrıca `/etc/system786-flatpak-stack` markeri ilə
  `flatpak`, `cosmic-store`, `appstream-data-pop`, `xdg-desktop-portal` və
  `xdg-desktop-portal-cosmic` paketlərini quraşdırır, `flathub` system
  remote-unu `flatpak` paketinin yanında gələn yerli
  `flathub.flatpakrepo` ilə qurur (şəbəkə olmadıqda belə), `/etc/flatpak/remotes.d/`
  faylını yerləşdirir və remote-un mövcudluğunu yoxlayır. CUPS/çap (`cups`,
  `cups-pk-helper`, `printer-driver-all`), `tlp`, `thermald`, `fwupd`, `dkms`,
  `build-essential`, `libelf1t64` (objtool üçün) və `cryptsetup-initramfs`
  isə `/etc/system786-system-stack` markeri ilə quraşdırılır.
- Bütün layihə `.sh` fayllarında `chmod +x` / `chmod -x` əmri qadağandır.
  `make check-scripts` bunu yoxlayır; icra biti `install -m 0755` və ya
  `chmod 0755` ilə verilir.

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
- Persistence: kernel əmr sətrində `system786_persist=LABEL` (default
  `sys786-persist`, `/proc/cmdline`-dən oxunur) verilmiş etiketli ext4 bölmə
  `findfs` ilə tapılarsa, `/persist`-ə mount edilib overlay-in
  `upperdir`/`workdir`-i kimi istifadə olunur; mount-dan əvvəl köhnə
  `/persist/work` təmizlənir. `Steam` oyunları, Wine/Lutris prefix-ləri və
  parametrlər rebootdan sonra qalır. Bölmə yoxdursa 50% RAM tmpfs overlay
  işləyir (dəyişikliklər itir). Persistence bölməsi yaratmaq:
  `sudo mkfs.ext4 -L sys786-persist /dev/sdXn`.
- `scripts/mk-disk.sh` default disk ölçüsü 20G-dir (`SIZE=32G make disk` ilə
  böyütmək olar). `scripts/mk-iso.sh` isolinux konfiqində `PROMPT 0` ilə
  BIOS-da avtomatik boot edir; UEFI GRUB da menyusuz boot edir.
- Initramfs-də busybox applet-ləri (`findfs`, `losetup`, `switch_root`,
  `chown`, ...) symlink olunur; `blkid` busybox-da yoxdur, ona görə label
  axtarışı `findfs` ilə edilir.

## system786 ter (terminal-only variant)

- `scripts/mk-rootfs.sh` variant parametrini qəbul edir: `full` (default,
  `system786 vista`) və `ter` (`system786 ter`). `ter` ayrıca `rootfs/ter`
  ağacına qurulur (git-ignored), `rootfs/full`-a toxunmur. `scripts/mk-iso.sh`
  də `full|ter` qəbul edir; `ter` üçün ayrıca `build/ter-rootfs.squashfs`,
  `build/ter-live-initramfs.cpio.gz`, `build/ter-iso-tree` və
  `build/system786-ter.iso` istifadə olunur, ISO daxilində rootfs yolu yenə
  `/system786/rootfs.squashfs`-dir. Make hədəfləri: `make rootfs-ter`,
  `make iso-ter`.
- Brendinq: hostname `system786-ter`, `/etc/issue` `system786 ter`,
  `/etc/system786-variant` = `ter`, MOTD-da əsas əmrlər (`firefox`, `xterm`,
  `cosmic-term`, `system786-install --list`).
- Desktop təmizliyi: `ter`-də dock/shortcut stack (`system786-dock`,
  `system786-shortcuts*`, `/etc/system786/dock.conf`, autostart entry-ləri,
  blueman/nm-applet autostart) quraşdırılmır və köhnə qalıqlar silinir;
  wallpaper PNG və `CosmicBackground*` konfiqləri, Firefox autostart wrapper/
  `.desktop`, installer avtomatik açılışı silinir. `CosmicPanel/v1/entries`
  boş `[]` yazılır (system/root/live), `CosmicTerm/v1/show_headerbar=false`
  və `Ctrl+Shift+Q`/`Ctrl+Shift+W` bağlama qısa yolları `shortcuts_custom`-da
  `Disable` edilir. `CosmicComp/v1` üçün `autotile=true`,
  `autotile_behavior=Global`, `active_hint=false`, `Dark`/`Light` (və
  `Builder/v2`) temalarında `gaps=(0, 0)` yazılır.
- Sessiya: `install -m 0755 scripts/system786-ter-session
  rootfs/ter/usr/local/bin/system786-ter-session` və
  `scripts/system786-ter-supervisor`; `/usr/share/wayland-sessions/cosmic.desktop`
  `Exec=/usr/local/bin/system786-ter-session`-a yönləndirilir. `cosmic-session`
  işə salınmır. Session skripti login-shell mühiti, `WGPU_BACKEND` aşkarlanması
  (VM/llvmpipe → `gl`), `XDG_RUNTIME_DIR`, `dbus-run-session`, D-Bus/systemd
  activation environment qurur, `COSMIC_DISABLE_XWAYLAND`-i silir və sonra
  `exec cosmic-comp /usr/local/bin/system786-ter-supervisor` edir.
  `cosmic-comp` kiosk rejimi kompozitor qısa yollarını söndürür və supervisor-a
  `WAYLAND_DISPLAY` (Xwayland hazır olduqda `DISPLAY=:1`) verir.
- Supervisor (`scripts/system786-ter-supervisor`): sonsuz dövrədə
  `cosmic-term --no-daemon` işə salır; terminal bağlansa/öldürülsə/`exit` etsə
  0.25 saniyə sonra yenidən başladır. Hər başlanğıcdan ~1 saniyə sonra
  `wtype -k Shift_L` göndərir — bu, yeni tiled `cosmic-term` səthinin ilk
  kadrını dərhal təqdim etməsini təmin edir (əks halda respawn-dan sonra növbəti
  klaviatura hadisəsinə qədər boş kompozitor fonu görünə bilir). `wtype`
  paketi `ter` rootfs-inə əlavə olunur.
- Firefox: `/usr/local/bin/firefox` wrapper-i `MOZ_ENABLE_WAYLAND=1` ilə
  `/opt/firefox/Firefox.AppImage`-i işə salır; `firefox-autostart` və XDG
  autostart `.desktop` `ter`-də silinir, yəni Firefox yalnız əmrlə başlayır.
  Xwayland üçün `xterm` və `x11-utils` baza paketlərinə əlavə edilir.
- `make check-scripts` `rootfs/ter`-i də istisna edir (generated tree).

## Profillər

- **minimal** (`rootfs/minimal`) — busybox initramfs; kernel/serial testi üçün.
- **full** (`rootfs/full`, `system786 vista`) — Ubuntu noble userland + Pop!_OS
  COSMIC Wayland masaüstü + PipeWire audio + Firefox AppImage +
  Steam/Wine/Lutris/oyunlar + kamera/QR stack + GPU/firmware; `system786.img`
  ext4 disk image kimi yığılır.
- **ter** (`rootfs/ter`, `system786 ter`) — eyni baza/drayver/firmware/Firefox
  AppImage/greeter/installer, lakin yalnız COSMIC Terminal (kiosk), dock/panel/
  wallpaper/autostart yoxdur; Firefox və digər tətbiqlər yalnız terminal
  əmrləri ilə işə salınır, Xwayland mövcuddur.

## Disk image sahibliyi

`mke2fs -d rootfs/full` host-da bütün faylları uid 1000 kimi görür.
Ona görə `unshare -Ur` daxilində işlədilir: həmin namespace-də uid 1000
**root** kimi görünür və image-də fayllar düzgün `root:root` olur. Tək ID
xəritələməsi səbəbindən `/home/live` də `root:root` kimi düşə bilər; buna görə
`scripts/mk-disk.sh` `debugfs set_inode_field` ilə `/home/live` altındakı bütün
inode-ların uid/gid-ni 1000 edir.
