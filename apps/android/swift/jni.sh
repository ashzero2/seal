#!/usr/bin/env bash
# Builds libSealJNI.so and stages it, stripped, with libc++_shared.so for Gradle's jniLibs.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
NDK="${ANDROID_NDK_HOME:-$(ls -d "$HOME"/Library/Android/sdk/ndk/30.* | sort -V | tail -1)}"
PREBUILT="$NDK/toolchains/llvm/prebuilt/darwin-x86_64"
# No pipe here: it would hide a failed build and stage the previous library.
BUILT="$("$HERE/build.sh" "$HERE" SealJNI)"
LIB="$(dirname "${BUILT##*$'\n'}")/libSealJNI.so"
JNILIBS="$HERE/.build-android/jniLibs/arm64-v8a"
mkdir -p "$JNILIBS"
"$PREBUILT/bin/llvm-strip" --strip-unneeded -o "$JNILIBS/libSealJNI.so" "$LIB"
cp "$PREBUILT/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so" "$JNILIBS/"
ls -l "$JNILIBS"
