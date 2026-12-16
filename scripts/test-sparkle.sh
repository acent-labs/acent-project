#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/sparkle-bundle.sh
if [[ $# != 1 ]]; then
  echo "Usage: bash scripts/test-sparkle.sh PATH_TO_Sparkle-2.11.0.tar.xz" >&2
  exit 2
fi
root="$(mktemp -d "${TMPDIR:-/tmp}/acent-project-sparkle-test.XXXXXXXX")"
echo "Test output: $root"
work="$root/work"
trap 'rm -rf "$work"' EXIT
app="$root/ACENT Project.app"
plist="$app/Contents/Info.plist"
mkdir -p "$work" "$app/Contents"
extract_sparkle "$1" "$work/sdk"
cp Resources/Info.plist "$plist"
plutil -replace CFBundleIdentifier -string app.git-desk.mac.sparkle-test "$plist"
plutil -replace CFBundleDisplayName -string "ACENT Project Sparkle Test" "$plist"
plutil -replace CFBundleShortVersionString -string 0.5.9 "$plist"
plutil -replace CFBundleVersion -string 9 "$plist"
build_sparkle_bundle "$app" "$work/sdk" "$work" test
sign_sparkle_bundle "$app" adhoc-test
verify_sparkle_bundle "$app" adhoc-test
"$app/Contents/MacOS/ACENTProject"
ditto "$app" "$work/altered.app"
printf 'changed' >> "$work/altered.app/Contents/Frameworks/Sparkle.framework/Versions/B/Resources/Info.plist"
if codesign --verify --strict --deep "$work/altered.app" >/dev/null 2>&1; then
  echo "Modified nested framework accepted" >&2
  exit 1
fi
echo "Tampered framework rejected"
