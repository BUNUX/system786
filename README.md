# system786 v0.40.2

Linux əsaslı hobbî əməliyyat sistemi: **özümüzün qurduğumuz Linux kernel** +
Ubuntu noble userland + **COSMIC** (Wayland) + **Firefox AppImage** (MPL-2.0).

İki profil var:

- **system786 vista** — tam COSMIC masaüstü (v0.40.1): dock, qlobal qısa yollar,
  wallpaper, Firefox autostart və quraşdırıcı GUI.
- **system786 ter** — terminal-only variant (v0.40.2): yalnız COSMIC Terminal,
  dock/panel/wallpaper/desktop ikonları yoxdur; Firefox yalnız `firefox` əmri ilə
  işə salınır; Xwayland və `xterm` mövcuddur.

![COSMIC desktop in system786](docs/cosmic-in-vm.png)

## Xüsusiyyətlər

- **Kernel:** Linux `7.4.0-system786`, mənbədən qurulur (x86_64); AMD
  (`amdgpu`, SI/CIK, Display Core, `radeon`), NVIDIA (`nouveau` + GSP/legacy
  firmware), Intel (`i915`, `xe`) və VM (`virtio-gpu`, `bochs`, `qxl`,
  `cirrus`, `vmwgfx`, `simpledrm`) GPU drayverləri; HDA/analog/HDMI/USB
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
- **Sol dok (Ubuntu üslubu):** Tətbiqlər ekranın solunda üzən şaquli dokda
  (`system786-dock`, GTK3 + Wayland layer-shell) yerləşir; tətbiqləri siçanla
  sürüşdürüb sırasını dəyişmək olar (sıra `~/.config/system786/dock.conf`-da
  saxlanır). Hər tətbiqin yanındakı kiçik top vəziyyəti göstərir: **yaşıl** —
  açıq/işləyir, **boz** — bağlıdır, **qırmızı** — donub/cavab vermir
  (`SIGSTOP`/`T`/`t`/`D`). Sağ klik → **Dok-dan çıxar**. Köhnə COSMIC alt
  dok paneli deaktiv edilib ki, iki dok yanaşı görünməsin
- **Qlobal qısa yollar (limitsiz):** **system786 Qısa Yollar** tətbiqi
  (`/usr/local/bin/system786-shortcuts`, tətbiq menyusunda *Settings*
  kateqoriyasında) ilə istənilən sayda qısa yol əlavə/redaktə/silmək və
  sınamaq olar. Format: `ctrl, i, o = apt%firefox`,
  `ctrl, i, o = flatpak%firefox`, `ctrl, i, o = ~/yol/firefox.AppImage`.
  `apt%tətbiq` `.desktop`/PATH-dən, `flatpak%tətbiq` Flatpak export
  `.desktop`-larından tapılır, tam yol/AppImage isə birbaşa işə salınır.
  Konfiqurasiya `~/.config/system786/shortcuts.conf` faylında saxlanır
  (sistem default-u `/etc/system786/shortcuts.conf`); fon xidməti
  `system786-shortcuts-daemon` `/dev/input/event*`-i oxuyub çoxdüyməli
  kombinasiyaları (`ctrl+i+o` kimi) işə salır və fayl dəyişəndə avtomatik
  yenilənir. `live` istifadəçisi `input` qrupundadır
- **Səs:** PipeWire + WirePlumber + `pipewire-pulse` (ALSA sink/source), həm `live`, həm də `root` sessiyasında işləyir
- **İstifadəçilər:** `live` (UID 1000, admin/`sudo`; live ISO-da parol `live`,
  quraşdırılmış sistemdə quraşdırıcı yeni/təsadüfi parol təyin edir) və
  **kilidli `root`** (greeter-də qadağandır; `sudo` istifadə olunur). Live ISO-da
  parol COSMIC Settings-də dəyişilə bilər
