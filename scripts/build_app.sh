#!/usr/bin/env zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/build/DroidBox.app"
DMG_PATH="$ROOT_DIR/build/DroidBox.dmg"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
CREATE_DMG=false
UNIVERSAL=true
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
NOTARIZE_PROFILE="${NOTARIZE_PROFILE:-}"

for arg in "$@"; do
    case "$arg" in
        --dmg)
            CREATE_DMG=true
            ;;
        --native)
            UNIVERSAL=false
            ;;
        *)
            echo "Unknown option: $arg" >&2
            echo "Usage: $0 [--dmg] [--native]" >&2
            exit 1
            ;;
    esac
done

RAW_VERSION="${APP_VERSION:-}"
if [ -z "$RAW_VERSION" ]; then
    RAW_VERSION="$(git -C "$ROOT_DIR" describe --tags --abbrev=0 2>/dev/null || true)"
fi
RESOLVED_VERSION="${RAW_VERSION#v}"
RESOLVED_VERSION="${RESOLVED_VERSION#V}"
if [ -z "$RESOLVED_VERSION" ]; then
    RESOLVED_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/Resources/Info.plist" 2>/dev/null || echo '1.0.0')"
fi

RESOLVED_BUILD="${BUILD_NUMBER:-}"
if [ -z "$RESOLVED_BUILD" ]; then
    RESOLVED_BUILD="$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || echo '1')"
fi

ARCH_FLAGS=()
if [ "$UNIVERSAL" = true ]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
    echo "Building DroidBox $RESOLVED_VERSION ($RESOLVED_BUILD) [release, universal: arm64 + x86_64]..."
else
    echo "Building DroidBox $RESOLVED_VERSION ($RESOLVED_BUILD) [release, native arch]..."
fi

swift build -c release "${ARCH_FLAGS[@]}" --package-path "$ROOT_DIR"

BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path --package-path "$ROOT_DIR")"
BIN_PATH="$BIN_DIR/DroidBox"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/DroidBox"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $RESOLVED_VERSION" "$CONTENTS_DIR/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $RESOLVED_BUILD" "$CONTENTS_DIR/Info.plist"

if [ -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

if command -v xcrun >/dev/null 2>&1 && xcrun -f vtool >/dev/null 2>&1; then
    echo "Aligning Mach-O build version to macos 14.0 (sdk 14.0)..."
    xcrun vtool -set-build-version macos 14.0 14.0 -replace -output "$MACOS_DIR/DroidBox" "$MACOS_DIR/DroidBox"
fi

if command -v codesign >/dev/null 2>&1; then
    echo "Signing $APP_DIR (identity: $SIGN_IDENTITY)..."
    CODESIGN_ARGS=(--force --deep --sign "$SIGN_IDENTITY" --entitlements "$ROOT_DIR/Resources/DroidBox.entitlements")
    if [ "$SIGN_IDENTITY" != "-" ]; then
        CODESIGN_ARGS+=(--options runtime)
    fi
    codesign "${CODESIGN_ARGS[@]}" "$APP_DIR"
fi

echo "Done: $APP_DIR (v$RESOLVED_VERSION, build $RESOLVED_BUILD)"

if [ "$CREATE_DMG" = true ]; then
    STAGE_DIR="$(mktemp -d)"
    trap 'rm -rf "$STAGE_DIR"' EXIT
    cp -R "$APP_DIR" "$STAGE_DIR/DroidBox.app"
    ln -s /Applications "$STAGE_DIR/Applications"
    rm -f "$DMG_PATH"
    echo "Creating DMG at $DMG_PATH..."
    hdiutil create -volname "DroidBox" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH"
    echo "Done: $DMG_PATH"

    if [ -n "$NOTARIZE_PROFILE" ]; then
        echo "Submitting $DMG_PATH for notarization (profile: $NOTARIZE_PROFILE)..."
        xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARIZE_PROFILE" --wait
        xcrun stapler staple "$DMG_PATH"
        echo "Notarization complete: $DMG_PATH"
    fi
fi
