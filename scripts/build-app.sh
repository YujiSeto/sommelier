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
DMG="$ROOT/dist/Sommelier-$VERSION.dmg"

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

# The update checker reads this. CI passes GITHUB_REPOSITORY; local builds use
# the origin remote.
REPO="${SOMMELIER_REPO:-${GITHUB_REPOSITORY:-}}"
if [[ -z "$REPO" ]]; then
    ORIGIN="$(git -C "$ROOT" remote get-url origin 2>/dev/null || true)"
    if [[ "$ORIGIN" == *github.com[:/]* ]]; then
        REPO="${ORIGIN#*github.com}"
        REPO="${REPO#:}"
        REPO="${REPO#/}"
        REPO="${REPO%.git}"
    fi
fi
if [[ -n "$REPO" && "$REPO" == */* ]]; then
    if ! /usr/libexec/PlistBuddy -c "Set :SommelierGitHubRepository $REPO" "$APP/Contents/Info.plist" >/dev/null 2>&1; then
        /usr/libexec/PlistBuddy -c "Add :SommelierGitHubRepository string $REPO" "$APP/Contents/Info.plist" >/dev/null 2>&1 || true
    fi
    echo "==> Update repository: $REPO"
fi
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

# Stable asset name for the one-line installer and /releases/latest/download.
cp "$ZIP" "$ROOT/dist/Sommelier-macos-arm64.zip"

echo "==> Creating DMG"
rm -f "$DMG"
STAGING="$ROOT/.tmp/dmg-staging"
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
if hdiutil create -volname "Sommelier" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null 2>&1; then
    echo "Built $DMG"
else
    echo "warning: DMG creation failed (sandbox or hdiutil); the zip is still usable."
    rm -f "$DMG"
fi
rm -rf "$STAGING"

echo ""
echo "Built $APP"
echo "Built $ZIP"
echo "Built $ROOT/dist/Sommelier-macos-arm64.zip"
