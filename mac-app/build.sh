#!/usr/bin/env bash
# Build "Sentimen Lab.app" (SwiftPM → app bundle). Folder build ditaruh di luar iCloud.
set -euo pipefail
cd "$(dirname "$0")"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
SCRATCH="$HOME/Library/Caches/SentimenLab-build"
APP="/Applications/Sentimen Lab.app"   # di luar iCloud supaya codesign tidak terganggu metadata iCloud

swift build -c release --scratch-path "$SCRATCH"
BIN="$(swift build -c release --scratch-path "$SCRATCH" --show-bin-path)/SentimenLab"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SentimenLab"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
mkdir -p "$APP/Contents/Resources/Logos" && cp Resources/Logos/* "$APP/Contents/Resources/Logos/"   # logo resmi tiap sumber
xattr -cr "$APP"   # buang metadata iCloud/Finder supaya codesign tidak menolak
codesign --force --sign - "$APP" >/dev/null

echo "✓ $APP"
