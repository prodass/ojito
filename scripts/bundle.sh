#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Ojito"
CONFIGURATION="${CONFIGURATION:-Release}"
OUT="build.noindex"
DERIVED="$OUT/DerivedData"

command -v xcodegen >/dev/null || { echo "Falta XcodeGen: brew install xcodegen" >&2; exit 1; }
if ! xcodebuild -version >/dev/null 2>&1; then
  if [ -d /Applications/Xcode.app ]; then
    echo "Xcode está instalado pero no seleccionado: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer" >&2
  else
    echo "Falta Xcode (las Command Line Tools no alcanzan)" >&2
  fi
  exit 1
fi

VERSION_SETTINGS=()
if [ -n "${VERSION:-}" ]; then
  VERSION_SETTINGS=("MARKETING_VERSION=$VERSION" "CURRENT_PROJECT_VERSION=$VERSION")
fi

SIGNING_ARGS=()
SIGNING_CONFIG="App/Signing.local.xcconfig"
if [ -f "$SIGNING_CONFIG" ]; then
  SIGNING_ARGS=(-xcconfig "$SIGNING_CONFIG")
fi

xcodegen generate --spec App/project.yml --quiet
xcodebuild ${VERSION_SETTINGS[@]+"${VERSION_SETTINGS[@]}"} \
  ${SIGNING_ARGS[@]+"${SIGNING_ARGS[@]}"} \
  -project "App/$APP_NAME.xcodeproj" \
  -scheme "$APP_NAME" \
  -configuration "$CONFIGURATION" \
  -destination "generic/platform=macOS" \
  -derivedDataPath "$DERIVED" \
  build

rm -rf "$OUT/$APP_NAME.app"
cp -R "$DERIVED/Build/Products/$CONFIGURATION/$APP_NAME.app" "$OUT/$APP_NAME.app"
"/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister" -u "$DERIVED/Build/Products/$CONFIGURATION/$APP_NAME.app" 2>/dev/null || true
echo "Listo: $OUT/$APP_NAME.app"
