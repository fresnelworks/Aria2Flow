#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-10}"
SPARKLE_EDKEY="${SPARKLE_EDKEY:-}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
UNIVERSAL="${UNIVERSAL:-0}"
CREATE_ARCHIVE="${CREATE_ARCHIVE:-0}"
BUNDLE_ARIA2C="${BUNDLE_ARIA2C:-1}"
ARIA2C_SOURCE="${ARIA2C_SOURCE:-}"

cd "$ROOT_DIR"

echo "==> Building Aria2Flow ($VERSION, build $BUILD_NUMBER)..."
UNIVERSAL_TMP=""
BUILD_BIN_DIR=""
if [[ "$UNIVERSAL" == "1" ]]; then
    # Build each slice separately with native SwiftPM and merge via lipo to avoid
    # SwiftPM 6.0's legacy XCBuild bug with multi---arch + .swiftLanguageMode(.v6).
    mkdir -p "$ROOT_DIR/dist"
    swift build -c release --arch arm64
    BUILD_BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"
    cp "${BUILD_BIN_DIR}/Aria2Flow" "$ROOT_DIR/dist/Aria2Flow-arm64"

    swift build -c release --arch x86_64
    X86_64_BIN="$(swift build -c release --arch x86_64 --show-bin-path)/Aria2Flow"
    cp "$X86_64_BIN" "$ROOT_DIR/dist/Aria2Flow-x86_64"

    UNIVERSAL_TMP="$ROOT_DIR/dist/Aria2Flow-universal"
    lipo -create -output "$UNIVERSAL_TMP" "$ROOT_DIR/dist/Aria2Flow-arm64" "$ROOT_DIR/dist/Aria2Flow-x86_64"
    rm -f "$ROOT_DIR/dist/Aria2Flow-arm64" "$ROOT_DIR/dist/Aria2Flow-x86_64"
    BIN_PATH="$UNIVERSAL_TMP"
else
    swift build -c release
    BUILD_BIN_DIR="$(swift build -c release --show-bin-path)"
    BIN_PATH="${BUILD_BIN_DIR}/Aria2Flow"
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

