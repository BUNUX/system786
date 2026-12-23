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

## Profillər

- **minimal** (`rootfs/minimal`) — busybox initramfs; kernel/serial testi üçün.
- **full** (`rootfs/full`) — Ubuntu noble userland + Pop!_OS COSMIC Wayland
  masaüstü + PipeWire audio + Firefox AppImage; `system786.img` ext4 disk image
  kimi yığılır.

## Disk image sahibliyi

`mke2fs -d rootfs/full` host-da bütün faylları uid 1000 kimi görür.
Ona görə `unshare -Ur` daxilində işlədilir: həmin namespace-də uid 1000
**root** kimi görünür və image-də fayllar düzgün `root:root` olur. Tək ID
xəritələməsi səbəbindən `/home/live` də `root:root` kimi düşə bilər; buna görə
`scripts/mk-disk.sh` `debugfs set_inode_field` ilə `/home/live` altındakı bütün
inode-ların uid/gid-ni 1000 edir.
