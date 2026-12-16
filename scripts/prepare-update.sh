#!/bin/bash
set -euo pipefail
umask 077
export GIT_NO_LAZY_FETCH=1 GIT_OPTIONAL_LOCKS=0
cd "$(dirname "$0")/.."
source scripts/sparkle-bundle.sh
if [[ $# == 0 || ( $# == 1 && "${1:-}" == local ) ]]; then set -- local acent-labs/acent-project v0.5.9 8; fi
if [[ $# == 3 ]]; then set -- local "$@"; fi
if [[ $# != 4 || ( "$1" != plan && "$1" != local && "$1" != candidate ) ]]; then
  echo "Usage: bash scripts/prepare-update.sh [local|plan|candidate] OWNER/REPO v0.5.N PREVIOUS_BUILD" >&2
  exit 2
fi
mode="$1"
repo="$2"
tag="$3"
previous="$4"
work="$(mktemp -d "${TMPDIR:-/tmp}/acent-project-prepare.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
swiftc -parse-as-library Sources/ACENTProject/Core/UpdatePolicy.swift scripts/UpdateRelease.swift -o "$work/check"
if [[ "$mode" == plan ]]; then
  "$work/check" plan "$repo" "$tag" "$previous"
  exit 0
fi
"$work/check" plan "$repo" "$tag" "$previous" >/dev/null

commit="$(git rev-parse --verify HEAD)"
if [[ "$mode" == candidate ]]; then
  test "$(uname -m)" = arm64
  tagged="$(git rev-parse --verify "refs/tags/$tag^{commit}")"
  status="$(git status --porcelain -uall)"
  test "$commit" = "$tagged" && test -z "$status" || { echo "A clean, tagged commit is required." >&2; exit 1; }
  test "$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)" = "${tag#v}" \
    && test "$(plutil -extract CFBundleVersion raw Resources/Info.plist)" = "${tag##*.}" \
    || { echo "Resources/Info.plist must match $tag." >&2; exit 1; }
  : "${ACENT_PROJECT_UPDATE_PUBLIC_KEY_FILE:?release public key file required}"
  [[ -t 0 && -t 1 && -z "${CI:-}" && -z "${GITHUB_ACTIONS:-}" ]] || exit 1
  printf 'Developer ID signing contacts the Apple timestamp service. No notarization.\nType TIMESTAMP %s %s to continue: ' "$tag" "$commit"
  IFS= read -r answer
  [[ "$answer" == "TIMESTAMP $tag $commit" ]] || exit 1
fi
archive="${ACENT_PROJECT_SPARKLE_ARCHIVE:-$PWD/build/isolated-sparkle-2.11.0/sdk/Sparkle-2.11.0.tar.xz}"
sdk="$work/sdk"
extract_sparkle "$archive" "$sdk"
app="$work/ACENT Project.app"
plist="$app/Contents/Info.plist"
mkdir -p "$app/Contents"
cp Resources/Info.plist "$plist"
plutil -insert GitDeskSourceCommit -string "$commit" "$plist"
plutil -insert GitDeskPreviousBuild -string "$previous" "$plist"
if [[ "$mode" == local ]]; then
  plutil -replace CFBundleIdentifier -string app.git-desk.mac.sparkle-test "$plist"
  plutil -replace CFBundleDisplayName -string "ACENT Project Sparkle Test" "$plist"
  plutil -replace CFBundleVersion -string "${tag##*.}" "$plist"
  plutil -replace CFBundleShortVersionString -string "${tag#v}" "$plist"
  build_sparkle_bundle "$app" "$sdk" "$work" test
  sign_sparkle_bundle "$app" adhoc-test
else
  "$work/check" configure "$repo" "$tag" "$previous" "$plist" "$ACENT_PROJECT_UPDATE_PUBLIC_KEY_FILE"
  build_sparkle_bundle "$app" "$sdk" "$work" release
  sign_sparkle_bundle "$app" developer-id
fi
ditto -c -k --norsrc --noextattr --noacl --keepParent "$app" "$work/review.zip"
python3 -B scripts/notary_review.py stage "$mode" "$tag" "$previous" "$commit" "$work/review.zip" "$repo"
