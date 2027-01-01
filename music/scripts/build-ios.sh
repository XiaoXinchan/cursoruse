#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IOS="$ROOT/ios"
DIST="$ROOT/dist"
SCHEME="MoeKoeMusic"
OUTPUT_NAME="HMMusic"

if [ -d "$ROOT/web/node_modules/kugoumusicapi" ] && command -v node >/dev/null 2>&1; then
  node "$ROOT/scripts/bundle-kugou.mjs"
fi

cd "$IOS"
xcodegen generate

mkdir -p "$DIST"

echo "Building iOS Simulator app..."
xcodebuild \
  -project MoeKoeMusic.xcodeproj \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination "generic/platform=iOS Simulator" \
  -derivedDataPath "$IOS/build/simulator" \
  CODE_SIGNING_ALLOWED=NO \
  build

SIM_APP="$(find "$IOS/build/simulator/Build/Products" -name 'MoeKoeMusic.app' -type d | head -n 1)"
rm -rf "$DIST/$OUTPUT_NAME-Simulator.app"
cp -R "$SIM_APP" "$DIST/$OUTPUT_NAME-Simulator.app"

echo "Building unsigned iPhone OS app..."
xcodebuild \
  -project MoeKoeMusic.xcodeproj \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -derivedDataPath "$IOS/build/iphoneos" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

DEVICE_APP="$(find "$IOS/build/iphoneos/Build/Products" -name 'MoeKoeMusic.app' -type d | head -n 1)"
rm -rf "$DIST/$OUTPUT_NAME.app" "$DIST/Payload" "$DIST/$OUTPUT_NAME.ipa"
cp -R "$DEVICE_APP" "$DIST/$OUTPUT_NAME.app"
mkdir -p "$DIST/Payload"
cp -R "$DEVICE_APP" "$DIST/Payload/$OUTPUT_NAME.app"
(
  cd "$DIST"
  zip -qry "$OUTPUT_NAME.ipa" Payload
  rm -rf Payload
)

mkdir -p "$ROOT/release"
cp "$DIST/$OUTPUT_NAME.ipa" "$ROOT/release/$OUTPUT_NAME.ipa"

echo "Outputs:"
echo "  $DIST/$OUTPUT_NAME-Simulator.app"
echo "  $DIST/$OUTPUT_NAME.app"
echo "  $DIST/$OUTPUT_NAME.ipa"
echo "  $ROOT/release/$OUTPUT_NAME.ipa"
