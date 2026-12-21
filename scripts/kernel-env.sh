# system786 build environment (no sudo needed)
# Toolchain debs extracted locally under toolchain/root
S360="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$S360/toolchain/bin:$S360/toolchain/root/usr/bin:$PATH"
export LD_LIBRARY_PATH="$S360/toolchain/root/usr/lib/x86_64-linux-gnu${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export BISON_PKGDATADIR="$S360/toolchain/root/usr/share/bison"
export M4="$S360/toolchain/root/usr/bin/m4"
export HOSTCFLAGS="-I$S360/toolchain/root/usr/include"
export HOSTLDFLAGS="-L$S360/toolchain/lib"
export MAKEFLAGS="-j$(nproc)"
