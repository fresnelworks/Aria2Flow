#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
RELEASE_KIT_SCRIPT="${FRESNEL_RELEASE_KIT_SCRIPT:-${ROOT_DIR}/../FresnelWorks/release-kit/scripts/macos-sign-and-package.sh}"

VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-10}"
UNIVERSAL="${UNIVERSAL:-1}"
ARCH="$([[ "$UNIVERSAL" == "1" ]] && echo "universal" || uname -m)"

cd "$ROOT_DIR"

VERSION="$VERSION" \
BUILD_NUMBER="$BUILD_NUMBER" \
SPARKLE_EDKEY="${SPARKLE_PUBLIC_ED_KEY:-${SPARKLE_EDKEY:-}}" \
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}" \
UNIVERSAL="$UNIVERSAL" \
CREATE_ARCHIVE=0 \
  "$ROOT_DIR/scripts/build-app.sh"

if [[ ! -x "$RELEASE_KIT_SCRIPT" ]]; then
  echo "ERROR: Shared FresnelWorks release-kit script not found at: $RELEASE_KIT_SCRIPT" >&2
  exit 1
fi

APP_NAME="Aria2Flow" \
BUNDLE_ID="com.fresnelworks.aria2flow" \
APP_BUNDLE="$ROOT_DIR/dist/Aria2Flow.app" \
OUT_DIR="$ROOT_DIR/dist" \
VERSION="$VERSION" \
BUILD_NUMBER="$BUILD_NUMBER" \
ARCH="$ARCH" \
MIN_SYSTEM_VERSION="14.0" \
HOMEPAGE_URL="https://fresnelworks.com/aria2flow" \
CASK_DESC="Modern native macOS client for local and remote HTTPS/WSS aria2 servers" \
RELEASE_BASE_URL="${RELEASE_BASE_URL:-https://github.com/fresnelworks/Aria2Flow/releases/download/v${VERSION}}" \
RELEASE_NOTES_URL="https://github.com/fresnelworks/Aria2Flow/releases/tag/v${VERSION}" \
APPCAST_JSON_URL="https://fresnelworks.com/aria2flow/appcast.json" \
SPARKLE_FEED_URL="https://fresnelworks.com/aria2flow/appcast.xml" \
SPARKLE_BIN_SEARCH_DIR="$ROOT_DIR/.build" \
  "$RELEASE_KIT_SCRIPT"
