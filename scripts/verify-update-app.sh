#!/bin/bash
set -euo pipefail
app="${1:?app bundle required}"
plist="$app/Contents/Info.plist"
requirement='anchor apple generic and identifier "app.git-desk.mac" and certificate leaf[subject.OU] = "88UAF8RKTZ" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
codesign --verify --deep --strict --verbose=2 -R="$requirement" "$app"
signature="$(codesign --display --verbose=4 "$app" 2>&1)"
grep -Eq '^CodeDirectory .+flags=.*runtime' <<< "$signature"
grep -Eq '^Timestamp=.' <<< "$signature"
test "$(plutil -extract CFBundleIdentifier raw "$plist")" = app.git-desk.mac
build="$(plutil -extract CFBundleVersion raw "$plist")"
[[ "$build" =~ ^[1-9][0-9]*$ ]]
test "$(plutil -extract CFBundleShortVersionString raw "$plist")" = "0.5.$build"
if [[ -n "${2:-}" ]]; then test "$build" = "$2"; fi
