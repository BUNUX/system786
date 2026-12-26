# LUKS köməkçisi

`cryptsetup` ilə şifrəli (LUKS) konteyner faylı idarə edir.

```bash
# 2 GB şifrəli konteyner yarat (parol soruşacaq)
./luks-helper.sh create /root/data.luks 2048

# aç → /dev/mapper/luksdata
./luks-helper.sh open /root/data.luks

# (açılandan sonra) ext4 fayl sistemi yarat və lazım olsa mount et
mkfs.ext4 /dev/mapper/luksdata
mkdir -p /mnt/data && mount /dev/mapper/luksdata /mnt/data

# bağla
umount /mnt/data
./luks-helper.sh close
```

Qeyd: bu, tam disk şifrələmə (root üçün) deyil; şifrəli məlumat konteyneridir.
Root fayl sistemini şifrələmək üçün install mərhələsində cryptsetup + initramfs
qurulması lazımdır.
