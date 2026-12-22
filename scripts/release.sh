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
cat > "$STAGE/Huong dan cai dat.txt" <<'T'
1. Kéo Keytone vào Applications, rồi mở Keytone từ Applications.
2. Lần đầu macOS sẽ chặn vì app chưa có chứng thực của Apple:
   vào System Settings > Privacy & Security, kéo xuống bấm "Open Anyway".
3. Bấm "Cấp quyền" trong app, bật Keytone ở Input Monitoring,
   rồi bấm "Đã bật, mở lại app".

Keytone tự chạy khi bật máy. Tắt được trong menu của app.
App chỉ đọc mã phím để phát tiếng, không lưu và không gửi đi đâu.
T
mkdir -p release
hdiutil create -quiet -ov -volname Keytone -srcfolder "$STAGE" -format UDZO "release/Keytone-$VERSION.dmg"
(cd release && shasum -a 256 "Keytone-$VERSION.dmg")