- **Şəbəkə:** NetworkManager + WiFi (`wpa_supplicant`, firmware) və Ethernet
  (e1000, e1000e, r8169, igb/igc, virtio-net, pcnet32); Geniş WiFi drayver
  dəstəyi (Intel, Realtek, MediaTek, Atheros, Broadcom)
- **Bluetooth:** `bluez` + `blueman` (kernel `BT`, `BT_HCIBTUSB`, `BT_HCIUART`, `BT_HCIVHCI`)
- **Proqramlaşdırma:** Rust (`rustc`, `cargo`), Lua 5.4, Java (OpenJDK 21), GCC/G++
- **Ofis:** LibreOffice (Writer, Calc, Impress)
- **Digər:** 7zip, LUKS (`cryptsetup` + `cryptsetup-initramfs` + `/opt/system786/luks/luks-helper.sh`), Ventoy media dəstəyi, cargoz GUI (`/usr/local/bin/cargoz`)
- **Təhlükəsizlik/yeniləmə:** kök hesab kilidli, `ttyS0`-də root autologin yoxdur,
  `unattended-upgrades` aktiv, `flatpak` + `cosmic-store` + Flathub remote
  (`flatpak` CLI, system helper, portal və remote ayrıca yoxlanılır),
  CUPS/çap, `tlp`/`thermald`, custom kernel üçün `/usr/src/linux-headers-*` + DKMS
- **Terminal monitoru:** `system786-monitor` — təmiz Python/curses ilə CPU
  (nüvə üzrə), RAM/swap, disk, şəbəkə və ən aktiv prosesləri göstərən TUI
  (`--once` bir kadr çap edir; JS/HTML/CSS istifadə etmir)
- **Kernel panic ekranı:** ortada `786` loqosu, üstündə **"786 crashed!"**
- **Boot:** BIOS (isolinux, avtomatik) və **UEFI** (GRUB) üçün bootable ISO;
  live init ISO-nu CD (`/dev/sr0`), Ventoy və ya USB-yə `dd` ilə yazılmış
  disks daxil olmaqla avtomatik tapır; həmçinin 20G ext4 disk image
  (`SIZE=32G make disk` ilə böyütmək olar)
- **Persistence:** əlavə ext4 bölmə `sys786-persist` etiketi ilə (və ya
  `system786_persist=LABEL` kernel parametri ilə göstərilən etiketlə) varsa live
  overlay onu upper layer kimi işlədir — quraşdırılan oyunlar, Steam
  yükləmələri və parametrlər rebootdan sonra qalır. Bölmə yoxdursa RAM-in 50%-i
  ölçüsündə tmpfs overlay istifadə olunur
- **SSD-yə quraşdırma:** live sistemdə **system786 Quraşdırıcı** tətbiqi
  (`/usr/local/bin/system786-installer-gui` / `system786-install`) SSD/HDD-ni
  formatlayır (GPT: BIOS boot + EFI + ext4 + `/swapfile`), rootfs-i və kernel-i
  köçürür, initramfs və GRUB-u (BIOS + UEFI, fallback `BOOTX64.EFI` daxil)
  quraşdırır. `--encrypt` ilə LUKS2 (ayrıca `/boot`) mümkündür. Quraşdırma
  `live` üçün yeni (və ya təsadüfi) parol təyin edir, `root` kilidli qalır.
  Növbəti açılışlar USB/ISO olmadan birbaşa SSD-dən edilir
- **Sudo tələb etmir (quruluş):** bütün quruluş user namespace (`unshare -Ur`) ilə gedir;
  işləyən sistemdə `live` hesabı `sudo` üçün `sudo` qrupundadır
- **Qrafika backend-i:** `WGPU_BACKEND=gl` yalnız VM/llvmpipe kimi hardware DRM
  drayveri olmayan sistemlərdə avtomatik təyin olunur (`system786-wgpu-detect`,
  greeter wrapper və `/etc/profile.d`); real AMD/Intel/NVIDIA (nouveau) GPU-larda
  Vulkan backend qalır. Kernel drayverləri `/lib/modules`-dən systemd/udev
  tərəfindən yüklənir; `bochs-drm` (QEMU std VGA), `simpledrm` (UEFI framebuffer),
  `virtio-gpu`, `vmwgfx` və `vboxvideo` dəstəklənir
