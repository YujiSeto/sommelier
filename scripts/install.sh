#!/bin/bash
# One-line installer for Sommelier (Apple Silicon, macOS 14+).
#
#   curl -fsSL https://raw.githubusercontent.com/YujiSeto/sommelier/main/scripts/install.sh | bash
#
# Downloads the latest release, verifies its SHA-256, installs to
# ~/Applications, clears the quarantine flag, and opens it.
set -euo pipefail

REPO="YujiSeto/sommelier"
BASE="${SOMMELIER_RELEASE_BASE_URL:-https://github.com/$REPO/releases/latest/download}"
ZIP_NAME="Sommelier-macos-arm64.zip"
DEST_DIR="${SOMMELIER_INSTALL_DIR:-$HOME/Applications}"
DEST="$DEST_DIR/Sommelier.app"

if [[ "$(uname -m)" != "arm64" ]]; then
    echo "Sommelier requires an Apple Silicon Mac (M1 or later)." >&2
    exit 1
fi
if [[ "$(sw_vers -productVersion | cut -d. -f1)" -lt 14 ]]; then
    echo "Sommelier requires macOS 14 (Sonoma) or newer." >&2
    exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> Downloading the latest Sommelier release"
curl -fL --retry 3 -o "$TMP/$ZIP_NAME" "$BASE/$ZIP_NAME"
curl -fL --retry 3 -o "$TMP/SHA256SUMS.txt" "$BASE/SHA256SUMS.txt"

echo "==> Verifying checksum"
(
    cd "$TMP"
    grep -E "  \\./$ZIP_NAME$" SHA256SUMS.txt | shasum -a 256 -c -
) || {
    echo "Checksum verification failed. Nothing was installed." >&2
    exit 1
}

echo "==> Installing to $DEST"
ditto -x -k "$TMP/$ZIP_NAME" "$TMP/extract"
APP_SRC="$(/usr/bin/find "$TMP/extract" -maxdepth 1 -name "*.app" -print -quit)"
if [[ -z "$APP_SRC" ]]; then
    echo "The release archive did not contain an app bundle." >&2
    exit 1
fi
mkdir -p "$DEST_DIR"
rm -rf "$DEST"
ditto "$APP_SRC" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

if [[ "${SOMMELIER_NO_OPEN:-0}" != "1" ]]; then
    echo "==> Opening Sommelier"
    open "$DEST"
fi
echo ""
echo "Installed: $DEST"
echo "Future updates are downloaded and installed from inside the app."
