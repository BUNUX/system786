# rootfs/

The full userland (`rootfs/full/`) is **generated** by
[`scripts/mk-rootfs.sh`](../scripts/mk-rootfs.sh) and is git-ignored.

- Base: Ubuntu noble (amd64) + Pop!_OS `release` repo (COSMIC packages),
  built with `mmdebstrap` in a user namespace (no sudo required).
- Graphics: Pop!_OS Mesa 26.1.6 + `libvulkan1` 1.3.280; `WGPU_BACKEND=gl` is
  set in `/etc/environment` so COSMIC/iced apps use OpenGL instead of llvmpipe
  Vulkan (which lacks `shaderFloat16` in VMs).
- Desktop: COSMIC (Wayland) with `cosmic-greeter` login screen; runtime
  accounts `live` (UID 1000, admin, password `live`) and `root` (password
  `root`, selectable in the greeter via *Enter name manually...*).
  Log out to switch accounts; `live` can change its password from COSMIC
  Settings → System & accounts → Users.
- Audio: PipeWire + WirePlumber + `pipewire-pulse`, enabled for both `live`
  and `root` sessions; kernel HDA/HDMI and USB audio drivers are enabled.
- Networking: WiFi via NetworkManager; Firefox and isokotrakk2 AppImages start
  from system XDG autostart; system786 wallpaper (`system786.png`) is applied
  to system, `root` and `live` COSMIC background configs.
- The disk image `build/system786.img` is created from it with
  `scripts/mk-disk.sh`, which fixes `/home/live` ownership to uid/gid 1000.

Init scripts that belong to this project live in `src/init/`.
