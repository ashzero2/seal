#!/usr/bin/env bash
# Turns a release tag into the version fields both apps need, as key=value lines (for $GITHUB_OUTPUT).
#   scripts/version.sh v1.4.2        -> name=1.4.2 code=1040299 prerelease=false
#   scripts/version.sh v1.5.0-beta.3 -> name=1.5.0-beta.3 code=1050035 prerelease=true
# Android needs an ever-increasing versionCode: major*1e6 + minor*1e4 + patch*100 + a stage number, with
# alpha.N = N, beta.N = 32+N, rc.N = 65+N (N up to 32) and the final release 99, so each stage updates the last.
set -euo pipefail

TAG="${1:?usage: version.sh <tag>}"
if [[ ! "$TAG" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)(-(alpha|beta|rc)\.([0-9]+))?$ ]]; then
    echo "tag '$TAG' is not vMAJOR.MINOR.PATCH or vMAJOR.MINOR.PATCH-(alpha|beta|rc).N" >&2
    exit 1
fi
MAJOR=${BASH_REMATCH[1]} MINOR=${BASH_REMATCH[2]} PATCH=${BASH_REMATCH[3]} STAGE=${BASH_REMATCH[5]:-} PRE=${BASH_REMATCH[6]:-}
if (( MINOR > 99 || PATCH > 99 )); then
    echo "minor and patch must be <= 99" >&2
    exit 1
fi
if [[ -n "$PRE" ]] && (( PRE < 1 || PRE > 32 )); then
    echo "pre-release numbers must be 1..32" >&2
    exit 1
fi
case "$STAGE" in
    alpha) STEP=$PRE ;;
    beta) STEP=$(( 32 + PRE )) ;;
    rc) STEP=$(( 65 + PRE )) ;;
    *) STEP=99 ;;
esac
echo "name=${TAG#v}"
echo "code=$(( MAJOR * 1000000 + MINOR * 10000 + PATCH * 100 + STEP ))"
echo "prerelease=$([[ -n "$PRE" ]] && echo true || echo false)"
