#!/bin/bash
# Builds M-tovik.app (Release) and packages it into a branded drag-and-drop DMG
# ("M-tovik.dmg") at the repo root, styled identically to ReTypeR / SingAR.
#
# Single source of truth for version:
#   - Sources/App/AppVersion.swift (`static let current`)
#   - project.yml (`MARKETING_VERSION`)
# Both must match; script fails on mismatch or missing version.
#
# Usage:
#   ./scripts/build_dmg.sh [--dry-run] [--require-tag] [--help]
set -euo pipefail

DRY_RUN=0
REQUIRE_TAG=0
for arg in "$@"; do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        --require-tag) REQUIRE_TAG=1 ;;
        --help|-h)
            sed -n '1,15p' "$0"
            exit 0
            ;;
        *)
            echo "ERROR: unknown argument: $arg (see --help)" >&2
            exit 1
            ;;
    esac
done

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="M-tovik"
DMG_TITLE="$APP_NAME"
DMG_PATH="$ROOT/$APP_NAME.dmg"
SHA_PATH="$DMG_PATH.sha256"
BUILD_DIR="$ROOT/build/DerivedData"
APP_PATH="$BUILD_DIR/Build/Products/Release/$APP_NAME.app"
STAGING="$ROOT/build/dmg-staging"
STAGED_APP_PATH="$STAGING/$APP_NAME.app"
SIGN_IDENTITY="Apple Development"
DMGBUILD_BIN="${DMGBUILD_BIN:-$(command -v dmgbuild 2>/dev/null || echo /opt/anaconda3/bin/dmgbuild)}"

APPVERSION_FILE="$ROOT/Sources/App/AppVersion.swift"
PROJECT_YML="$ROOT/project.yml"

VERSION=$(grep 'static let current' "$APPVERSION_FILE" 2>/dev/null | sed -E 's/.*"([^"]+)".*/\1/' || true)
YML_VERSION=$(grep 'MARKETING_VERSION:' "$PROJECT_YML" 2>/dev/null | sed -E 's/.*"([^"]+)".*/\1/' || true)

if [ -z "${VERSION:-}" ] || [ -z "${YML_VERSION:-}" ]; then
    echo "ERROR: version missing in AppVersion.swift ('$VERSION') or project.yml ('$YML_VERSION')" >&2
    exit 1
fi
if ! [[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "ERROR: version '$VERSION' from AppVersion.current is not SemVer X.Y.Z" >&2
    exit 1
fi
if [ "$VERSION" != "$YML_VERSION" ]; then
    echo "ERROR: version mismatch: AppVersion.swift=$VERSION != project.yml MARKETING_VERSION=$YML_VERSION" >&2
    exit 1
fi
echo "==> Version source verified: v$VERSION"

if git rev-parse --git-dir >/dev/null 2>&1; then
    if git tag --list | grep -qx "v$VERSION"; then
        echo "==> Git tag check: v$VERSION exists."
    else
        MSG="WARNING: git tag v$VERSION not found for AppVersion.current=$VERSION."
        if [ "$REQUIRE_TAG" -eq 1 ]; then
            echo "ERROR: $MSG" >&2
            exit 1
        else
            echo "$MSG" >&2
        fi
    fi
fi

if [ "$DRY_RUN" -eq 1 ]; then
    echo "==> DRY-RUN OK: version=$VERSION, project.yml synced, build_dmg.sh checks passed."
    exit 0
fi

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

echo "==> Verifying Universal architectures..."
ARCHS=$(lipo -archs "$APP_PATH/Contents/MacOS/$APP_NAME")
echo "    Architectures: $ARCHS"
if [[ "$ARCHS" != *"arm64"* ]] || [[ "$ARCHS" != *"x86_64"* ]]; then
    echo "ERROR: expected universal arm64 + x86_64 binary, got: $ARCHS" >&2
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

echo "==> spctl assessment (informational — non-notarized rejection is expected)..."
spctl -a -t exec -vv "$STAGED_APP_PATH" || echo "INFO: spctl rejected as expected without notarization."

echo "==> Staged app size:"
du -sh "$STAGED_APP_PATH"

# Preserve previous DMG + checksum for rollback (SingAR pattern)
if [ -f "$DMG_PATH" ]; then
    PREV_DMG="${DMG_PATH%.dmg}.prev.dmg"
    echo "==> Preserving previous DMG for rollback: $PREV_DMG"
    mv -f "$DMG_PATH" "$PREV_DMG"
    if [ -f "$SHA_PATH" ]; then
        mv -f "$SHA_PATH" "${PREV_DMG}.sha256"
    fi
fi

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
(cd "$ROOT" && shasum -a 256 "$(basename "$DMG_PATH")") | tee "$SHA_PATH"

echo "==> Done: $DMG_PATH"
ls -lh "$DMG_PATH" "$SHA_PATH"
