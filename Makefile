# system786
#
# Linux əsaslı hobbî OS: öz qurduğumuz Linux kernel + Ubuntu noble userland
# + COSMIC (Wayland) + Firefox AppImage. Bütün quruluş sudo-suz (user namespace) aparılır.

SHELL := /bin/bash
S360  := $(CURDIR)
BUILD := $(S360)/build
KSRC  := $(S360)/kernel/src
KOUT  := $(KSRC)/arch/x86/boot/bzImage

.PHONY: all kernel initramfs appimage rootfs iso iso-split iso-join disk run run-min clean distclean

all: kernel initramfs appimage

## Kernel ---------------------------------------------------------------
# Kernel image + loadable modules (real-hardware drivers need to load after
# switch_root so they can read /lib/firmware from the rootfs).
KERNEL_MODULES := $(BUILD)/kernel-modules

kernel:
	cd $(KSRC) && source $(S360)/scripts/kernel-env.sh && make -j$$(nproc) bzImage modules
	rm -rf $(KERNEL_MODULES)
	cd $(KSRC) && source $(S360)/scripts/kernel-env.sh && make INSTALL_MOD_STRIP=1 INSTALL_MOD_PATH=$(KERNEL_MODULES) modules_install
	rm -f $(KERNEL_MODULES)/lib/modules/*/build $(KERNEL_MODULES)/lib/modules/*/source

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

## Split the ISO for GitHub releases (2 GB per-file limit) ---------------
ISO_BASE ?= system786-v0.30.0
iso-split:
	cd $(BUILD) && rm -f $(ISO_BASE).z* $(ISO_BASE).zip $(ISO_BASE)-full.zip && \
	zip -s 1900m $(ISO_BASE).zip system786.iso && \
	sha256sum system786.iso > $(ISO_BASE).sha256 && ls -lh $(ISO_BASE).z* $(ISO_BASE).zip

## Reassemble the ISO from the split parts -------------------------------
iso-join:
	$(S360)/scripts/join-iso.sh $(ISO_BASE) $(BUILD)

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
