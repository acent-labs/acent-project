#!/bin/bash
set +x
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
source scripts/signing-keychain.sh

work="$(mktemp -d)"
keychain="$work/test signing.keychain-db"
cleanup() {
  /usr/bin/security delete-keychain "$keychain" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT

keychain_password="$(openssl rand -hex 16)"
p12_password="$(openssl rand -hex 16)"$' \t\'"\\ %* $() '
p12="$work/fixture identity.p12"
identity="ACENT temporary signing test"
openssl req -new -newkey rsa:2048 -nodes -x509 -days 1 -subj "/CN=$identity" \
  -addext extendedKeyUsage=codeSigning -keyout "$work/key.pem" -out "$work/cert.pem" >/dev/null 2>&1
ACENT_TEST_P12_PASSWORD="$p12_password" openssl pkcs12 -export \
  -inkey "$work/key.pem" -in "$work/cert.pem" -out "$p12" -passout env:ACENT_TEST_P12_PASSWORD

run_signing_keychain_command create-keychain -p "$keychain_password" "$keychain"
/usr/bin/security lock-keychain "$keychain"
run_signing_keychain_command unlock-keychain -p "$keychain_password" "$keychain"

if run_signing_keychain_command import "$p12" -k "$keychain" -f pkcs12 -P "$keychain_password" -T /usr/bin/codesign 2>"$work/failure"; then
  echo "The test PKCS#12 accepted an incorrect password." >&2
  exit 1
fi
if [[ $(<"$work/failure") != "Keychain command failed: import" ]]; then
  echo "The failed import did not return the expected safe diagnostic." >&2
  exit 1
fi
run_signing_keychain_command import "$p12" -k "$keychain" -f pkcs12 -P "$p12_password" -T /usr/bin/codesign
run_signing_keychain_command set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keychain_password" "$keychain"
/usr/bin/security find-identity -p codesigning "$keychain" | grep -F "\"$identity\"" >/dev/null
echo "Temporary signing identity import and keychain checks passed."
