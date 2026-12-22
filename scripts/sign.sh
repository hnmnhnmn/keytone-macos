#!/bin/sh
# Signs an app. With the maintainer's certificate, macOS keeps the Input Monitoring permission across updates.
# Without it, the app gets an ad-hoc signature and works too, but asks again after each build.
set -e
KEYS="$HOME/.keytone-signing"
CHAIN="$KEYS/keytone.keychain-db"
if [ ! -f "$CHAIN" ]; then
  exec codesign --force --sign "${SIGN_ID:--}" "$1"
fi
ID=$(/usr/bin/openssl x509 -in "$KEYS/keytone.cer" -noout -fingerprint -sha1 | sed 's/.*=//; s/://g')
# codesign only finds keys in listed keychains, so list this one while signing.
OLD=$(security list-keychains -d user | sed 's/^ *"//; s/"$//' | grep -vxF "$CHAIN" || true)
use() { (IFS='
'; set -f; security list-keychains -d user -s $OLD "$@"); }
trap use EXIT
use "$CHAIN"
security unlock-keychain -p "$(cat "$KEYS/password")" "$CHAIN"
codesign --force --timestamp=none --sign "$ID" "$1"
