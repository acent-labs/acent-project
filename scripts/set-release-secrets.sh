#!/bin/bash
set +x
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
source scripts/signing-keychain.sh
repo=acent-labs/acent-project
env=acent-project-release
identity='Developer ID Application: ACENT Co., Ltd. (88UAF8RKTZ)'
sparkle_url=https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-2.11.0.tar.xz
sparkle_digest=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
sparkle_archive="${ACENT_PROJECT_SPARKLE_ARCHIVE:-$PWD/build/isolated-sparkle-2.11.0/sdk/Sparkle-2.11.0.tar.xz}"
work="$(mktemp -d)"
check="$work/check.keychain-db"
cleanup() {
  security delete-keychain "$check" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT
stop() {
  echo "  $1"
  echo "  아무 값도 등록하지 않았습니다."
  exit 1
}
ask_path() {
  local answer
  read -r -p "  $1 [$2]: " answer
  answer="${answer:-$2}"
  answer="${answer//\\/}"
  answer="${answer#\'}"
  answer="${answer%\'}"
  answer="${answer#\"}"
  answer="${answer%\"}"
  printf '%s' "$answer"
}
put() {
  gh secret set "$1" --env "$env" --repo "$repo"
  echo "  등록함: $1"
}

gh auth status >/dev/null 2>&1 || stop "gh 로그인이 필요합니다. 터미널에서 gh auth login을 먼저 실행해 주세요."

echo "1/3 Developer ID 인증서(.p12)"
p12="$(ask_path ".p12 파일 경로" "$HOME/Desktop/developer-id.p12")"
test -f "$p12" || stop "파일이 없습니다: $p12"
IFS= read -r -s -p "  .p12를 내보낼 때 정한 암호: " p12_password
echo
test -n "$p12_password" || stop "암호가 비어 있습니다. 암호를 정해 다시 내보내 주세요."
check_password="$(openssl rand -hex 16)"
run_signing_keychain_command create-keychain -p "$check_password" "$check"
run_signing_keychain_command unlock-keychain -p "$check_password" "$check"
run_signing_keychain_command import "$p12" -k "$check" -f pkcs12 -P "$p12_password" || stop "암호가 틀렸거나 .p12 파일이 아닙니다."
security find-identity -p codesigning "$check" | grep -F "\"$identity\"" >/dev/null || stop "이 파일에 '$identity' 인증서와 개인키가 없습니다."
security delete-keychain "$check"
echo "  확인함"

echo "2/3 Apple 공증 API 키(.p8)"
p8="$(ls -t "$HOME"/Downloads/AuthKey_*.p8 2>/dev/null | head -n 1 || true)"
p8="$(ask_path ".p8 파일 경로" "${p8:-찾지 못함}")"
test -f "$p8" || stop "파일이 없습니다: $p8"
key_id="$(basename "$p8" .p8)"
key_id="${key_id#AuthKey_}"
read -r -p "  Key ID [$key_id]: " answer
key_id="${answer:-$key_id}"
[[ "$key_id" =~ ^[A-Z0-9]{10}$ ]] || stop "Key ID 형식이 아닙니다. App Store Connect의 키 목록에 있는 10자리 값입니다."
read -r -p "  Issuer ID(발급자 ID): " issuer
[[ "$issuer" =~ ^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$ ]] || stop "Issuer ID 형식이 아닙니다."
printf '%s\n' "$(cat "$p8")" > "$work/notary.p8"
xcrun notarytool history --key "$work/notary.p8" --key-id "$key_id" --issuer "$issuer" >/dev/null \
  || stop "Apple이 이 키를 받지 않았습니다. Key ID, Issuer ID와 키 권한(개발자 이상)을 확인해 주세요."
echo "  확인함"

echo "3/3 업데이트 서명 키. 키체인 창이 한 번 뜨면 Mac 로그인 암호를 넣고 '허용'을 눌러 주세요."
if [ ! -f "$sparkle_archive" ]; then
  sparkle_archive="$work/Sparkle-2.11.0.tar.xz"
  curl -fsSL --retry 3 -o "$sparkle_archive" "$sparkle_url" || stop "Sparkle 배포본을 내려받지 못했습니다."
fi
test "$(shasum -a 256 "$sparkle_archive" | cut -d ' ' -f 1)" = "$sparkle_digest" || stop "Sparkle 배포본 체크섬이 다릅니다."
mkdir "$work/sdk"
tar -xf "$sparkle_archive" -C "$work/sdk"
"$work/sdk/bin/generate_keys" --account git-desk-updates -x "$work/sparkle.key" >/dev/null || stop "키체인에서 업데이트 서명 키를 꺼내지 못했습니다."
test -s "$work/sparkle.key" || stop "업데이트 서명 키 파일이 비어 있습니다."
cat > "$work/public-key.swift" <<'SWIFT'
import CryptoKit
import Foundation
let text = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
guard let raw = Data(base64Encoded: text) else { exit(1) }
switch raw.count {
case 32: print(try Curve25519.Signing.PrivateKey(rawRepresentation: raw).publicKey.rawRepresentation.base64EncodedString())
case 96: print(raw.suffix(32).base64EncodedString())
default: exit(1)
}
SWIFT
derived="$(swift "$work/public-key.swift" "$work/sparkle.key" 2>/dev/null)" || stop "업데이트 서명 키 형식을 읽지 못했습니다."
expected="$(gh api "repos/$repo/environments/$env/variables/ACENT_PROJECT_UPDATE_PUBLIC_KEY" --jq .value)" \
  || stop "환경 변수 ACENT_PROJECT_UPDATE_PUBLIC_KEY를 읽지 못했습니다."
test "$derived" = "$expected" || stop "키체인의 업데이트 서명 키가 설치된 앱의 공개키와 다릅니다. 이 키로 서명하면 설치된 앱이 업데이트를 받지 못합니다."
echo "  확인함"

echo
echo "세 가지를 모두 확인했습니다. 여섯 값을 등록합니다."
base64 -i "$p12" | put ACENT_PROJECT_DEVELOPER_ID_P12
printf '%s' "$p12_password" | put ACENT_PROJECT_DEVELOPER_ID_PASSWORD
put ACENT_PROJECT_NOTARY_KEY < "$p8"
printf '%s' "$key_id" | put ACENT_PROJECT_NOTARY_KEY_ID
printf '%s' "$issuer" | put ACENT_PROJECT_NOTARY_ISSUER_ID
put ACENT_PROJECT_SPARKLE_PRIVATE_KEY < "$work/sparkle.key"

echo
echo "완료했습니다. 등록된 비밀값 이름:"
gh secret list --env "$env" --repo "$repo"
echo
echo "$p12 와 $p8 은 안전한 곳(예: 1Password)에 보관한 뒤 지워도 됩니다. .p8은 Apple에서 다시 받을 수 없습니다."
