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

Quruluşdan sonra `ld.so.preload` və shim rootfs-dən silinir.

## Profillər

- **minimal** (`rootfs/minimal`) — busybox initramfs; kernel/serial testi üçün.
- **full** (`rootfs/full`) — Ubuntu noble userland, Xorg + Openbox + Firefox
  AppImage; `system786.img` ext4 disk image kimi yığılır.

## Disk image sahibliyi

`mke2fs -d rootfs/full` host-da bütün faylları uid 1000 kimi görür.
Ona görə `unshare -Ur` daxilində işlədilir: həmin namespace-də uid 1000
**root** kimi görünür və image-də fayllar düzgün `root:root` olur.
