#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/acent-project-update-test.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
reject() {
  if "$@" > "$work/rejected.log" 2>&1; then
    echo "Unexpected acceptance: $1" >&2
    exit 1
  fi
}
swiftc -parse-as-library -package-name ACENTProject Sources/ACENTProject/Core/UpdatePolicy.swift scripts/UpdateRelease.swift -o "$work/check"
release=(acent-labs/git-desk v0.5.10 9)
renamed=(acent-labs/acent-project v0.5.10 9)
"$work/check" plan "${release[@]}"
oldplan="$("$work/check" plan "${release[@]}")"
newplan="$("$work/check" plan "${renamed[@]}")"
test "${oldplan##*/}" = Git-Desk-0.5.10-macOS.zip
test "${newplan##*/}" = ACENT-Project-0.5.10-macOS.zip
test "$(head -n 1 <<< "$newplan")" = https://github.com/acent-labs/acent-project/releases/latest/download/appcast.xml
reject "$work/check" plan acent-labs/acent-projects v0.5.10 9
reject "$work/check" plan other/acent-project v0.5.10 9
reject "$work/check" plan acent-labs/git-desk v0.5.8 2
reject "$work/check" plan acent-labs/git-desk v0.5.10 10
reject "$work/check" plan acent-labs/git-desk v0.5.11-beta 10
reject "$work/check" plan example/../other v0.5.10 9
minorplan="$("$work/check" plan acent-labs/acent-project v0.6.80 79)"
test "${minorplan##*/}" = ACENT-Project-0.6.80-macOS.zip
test "$(tail -n 1 <<< "$minorplan")" = https://github.com/acent-labs/acent-project/releases/download/v0.6.80/ACENT-Project-0.6.80-macOS.zip
for tag in v0.4.80 v0.06.80 v1.6.80 v0.6.080; do
  reject "$work/check" plan acent-labs/acent-project "$tag" 79
done
reject "$work/check" plan acent-labs/acent-project v0.6.79 79
commit=0123456789abcdef0123456789abcdef01234567
plist="$work/Info.plist"
plutil -create xml1 "$plist"
plutil -insert CFBundleIdentifier -string app.git-desk.mac "$plist"
plutil -insert CFBundleVersion -string 10 "$plist"
plutil -insert CFBundleShortVersionString -string 0.5.10 "$plist"
plutil -insert GitDeskPreviousBuild -string 9 "$plist"
plutil -insert GitDeskSourceCommit -string "$commit" "$plist"
source_check=("$work/check" verify-source "${release[@]}" "$plist")
"${source_check[@]}" "$commit"
reject "${source_check[@]}" 0123456789abcdef0123456789abcdef01234568
reject "$work/check" verify-source acent-labs/git-desk v0.5.10 8 "$plist" "$commit"
reject "$work/check" verify-source acent-labs/git-desk v0.5.11 9 "$plist" "$commit"
plutil -remove GitDeskSourceCommit "$plist"
reject "${source_check[@]}" "$commit"
echo "Release commit and previous build checks passed"
cat > "$work/feed.xml" <<'XML'
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <sparkle:bundleIdentifier>app.git-desk.mac</sparkle:bundleIdentifier>
    <item>
      <sparkle:version>10</sparkle:version>
      <sparkle:shortVersionString>0.5.10</sparkle:shortVersionString>
      <enclosure url="https://github.com/acent-labs/git-desk/releases/download/v0.5.10/Git-Desk-0.5.10-macOS.zip"
        length="42" sparkle:edSignature="AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA==" />
    </item>
  </channel>
</rss>
XML
lint=("$work/check" lint "${release[@]}")
"${lint[@]}" "$work/feed.xml" 42
sed -e 's@/acent-labs/git-desk/@/acent-labs/acent-project/@' -e 's@/Git-Desk-@/ACENT-Project-@' "$work/feed.xml" > "$work/new-feed.xml"
"$work/check" lint "${renamed[@]}" "$work/new-feed.xml" 42
reject "$work/check" lint "${renamed[@]}" "$work/feed.xml" 42
reject "${lint[@]}" "$work/new-feed.xml" 42
sed 's@/ACENT-Project-@/Git-Desk-@' "$work/new-feed.xml" > "$work/mixed.xml"
reject "$work/check" lint "${renamed[@]}" "$work/mixed.xml" 42
echo "Legacy and renamed feed/archive pairing passed"
reject "${lint[@]}" "$work/feed.xml" 41
for alteration in \
  's@https://@http://@' 's@github.com@example.org@' 's@v0.5.10/@v0.5.9/@' \
  's@>10<@>9<@' 's@>0.5.10<@>0.5.12<@' 's@app.git-desk.mac@app.other.mac@' \
  's@sparkle:edSignature@other@' 's@</item>@</item><item/>@' 's@<rss @<!DOCTYPE rss><rss @'; do
  sed "$alteration" "$work/feed.xml" > "$work/changed.xml"
  reject "${lint[@]}" "$work/changed.xml" 42
done
echo "Release policy and appcast metadata checks passed (structural fixture only)"
if [[ $# -gt 0 ]]; then
  app="$work/ACENT Project.app"
  ditto "$1" "$app"
  bash scripts/verify-update-app.sh "$app"
  printf 'tampered' >> "$app/Contents/Resources/AppIcon.icns"
  reject bash scripts/verify-update-app.sh "$app"
  echo "Developer ID copy passed, altered copy rejected"
fi
