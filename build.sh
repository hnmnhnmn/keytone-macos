#!/bin/sh
# Builds Keytone.app here. `./build.sh --install` also copies it to /Applications.
set -e
cd "$(dirname "$0")"
VERSION=$(cat VERSION)
# Universal: Apple Silicon and Intel.
for arch in arm64 x86_64; do
  swift build -c release --quiet --triple $arch-apple-macosx14.0
done
if [ ! -f Resources/AppIcon.icns ]; then
  swift scripts/icon.swift AppIcon.iconset
  iconutil -c icns AppIcon.iconset -o Resources/AppIcon.icns
  rm -r AppIcon.iconset
fi
APP=Keytone.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
lipo -create .build/arm64-apple-macosx/release/Keytone .build/x86_64-apple-macosx/release/Keytone -output "$APP/Contents/MacOS/Keytone"
cp -R Resources "$APP/Contents/Resources"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.huy.keytone</string>
<key>CFBundleName</key><string>Keytone</string>
<key>CFBundleExecutable</key><string>Keytone</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array>$(for l in en vi zh-Hans ja ko es fr de pt-BR ru hi; do printf '<string>%s</string>' $l; done)</array>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign "${SIGN_ID:--}" "$APP"
"$APP/Contents/MacOS/Keytone" --selftest
if [ "$1" = "--install" ]; then
  rm -rf "/Applications/$APP"
  cp -R "$APP" /Applications/
  echo "Installed: /Applications/$APP"
fi
