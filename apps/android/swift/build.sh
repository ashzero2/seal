#!/usr/bin/env bash
# Cross-compiles Shuin's Swift core for Android (arm64) with the swift.org toolchain and Swift SDK.
#   apps/android/swift/build.sh <package-dir> <product> [extra swift build args...]
# Needs: swift.org toolchain $SWIFT_VERSION in ~/Library/Developer/Toolchains (Apple's Swift can't
# cross-compile), `swift sdk install` of the matching Android SDK, and NDK r30.
set -euo pipefail

SWIFT_VERSION="${SWIFT_VERSION:-6.4.3}"
SQLITE_VERSION="${SQLITE_VERSION:-3540100}"
API_LEVEL="${API_LEVEL:-29}"
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/.build-android"
SWIFT="$HOME/Library/Developer/Toolchains/swift-$SWIFT_VERSION-RELEASE.xctoolchain/usr/bin/swift"
SDK="swift-$SWIFT_VERSION-RELEASE_android"
TRIPLE="aarch64-unknown-linux-android$API_LEVEL"
NDK="${ANDROID_NDK_HOME:-$(ls -d "$HOME"/Library/Android/sdk/ndk/30.* | sort -V | tail -1)}"
CLANG="$NDK/toolchains/llvm/prebuilt/darwin-x86_64/bin/aarch64-linux-android$API_LEVEL-clang"

[ -x "$SWIFT" ] || { echo "missing $SWIFT" >&2; exit 1; }
[ -x "$CLANG" ] || { echo "missing NDK clang at $CLANG" >&2; exit 1; }

# One-time: the SDK bundle links the NDK's sysroot into itself.
BUNDLE="$HOME/Library/org.swift.swiftpm/swift-sdks/$SDK.artifactbundle/swift-android"
[ -d "$BUNDLE/ndk-sysroot" ] || ANDROID_NDK_HOME="$NDK" "$BUNDLE/scripts/setup-android-sdk.sh"

# GRDB links -lsqlite3 and includes <sqlite3.h>; Android has no public SQLite, so build one with
# the options GRDB compiles against (FTS5, snapshots).
SQLITE_DIR="$OUT/sqlite"
if [ ! -f "$SQLITE_DIR/libsqlite3.a" ]; then
    mkdir -p "$SQLITE_DIR"
    curl -fsSL -o "$SQLITE_DIR/sqlite.zip" "https://sqlite.org/2026/sqlite-amalgamation-$SQLITE_VERSION.zip"
    unzip -qo "$SQLITE_DIR/sqlite.zip" -d "$SQLITE_DIR"
    cp "$SQLITE_DIR/sqlite-amalgamation-$SQLITE_VERSION/"sqlite3.{c,h} "$SQLITE_DIR/"
    "$CLANG" -c -O2 -fPIC -DSQLITE_ENABLE_FTS5 -DSQLITE_ENABLE_SNAPSHOT -DSQLITE_THREADSAFE=1 \
        -DSQLITE_DQS=0 -DSQLITE_DEFAULT_WAL_SYNCHRONOUS=1 \
        "$SQLITE_DIR/sqlite3.c" -o "$SQLITE_DIR/sqlite3.o"
    "$NDK/toolchains/llvm/prebuilt/darwin-x86_64/bin/llvm-ar" rcs "$SQLITE_DIR/libsqlite3.a" "$SQLITE_DIR/sqlite3.o"
fi

PACKAGE="$1"
PRODUCT="$2"
shift 2
ARGS=(--package-path "$PACKAGE" --swift-sdk "$SDK" --triple "$TRIPLE" --static-swift-stdlib -c release
    --scratch-path "$OUT/$(basename "$PACKAGE")" -Xcc -I"$SQLITE_DIR" -Xlinker -L"$SQLITE_DIR" "$@")
"$SWIFT" build "${ARGS[@]}" --product "$PRODUCT" >&2
echo "$("$SWIFT" build "${ARGS[@]}" --show-bin-path)/$PRODUCT"
