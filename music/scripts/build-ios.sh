#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IOS="$ROOT/ios"
DIST="$ROOT/dist"
SCHEME="MoeKoeMusic"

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
rm -rf "$DIST/MoeKoeMusic-Simulator.app"
cp -R "$SIM_APP" "$DIST/MoeKoeMusic-Simulator.app"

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
rm -rf "$DIST/MoeKoeMusic.app" "$DIST/Payload" "$DIST/MoeKoeMusic.ipa"
cp -R "$DEVICE_APP" "$DIST/MoeKoeMusic.app"
mkdir -p "$DIST/Payload"
cp -R "$DEVICE_APP" "$DIST/Payload/MoeKoeMusic.app"
(
  cd "$DIST"
  zip -qry MoeKoeMusic.ipa Payload
  rm -rf Payload
)

cp "$DIST/MoeKoeMusic.ipa" "$ROOT/release/MoeKoeMusic.ipa"

echo "Outputs:"
echo "  $DIST/MoeKoeMusic-Simulator.app"
echo "  $DIST/MoeKoeMusic.app"
echo "  $DIST/MoeKoeMusic.ipa"
echo "  $ROOT/release/MoeKoeMusic.ipa"
