#!/bin/bash
# Apply tracked kernel source patches to kernel/src before building.
set -euo pipefail
S360="$(cd "$(dirname "$0")/.." && pwd)"
KSRC="$S360/kernel/src"
PATCH_DIR="$S360/kernel/patches"

[ -d "$KSRC" ] || { echo "kernel/src yoxdur (linux-7.4.tar.xz-i açın)" >&2; exit 1; }
[ -d "$PATCH_DIR" ] || exit 0

for patch in "$PATCH_DIR"/*.patch; do
  [ -f "$patch" ] || continue
  if patch -d "$KSRC" -p1 -R --dry-run -s < "$patch" >/dev/null 2>&1; then
    echo "kernel patch artıq tətbiq olunub: $(basename "$patch")"
  elif patch -d "$KSRC" -p1 --dry-run -s < "$patch" >/dev/null 2>&1; then
    echo "kernel patch tətbiq olunur: $(basename "$patch")"
    patch -d "$KSRC" -p1 -N -s < "$patch"
  else
    echo "XƏTA: kernel patch tətbiq edilə bilmədi: $patch" >&2
    exit 1
  fi
done
