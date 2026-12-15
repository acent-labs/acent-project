#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 -B scripts/test_notary_review.py
work="$(mktemp -d "${TMPDIR:-/tmp}/gitdesk-update-test.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
reject() {
  if "$@" > "$work/rejected.log" 2>&1; then
    echo "Unexpected acceptance: $1" >&2
    exit 1
  fi
}
swiftc -parse-as-library Sources/GitDesk/Core/UpdatePolicy.swift scripts/UpdateRelease.swift -o "$work/check"
release=(acent-labs/git-desk v0.5.10 9)
"$work/check" plan "${release[@]}"
reject "$work/check" plan acent-labs/git-desk v0.5.8 2
reject "$work/check" plan acent-labs/git-desk v0.5.10 10
reject "$work/check" plan acent-labs/git-desk v0.5.11-beta 10
reject "$work/check" plan example/../other v0.5.10 9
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
  app="$work/Git Desk.app"
  ditto "$1" "$app"
  bash scripts/verify-update-app.sh "$app"
  printf 'tampered' >> "$app/Contents/Resources/AppIcon.icns"
  reject bash scripts/verify-update-app.sh "$app"
  echo "Developer ID copy passed, altered copy rejected"
fi
