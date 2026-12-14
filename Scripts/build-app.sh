#!/bin/bash
set -euo pipefail

# Builds StoryDock.app (executable StoryDock, CFBundleIdentifier io.github.simoneobo.storydock).
# Data saved by builds made before the rename is moved at first launch by LegacyDataMigration.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD="$ROOT/build"
STAGE="$BUILD/StoryDock"
APP="$STAGE/StoryDock.app"
ZIP="$BUILD/StoryDock.zip"

cd "$ROOT"
swift build -c release --product StoryDock
BIN_DIR="$(swift build -c release --show-bin-path)"

rm -rf "$BUILD/StoryDock.app" "$STAGE" "$ZIP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/StoryDock" "$APP/Contents/MacOS/StoryDock"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
# Localizations (Italian, English fallback): SwiftUI and StoryDockCore both read them from the main bundle.
for LPROJ in "$ROOT"/Resources/*.lproj; do
    cp -R "$LPROJ" "$APP/Contents/Resources/"
done
plutil -lint "$APP/Contents/Info.plist" >/dev/null
plutil -lint "$APP"/Contents/Resources/*.lproj/* >/dev/null

codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

cp "$ROOT/LEGGIMI.txt" "$STAGE/LEGGIMI.txt"
ditto -c -k --keepParent "$STAGE" "$ZIP"

# App also exposed at build/StoryDock.app for direct use.
ditto "$APP" "$BUILD/StoryDock.app"

echo "App: $BUILD/StoryDock.app"
echo "Zip: $ZIP"
