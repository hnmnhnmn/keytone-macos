#!/bin/sh
# Builds the app and packs release/Keytone-<version>.dmg.
set -e
cd "$(dirname "$0")/.."
./build.sh
VERSION=$(cat VERSION)
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R Keytone.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cat > "$STAGE/How to install.txt" <<'T'
1. Drag Keytone into Applications, then open it from there.
2. macOS blocks the first launch because the app is not notarized by Apple:
   open System Settings > Privacy & Security, scroll down and click "Open Anyway".
3. Click "Allow access" in Keytone, turn it on under Input Monitoring,
   then click "It's on, reopen Keytone".

Keytone starts at login. You can turn that off in its menu.
It only reads key codes to play sounds. Nothing is stored or sent anywhere.
T
mkdir -p release
hdiutil create -quiet -ov -volname Keytone -srcfolder "$STAGE" -format UDZO "release/Keytone-$VERSION.dmg"
(cd release && shasum -a 256 "Keytone-$VERSION.dmg")
