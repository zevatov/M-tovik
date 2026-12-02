#!/bin/bash
# Builds M-tovik.app (Release) and packages it into a branded drag-and-drop DMG
# ("M-tovik.dmg") at the repo root, styled identically to ReTypeR.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="M-tovik"
DMG_TITLE="$APP_NAME"
DMG_PATH="$ROOT/$APP_NAME.dmg"
BUILD_DIR="$ROOT/build/DerivedData"
APP_PATH="$BUILD_DIR/Build/Products/Release/$APP_NAME.app"
STAGING="$ROOT/build/dmg-staging"
STAGED_APP_PATH="$STAGING/$APP_NAME.app"
SIGN_IDENTITY="Apple Development"
DMGBUILD_BIN="${DMGBUILD_BIN:-/opt/anaconda3/bin/dmgbuild}"

if [ ! -f "$ROOT/dmg_background.png" ]; then
    echo "==> Generating Retina DMG background assets..."
    swift "$ROOT/scripts/generate_dmg_assets.swift"
fi

echo "==> Regenerating Xcode project with XcodeGen..."
xcodegen generate

echo "==> Building Release configuration (Universal arm64 + x86_64)..."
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

echo "==> Cleaning extended attributes (codesign detritus guard)..."
xattr -cr "$APP_PATH" 2>/dev/null || true

echo "==> Preparing drag-and-drop staging folder..."
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R "$APP_PATH" "$STAGED_APP_PATH"

echo "==> Re-signing bundle (Apple Development identity, hardened runtime)..."
xattr -cr "$STAGED_APP_PATH" 2>/dev/null || true
codesign --force --deep --sign "$SIGN_IDENTITY" --options runtime --timestamp=none "$STAGED_APP_PATH"

echo "==> Verifying signature..."
codesign --verify --deep --strict "$STAGED_APP_PATH" || {
    echo "ERROR: codesign verification failed" >&2
    exit 1
}

echo "==> Staged app size:"
du -sh "$STAGED_APP_PATH"

echo "==> Removing stale DMG..."
rm -f "$DMG_PATH"

if [ -x "$DMGBUILD_BIN" ]; then
    echo "==> Creating branded DMG via dmgbuild..."
    "$DMGBUILD_BIN" -s "$ROOT/dmg_settings.py" \
        -D app="$STAGED_APP_PATH" \
        -D background="$ROOT/dmg_background.png" \
        -D icon="$ROOT/scripts/dmg_assets/icon.icns" \
        "$DMG_TITLE" "$DMG_PATH"

    echo "==> Setting custom icon on DMG file..."
    swift "$ROOT/scripts/set_dmg_icon.swift" "$DMG_PATH" "$ROOT/scripts/dmg_assets/app_icon.png"
else
    echo "==> dmgbuild not found; falling back to hdiutil..."
    ln -s /Applications "$STAGING/Applications"
    hdiutil create -volname "$DMG_TITLE" -srcfolder "$STAGING" -ov -format UDZO "$DMG_PATH"
fi

rm -rf "$STAGING"
shasum -a 256 "$DMG_PATH" > "$DMG_PATH.sha256"

echo "==> Done: $DMG_PATH"
ls -lh "$DMG_PATH"
