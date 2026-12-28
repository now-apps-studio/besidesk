#!/bin/sh
# Builds the app, for Apple silicon and Intel Macs.
#   sh build-app.sh            -> build/<NAME>.app
#   sh build-app.sh --install  -> also copies it to /Applications and starts it
#   sh build-app.sh --zip      -> also makes build/<NAME>-<VERSION>.zip, the file to give to other people
set -eu
cd "$(dirname "$0")"

# the only place to change the name (a new ID also starts with fresh settings)
NAME="Besidesk"
ID="local.besidesk"
VERSION="0.2"

OUT="build/$NAME.app"
rm -rf "$OUT" build/arm64 build/x86_64
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -target "$ARCH-apple-macos13.0" Sources/*.swift -o "build/$ARCH" &
done
wait
lipo -create build/arm64 build/x86_64 -output "$OUT/Contents/MacOS/$NAME" # fails when one of them did not build
rm build/arm64 build/x86_64
cp -R characters "$OUT/Contents/Resources/characters"
cp AppIcon.icns "$OUT/Contents/Resources/AppIcon.icns" # made by make-icon.swift
rm -rf "$OUT"/Contents/Resources/characters/*/preview "$OUT"/Contents/Resources/characters/*/README.md # reference only

cat > "$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force -s - "$OUT" # ad-hoc signature: on other Macs the first launch has to be allowed in System Settings
echo "built $OUT"

if [ "${1:-}" = "--install" ]; then
  osascript -e "if application id \"$ID\" is running then quit app id \"$ID\"" >/dev/null 2>&1 || true
  sleep 1
  rm -rf "/Applications/$NAME.app"
  cp -R "$OUT" /Applications/
  open "/Applications/$NAME.app"
  echo "installed /Applications/$NAME.app"
fi

if [ "${1:-}" = "--zip" ]; then
  ZIP="build/$NAME-$VERSION.zip"
  rm -f "$ZIP"
  ditto -c -k --norsrc --keepParent "$OUT" "$ZIP"
  echo "made $ZIP"
fi
