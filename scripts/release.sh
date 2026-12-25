#!/bin/bash
set -euo pipefail
umask 077
export GIT_NO_LAZY_FETCH=1 GIT_OPTIONAL_LOCKS=0
cd "$(dirname "$0")/.."
source scripts/sparkle-bundle.sh

repo="${RELEASE_REPO:?}"
tag="${RELEASE_TAG:?}"
previous="${RELEASE_PREVIOUS:?}"
: "${SPARKLE_ARCHIVE:?}" "${UPDATE_PUBLIC_KEY_FILE:?}" "${SPARKLE_PRIVATE_KEY:?}"
: "${NOTARY_KEY_FILE:?}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER_ID:?}"

version="${tag#v}"
build="${tag##*.}"
test "$(uname -m)" = arm64
test "$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)" = "$version"
test "$(plutil -extract CFBundleVersion raw Resources/Info.plist)" = "$build"
test -z "$(git status --porcelain -uall)"
commit="$(git rev-parse --verify HEAD)"

work="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/acent-project-release.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
swiftc -parse-as-library -package-name ACENTProject Sources/ACENTProject/Core/UpdatePolicy.swift scripts/UpdateRelease.swift -o "$work/check"
plan="$("$work/check" plan "$repo" "$tag" "$previous")"
feed_url="$(head -n 1 <<< "$plan")"
archive_name="${plan##*/}"

extract_sparkle "$SPARKLE_ARCHIVE" "$work/sdk"
app="$work/ACENT Project.app"
plist="$app/Contents/Info.plist"
mkdir -p "$app/Contents"
cp Resources/Info.plist "$plist"
plutil -insert GitDeskSourceCommit -string "$commit" "$plist"
plutil -insert GitDeskPreviousBuild -string "$previous" "$plist"
"$work/check" configure "$repo" "$tag" "$previous" "$plist" "$UPDATE_PUBLIC_KEY_FILE"
build_sparkle_bundle "$app" "$work/sdk" "$work" release
sign_sparkle_bundle "$app" developer-id

verify_release_app() {
  local bundle="$1" info="$1/Contents/Info.plist" key
  verify_sparkle_bundle "$bundle" developer-id
  bash scripts/verify-update-app.sh "$bundle" "$build"
  "$work/check" verify-source "$repo" "$tag" "$previous" "$info" "$commit"
  test "$(plutil -extract CFBundleIdentifier raw "$info")" = app.git-desk.mac
  test "$(plutil -extract SUFeedURL raw "$info")" = "$feed_url"
  test "$(plutil -extract SUPublicEDKey raw "$info")" = "$(tr -d '[:space:]' < "$UPDATE_PUBLIC_KEY_FILE")"
  for key in SURequireSignedFeed SURequireFeedBundleIdentifier SUVerifyUpdateBeforeExtraction SUEnableAutomaticChecks; do
    test "$(plutil -extract "$key" raw "$info")" = true
  done
  for key in SUAutomaticallyUpdate SUAllowsAutomaticUpdates; do
    test "$(plutil -extract "$key" raw "$info")" = false
  done
}

verify_release_app "$app"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$app" "$work/notarize.zip"

notary=(--key "$NOTARY_KEY_FILE" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
xcrun notarytool submit "$work/notarize.zip" "${notary[@]}" --wait --timeout 45m --output-format json > "$work/notary.json" || true
submission="$(plutil -extract id raw -o - "$work/notary.json" 2>/dev/null || true)"
status="$(plutil -extract status raw -o - "$work/notary.json" 2>/dev/null || true)"
echo "Apple notarization ${submission:-unknown}: ${status:-unknown}"
if [[ "$status" != Accepted ]]; then
  if [[ -n "$submission" ]]; then xcrun notarytool log "$submission" "${notary[@]}" || true; fi
  exit 1
fi

xcrun stapler staple "$app"
xcrun stapler validate "$app"
publish="$work/publish"
mkdir "$publish"
archive="$publish/$archive_name"
ditto -c -k --sequesterRsrc --keepParent "$app" "$archive"

mkdir "$work/roundtrip"
ditto -x -k "$archive" "$work/roundtrip"
final="$work/roundtrip/ACENT Project.app"
verify_release_app "$final"
xcrun stapler validate "$final"
spctl --assess --type execute "$final"

printf '%s' "$SPARKLE_PRIVATE_KEY" | "$work/sdk/bin/generate_appcast" --ed-key-file - --maximum-deltas 0 \
  --download-url-prefix "https://github.com/$repo/releases/download/$tag/" "$publish"
feed="$publish/appcast.xml"
"$work/check" verify "$repo" "$tag" "$previous" "$final/Contents/Info.plist" "$feed" "$archive"
"$work/check" verify-asset "$repo" "$tag" "$previous" "$UPDATE_PUBLIC_KEY_FILE" "$feed" "$archive"

out="build/updates/$tag"
rm -rf "$out"
mkdir -p "$out"
cp "$archive" "$feed" "$out/"
shasum -a 256 "$out/$archive_name" "$out/appcast.xml"
