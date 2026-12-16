#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
build=$(plutil -extract CFBundleVersion raw Resources/Info.plist)
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
if ! [[ "$build" =~ ^[1-9][0-9]*$ && "$version" == "0.5.$build" ]]; then
  echo "Resources/Info.plist의 CFBundleShortVersionString은 0.5.N, CFBundleVersion은 N이어야 합니다." >&2
  exit 1
fi
swift build --disable-automatic-resolution -c release --product ACENTProject
BIN="$(swift build --disable-automatic-resolution -c release --show-bin-path)/ACENTProject"
APP="build/ACENT Project.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ACENTProject"
ditto Sources/ACENTProject/Resources/Fonts "$APP/Contents/Resources/Fonts"
cp Resources/Info.plist "$APP/Contents/Info.plist"
commit=$(git rev-parse --verify HEAD 2>/dev/null || true)
if [[ -n "$commit" ]]; then
  plutil -replace GitDeskSourceCommit -string "$commit" "$APP/Contents/Info.plist"
fi
# 아이콘 원본: Resources/AppIcon.iconset (scripts/brand/build_brand_assets.py 로 생성해 커밋)
iconutil -c icns Resources/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
identity="${ACENT_PROJECT_SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null \
    | awk '/"Developer ID Application: .*\(88UAF8RKTZ\)"/ {print $2; exit}')
  identity="${identity:--}"
fi
codesign --force --deep --timestamp=none -s "$identity" "$APP"
codesign --verify --deep --strict "$APP"
if [[ "$identity" == "-" ]]; then
  signature="임시 서명"
else
  signature=$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=//p' | head -1)
fi
echo "$APP · $version · ${commit:0:7} · $signature"
if [ "${1:-}" = "--install" ]; then
  for existing in "/Applications/Git Desk.app" "/Applications/ACENT Project.app"; do
    if [[ -e "$existing" || -L "$existing" ]]; then
      echo "기존 앱을 보존하기 위해 설치를 중단했습니다. $existing" >&2
      exit 1
    fi
  done
  ditto "$APP" "/Applications/ACENT Project.app"
  echo "설치됨: /Applications/ACENT Project.app"
fi
