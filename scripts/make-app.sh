#!/bin/bash
# "Git Desk.app" 을 build/ 에 만듭니다. 사용: ./scripts/make-app.sh [--install]
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
BIN="$(swift build -c release --show-bin-path)/GitDesk"
APP="build/Git Desk.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/GitDesk"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ ! -f build/AppIcon.icns ]; then
  swift scripts/make-icon.swift build/AppIcon.iconset >/dev/null
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep -s - "$APP"
echo "만들어짐: $APP"
if [ "${1:-}" = "--install" ]; then
  rm -rf "/Applications/Git Desk.app"
  cp -R "$APP" /Applications/
  echo "설치됨: /Applications/Git Desk.app"
fi
