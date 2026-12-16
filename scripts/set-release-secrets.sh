#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
repo=acent-labs/acent-project
env=acent-project-release
identity='Developer ID Application: ACENT Co., Ltd. (88UAF8RKTZ)'
sparkle_archive="${ACENT_PROJECT_SPARKLE_ARCHIVE:-$PWD/build/isolated-sparkle-2.11.0/sdk/Sparkle-2.11.0.tar.xz}"
sparkle_digest=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
work="$(mktemp -d)"
check="$work/check.keychain-db"
cleanup() {
  security delete-keychain "$check" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT
put() {
  gh secret set "$1" --env "$env" --repo "$repo"
  echo "  등록함: $1"
}
stop() {
  echo "  $1"
  exit 1
}

gh auth status >/dev/null 2>&1 || stop "gh 로그인이 필요합니다. 터미널에서 gh auth login을 먼저 실행해 주세요."

echo "1/3 Developer ID 인증서"
p12="$HOME/Desktop/developer-id.p12"
read -r -p "  .p12 파일 경로 [$p12]: " answer
p12="${answer:-$p12}"
test -f "$p12" || stop "파일이 없습니다: $p12"
read -r -s -p "  .p12를 내보낼 때 정한 암호: " p12_password
echo
security create-keychain -p "$(openssl rand -hex 16)" "$check"
security import "$p12" -k "$check" -f pkcs12 -P "$p12_password" >/dev/null 2>&1 || stop "암호가 틀렸거나 .p12 파일이 아닙니다."
security find-identity -p codesigning "$check" | grep -F "\"$identity\"" >/dev/null || stop "이 파일에 '$identity' 인증서와 개인키가 없습니다."
security delete-keychain "$check"
base64 -i "$p12" | put ACENT_PROJECT_DEVELOPER_ID_P12
printf '%s' "$p12_password" | put ACENT_PROJECT_DEVELOPER_ID_PASSWORD

echo "2/3 Apple 공증 API 키"
p8="$(ls -t "$HOME"/Downloads/AuthKey_*.p8 2>/dev/null | head -n 1 || true)"
read -r -p "  .p8 파일 경로 [${p8:-찾지 못함}]: " answer
p8="${answer:-$p8}"
test -f "$p8" || stop "파일이 없습니다: $p8"
key_id="$(basename "$p8" .p8)"
key_id="${key_id#AuthKey_}"
read -r -p "  Key ID [$key_id]: " answer
key_id="${answer:-$key_id}"
read -r -p "  Issuer ID(발급자 ID): " issuer
[[ "$issuer" =~ ^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$ ]] || stop "Issuer ID 형식이 아닙니다."
xcrun notarytool history --key "$p8" --key-id "$key_id" --issuer "$issuer" >/dev/null 2>&1 \
  || stop "Apple이 이 키를 받지 않았습니다. Key ID, Issuer ID와 키 권한(개발자 이상)을 확인해 주세요."
put ACENT_PROJECT_NOTARY_KEY < "$p8"
printf '%s' "$key_id" | put ACENT_PROJECT_NOTARY_KEY_ID
printf '%s' "$issuer" | put ACENT_PROJECT_NOTARY_ISSUER_ID

echo "3/3 업데이트 서명 키. 키체인 창이 한 번 뜨면 Mac 로그인 암호를 넣고 '허용'을 눌러 주세요."
test -f "$sparkle_archive" || stop "Sparkle 배포본이 없습니다: $sparkle_archive"
test "$(shasum -a 256 "$sparkle_archive" | cut -d ' ' -f 1)" = "$sparkle_digest" || stop "Sparkle 배포본 체크섬이 다릅니다."
mkdir "$work/sdk"
tar -xf "$sparkle_archive" -C "$work/sdk"
"$work/sdk/bin/generate_keys" --account git-desk-updates -x "$work/sparkle.key" >/dev/null || stop "키체인에서 업데이트 서명 키를 꺼내지 못했습니다."
test -s "$work/sparkle.key" || stop "업데이트 서명 키 파일이 비어 있습니다."
put ACENT_PROJECT_SPARKLE_PRIVATE_KEY < "$work/sparkle.key"
rm -P "$work/sparkle.key"

echo
echo "완료했습니다. 등록된 비밀값 이름:"
gh secret list --env "$env" --repo "$repo"
echo
echo "$p12 와 $p8 은 안전한 곳(예: 1Password)에 보관한 뒤 지워도 됩니다. .p8은 Apple에서 다시 받을 수 없습니다."
