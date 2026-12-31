#!/bin/bash
# Reassemble the ISO from split zip parts
# (BASE.z01, BASE.z02, ..., BASE.zip).
#
#   ./join-iso.sh [BASE_NAME] [DIR]
#   ./join-iso.sh system786-v0.40.0
#   ./join-iso.sh system786-v0.40.0 ~/Downloads
#
# Uses 7-Zip when available, otherwise Python 3.  Info-ZIP's
# "zip -s 0" + unzip combination corrupts split archives.
#
# The ISO is verified against BASE.sha256 when that file is present.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
BASE="${1:-system786-v0.40.0}"
DIR="${2:-$HERE}"
ISO_NAME="${3:-${ISO_NAME:-system786.iso}}"

cd "$DIR"
[ -f "$BASE.zip" ] || { echo "missing: $DIR/$BASE.zip"; exit 1; }

first=$(ls "$BASE".z[0-9]* 2>/dev/null | sed -E 's/.*\.z([0-9]+)$/\1/' | sort -n | head -1 || true)
if [ -n "$first" ] && [ "$first" != "1" ] && [ "$first" != "01" ]; then
    echo "error: first part is not .z01 (found .z$first)"; exit 1
fi

echo "joining parts: $BASE"

SEVENZ=""
for cmd in 7z 7zz 7za; do
    if command -v "$cmd" >/dev/null 2>&1; then
        SEVENZ="$cmd"
        break
    fi
done

if [ -n "$SEVENZ" ]; then
    "$SEVENZ" x -y -bd "$BASE.zip" >/dev/null
elif command -v python3 >/dev/null 2>&1; then
    python3 - "$BASE" <<'PY'
import bisect
import os
import re
import struct
import sys
import zipfile

base = sys.argv[1]

zparts = sorted(
    (f for f in os.listdir(".") if re.fullmatch(re.escape(base) + r"\.z[0-9]+", f)),
    key=lambda f: int(f.rsplit(".z", 1)[1]),
)
expected = 1
for name in zparts:
    number = int(name.rsplit(".z", 1)[1])
    if number != expected:
        raise SystemExit("error: missing split part .z%02d" % expected)
    expected += 1

parts = zparts + [base + ".zip"]
sizes = [os.path.getsize(p) for p in parts]
cum = [0]
for size in sizes:
    cum.append(cum[-1] + size)
files = [open(p, "rb") for p in parts]


def read_orig(offset, size):
    """Read from the raw concatenation of all parts."""
    out = bytearray()
    while size > 0:
        if offset >= cum[-1]:
            raise EOFError("unexpected end of archive")
        idx = bisect.bisect_right(cum, offset) - 1
        pos = offset - cum[idx]
        take = min(size, sizes[idx] - pos)
        files[idx].seek(pos)
        chunk = files[idx].read(take)
        if not chunk:
            raise EOFError("unexpected end of archive")
        out += chunk
        offset += len(chunk)
        size -= len(chunk)
    return bytes(out)


# Strip the 4-byte spanning signature Info-ZIP writes at the start of .z01.
marker = 0
head = read_orig(0, 4)
if head == b"PK\x07\x08":
    marker = 4
elif head[:2] != b"PK":
    raise SystemExit("error: not a zip archive: %s.zip" % base)

total_orig = cum[-1]
total_virtual = total_orig - marker
last_start = cum[-2] if len(parts) > 1 else 0

# Locate the end-of-central-directory record in the last part.
last_off = total_orig - min(sizes[-1], 65557)
tail = read_orig(last_off, total_orig - last_off)
eocd_rel = -1
for i in range(len(tail) - 22, -1, -1):
    if tail[i:i + 4] == b"PK\x05\x06":
        comment_len = int.from_bytes(tail[i + 20:i + 22], "little")
        if i + 22 + comment_len == len(tail):
            eocd_rel = i
            break
if eocd_rel < 0:
    raise SystemExit("error: end-of-central-directory record not found")
eocd_abs = last_off + eocd_rel
eocd = bytearray(read_orig(eocd_abs, len(tail) - eocd_rel))
if eocd[:4] != b"PK\x05\x06":
    raise SystemExit("error: bad EOCD signature")

disk_num, cd_disk, n_disk, n_total, cd_size, cd_off, comment_len = (
    struct.unpack_from("<4H2IH", eocd, 4)
)

# Optional Zip64 end-of-central-directory record + locator.
have_zip64 = False
locator = None
z64 = None
locator_abs = eocd_abs - 20
if locator_abs > 0 and read_orig(locator_abs, 4) == b"PK\x06\x07":
    locator = bytearray(read_orig(locator_abs, 20))
    z64_off_rel = struct.unpack_from("<Q", locator, 8)[0]
    z64_abs = last_start + z64_off_rel
    if read_orig(z64_abs, 4) == b"PK\x06\x06":
        z64_size = 12 + struct.unpack_from("<Q", read_orig(z64_abs + 4, 8), 0)[0]
        z64 = bytearray(read_orig(z64_abs, z64_size))
        cd_size = struct.unpack_from("<Q", z64, 40)[0]
        cd_off = struct.unpack_from("<Q", z64, 48)[0]
        have_zip64 = True

# Central directory offsets are relative to the (last) split disk.
cd_abs = last_start + cd_off
cd = bytearray(read_orig(cd_abs, cd_size))

