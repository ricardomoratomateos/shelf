#!/bin/sh
# Builds dist/Shelf.app and its disk image. Set SIGN_IDENTITY to sign with a certificate instead of ad hoc.
set -eu
identity=${SIGN_IDENTITY:--}
cd "$(dirname "$0")/.."
app=dist/Shelf.app
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/Shelf.iconset"
blood build shelf.main --release --opt z --lto full -o "$app/Contents/MacOS/shelf"
cp packaging/Info.plist "$app/Contents/Info.plist"

clang -fobjc-arc packaging/icon.m -framework AppKit -o "$work/icon"
"$work/icon" "$work/icon.png"
for size in 16 32 128 256; do
    double=$((size * 2))
    sips -z $size $size "$work/icon.png" --out "$work/Shelf.iconset/icon_${size}x${size}.png" >/dev/null
    sips -z $double $double "$work/icon.png" --out "$work/Shelf.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$work/Shelf.iconset" -o "$app/Contents/Resources/Shelf.icns"

codesign --force --options runtime --timestamp=none --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "built $app"

# The download: the app next to a link to Applications.
mkdir "$work/disk"
cp -R "$app" "$work/disk/"
ln -s /Applications "$work/disk/Applications"
rm -f dist/Shelf.dmg
hdiutil create -quiet -volname Shelf -srcfolder "$work/disk" -fs APFS -format ULMO dist/Shelf.dmg
echo "built dist/Shelf.dmg"
