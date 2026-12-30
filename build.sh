#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ "$(uname -s)" != Darwin ]]; then
  echo "This build requires macOS and Apple Command Line Tools (or Xcode)." >&2
  exit 1
fi
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Install Apple developer tools: xcode-select --install" >&2
  exit 1
fi
ARCH="$(uname -m)"
case "$ARCH" in arm64|x86_64) ;; *) echo "Unsupported architecture: $ARCH"; exit 1;; esac
BUILD="$PWD/build"
APP="$BUILD/LifeOS.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/LifeOS.html "$APP/Contents/Resources/LifeOS.html"
plutil -lint "$APP/Contents/Info.plist"
ICONSET="$BUILD/LifeOS.iconset"
mkdir -p "$ICONSET"
for SIZE in 16 32 128 256 512; do
  sips -z "$SIZE" "$SIZE" Resources/Icon.png --out "$ICONSET/icon_${SIZE}x${SIZE}.png" >/dev/null
  DOUBLE=$((SIZE * 2))
  sips -z "$DOUBLE" "$DOUBLE" Resources/Icon.png --out "$ICONSET/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/LifeOS.icns"
echo "Building LifeOS for ${ARCH}..."
xcrun swiftc -O -target "${ARCH}-apple-macos13.0" Sources/main.swift Sources/ReminderScheduler.swift -o "$APP/Contents/MacOS/LifeOS" -framework AppKit -framework WebKit -framework UserNotifications -framework CryptoKit
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
echo "Built: $APP"
open "$APP"
