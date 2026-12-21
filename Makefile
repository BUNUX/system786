# system360
#
# Linux əsaslı hobbî OS: öz qurduğumuz Linux kernel + Ubuntu noble userland
# + Firefox AppImage. Bütün quruluş sudo-suz (user namespace) aparılır.

SHELL := /bin/bash
S360  := $(CURDIR)
BUILD := $(S360)/build
KSRC  := $(S360)/kernel/src
KOUT  := $(KSRC)/arch/x86/boot/bzImage

.PHONY: all kernel initramfs appimage rootfs disk run run-min clean distclean

all: kernel initramfs appimage

## Kernel ---------------------------------------------------------------
kernel:
	cd $(KSRC) && source $(S360)/scripts/kernel-env.sh && make -j$$(nproc) bzImage

## Minimal initramfs ----------------------------------------------------
initramfs:
	$(S360)/scripts/mk-initramfs.sh

## Firefox AppImage -----------------------------------------------------
appimage:
	cd $(S360)/appimage && ARCH=x86_64 ./squashfs-root/AppRun --no-appstream Firefox.AppDir Firefox.AppImage

## Ubuntu noble userland (unshare, sudo-suz) ----------------------------
rootfs:
	$(S360)/scripts/mk-rootfs.sh

## Bootable ISO ----------------------------------------------------------
iso:
	$(S360)/scripts/mk-iso.sh

## Bootable ext4 disk image --------------------------------------------
disk: rootfs
	$(S360)/scripts/mk-disk.sh

## Run QEMU -------------------------------------------------------------
run-min:
	$(S360)/scripts/run-qemu.sh minimal

run:
	$(S360)/scripts/run-qemu.sh full

clean:
	rm -rf $(BUILD)/*

distclean: clean
	rm -rf $(S360)/rootfs/full
