#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
SPARKLE_EDKEY="${SPARKLE_EDKEY:-}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
UNIVERSAL="${UNIVERSAL:-0}"
CREATE_ARCHIVE="${CREATE_ARCHIVE:-0}"

cd "$ROOT_DIR"

echo "==> Building Aria2Flow ($VERSION, build $BUILD_NUMBER)..."
UNIVERSAL_TMP=""
if [[ "$UNIVERSAL" == "1" ]]; then
    # Build each slice separately with native SwiftPM and merge via lipo to avoid
    # SwiftPM 6.0's legacy XCBuild bug with multi---arch + .swiftLanguageMode(.v6).
    # Copy each slice out immediately since newer SwiftPM reuses a single Products/Release path.
    mkdir -p "$ROOT_DIR/dist"
    swift build -c release --arch arm64
    ARM64_BIN="$(swift build -c release --arch arm64 --show-bin-path)/Aria2Flow"
    cp "$ARM64_BIN" "$ROOT_DIR/dist/Aria2Flow-arm64"

    swift build -c release --arch x86_64
    X86_64_BIN="$(swift build -c release --arch x86_64 --show-bin-path)/Aria2Flow"
    cp "$X86_64_BIN" "$ROOT_DIR/dist/Aria2Flow-x86_64"

    UNIVERSAL_TMP="$ROOT_DIR/dist/Aria2Flow-universal"
    lipo -create -output "$UNIVERSAL_TMP" "$ROOT_DIR/dist/Aria2Flow-arm64" "$ROOT_DIR/dist/Aria2Flow-x86_64"
    rm -f "$ROOT_DIR/dist/Aria2Flow-arm64" "$ROOT_DIR/dist/Aria2Flow-x86_64"
    BIN_PATH="$UNIVERSAL_TMP"
else
    swift build -c release
    BIN_PATH="$(swift build -c release --show-bin-path)/Aria2Flow"
fi

if [[ ! -f "$BIN_PATH" ]]; then
    echo "ERROR: Built binary not found at $BIN_PATH" >&2
    exit 1
fi

APP_DIR="$ROOT_DIR/dist/Aria2Flow.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$APP_DIR/Contents/Frameworks"

cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/Aria2Flow"
chmod +x "$APP_DIR/Contents/MacOS/Aria2Flow"
if [[ -n "$UNIVERSAL_TMP" ]]; then
    rm -f "$UNIVERSAL_TMP"
fi

# Embed Sparkle.framework from SwiftPM artifact cache
SPARKLE_FW="$(find "$ROOT_DIR/.build" -type d -name "Sparkle.framework" | head -n 1 || true)"
if [[ -n "$SPARKLE_FW" ]]; then
    echo "==> Embedding Sparkle.framework..."
    cp -R "$SPARKLE_FW" "$APP_DIR/Contents/Frameworks/"
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP_DIR/Contents/MacOS/Aria2Flow" 2>/dev/null || true
else
    echo "WARNING: Sparkle.framework not found in .build" >&2
fi

# Generate AppIcon.icns
ICONSET_DIR="$ROOT_DIR/dist/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
swift "$ROOT_DIR/Packaging/generate_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$APP_DIR/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET_DIR"

# Render Info.plist (use '|' delimiter so Base64 Sparkle keys containing '/' never break sed)
ESCAPED_VERSION="${VERSION//&/\\&}"
ESCAPED_BUILD="${BUILD_NUMBER//&/\\&}"
ESCAPED_EDKEY="${SPARKLE_EDKEY//&/\\&}"
sed \
    -e "s|__VERSION__|$ESCAPED_VERSION|g" \
    -e "s|__BUILD__|$ESCAPED_BUILD|g" \
    -e "s|__SPARKLE_EDKEY__|$ESCAPED_EDKEY|g" \
    "$ROOT_DIR/Packaging/Info.plist" > "$APP_DIR/Contents/Info.plist"

# Sign Sparkle nested components & main bundle
echo "==> Signing app bundle (identity: $CODESIGN_IDENTITY)..."
if [[ -d "$APP_DIR/Contents/Frameworks/Sparkle.framework" ]]; then
    if [[ "$CODESIGN_IDENTITY" == "-" ]]; then
        codesign --force --deep --sign - "$APP_DIR"
    else
        codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Installer.xpc" || true
        codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Downloader.xpc" || true
        codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR/Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate" || true
        codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR/Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app" || true
        codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR/Contents/Frameworks/Sparkle.framework"
        codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR"
    fi
else
    codesign --force --sign "$CODESIGN_IDENTITY" "$APP_DIR"
fi

echo "==> Built: $APP_DIR"

if [[ "$CREATE_ARCHIVE" == "1" ]]; then
    ZIP_PATH="$ROOT_DIR/dist/Aria2Flow-${VERSION}.zip"
    rm -f "$ZIP_PATH"
    ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"
    echo "==> Archive: $ZIP_PATH"
    shasum -a 256 "$ZIP_PATH"
fi
