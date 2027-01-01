#!/bin/sh
# Rebuild Tesla-Advanced-Set (CarWith) port + btd pairing guard for
# Tesla Model 3/Y Intel Atom MCU2, firmware customer-2026.26.300.12.
# Self-contained: uses ./tools/zig and ./deps next to this script.
set -eu
ROOT="$(cd "$(dirname "$0")" && pwd)"
export ZIG="$ROOT/tools/zigpkg/ziglang/zig"
if [ ! -x "$ZIG" ] || [ ! -d "$ROOT/deps/sdk/usr/include" ]; then
    echo "ERROR: local toolchain/deps missing." >&2
    echo "  Need $ZIG and $ROOT/deps (see README '从源码重建')." >&2
    echo "  The verified package in dist/ can be deployed directly without rebuilding." >&2
    exit 1
fi
export CARWITH_SDK_INCLUDE="$ROOT/deps/sdk/usr/include"
export CARWITH_QT4_INCLUDE="$ROOT/deps/qt4/usr/include/qt4"
export CARWITH_SYSLIB_DIR="$ROOT/deps/syslibs/usr/lib"
export CARWITH_ICCOA_DIR="$ROOT/src/third_party/touareg-iccoa"
cd "$ROOT/src"
python3 build_stage4.py
SHA=$(shasum -a 256 build/carwith-stage4-0.1.0.tar.gz | awk '{print $1}')
cp build/carwith-stage4-0.1.0.tar.gz "$ROOT/dist/carwith-stage4-0.1.0-2026.26.300.tar.gz"
printf '%s  carwith-stage4-0.1.0-2026.26.300.tar.gz\n' "$SHA" > "$ROOT/dist/carwith-stage4-0.1.0-2026.26.300.tar.gz.sha256"
echo "SHA256: $SHA"
echo "READY: $ROOT/dist/carwith-stage4-0.1.0-2026.26.300.tar.gz"
