#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST="$ROOT/dist"
APP="$DIST/MorphCursor.app"
CONTENTS="$APP/Contents"

cd "$ROOT"
swift run -c release CoreTests
swift run -c release RenderingTests
TEST_PLUGINS="$(dirname "$(xcrun --find swiftc)")/../lib/swift/host/plugins/testing"
if [[ -f "$TEST_PLUGINS/libTestingMacros.dylib" ]]; then
  swift test --disable-xctest --filter MacTests -Xswiftc -plugin-path -Xswiftc "$TEST_PLUGINS"
else
  swift test --filter MacTests
fi
swift build -c release --product MorphCursor
swift build -c release --product MorphCursorUpdater

BIN_DIR="$(swift build -c release --show-bin-path)"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Helpers" "$CONTENTS/Resources"
cp "$BIN_DIR/MorphCursor" "$CONTENTS/MacOS/MorphCursor"
cp "$BIN_DIR/MorphCursorUpdater" "$CONTENTS/Helpers/MorphCursorUpdater"
cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
cp "$ROOT/Resources/settings.json" "$CONTENTS/Resources/settings.json"
cp "$ROOT/Resources/RELEASE_NOTES.md" "$CONTENTS/Resources/RELEASE_NOTES.md"

ICONSET="$DIST/AppIcon.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
swift "$ROOT/scripts/generate-icon.swift" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$CONTENTS/Resources/AppIcon.icns"
rm -rf "$ICONSET"

plutil -lint "$CONTENTS/Info.plist"
codesign --force --sign - "$CONTENTS/Helpers/MorphCursorUpdater"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"

file "$CONTENTS/MacOS/MorphCursor"
file "$CONTENTS/Helpers/MorphCursorUpdater"
codesign -dv --verbose=2 "$APP" 2>&1 | sed -n '1,12p'
printf 'Built %s\n' "$APP"
