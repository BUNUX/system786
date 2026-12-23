#!/bin/bash
# Reassemble the ISO from split zip parts
# (BASE.z01, BASE.z02, ..., BASE.zip).
#
#   ./join-iso.sh [BASE_NAME] [DIR]
#   ./join-iso.sh system786-v0.30.0
#   ./join-iso.sh system786-v0.30.0 ~/Downloads
#
# The ISO is verified against BASE.sha256 when that file is present.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
BASE="${1:-system786-v0.30.0}"
DIR="${2:-$HERE}"
ISO_NAME="${ISO_NAME:-system786.iso}"

cd "$DIR"
[ -f "$BASE.zip" ] || { echo "missing: $DIR/$BASE.zip"; exit 1; }

first=$(ls "$BASE".z[0-9]* 2>/dev/null | head -1 | sed -E 's/.*\.z([0-9]+)$/\1/' || true)
if [ -n "$first" ] && [ "$first" != "01" ]; then
    echo "error: first part is not .z01 (found .z$first)"; exit 1
fi

echo "joining parts: $BASE"
rm -f "$BASE-full.zip"
zip -s 0 "$BASE.zip" --out "$BASE-full.zip" >/dev/null
unzip -o "$BASE-full.zip" >/dev/null
rm -f "$BASE-full.zip"

if [ -f "$BASE.sha256" ]; then
    sha256sum -c "$BASE.sha256"
else
    sha256sum "$ISO_NAME"
fi
ls -lh "$ISO_NAME"
