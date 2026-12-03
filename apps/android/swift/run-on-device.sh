#!/usr/bin/env bash
# Runs a cross-compiled Swift executable on the connected Android device (or emulator).
#   apps/android/swift/run-on-device.sh <binary> [--push <local path>]... [-- args...]
set -euo pipefail

DIR=/data/local/tmp/shuin
NDK="${ANDROID_NDK_HOME:-$(ls -d "$HOME"/Library/Android/sdk/ndk/30.* | sort -V | tail -1)}"
BIN="$1"
shift
adb shell mkdir -p "$DIR"
while [ $# -gt 0 ] && [ "$1" = "--push" ]; do
    adb push -q "$2" "$DIR/"
    shift 2
done
[ "${1:-}" = "--" ] && shift
adb push -q "$NDK/toolchains/llvm/prebuilt/darwin-x86_64/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so" "$DIR/"
adb push -q "$BIN" "$DIR/"
adb shell "cd $DIR && chmod +x $(basename "$BIN") && LD_LIBRARY_PATH=$DIR ./$(basename "$BIN") $*"
