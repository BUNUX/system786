# appimage/

Recipes and licenses for the AppImages shipped with system786.

| App | Recipe | License |
| --- | --- | --- |
| Firefox | official Mozilla binary, repackaged | MPL-2.0 (`MPL-2.0.txt`) |
| isokotrakk2 | `isokotrakk2.AppDir/` (COSMIC Text Editor front-end) | MIT (project) |

Built AppImages (`*.AppImage`, `*.appimage`) are git-ignored; they are
produced by the build scripts and shipped inside the ISO.

To build isokotrakk2:

```bash
cd appimage
ARCH=x86_64 ./squashfs-root/AppRun --no-appstream \
  isokotrakk2.AppDir isokotrakk2.appimage
```
