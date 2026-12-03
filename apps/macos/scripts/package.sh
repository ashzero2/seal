#!/usr/bin/env bash
# Builds Shuin.app and Shuin-<version>.dmg from the SwiftPM package (there is no Xcode project).
#   apps/macos/scripts/package.sh <version> <out-dir>
# ARCHS (default: this Mac's) picks the slices; "arm64 x86_64" builds a universal app and needs Xcode.
# Signs ad-hoc unless MACOS_SIGN_IDENTITY names a Developer ID certificate in the keychain.
set -euo pipefail

VERSION="$1"
OUT="$(mkdir -p "$2" && cd "$2" && pwd)"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
ARCHS="${ARCHS:-$(uname -m)}"
HERE="$(cd "$(dirname "$0")" && pwd)"
PACKAGE="$(dirname "$HERE")"

arch_args=()
for a in $ARCHS; do arch_args+=(--arch "$a"); done
swift build --package-path "$PACKAGE" -c release --product ShuinApp "${arch_args[@]}"
BIN_DIR="$(swift build --package-path "$PACKAGE" -c release --product ShuinApp "${arch_args[@]}" --show-bin-path)"

APP="$OUT/Shuin.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/ShuinApp" "$APP/Contents/MacOS/Shuin"
# SwiftPM resource bundles (the editor's fonts); Bundle.module looks in Contents/Resources.
for bundle in "$BIN_DIR"/*.bundle; do cp -R "$bundle" "$APP/Contents/Resources/"; done

ICONSET="$(mktemp -d)/AppIcon.iconset"
swift "$HERE/render-icon.swift" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>Shuin</string>
    <key>CFBundleIdentifier</key><string>dev.shuin.app</string>
    <key>CFBundleName</key><string>Shuin</string>
    <key>CFBundleDisplayName</key><string>Shuin</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>Shuin contributors</string>
</dict>
</plist>
PLIST

IDENTITY="${MACOS_SIGN_IDENTITY:--}"
if [ "$IDENTITY" = "-" ]; then
    codesign --force --sign - "$APP"
else
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"

DMG="$OUT/Shuin-$VERSION.dmg"
STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "Shuin $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
[ "$IDENTITY" = "-" ] || codesign --force --timestamp --sign "$IDENTITY" "$DMG"
echo "$DMG"
