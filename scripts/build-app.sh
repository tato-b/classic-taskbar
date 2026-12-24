#!/usr/bin/env bash
# Builds a release binary and assembles build/ClassicTaskbar.app (ad-hoc signed).
#
#   scripts/build-app.sh          incremental release build
#   scripts/build-app.sh --clean  wipe .build and build/ first
#
# Needs only the Xcode Command Line Tools (swift, codesign, iconutil, plutil).
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$(pwd)"
APP_NAME="ClassicTaskbar"
BUILD_DIR="$ROOT/build"
APP="$BUILD_DIR/$APP_NAME.app"
BUNDLE_ID="io.github.tato-b.ClassicTaskbar"

if [[ "${1:-}" == "--clean" ]]; then
    echo "==> Cleaning"
    rm -rf "$ROOT/.build" "$BUILD_DIR"
fi

echo "==> Building release binary"
swift build -c release --product "$APP_NAME"
BIN_DIR="$(swift build -c release --show-bin-path)"
BIN="$BIN_DIR/$APP_NAME"
[[ -x "$BIN" ]] || { echo "error: binary not found at $BIN" >&2; exit 1; }

echo "==> Running self-test"
mkdir -p "$BUILD_DIR"
LOG="$BUILD_DIR/selftest.log"
"$BIN" --self-test > "$LOG" 2>&1 || { cat "$LOG"; echo "error: self-test failed" >&2; exit 1; }
tail -n 1 "$LOG"

VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' Sources/ClassicTaskbar/App/AppInfo.swift)"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

echo "==> Assembling $APP (version $VERSION, build $BUILD_NUMBER)"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" Resources/Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"
plutil -lint "$APP/Contents/Info.plist" > /dev/null

echo "==> Rendering icon"
ICONSET="$BUILD_DIR/AppIcon.iconset"
rm -rf "$ICONSET"
"$BIN" --render-icon "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

echo "==> Signing (ad-hoc)"
codesign --force --sign - --identifier "$BUNDLE_ID" --timestamp=none "$APP"
codesign --verify --strict --verbose=1 "$APP"

echo "==> Done: $APP"
echo "    Run it with:  open \"$APP\""
