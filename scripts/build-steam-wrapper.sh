#!/bin/bash
# Rebuilds Resources/steam/steamwebhelper.exe with a pinned llvm-mingw.
# Requires network access the first time (toolchain ~125 MB).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="20261117"
NAME="llvm-mingw-$VERSION-ucrt-macos-universal"
URL="https://github.com/mstorsjo/llvm-mingw/releases/download/$VERSION/$NAME.tar.xz"
TOOLCHAIN="$ROOT/.cache/toolchain/$NAME"

if [[ ! -x "$TOOLCHAIN/bin/x86_64-w64-mingw32-gcc" ]]; then
    mkdir -p "$ROOT/.cache/toolchain"
    echo "==> Downloading llvm-mingw $VERSION"
    curl -fL --retry 3 -o "$ROOT/.cache/toolchain/llvm-mingw.tar.xz" "$URL"
    tar -xJf "$ROOT/.cache/toolchain/llvm-mingw.tar.xz" -C "$ROOT/.cache/toolchain"
fi

echo "==> Building shim"
"$TOOLCHAIN/bin/x86_64-w64-mingw32-gcc" \
    -municode -O2 -Wall -Wextra -static -mwindows \
    -o "Resources/steam/steamwebhelper.exe" \
    "Resources/steam/steamwebhelper-wrapper.c" \
    -lshell32

echo "==> SHA-256"
shasum -a 256 "Resources/steam/steamwebhelper.exe"
echo "Update StoreManager.steamWrapperSHA256 if this changed."
