#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
base=c5969c652d5579b85eec314d507e1327ff73f127
build="${GIT_DESK_BUILD_NUMBER:-}"
if [[ -z "$build" ]]; then
  if ! git merge-base --is-ancestor "$base" HEAD 2>/dev/null; then
    echo "전체 Git 이력을 가져오거나 GIT_DESK_BUILD_NUMBER를 지정하세요." >&2
    exit 1
  fi
  build=$(git rev-list --count --first-parent "$base..HEAD")
  if [[ "$build" == 0 ]]; then build=1; fi
fi
if ! [[ "$build" =~ ^[1-9][0-9]*$ ]]; then
  echo "GIT_DESK_BUILD_NUMBER는 양의 정수여야 합니다." >&2
  exit 1
fi
version="0.5.$build"
swift build --disable-automatic-resolution -c release --product ACENTProject
BIN="$(swift build --disable-automatic-resolution -c release --show-bin-path)/ACENTProject"
APP="build/ACENT Project.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ACENTProject"
ditto Sources/GitDesk/Resources/Fonts "$APP/Contents/Resources/Fonts"
cp Resources/Info.plist "$APP/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$APP/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$build" "$APP/Contents/Info.plist"
# 아이콘 원본: Resources/AppIcon.iconset (scripts/brand/build_brand_assets.py 로 생성해 커밋)
iconutil -c icns Resources/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
identity="${GIT_DESK_SIGN_IDENTITY:-}"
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
echo "$APP · $version · $signature"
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
