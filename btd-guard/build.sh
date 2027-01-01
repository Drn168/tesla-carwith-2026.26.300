#!/bin/sh
# Standalone build of btd_pairing_guard (x86_64-linux-gnu.2.38, goldmont, no AVX)
set -eu
D="$(cd "$(dirname "$0")" && pwd)"
ZIG="${ZIG:-$D/../tools/zigpkg/ziglang/zig}"
"$ZIG" cc -target x86_64-linux-gnu.2.38 -march=goldmont -mno-avx -mno-avx2 -O2 -std=gnu11 \
    -o "$D/btd_pairing_guard" "$D/btd_pairing_guard.c"
echo "BUILT: $D/btd_pairing_guard"
