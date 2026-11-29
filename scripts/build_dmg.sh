#!/bin/bash
# Builds M-tovik.app (Release) and packages it into a drag-and-drop DMG ("M-tovik.dmg").
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="M-tovik"
DMG_PATH="$ROOT/$APP_NAME.dmg"
BUILD_DIR="$ROOT/build/DerivedData"
APP_PATH="$BUILD_DIR/Build/Products/Release/$APP_NAME.app"
STAGING="$ROOT/build/dmg-staging"
STAGED_APP_PATH="$STAGING/$APP_NAME.app"
SIGN_IDENTITY="Apple Development"

echo "==> Regenerating Xcode project with XcodeGen..."
xcodegen generate

echo "==> Building Release configuration..."
xcodebuild build \
    -project "$ROOT/$APP_NAME.xcodeproj" \
    -scheme "$APP_NAME" \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$BUILD_DIR" \
    -quiet

if [ ! -d "$APP_PATH" ]; then
    echo "ERROR: $APP_PATH not found after build" >&2
    exit 1
fi

echo "==> Preparing drag-and-drop staging folder..."
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R "$APP_PATH" "$STAGED_APP_PATH"
ln -s /Applications "$STAGING/Applications"

echo "==> Re-signing bundle (Apple Development identity, hardened runtime)..."
xattr -cr "$STAGED_APP_PATH" 2>/dev/null || true
codesign --force --deep --sign "$SIGN_IDENTITY" --options runtime --timestamp=none "$STAGED_APP_PATH"
codesign --verify --deep --strict "$STAGED_APP_PATH"

echo "==> Creating DMG..."
rm -f "$DMG_PATH"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -ov -format UDZO "$DMG_PATH"

rm -rf "$STAGING"
shasum -a 256 "$DMG_PATH" > "$DMG_PATH.sha256"

echo "==> Done: $DMG_PATH"
ls -lh "$DMG_PATH"
