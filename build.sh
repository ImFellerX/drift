#!/bin/bash
# Builds Drift.app (universal: Apple Silicon + Intel) into ./build
# Usage: ./build.sh          build the app
#        ./build.sh --zip    also package build/Drift.zip for a release
set -euo pipefail
cd "$(dirname "$0")"
APP=build/Drift.app
BIN="$APP/Contents/MacOS/Drift"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/obj

for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -target "$ARCH-apple-macos14.0" \
    Sources/*.swift -o "build/obj/Drift-$ARCH" \
    -framework AppKit -framework SpriteKit -framework ServiceManagement
done
lipo -create build/obj/Drift-arm64 build/obj/Drift-x86_64 -output "$BIN"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Drift</string>
  <key>CFBundleDisplayName</key><string>Drift</string>
  <key>CFBundleIdentifier</key><string>local.drift.snow</string>
  <key>CFBundleExecutable</key><string>Drift</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP ($(lipo -archs "$BIN"))"

if [[ "${1:-}" == "--zip" ]]; then
  rm -f build/Drift.zip
  ditto -c -k --keepParent "$APP" build/Drift.zip
  echo "Packaged build/Drift.zip"
fi