- **QEMU sürəti:** `make run` KVM əlçatan olduqda avtomatik `-enable-kvm -cpu host`
  işlədir. KVM olmadan (TCG) COSMIC-in proqram renderi çox yavaşdır və girişdən
  sonra ekran bir neçə dəqiqə boş/qara qala bilər. Firefox sessiya başlayandan
  ~10 saniyə sonra açılır ki, əvvəlcə panel/dock görünsün

## Giriş və hesablar

| İstifadəçi | Parol | Qeyd |
| --- | --- | --- |
| `live` | live ISO: `live`; quraşdırılmış: seçilən/təsadüfi | `cosmic-greeter`-də **Live User**; UID 1000, admin (`sudo`) |
| `root` | kilidli | Greeter PAM-ı tərəfindən rədd edilir; `sudo -i` ilə `live`-dən istifadə edin |

- `cosmic-greeter` açılışda işə düşür və yalnız `live` istifadəçisini göstərir.
- `root` hesabı kilidlidir, `cosmic-greeter` PAM-ında root girişi qadağandır;
  `ttyS0` serial getty normal login promptudur (root autologin yoxdur).
- Quraşdırıcı hədəf sistemdə `live` üçün yeni parol (GUI/CLI-da verilməzsə
  təsadüfi) təyin edir; `root` yenə kilidli qalır. Parolu dəyişmək:
  **COSMIC Settings → System & accounts → Users → Live User → Change password**.

![COSMIC Settings Users](docs/cosmic-users-in-vm.png)

## Sol dok və qısa yollar

- **Sol dok:** `system786-dock` COSMIC sessiyası ilə avtomatik başlayır
  (`/etc/xdg/autostart/system786-dock.desktop`). Ekranın sol kənarında
  layer-shell səthi kimi 80 px-lik eksklüziv zona tutur. Default tətbiqlər
  `/etc/system786/dock.conf`-dadır: Firefox, Files, Terminal, Text Editor,
  Store, Settings və **system786 Qısa Yollar** (`apt%system786-shortcuts`).
  Siçanla yuxarı/aşağı sürüşdürdükdə sıra dərhal `~/.config/system786/dock.conf`
  faylına yazılır. Top rəngləri: yaşıl = ən azı bir proses işləyir, boz =
  proses yoxdur, qırmızı = proses donub (`T`/`t`) və ya yalnız bloklanmış
  (`D`) proseslər var; zombie/çıxmış proseslər bağlı sayılır. Tətbiqə sol
  klik onu işə salır.
- **Qısa yollar tənzimləməsi:** tətbiq menyusunda **system786 Qısa Yollar**
  və ya terminalda `system786-shortcuts` işə salın. Pəncərədə mövcud qısa
  yolların siyahısı, hər biri üçün **İşə sal / Redaktə / Sil**, aşağıda isə
  **Düymələr** (`ctrl, i, o`) və **Hədəf** (`apt%firefox`) sahələri var.
  `Ctrl+S` və ya **Yadda saxla** dəyişiklikləri yazır. Fayl əl ilə də
  redaktə oluna bilər — daemon `0.5` saniyə ərzində dəyişikliyi görüb
  yenidən yükləyir. Sintaksis nümunələri:
  ```text
  ctrl, i, o = apt%firefox
  ctrl, i, o = flatpak%firefox
  alt, f1 = ~/yol/firefox.AppImage
  super, f = apt%cosmic-files
  ```
  Faylda boş sətirlər və `#` şərhləri nəzərə alınmır; eyni kombinasiya iki
  dəfə yazılsa, ikinci sətir xəta kimi göstərilir. Daemon `live` istifadəçisi
  `input` qrupunda olduğu üçün klaviatura hadisələrini oxuya bilir; icazə
  yoxdursa `system786-shortcuts-daemon` jurnalına xəbərdarlıq yazır.
