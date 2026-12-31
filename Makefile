# system786
#
# Linux əsaslı hobbî OS: öz qurduğumuz Linux kernel + Ubuntu noble userland
# + COSMIC (Wayland) + Firefox AppImage. Bütün quruluş sudo-suz (user namespace) aparılır.

SHELL := /bin/bash
S360  := $(CURDIR)
BUILD := $(S360)/build
KSRC  := $(S360)/kernel/src
KOUT  := $(KSRC)/arch/x86/boot/bzImage

.PHONY: all check-scripts kernel initramfs appimage rootfs rootfs-ter iso iso-ter iso-split iso-join disk run run-min clean distclean

all: check-scripts kernel initramfs appimage

## Repository guard: no .sh file may contain `chmod +x` / `chmod -x` -------
check-scripts:
	@mapfile -t files < <(find "$(S360)" -type f -name '*.sh' \
		-not -path '*/kernel/src/*' -not -path '*/rootfs/full/*' \
		-not -path '*/rootfs/ter/*' \
		-not -path '*/build/*' -not -path '*/toolchain/*' \
		-not -path '*/appimage/*' -not -path '*/microbe_evo/*' \
		-not -path '*/.git/*'); \
	if [ "$${#files[@]}" -gt 0 ] && grep -nHE '^[[:space:]]*[^#]*chmod[[:space:]]+[^#]*([+-][ugoa]*[rwxXst]*[xX]|[=][ugoa]*[rwxXst]*[xX]|,[ugoa]*[rwxXst]*[xX])' "$${files[@]}"; then \
		echo "XƏTA: .sh fayllarında 'chmod +x' / 'chmod -x' qadağandır — 'install -m 0755' və ya 'chmod 0755' istifadə edin." >&2; \
		exit 1; \
	fi

## Kernel ---------------------------------------------------------------
# Kernel image + loadable modules (real-hardware drivers need to load after
# switch_root so they can read /lib/firmware from the rootfs).
KERNEL_MODULES := $(BUILD)/kernel-modules

kernel: check-scripts
	bash $(S360)/scripts/kernel-patch.sh
	cd $(KSRC) && source $(S360)/scripts/kernel-env.sh && make -j$$(nproc) bzImage modules
	rm -rf $(KERNEL_MODULES)
	cd $(KSRC) && source $(S360)/scripts/kernel-env.sh && make INSTALL_MOD_STRIP=1 INSTALL_MOD_PATH=$(KERNEL_MODULES) modules_install
	rm -f $(KERNEL_MODULES)/lib/modules/*/build $(KERNEL_MODULES)/lib/modules/*/source

## Minimal initramfs ----------------------------------------------------
initramfs: check-scripts
	$(S360)/scripts/mk-initramfs.sh

## Firefox AppImage -----------------------------------------------------
appimage:
	cd $(S360)/appimage && ARCH=x86_64 ./squashfs-root/AppRun --no-appstream Firefox.AppDir Firefox.AppImage

## Ubuntu noble userland (unshare, sudo-suz) ----------------------------
rootfs: check-scripts
	$(S360)/scripts/mk-rootfs.sh full

## Terminal-only variant: system786 ter (separate rootfs/ter) ------------
rootfs-ter: check-scripts
	$(S360)/scripts/mk-rootfs.sh ter

## Bootable ISO ----------------------------------------------------------
iso: check-scripts
	$(S360)/scripts/mk-iso.sh full

## Terminal-only bootable ISO (system786 ter) -----------------------------
iso-ter: check-scripts
	$(S360)/scripts/mk-iso.sh ter

## Split the ISO for GitHub releases (2 GB per-file limit) ---------------
ISO_BASE ?= system786-v0.40.0
ISO_FILE ?= system786.iso
ISO_NAME ?= $(ISO_FILE)
iso-split:
	cd $(BUILD) && rm -f $(ISO_BASE).z* $(ISO_BASE).zip $(ISO_BASE)-full.zip && \
		zip -s 1900m $(ISO_BASE).zip $(ISO_FILE) && \
		sha256sum $(ISO_FILE) > $(ISO_BASE).sha256 && ls -lh $(ISO_BASE).z* $(ISO_BASE).zip

## Reassemble the ISO from the split parts -------------------------------
iso-join:
	$(S360)/scripts/join-iso.sh $(ISO_BASE) $(BUILD) $(ISO_NAME)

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
	rm -rf $(S360)/rootfs/full $(S360)/rootfs/ter