# Bundle SwiftPM resource bundles (required by FresnelKit Bundle.module at runtime)
for res_bundle in "$BUILD_BIN_DIR"/FresnelKit_FresnelKit.bundle "$ROOT_DIR"/.build/*/release/FresnelKit_FresnelKit.bundle "$ROOT_DIR"/.build/out/Products/Release/FresnelKit_FresnelKit.bundle; do
    if [[ -d "$res_bundle" ]]; then
        echo "==> Embedding FresnelKit_FresnelKit.bundle..."
        ditto "$res_bundle" "$APP_DIR/Contents/Resources/FresnelKit_FresnelKit.bundle"
        break
    fi
done

# Embed Sparkle.framework from SwiftPM artifact cache
SPARKLE_FW="$(find "$ROOT_DIR/.build" -type d -name "Sparkle.framework" | head -n 1 || true)"
if [[ -n "$SPARKLE_FW" ]]; then
    echo "==> Embedding Sparkle.framework..."
    ditto "$SPARKLE_FW" "$APP_DIR/Contents/Frameworks/Sparkle.framework"
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP_DIR/Contents/MacOS/Aria2Flow" 2>/dev/null || true
else
    echo "WARNING: Sparkle.framework not found in .build" >&2
fi

# Bundle self-contained aria2c helper (relocating non-system Homebrew dylibs inside Contents/Frameworks/aria2-libs)
bundle_aria2c_helper() {
    local src_bin="$1"
    local helpers_dir="$APP_DIR/Contents/Helpers"
    local libs_dir="$APP_DIR/Contents/Frameworks/aria2-libs"
    local dst_bin="$helpers_dir/aria2c"

    mkdir -p "$helpers_dir" "$libs_dir"
    cp -L "$src_bin" "$dst_bin"
    chmod 755 "$dst_bin"

    # BFS over transitive non-system dylibs
    local queue=("$dst_bin")
    local visited="|"
    while [[ ${#queue[@]} -gt 0 ]]; do
        local target="${queue[0]}"
        queue=("${queue[@]:1}")

        while IFS= read -r dep; do
            [[ -z "$dep" ]] && continue
            case "$dep" in
                /System/*|/usr/lib/*|@*) continue ;;
            esac
            if [[ ! -f "$dep" ]]; then
                echo "WARNING: Referenced dylib missing while bundling aria2c: $dep" >&2
                continue
            fi
            local base
            base="$(basename "$dep")"
            local staged="$libs_dir/$base"
            if [[ "$visited" != *"|${base}|"* ]]; then
                visited="${visited}${base}|"
                cp -L "$dep" "$staged"
                chmod 755 "$staged"
                install_name_tool -id "@loader_path/$base" "$staged" 2>/dev/null || true
                queue+=("$staged")
            fi
            if [[ "$target" == "$dst_bin" ]]; then
                install_name_tool -change "$dep" "@executable_path/../Frameworks/aria2-libs/$base" "$target" 2>/dev/null || true
            else
                install_name_tool -change "$dep" "@loader_path/$base" "$target" 2>/dev/null || true
            fi
        done < <(otool -L "$target" | tail -n +2 | awk '{print $1}')
    done

    echo "==> Bundled self-contained aria2c helper (+ $(ls -1 "$libs_dir" | wc -l | tr -d ' ') relocated dylibs)"

    # Bundle OpenSSL legacy provider module (required by Homebrew OpenSSL 3/4 under Hardened Runtime)
    for crypto_lib in "$libs_dir"/libcrypto*.dylib; do
        [[ -f "$crypto_lib" ]] || continue
        local crypto_base
        crypto_base="$(basename "$crypto_lib")"
        local src_crypto=""
        src_crypto="$(otool -L "$src_bin" | awk '{print $1}' | grep 'libcrypto' | head -n 1 || true)"
        if [[ -n "$src_crypto" ]]; then
            local src_ossl_dir
            src_ossl_dir="$(dirname "$src_crypto")/ossl-modules"
            if [[ -f "$src_ossl_dir/legacy.dylib" ]]; then
                mkdir -p "$libs_dir/ossl-modules"
                cp -L "$src_ossl_dir/legacy.dylib" "$libs_dir/ossl-modules/legacy.dylib"
                chmod 755 "$libs_dir/ossl-modules/legacy.dylib"
                install_name_tool -id "@loader_path/legacy.dylib" "$libs_dir/ossl-modules/legacy.dylib" 2>/dev/null || true
                local orig_crypto_ref
                orig_crypto_ref="$(otool -L "$libs_dir/ossl-modules/legacy.dylib" | tail -n +2 | awk '{print $1}' | grep 'libcrypto' | head -n 1 || true)"
                if [[ -n "$orig_crypto_ref" ]]; then
                    install_name_tool -change "$orig_crypto_ref" "@loader_path/../$crypto_base" "$libs_dir/ossl-modules/legacy.dylib" 2>/dev/null || true
                fi
                echo "==> Bundled OpenSSL legacy provider module for Hardened Runtime"
            fi
        fi
        break
    done
}

if [[ "$BUNDLE_ARIA2C" == "1" ]]; then
    CANDIDATE_ARIA2C="$ARIA2C_SOURCE"
    if [[ -z "$CANDIDATE_ARIA2C" ]]; then
        for p in /opt/homebrew/bin/aria2c /usr/local/bin/aria2c "$(command -v aria2c 2>/dev/null || true)"; do
            if [[ -n "$p" && -x "$p" ]]; then
                CANDIDATE_ARIA2C="$p"
                break
            fi
        done
    fi
    if [[ -n "$CANDIDATE_ARIA2C" && -x "$CANDIDATE_ARIA2C" ]]; then
        bundle_aria2c_helper "$CANDIDATE_ARIA2C"
    else
        echo "INFO: aria2c not found locally; skipping bundled helper."
    fi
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

# Sign nested helpers, dylibs, Sparkle components & main bundle inside-out
echo "==> Signing app bundle (identity: $CODESIGN_IDENTITY)..."
if [[ "$CODESIGN_IDENTITY" == "-" ]]; then
    if [[ -d "$APP_DIR/Contents/Frameworks/aria2-libs/ossl-modules" ]]; then
        for mod in "$APP_DIR/Contents/Frameworks/aria2-libs/ossl-modules"/*.dylib; do
            [[ -f "$mod" ]] && codesign --force --sign - "$mod"
        done
    fi
    if [[ -d "$APP_DIR/Contents/Frameworks/aria2-libs" ]]; then
        for dylib in "$APP_DIR/Contents/Frameworks/aria2-libs"/*.dylib; do
            [[ -f "$dylib" ]] && codesign --force --sign - "$dylib"
        done
    fi
    if [[ -f "$APP_DIR/Contents/Helpers/aria2c" ]]; then
        codesign --force --sign - "$APP_DIR/Contents/Helpers/aria2c"
    fi
    codesign --force --deep --sign - "$APP_DIR"
else
    if [[ -d "$APP_DIR/Contents/Frameworks/aria2-libs/ossl-modules" ]]; then
        for mod in "$APP_DIR/Contents/Frameworks/aria2-libs/ossl-modules"/*.dylib; do
            [[ -f "$mod" ]] && codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$mod"
        done
    fi
    if [[ -d "$APP_DIR/Contents/Frameworks/aria2-libs" ]]; then
        for dylib in "$APP_DIR/Contents/Frameworks/aria2-libs"/*.dylib; do
            [[ -f "$dylib" ]] && codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$dylib"
        done
    fi
    if [[ -f "$APP_DIR/Contents/Helpers/aria2c" ]]; then
        codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR/Contents/Helpers/aria2c"
    fi
    if [[ -d "$APP_DIR/Contents/Frameworks/Sparkle.framework" ]]; then
        codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Installer.xpc" || true
        codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Downloader.xpc" || true
        codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR/Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate" || true
        codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR/Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app" || true
        codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR/Contents/Frameworks/Sparkle.framework"
    fi
    codesign --force --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_DIR"
fi

echo "==> Built: $APP_DIR"

if [[ "$CREATE_ARCHIVE" == "1" ]]; then
    ZIP_PATH="$ROOT_DIR/dist/Aria2Flow-${VERSION}.zip"
    rm -f "$ZIP_PATH"
    ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"
    echo "==> Archive: $ZIP_PATH"
    shasum -a 256 "$ZIP_PATH"
fi
