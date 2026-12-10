#!/usr/bin/env zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/build/DroidBox.app"
DMG_PATH="$ROOT_DIR/build/DroidBox.dmg"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
CREATE_DMG=false
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

for arg in "$@"; do
    case "$arg" in
        --dmg)
            CREATE_DMG=true
            ;;
        *)
            echo "Unknown option: $arg" >&2
            echo "Usage: $0 [--dmg]" >&2
            exit 1
            ;;
    esac
done

echo "Building DroidBox (release)..."
swift build -c release --package-path "$ROOT_DIR"

BIN_PATH="$(swift build -c release --show-bin-path --package-path "$ROOT_DIR")/DroidBox"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/DroidBox"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
if [ -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

if command -v codesign >/dev/null 2>&1; then
    echo "Signing $APP_DIR (identity: $SIGN_IDENTITY)..."
    codesign --force --deep --options runtime --sign "$SIGN_IDENTITY" \
        --entitlements "$ROOT_DIR/Resources/DroidBox.entitlements" "$APP_DIR" || true
fi

echo "Done: $APP_DIR"

if [ "$CREATE_DMG" = true ]; then
    STAGE_DIR="$(mktemp -d)"
    trap 'rm -rf "$STAGE_DIR"' EXIT
    cp -R "$APP_DIR" "$STAGE_DIR/DroidBox.app"
    ln -s /Applications "$STAGE_DIR/Applications"
    rm -f "$DMG_PATH"
    echo "Creating DMG at $DMG_PATH..."
    hdiutil create -volname "DroidBox" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH"
    echo "Done: $DMG_PATH"
fi
