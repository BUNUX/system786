# rootfs/

The full userland (`rootfs/full/`) is **generated** by
[`scripts/mk-rootfs.sh`](../scripts/mk-rootfs.sh) and is git-ignored.

- Base: Ubuntu noble (amd64), built with `mmdebstrap` in a user namespace
  (no sudo required).
- Desktop: Xorg + XFCE; WiFi via NetworkManager; Firefox and isokotrakk2
  AppImages.
- The disk image `build/system360.img` is created from it with
  `scripts/mk-disk.sh`.

Init scripts that belong to this project live in `src/init/`.