- **Paketlər:** `gir1.2-gtk-3.0`, `gir1.2-gtklayershell-0.1`,
  `libgtk-layer-shell0`, `python3-gi`, `python3-gi-cairo`,
  `gir1.2-gdkpixbuf-2.0` (`/etc/system786-dock-stack` markeri ilə).

## system786 ter (terminal-only)

`system786 ter` ayrıca profile kimi qurulur:

- `make rootfs-ter` → `rootfs/ter` (git-ignored), tam `rootfs/full`-a toxunmur.
- `make iso-ter` → `build/system786-ter.iso`.

Xüsusiyyətləri:

- **Yalnız COSMIC Terminal:** `cosmic-greeter` loginindən sonra
  `system786-ter-session` `cosmic-comp`-i kiosk rejimində başladır; kiosk child
  `/usr/local/bin/system786-ter-supervisor`-dur. `cosmic-session`,
  `cosmic-panel`, dock, wallpaper, desktop ikonları və XDG autostart tətbiqləri
  işə düşmür.
- **Bağlanmayan terminal:** `cosmic-term` başlıq sətri (headerbar) gizlədilib,
  `Ctrl+Shift+Q` / `Ctrl+Shift+W` bağlama qısa yolları söndürülüb, pəncərə
  ekranı tam doldurur (zero theme gaps, autotile). Proses öldürülsə və ya
  `exit` versə, supervisor `cosmic-term --no-daemon`-i yenidən başladır.
- **Əmrlə tətbiqlər:** Firefox AppImage quraşdırılıb, heç vaxt avtomatik
  başlamır; terminalda `firefox` ilə işə salınır. Xwayland aktivdir
  (`DISPLAY=:1`), `xterm` və digər X11/Wayland tətbiqləri əmrlə açılır.
- **Quraşdırıcı:** `system786-install` CLI və `system786-installer-gui` mövcuddur,
  lakin live ISO-da avtomatik açılmır. MOTD-da əsas əmrlər göstərilir:
  ```text
  firefox                    launch Firefox
  xterm                      launch an X11 terminal via Xwayland
  cosmic-term                open another COSMIC Terminal window
  system786-install --list   disk installer (command line)
  ```
- **Giriş:** `cosmic-greeter` saxlanılır; live ISO parolu `live` / istifadəçi
  `live`-dir (tam desktop ilə eyni hesab qaydası).

## Real kompüterdə boot, GPU və oyunlar

1. **ISO-nu yaz:** `build/system786.iso`-nu Ventoy ilə USB-yə at və ya `dd` ilə
   USB-yə yaz (`sudo dd if=build/system786.iso of=/dev/sdX bs=4M status=progress`).
   BIOS və UEFI boot dəstəklənir; UEFI-də **Secure Boot söndürülməlidir**.
2. **SSD-yə quraşdır (tövsiyə olunur):** live sistem açılanda **system786
   Quraşdırıcı** pəncərəsi avtomatik gəlir (tətbiq menyusunda da var). Hədəf
   SSD/HDD-ni seçin, məlumatların silinəcəyini təsdiqləyin və **SSD-yə
   quraşdır** düyməsini basın. Quraşdırıcı diski GPT ilə bölür (1 MiB BIOS boot
   + 512 MiB EFI FAT32 + qalan hissə ext4 `system786` + `/swapfile`), rootfs-i
   açıb köçürür, kernel + initramfs yaradır, fstab-ı UUID-lərlə yazır və GRUB-u
   həm BIOS, həm də UEFI üçün quraşdırır (`EFI/system786` və fallback
   `EFI/BOOT/BOOTX64.EFI`). Yeni `live` parolu təyin edilir (verilməzsə təsadüfi
   yaradılıb jurnalda göstərilir), `root` kilidlənir. Sonra **Yenidən başlat**
   düyməsini basıb USB-ni çıxarın — sistem SSD-dən işləyəcək. Terminaldan da
   mümkündür: `sudo system786-install --disk /dev/nvme0n1` (və ya `--list`).
   LUKS2 ilə şifrələmə: `--encrypt` (ayrıca `/boot`, parol `--luks-password`
   və ya təsadüfi). Hədəf disk **tam formatlanır**, live USB-nin öz diski qorunur.
