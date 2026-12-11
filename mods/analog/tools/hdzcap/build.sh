#!/bin/bash
# SPDX-License-Identifier: AGPL-3.0-or-later
# Builds hdzcap for the goggles (arm64, Android API 28) with the Android NDK.
# The mod's own build (`./tg dev build --only=analog`) does not compile this folder.
#
#   ./build.sh [OUTDIR]        -> OUTDIR/hdzcap   (default OUTDIR: ./out)
#
# Needs the NDK (ANDROID_NDK_HOME, ANDROID_NDK_ROOT, or ~/android-ndk).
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

"$BIN/clang" --target=aarch64-linux-android28 -O2 -std=gnu11 -fPIE -pie \
  -Wall -Wextra -Wno-unused-parameter \
  -I"$ROOT/mods/analog/view" -I"$ROOT/device/sdk" \
  -o "$OUT/hdzcap" "$HERE/cap.c" "$ROOT/mods/analog/view/radio.c" \
  -ldl -lm
echo "built $OUT/hdzcap"

# The hook image that carries IQP_FMT_IQ8X1 does not fit today: see build-hook.sh.
