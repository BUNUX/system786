# system786 əlavələri

Bu qovluqdakı əlavələr istənilən vaxt silinə bilər.

| Nə | Yer | Silmək üçün |
| --- | --- | --- |
| cargoz GUI | `/opt/cargoz-gui/` | `/opt/cargoz-gui/uninstall.sh` |
| LUKS köməkçisi | `/opt/system786/luks/` | `rm -rf /opt/system786/luks` |
| 7zip | sistem paketi | `apt remove 7zip` |
| LibreOffice | sistem paketi | `apt remove libreoffice-*` |
| Java (OpenJDK 21) | sistem paketi | `apt remove openjdk-21-jdk` |
| Rust | sistem paketi | `apt remove rustc cargo` |
| Bluetooth | sistem paketi | `apt remove blueman bluez` |

## cargoz GUI

`.cargoz` paketlərini seçib işə salmaq / qurmaq / manifest göstərmək / açmaq üçün
zenity dialoqları. CLI: `/usr/local/bin/cargoz`.

## LUKS

`/opt/system786/luks/luks-helper.sh` ilə şifrəli konteyner yaratmaq/açmaq:
hazırlıq üçün bax [`luks/README.md`](luks/README.md).
