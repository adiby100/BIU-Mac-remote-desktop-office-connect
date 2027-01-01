#!/bin/bash
# Builds "BIU Remote Desktop Office Connect for Mac.app" for Apple silicon and Intel Macs.
# Usage: ./build.sh [output folder]   (default: next to this script)
set -euo pipefail
OUT="$(cd "${1:-$(dirname "$0")}" && pwd)"
cd "$(dirname "$0")"
APP="BIU Remote Desktop Office Connect for Mac.app"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/$APP/Contents/MacOS" "$WORK/$APP/Contents/Resources" "$WORK/AppIcon.iconset"
swiftc -O -target arm64-apple-macosx14.0 Sources/*.swift -o "$WORK/arm64" & ARM=$!
swiftc -O -target x86_64-apple-macosx14.0 Sources/*.swift -o "$WORK/x86_64"
wait "$ARM"
lipo -create "$WORK/arm64" "$WORK/x86_64" -output "$WORK/$APP/Contents/MacOS/OfficeConnect"
swift icon.swift "$WORK/AppIcon.iconset"
iconutil -c icns "$WORK/AppIcon.iconset" -o "$WORK/$APP/Contents/Resources/AppIcon.icns"
cat > "$WORK/$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.office-connect</string>
<key>CFBundleName</key><string>BIU Remote Desktop Office Connect for Mac</string>
<key>CFBundleDisplayName</key><string>BIU Remote Desktop Office Connect for Mac</string>
<key>CFBundleExecutable</key><string>OfficeConnect</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.1</string>
<key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$WORK/$APP"
rm -rf "$OUT/$APP"
ditto "$WORK/$APP" "$OUT/$APP"
echo "Built $OUT/$APP"