3. **Qrafika:** sistem açılışda AMD (`amdgpu`/`radeon`), NVIDIA (`nouveau`) və
   Intel (`i915`/`xe`) üçün uyğun drayveri və firmware-i avtomatik yükləyir.
   NVIDIA üçün açıq mənbə `nouveau` + rəsmi firmware daxildir (proprietary
   `nvidia-driver` paketi quraşdırılmayıb). Monitor/audio ilkin olaraq
   `simpledrm`/`snd_hda_intel` ilə işləyir, sonra GPU drayveri öz üzərinə götürür.
4. **Persistence (yalnız live rejim üçün, istəyə bağlı):** əgər SSD-yə
   quraşdırma etmirsinizsə, USB-də və ya başqa diskdə boş bölmə yaradıb
   `mkfs.ext4 -L sys786-persist /dev/sdXn` ilə formatlayın. Live sistem bu
   bölməni overlay upper layer kimi istifadə edəcək; Steam oyunları,
   Lutris/Wine prefix-ləri və parametrlər rebootdan sonra qalır. Belə bölmə
   olmasa 50% RAM overlay işləyir və dəyişikliklər rebootda silinir.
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
├── rootfs/            userland izahatı (rootfs/full, rootfs/ter git-ignored)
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
make rootfs      # Ubuntu noble + Pop!_OS COSMIC + GPU/firmware + gaming/QR + installer → rootfs/full (vista)
make rootfs-ter  # eyni baza ilə terminal-only system786 ter → rootfs/ter
make disk        # rootfs/full → build/system786.img (ext4, default 20G; SIZE=32G make disk)
make iso         # rootfs/full → build/system786.iso (BIOS + UEFI live ISO, vista)
make iso-ter     # rootfs/ter → build/system786-ter.iso (BIOS + UEFI live ISO, ter)
```

`make rootfs` əvvəl `make kernel` tələb edir ki, `build/kernel-modules`
içindəki drayver modulları (amdgpu, radeon, nouveau, xe, uvcvideo, WiFi, ...)
`rootfs/full/lib/modules`-ə köçürülsün. Köhnə rootfs-i yeniləmək üçün sadəcə
`make rootfs` işlətmək kifayətdir: o, əskik oyun/kamera paketlərini və
modulları əlavə edir. `make check-scripts` bütün `.sh` fayllarında
`chmod +x` / `chmod -x` əmrlərini qadağan edir (`install -m 0755` və ya
`chmod 0755` istifadə olunur).

## İşə salma

```bash
make run-min   # kernel + initramfs (serial konsol)
make run       # kernel + disk image, COSMIC + Firefox (GUI, emulyasiya olunmuş HDA audio)
```

ISO-dan:

```bash
qemu-system-x86_64 -enable-kvm -cpu host -cdrom build/system786.iso -boot d -m 2G
qemu-system-x86_64 -enable-kvm -cpu host -cdrom build/system786-ter.iso -boot d -m 2G
```

`system786-ter.iso` faylı barədə: ISO daxilində rootfs yolu yenə
`/system786/rootfs.squashfs`-dir, ona görə live init və installer dəyişməz
işləyir; yalnız host tərəfdə ayrıca `build/ter-rootfs.squashfs`,
`build/ter-live-initramfs.cpio.gz`, `build/ter-iso-tree` və
`build/system786-ter.iso` yolları istifadə olunur.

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
