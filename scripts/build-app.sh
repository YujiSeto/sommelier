#!/bin/bash
# Builds Sommelier.app and a distributable zip.
#
# Works with the Command Line Tools alone (no full Xcode): the app avoids the
# @State macro, which needs Xcode's macro plugin.
#
#   scripts/build-app.sh [debug|release]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG="${1:-release}"
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" packaging/Info.plist)"
APP="$ROOT/dist/Sommelier.app"
ZIP="$ROOT/dist/Sommelier-$VERSION-macos-arm64.zip"

export TMPDIR="$ROOT/.tmp"
export CLANG_MODULE_CACHE_PATH="$ROOT/.build/clang-cache"
export SWIFT_MODULE_CACHE_PATH="$ROOT/.build/swift-cache"
mkdir -p "$TMPDIR"

echo "==> Building ($CONFIG)"
swift build -c "$CONFIG" \
    --disable-sandbox \
    --cache-path .build/spm-cache \
    --config-path .build/spm-config

echo "==> Assembling $(basename "$APP")"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin"
cp ".build/$CONFIG/SommelierGUI" "$APP/Contents/MacOS/Sommelier"
cp ".build/$CONFIG/sommelier" "$APP/Contents/Resources/bin/sommelier"
cp packaging/Info.plist "$APP/Contents/Info.plist"
if [[ -f packaging/AppIcon.icns ]]; then
    cp packaging/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
cp -R Resources/recipes "$APP/Contents/Resources/recipes"
cp -R Resources/steam "$APP/Contents/Resources/steam"

# Ad-hoc signature: enough for local use. Friends must right-click → Open the
# first time, or run `xattr -dr com.apple.quarantine Sommelier.app`.
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "warning: ad-hoc signing failed"

echo "==> Zipping"
rm -f "$ZIP"
COPYFILE_DISABLE=1 ditto -c -k --norsrc --keepParent "$APP" "$ZIP"

echo ""
echo "Built $APP"
echo "Built $ZIP"
