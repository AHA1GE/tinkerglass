#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-or-later
# Builds the research hook image that carries IQP_FMT_IQ8X1 (the one-antenna 8-bit I/Q stream
# hdzcap records), as a separate image: the shipped image is full.
#
#   ./build-hook.sh [OUTDIR]        -> OUTDIR/radio_hook_iq8.bin
#
# -Os, not the shipped image's -O2: with -O2 the image overflows its 24 KiB region by 392 bytes
# (NDK r27c), with -Os it is 19,844 bytes and has room. The packer's speed at -Os is not measured
# yet: time it with CMD_PACK_BENCH before trusting a long capture.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../../../.." && pwd)"
OUT="${1:-$HERE/out}"
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"

NDK="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-$HOME/android-ndk}}"
BIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
if [ ! -x "$BIN/clang" ]; then
  echo "no NDK clang at $BIN (set ANDROID_NDK_HOME)" >&2
  exit 1
fi

"$BIN/clang" --target=armv7em-none-eabi -mcpu=cortex-m7 -mthumb -mfloat-abi=soft -Os \
  -ffreestanding -fno-builtin -nostdlib -std=gnu11 -DHOOK_IQ8 \
  -I"$ROOT/mods/analog/view" \
  -Wl,-T,"$ROOT/mods/analog/hook/hook.ld" -Wl,--oformat=binary \
  -o "$OUT/radio_hook_iq8.bin" "$ROOT/mods/analog/hook/hook.c"
echo "built $OUT/radio_hook_iq8.bin ($(stat -c%s "$OUT/radio_hook_iq8.bin") bytes)"
