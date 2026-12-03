#!/usr/bin/env bash
# Installs or updates Shuin for Mac from the latest GitHub release:
#   curl -fsSL https://raw.githubusercontent.com/ashzero2/shuin/main/deploy/mac.sh | bash
# Downloaded with curl rather than a browser, the app isn't quarantined, so macOS opens it without the
# Privacy & Security step an un-notarized download needs. Your notes live elsewhere and stay as they are.
set -euo pipefail

REPO=ashzero2/shuin
die() { printf '\033[31mx %s\033[0m\n' "$*" >&2; exit 1; }
say() { printf '%s\n' "$*"; }

[ "$(uname -s)" = Darwin ] || die "This installs the Mac app; run it on a Mac."
major="$(sw_vers -productVersion | cut -d. -f1)"
[ "$major" -ge 15 ] || die "Shuin needs macOS 15 or later (this Mac has $(sw_vers -productVersion))."

say "Finding the latest Shuin release…"
# github.com's redirect to the latest tag, not the REST API, which allows only 60 calls an hour per address.
tag="$(curl -fsSI -o /dev/null -w '%{redirect_url}' "https://github.com/$REPO/releases/latest")"
tag="${tag##*/tag/}"
[[ "$tag" =~ ^v[0-9] ]] || die "Couldn't find the latest Shuin release."
version="Shuin-${tag#v}"
dmg_url="https://github.com/$REPO/releases/download/$tag/$version.dmg"
sums_url="https://github.com/$REPO/releases/download/$tag/SHA256SUMS.txt"

work="$(mktemp -d)"
mnt="$work/mnt"
cleanup() {
    hdiutil detach -quiet "$mnt" 2>/dev/null || true
    rm -rf "$work"
}
trap cleanup EXIT

say "Downloading ${version}…"
curl -fL --progress-bar -o "$work/$(basename "$dmg_url")" "$dmg_url"
if [ -n "$sums_url" ]; then
    curl -fsSL -o "$work/SHA256SUMS.txt" "$sums_url"
    (cd "$work" && grep " $(basename "$dmg_url")\$" SHA256SUMS.txt | shasum -a 256 -c --quiet -) \
        || die "The download doesn't match the release checksum; nothing was installed."
fi

hdiutil attach -quiet -nobrowse -readonly -mountpoint "$mnt" "$work/$(basename "$dmg_url")"
[ -d "$mnt/Shuin.app" ] || die "Shuin.app isn't in the download."

target=/Applications
[ -w "$target" ] || target="$HOME/Applications"
mkdir -p "$target"

# Seal is Shuin's old name (ADR-009): it must be closed before Shuin moves its notes across.
for app in Shuin Seal; do
    pgrep -xq "$app" || continue
    say "Quitting ${app}…"
    osascript -e "quit app \"$app\"" >/dev/null 2>&1 || true
    for _ in $(seq 1 20); do pgrep -xq "$app" || break; sleep 0.5; done
    pgrep -xq "$app" && die "$app is still running; quit it and run this again."
done

rm -rf "$target/Shuin.app"
ditto "$mnt/Shuin.app" "$target/Shuin.app"
xattr -dr com.apple.quarantine "$target/Shuin.app" 2>/dev/null || true
for old in /Applications/Seal.app "$HOME/Applications/Seal.app"; do
    [ ! -d "$old" ] || { rm -rf "$old" && say "Removed the old Seal app; Shuin opens your notes."; }
done

say "Installed $version in $target. Opening it…"
open "$target/Shuin.app"