# Rewrite central directory entries for a single-disk archive.
pos = 0
while pos < len(cd):
    if cd[pos:pos + 4] != b"PK\x01\x02":
        raise SystemExit("error: bad central directory signature")
    fnlen, exlen, cmlen = struct.unpack_from("<HHH", cd, pos + 28)
    disk_start = struct.unpack_from("<H", cd, pos + 34)[0]
    off32 = struct.unpack_from("<I", cd, pos + 42)[0]
    if disk_start >= len(parts):
        raise SystemExit("error: invalid disk number in central directory")
    disk_start_orig = cum[disk_start]

    # Locate the Zip64 extra-field slots for local offset / disk number.
    ex_pos = pos + 46 + fnlen
    ex_end = ex_pos + exlen
    zip64_off_slot = None
    zip64_disk_slot = None
    while ex_pos + 4 <= ex_end:
        hid, hsz = struct.unpack_from("<HH", cd, ex_pos)
        data_pos = ex_pos + 4
        if hid == 0x0001 and data_pos + hsz <= ex_end:
            p = data_pos
            if struct.unpack_from("<I", cd, pos + 24)[0] == 0xffffffff:
                p += 8
            if struct.unpack_from("<I", cd, pos + 20)[0] == 0xffffffff:
                p += 8
            if off32 == 0xffffffff and p + 8 <= data_pos + hsz:
                zip64_off_slot = p
                p += 8
            if p + 4 <= data_pos + hsz:
                zip64_disk_slot = p
        ex_pos = data_pos + hsz

    if off32 == 0xffffffff:
        if zip64_off_slot is None:
            raise SystemExit("error: missing Zip64 local header offset")
        stored = struct.unpack_from("<Q", cd, zip64_off_slot)[0]
    else:
        stored = off32
    virtual_off = disk_start_orig + stored - marker
    if virtual_off < 0:
        raise SystemExit("error: invalid local header offset")

    struct.pack_into("<H", cd, pos + 34, 0)
    if zip64_disk_slot is not None:
        struct.pack_into("<I", cd, zip64_disk_slot, 0)
    if virtual_off <= 0xffffffff:
        struct.pack_into("<I", cd, pos + 42, virtual_off)
        if zip64_off_slot is not None:
            struct.pack_into("<Q", cd, zip64_off_slot, virtual_off)
    else:
        if zip64_off_slot is None:
            raise SystemExit("error: archive offset exceeds 32-bit range")
        struct.pack_into("<I", cd, pos + 42, 0xffffffff)
        struct.pack_into("<Q", cd, zip64_off_slot, virtual_off)
    pos += 46 + fnlen + exlen + cmlen
if pos != len(cd):
    raise SystemExit("error: malformed central directory")

virtual_cd_abs = cd_abs - marker
tail_parts = [bytes(cd)]

if have_zip64:
    virtual_z64_abs = z64_abs - marker
    struct.pack_into("<IQ", locator, 4, 0, virtual_z64_abs)
    struct.pack_into("<I", locator, 16, 1)
    struct.pack_into("<II", z64, 16, 0, 0)
    struct.pack_into("<Q", z64, 48, virtual_cd_abs)
    tail_parts.append(bytes(z64))
    tail_parts.append(bytes(locator))

struct.pack_into("<HH", eocd, 4, 0, 0)
struct.pack_into("<I", eocd, 16, virtual_cd_abs if virtual_cd_abs <= 0xffffffff else 0xffffffff)
struct.pack_into("<I", eocd, 12, cd_size if cd_size <= 0xffffffff else 0xffffffff)
tail_parts.append(bytes(eocd))
tail_bytes = b"".join(tail_parts)

if virtual_cd_abs + len(tail_bytes) != total_virtual:
    raise SystemExit("error: archive layout mismatch")


class PatchedArchive:
    """Seekable view of the split parts as one repaired single-file zip."""

    def __init__(self):
        self.pos = 0
        self.data_len = virtual_cd_abs

    def seekable(self):
        return True

    def readable(self):
        return True

    def tell(self):
        return self.pos

    def seek(self, offset, whence=0):
        if whence == 0:
            self.pos = offset
        elif whence == 1:
            self.pos += offset
        elif whence == 2:
            self.pos = total_virtual + offset
        else:
            raise ValueError("invalid whence")
        if self.pos < 0:
            raise ValueError("negative seek position")
        return self.pos

    def _read_at(self, offset, size):
        out = bytearray()
        while size > 0 and offset < total_virtual:
            if offset >= self.data_len:
                p = offset - self.data_len
                take = min(size, len(tail_bytes) - p)
                out += tail_bytes[p:p + take]
                offset += take
                size -= take
                continue
            take = min(size, self.data_len - offset)
            orig = offset + marker
            while take > 0:
                idx = bisect.bisect_right(cum, orig) - 1
                p = orig - cum[idx]
                chunk_len = min(take, sizes[idx] - p)
                files[idx].seek(p)
                chunk = files[idx].read(chunk_len)
                if not chunk:
                    raise EOFError("unexpected end of archive")
                out += chunk
                orig += len(chunk)
                offset += len(chunk)
                take -= len(chunk)
                size -= len(chunk)
        return bytes(out)

    def read(self, size=-1):
        if size is None or size < 0:
            size = total_virtual - self.pos
        data = self._read_at(self.pos, size)
        self.pos += len(data)
        return data

    def close(self):
        pass


with zipfile.ZipFile(PatchedArchive()) as zf:
    for info in zf.infolist():
        dest = zf.extract(info, ".")
        mode = (info.external_attr >> 16) & 0o7777
        if mode:
            try:
                os.chmod(dest, mode)
            except OSError:
                pass
PY
else
    echo "error: 7z (p7zip-full) or python3 is required to join split archives" >&2
    exit 1
fi

if [ -f "$BASE.sha256" ]; then
    sha256sum -c "$BASE.sha256"
else
    sha256sum "$ISO_NAME"
fi
ls -lh "$ISO_NAME"
