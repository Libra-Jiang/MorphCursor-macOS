#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/dist/MorphCursor.app"
BINARY="$APP/Contents/MacOS/MorphCursor"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Resources/Info.plist")"
ARCHIVE="MorphCursor-${VERSION}-macos-arm64.zip"

if [[ "$(lipo -archs "$BINARY")" != arm64 ]]; then
  echo 'Release must be an arm64 build.' >&2
  exit 1
fi

codesign --verify --deep --strict "$APP"
cd "$ROOT/dist"
rm -f "$ARCHIVE" SHA256SUMS.txt
ditto -c -k --sequesterRsrc --keepParent 'MorphCursor.app' "$ARCHIVE"
shasum -a 256 "$ARCHIVE" > SHA256SUMS.txt
unzip -tq "$ARCHIVE"
cat SHA256SUMS.txt
