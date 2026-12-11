#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-or-later
# Builds the research hook image that carries IQP_FMT_IQ8X1 (the one-antenna 8-bit I/Q stream
# hdzcap records), as a separate image: the shipped image is full.
#
#   ./build-hook.sh [OUTDIR]        -> OUTDIR/radio_hook_iq8.bin
#
# KNOWN OPEN: it does not fit. With -DHOOK_IQ8 the link fails with
#   section '.text' will not fit in region 'HOOK_ITCM': overflowed by 392 bytes   (NDK r27c)
# because the shipped image already fills the 24 KiB region. Before this can run on the goggles,
# the image has to lose about 400 bytes somewhere (a format this research build does not need, or
# a smaller packer). Do not flash a hook that does not link.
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

"$BIN/clang" --target=armv7em-none-eabi -mcpu=cortex-m7 -mthumb -mfloat-abi=soft -O2 \
  -ffreestanding -fno-builtin -nostdlib -std=gnu11 -DHOOK_IQ8 \
  -I"$ROOT/mods/analog/view" \
  -Wl,-T,"$ROOT/mods/analog/hook/hook.ld" -Wl,--oformat=binary \
  -o "$OUT/radio_hook_iq8.bin" "$ROOT/mods/analog/hook/hook.c"
echo "built $OUT/radio_hook_iq8.bin ($(stat -c%s "$OUT/radio_hook_iq8.bin") bytes)"
