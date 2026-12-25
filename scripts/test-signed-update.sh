#!/bin/bash
set -euo pipefail
if [[ $# != 3 ]]; then
  echo "Usage: bash scripts/test-signed-update.sh OLD_QA_APP FEED_XML UPDATE_ZIP" >&2
  exit 2
fi
absolute() { printf '%s/%s' "$(cd "$(dirname "$1")" && pwd -P)" "$(basename "$1")"; }
old="$(absolute "$1")"
feed="$(absolute "$2")"
archive="$(absolute "$3")"
cd "$(dirname "$0")/.."
source scripts/sparkle-bundle.sh
work="$(mktemp -d "${TMPDIR:-/tmp}/acent-project-ed25519-test.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
verify_sparkle_bundle "$old" developer-id legacy-qa
swiftc -parse-as-library -package-name ACENTProject -DACENT_PROJECT_SPARKLE_TEST Sources/ACENTProject/Core/UpdatePolicy.swift scripts/UpdateRelease.swift -o "$work/check"
release=(acent-labs/git-desk v0.5.10 9)
verify=("$work/check" verify-upgrade "${release[@]}" "$old/Contents/Info.plist")
"${verify[@]}" "$feed" "$archive"
echo "0.5.9 verified the signed feed and 0.5.10 archive"
ditto -x -k "$archive" "$work/expanded"
new="$work/expanded/Git Desk.app"
verify_sparkle_bundle "$new" developer-id legacy-qa
"$work/check" verify "${release[@]}" "$new/Contents/Info.plist" "$feed" "$archive"
if bash scripts/verify-update-app.sh "$new" 10 > "$work/production.log" 2>&1; then
  echo "Production gate accepted a QA bundle" >&2
  exit 1
fi
reject() {
  local reason="$1"
  shift
  if "$@" > "$work/negative.log" 2>&1; then
    echo "Unexpected acceptance" >&2
    exit 1
  fi
  grep -Fq "· $reason" "$work/negative.log"
}
python3 - "$feed" "$archive" "$work" <<'PY'
from pathlib import Path
import sys
feed, archive, work = map(Path, sys.argv[1:])
payload = feed.read_bytes()
marker = payload.index(b"<!-- sparkle-signatures:")
(work / "unsigned.xml").write_bytes(payload[:marker])
(work / "extra.xml").write_bytes(payload + b" ")
changed = bytearray(payload)
changed[payload.index(b"<title>") + len(b"<title>")] ^= 1
(work / "changed.xml").write_bytes(changed)
changed = bytearray(archive.read_bytes())
changed[len(changed)//2] ^= 1
(work / "changed.zip").write_bytes(changed)
PY
for name in unsigned extra changed; do
  reject invalidFeedSignature "${verify[@]}" "$work/$name.xml" "$archive"
done
reject invalidSignature "${verify[@]}" "$feed" "$work/changed.zip"
reject invalidRelease "$work/check" verify-upgrade acent-labs/git-desk v0.5.10 10 "$new/Contents/Info.plist" "$feed" "$archive"
reject invalidBundle "$work/check" verify-upgrade "${release[@]}" "$new/Contents/Info.plist" "$feed" "$archive"
bridge="$work/bridge.plist"
cp "$old/Contents/Info.plist" "$bridge"
plutil -replace SUFeedURL -string https://github.com/acent-labs/acent-project/releases/latest/download/appcast.xml "$bridge"
reject invalidBundle "$work/check" verify-upgrade "${release[@]}" "$bridge" "$feed" "$archive"
plutil -insert ACENTProjectRepositoryTransition -bool YES "$bridge"
"$work/check" verify-upgrade "${release[@]}" "$bridge" "$feed" "$archive"
reject invalidSignature "$work/check" verify-upgrade "${release[@]}" "$bridge" "$feed" "$work/changed.zip"
reject invalidFeedSignature "$work/check" verify-upgrade "${release[@]}" "$bridge" "$work/changed.xml" "$archive"
echo "Transition client accepted signed rollback route and rejected modified content"
echo "Rejected unsigned, appended and altered feeds, altered ZIP, replay, wrong base and production use of QA"
