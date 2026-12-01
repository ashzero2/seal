#!/usr/bin/env bash
# One-line setup for a fresh server (Debian or Ubuntu):
#   curl -fsSL https://raw.githubusercontent.com/ashzero2/seal/main/deploy/get.sh | sudo bash
# Downloads Seal to /opt/seal and starts the guided install. Running it again updates the copy.
set -euo pipefail

DIR=/opt/seal
[ "$(id -u)" -eq 0 ] || { echo "Run with sudo: curl -fsSL ... | sudo bash" >&2; exit 1; }

if ! command -v git >/dev/null || ! command -v curl >/dev/null; then
    if command -v apt-get >/dev/null; then
        apt-get update -qq && apt-get install -y -qq git curl ca-certificates >/dev/null
    else
        echo "Install git and curl, then run this again." >&2
        exit 1
    fi
fi

if [ -d "$DIR/.git" ]; then
    git -C "$DIR" pull --ff-only
else
    git clone --depth 1 https://github.com/ashzero2/seal.git "$DIR"
fi
exec "$DIR/deploy/seal" install
