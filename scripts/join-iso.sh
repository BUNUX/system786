#!/bin/bash
# Join the split zip parts (system786-vXXX.z01, z02, ..., .zip) back into
# a single ISO.
#
#   join-iso.sh [BASE_NAME] [DIR]
#   join-iso.sh system786-v020 build
set -euo pipefail
S360="$(cd "$(dirname "$0")/.." && pwd)"
BASE="${1:-system786-v020}"
DIR="${2:-$S360/build}"
ISO_NAME="${ISO_NAME:-system786.iso}"

cd "$DIR"
[ -f "$BASE.zip" ] || { echo "tapılmadı: $DIR/$BASE.zip"; exit 1; }

# All parts must be present: .z01 .z02 ... .zip
first=$(ls "$BASE".z* 2>/dev/null | head -1 | sed -E 's/.*\.z([0-9]+)$/\1/')
if [ -n "$first" ] && [ "$first" != "01" ]; then
    echo "xəta: ilk hissə .z01 deyil (.z$first)"; exit 1
fi

echo "hissələr birləşdirilir: $BASE"
rm -f "$BASE-full.zip"
zip -s 0 "$BASE.zip" --out "$BASE-full.zip" >/dev/null
unzip -o "$BASE-full.zip" >/dev/null
rm -f "$BASE-full.zip"

# Verify checksum if a .sha256 file is shipped next to the parts
if [ -f "$BASE.sha256" ]; then
    sha256sum -c "$BASE.sha256"
else
    sha256sum "$ISO_NAME"
fi
ls -lh "$ISO_NAME"
