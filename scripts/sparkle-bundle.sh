#!/bin/bash

extract_sparkle() {
  local archive="$1" sdk="$2"
  local digest=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
  mkdir "$sdk"
  cp "$archive" "$sdk/distribution.tar.xz"
  if [[ "$(shasum -a 256 "$sdk/distribution.tar.xz" | cut -d ' ' -f 1)" != "$digest" ]]; then
    echo "Rejected archive: expected official Sparkle 2.11.0 tar.xz" >&2
    return 1
  fi
  tar -xf "$sdk/distribution.tar.xz" -C "$sdk"
  local framework="$sdk/Sparkle.framework"
  test "$(plutil -extract CFBundleShortVersionString raw "$framework/Resources/Info.plist")" = 2.11.0
  test "$(plutil -extract CFBundleIdentifier raw "$framework/Resources/Info.plist")" = org.sparkle-project.Sparkle
  codesign --verify --strict --deep "$framework"
  test -f "$sdk/LICENSE"
  test -x "$sdk/bin/generate_appcast"
}

build_sparkle_bundle() {
  local app="$1" sdk="$2" work="$3" mode="$4"
  local contents="$app/Contents" bin
  local flags=(--disable-automatic-resolution -Xswiftc -DGIT_DESK_UPDATER
    -Xswiftc -F -Xswiftc "$sdk" -Xlinker -F -Xlinker "$sdk"
    -Xlinker -framework -Xlinker Sparkle -Xlinker -rpath -Xlinker '@executable_path/../Frameworks')
  case "$mode" in
    test) test "$(plutil -extract CFBundleIdentifier raw "$contents/Info.plist")" = app.git-desk.mac.sparkle-test ;;
    release) test "$(plutil -extract CFBundleIdentifier raw "$contents/Info.plist")" = app.git-desk.mac ;;
    *) return 2 ;;
  esac
  swift test "${flags[@]}" --scratch-path "$work/tests" -Xlinker -rpath -Xlinker "$sdk"
  if [[ "$mode" == test ]]; then flags+=(-Xswiftc -DGIT_DESK_SPARKLE_TEST); fi
  flags+=(-c release --scratch-path "$work/build")
  swift build "${flags[@]}"
  bin="$(swift build "${flags[@]}" --show-bin-path)/ACENTProject"
  mkdir -p "$contents/MacOS" "$contents/Frameworks" "$contents/Resources"
  cp "$bin" "$contents/MacOS/ACENTProject"
  ditto "$(dirname "$bin")/ACENTProject_ACENTProject.bundle" "$contents/Resources/ACENTProject_ACENTProject.bundle"
  iconutil -c icns Resources/AppIcon.iconset -o "$contents/Resources/AppIcon.icns"
  ditto "$sdk/Sparkle.framework" "$contents/Frameworks/Sparkle.framework"
  cp "$sdk/LICENSE" "$contents/Resources/Sparkle-LICENSE.txt"
}

sign_sparkle_bundle() {
  local app="$1" mode="$2"
  local framework="$app/Contents/Frameworks/Sparkle.framework"
  local helpers="$framework/Versions/B"
  local sign=(codesign --force)
  case "$mode" in
    developer-id) sign+=(--options runtime --timestamp --sign "Developer ID Application: ACENT Co., Ltd. (88UAF8RKTZ)") ;;
    adhoc-test)
      test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = app.git-desk.mac.sparkle-test
      sign+=(--timestamp=none --sign -) ;;
    *) return 2 ;;
  esac
  "${sign[@]}" "$helpers/XPCServices/Installer.xpc"
  "${sign[@]}" --preserve-metadata=entitlements "$helpers/XPCServices/Downloader.xpc"
  "${sign[@]}" "$helpers/Autoupdate"
  "${sign[@]}" "$helpers/Updater.app"
  "${sign[@]}" "$framework"
  "${sign[@]}" "$app"
}

verify_sparkle_bundle() {
  local app="$1" mode="$2"
  local name="ACENT Project" executable=ACENTProject plist="$1/Contents/Info.plist"
  case "${3:-current}" in
    current) ;;
    legacy-qa)
      test "$mode" = developer-id
      test "$(plutil -extract CFBundleIdentifier raw "$plist")" = app.git-desk.mac.sparkle-test
      name="Git Desk"
      executable=GitDesk
      ;;
    *) return 2 ;;
  esac
  local display="$name"
  if [[ "$(plutil -extract CFBundleIdentifier raw "$plist")" == app.git-desk.mac.sparkle-test ]]; then
    display="$name Sparkle Test"
  fi
  test "$(basename "$app")" = "$name.app"
  test "$(plutil -extract CFBundleName raw "$plist")" = "$name"
  test "$(plutil -extract CFBundleDisplayName raw "$plist")" = "$display"
  test "$(plutil -extract CFBundleExecutable raw "$plist")" = "$executable"
  test -x "$app/Contents/MacOS/$executable"
  local framework="$app/Contents/Frameworks/Sparkle.framework"
  local helpers="$framework/Versions/B" component
  local verify=(codesign --verify --strict --all-architectures)
  case "$mode" in
    developer-id) verify+=(-R='anchor apple generic and certificate leaf[subject.OU] = "88UAF8RKTZ" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists') ;;
    adhoc-test) test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = app.git-desk.mac.sparkle-test ;;
    *) return 2 ;;
  esac
  otool -L "$app/Contents/MacOS/$executable" | grep -F '@rpath/Sparkle.framework/Versions/B/Sparkle '
  otool -l "$app/Contents/MacOS/$executable" | grep -F 'path @executable_path/../Frameworks ('
  test -s "$app/Contents/Resources/Sparkle-LICENSE.txt"
  test "$(plutil -extract CFBundleShortVersionString raw "$framework/Resources/Info.plist")" = 2.11.0
  for component in "$helpers/XPCServices/Installer.xpc" "$helpers/XPCServices/Downloader.xpc" \
      "$helpers/Autoupdate" "$helpers/Updater.app" "$framework" "$app"; do
    "${verify[@]}" "$component"
    if [[ "$mode" == developer-id ]]; then
      local metadata
      metadata="$(codesign --display --verbose=4 "$component" 2>&1)"
      grep -Eq '^CodeDirectory .+flags=.*runtime' <<< "$metadata"
      grep -Eq '^Timestamp=.' <<< "$metadata"
    fi
  done
  codesign --verify --strict --deep --all-architectures "$app"
}
