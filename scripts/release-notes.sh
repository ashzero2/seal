#!/usr/bin/env bash
# Writes Markdown release notes for <tag> from conventional commit subjects since the previous release.
#   scripts/release-notes.sh <tag> [repo-url]
# A final release is compared with the previous final release, so its notes include what its betas
# shipped; a pre-release is compared with the tag just before it. An annotated tag's message becomes
# the highlights at the top. MACOS_NOTARIZED=true drops the first-launch step from the install notes.
set -euo pipefail

TAG="${1:?usage: release-notes.sh <tag> [repo-url]}"
REPO="${2:-https://github.com/ashzero2/shuin}"

is_pre() { [[ "$1" == *-* ]]; }
previous=""
while read -r t; do
    [ "$t" = "$TAG" ] && continue
    if is_pre "$TAG" || ! is_pre "$t"; then previous="$t"; break; fi
done < <(git tag --merged "$TAG^" --sort=-creatordate 2>/dev/null || true)
range="${previous:+$previous..}$TAG"

declare -a breaking=() feat=() fix=() perf=() inner=()
while IFS=$'\x1f' read -r hash subject; do
    [ -z "$hash" ] && continue
    if [[ "$subject" =~ ^([a-z]+)(\(([^\)]+)\))?(!)?:\ (.*)$ ]]; then
        type=${BASH_REMATCH[1]} scope=${BASH_REMATCH[3]} bang=${BASH_REMATCH[4]} text=${BASH_REMATCH[5]}
    else
        type=other scope="" bang="" text="$subject"
    fi
    line="- ${scope:+**$scope:** }$text ([\`$hash\`]($REPO/commit/$hash))"
    [ -n "$bang" ] && breaking+=("$line")
    case "$type" in
        feat) feat+=("$line") ;;
        fix) fix+=("$line") ;;
        perf) perf+=("$line") ;;
        refactor) inner+=("$line") ;;
        docs | test | chore | ci | build | style) ;;
        *) inner+=("$line") ;;
    esac
done < <(git log --no-merges --reverse --format='%h%x1f%s' "$range")

section() {
    local title="$1"; shift
    [ $# -eq 0 ] && return
    printf '### %s\n\n' "$title"
    printf '%s\n' "$@"
    printf '\n'
}

highlights=""
if [ "$(git cat-file -t "$TAG" 2>/dev/null)" = "tag" ]; then
    highlights="$(git tag -l --format='%(contents:body)' "$TAG" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}')"
    subject="$(git tag -l --format='%(contents:subject)' "$TAG")"
    [ "$subject" != "$TAG" ] && highlights="$subject${highlights:+$'\n\n'$highlights}"
fi

{
    if [ -n "$highlights" ]; then printf '%s\n\n' "$highlights"; fi
    if is_pre "$TAG"; then printf '> A pre-release for testing. Back up your notes first.\n\n'; fi
    section "Breaking changes" "${breaking[@]+"${breaking[@]}"}"
    section "New" "${feat[@]+"${feat[@]}"}"
    section "Fixes" "${fix[@]+"${fix[@]}"}"
    section "Performance" "${perf[@]+"${perf[@]}"}"
    section "Under the hood" "${inner[@]+"${inner[@]}"}"
    printf '### Install\n\n'
    if [ "${MACOS_NOTARIZED:-false}" = true ]; then
        printf '**macOS** (15 Sequoia or later, Apple silicon and Intel): open the `.dmg` and drag Shuin to Applications.\n\n'
    else
        printf '**macOS** (15 Sequoia or later, Apple silicon and Intel): run this in Terminal to install or update\n'
        printf 'Shuin and open it, with no security prompts:\n\n'
        printf '```sh\ncurl -fsSL https://raw.githubusercontent.com/ashzero2/shuin/main/deploy/mac.sh | bash\n```\n\n'
        printf 'Or open the `.dmg` and drag Shuin to Applications. This build isn\x27t notarized yet, so macOS blocks\n'
        printf 'the first launch of each version: open System Settings → Privacy & Security and click **Open Anyway**.\n\n'
    fi
    printf '**Android** (10 or later, 64-bit ARM): download the `.apk` on your phone and open it. Android asks\n'
    printf 'once to allow installs from your browser or file manager. Later releases install over this one.\n\n'
    printf '**Server**: on a Debian or Ubuntu server, run `curl -fsSL https://raw.githubusercontent.com/ashzero2/shuin/main/deploy/get.sh | sudo bash` ([details](%s#on-your-own-server-vps)).\n\n' "$REPO"
    printf 'Check a download against `SHA256SUMS.txt` with `shasum -a 256 -c SHA256SUMS.txt`.\n'
    if [ -n "$previous" ]; then
        printf '\n**Full changelog**: [%s...%s](%s/compare/%s...%s)\n' "$previous" "$TAG" "$REPO" "$previous" "$TAG"
    fi
}
