#!/usr/bin/env bash
# Arma build/VPSMonitor.app (release, firma ad-hoc). Requiere Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="VPSMonitor"
BUNDLE_ID="com.simix.vpsmonitor"
VERSION="${VERSION:-0.1.0}"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"

swift build -c release --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"

# Bundles de recursos de SwiftPM (collector.sh, etc.)
find "$BIN_DIR" -maxdepth 1 -name "*.bundle" -exec cp -R {} "$APP/Contents/Resources/" \;

sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUNDLE_ID__/$BUNDLE_ID/g" -e "s/__NAME__/$APP_NAME/g" \
  scripts/Info.plist > "$APP/Contents/Info.plist"

codesign --force --deep --sign - "$APP"
echo "Listo: $APP"
