#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT/build"
APP_DIR="$BUILD_DIR/TransitDrop.app"
CONTENTS="$APP_DIR/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS" "$RESOURCES"

/usr/bin/swiftc \
  -target arm64-apple-macos26.0 \
  -O \
  -framework AppKit \
  -framework Foundation \
  "$ROOT/src/App/"*.swift \
  -o "$MACOS/TransitDrop"

/usr/bin/swiftc \
  -target arm64-apple-macos26.0 \
  -O \
  -framework Foundation \
  "$ROOT/src/Host/"*.swift \
  -o "$MACOS/TransitDropHost"

cp "$ROOT/app/Info.plist" "$CONTENTS/Info.plist"
chmod +x "$MACOS/TransitDrop" "$MACOS/TransitDropHost"

echo "Built $APP_DIR"

