#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Ojito"
CONFIGURATION="${CONFIGURATION:-Release}"
DERIVED="build/DerivedData"

command -v xcodegen >/dev/null || { echo "Falta XcodeGen: brew install xcodegen" >&2; exit 1; }
xcodebuild -version >/dev/null 2>&1 || { echo "Falta Xcode (las Command Line Tools no alcanzan)" >&2; exit 1; }

xcodegen generate --spec App/project.yml --quiet
xcodebuild \
  -project "App/$APP_NAME.xcodeproj" \
  -scheme "$APP_NAME" \
  -configuration "$CONFIGURATION" \
  -destination "generic/platform=macOS" \
  -derivedDataPath "$DERIVED" \
  build

rm -rf "build/$APP_NAME.app"
cp -R "$DERIVED/Build/Products/$CONFIGURATION/$APP_NAME.app" "build/$APP_NAME.app"
echo "Listo: build/$APP_NAME.app"
