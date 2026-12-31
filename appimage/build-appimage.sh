#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_VER="${1:-1.5.1}"
OUT_DIR="${2:-$ROOT_DIR/build}"
APPDIR="$ROOT_DIR/build/appimage/SimpleDownloadManager.AppDir"

"$ROOT_DIR/bin/build"

rm -rf "$ROOT_DIR/build/appimage"
mkdir -p \
    "$APPDIR/usr/bin" \
    "$APPDIR/usr/share/simple-download-manager" \
    "$APPDIR/usr/share/applications" \
    "$APPDIR/usr/share/icons/hicolor/scalable/apps" \
    "$OUT_DIR"

install -Dm755 "$ROOT_DIR/build/simple-download-manager" "$APPDIR/usr/bin/simple-download-manager"
install -Dm755 "$ROOT_DIR/data/integrated-downloader.sh" "$APPDIR/usr/share/simple-download-manager/integrated-downloader.sh"
install -d "$APPDIR/usr/share/simple-download-manager/extension"
cp -r "$ROOT_DIR/extension/." "$APPDIR/usr/share/simple-download-manager/extension/"
install -Dm644 "$ROOT_DIR/LICENSE" "$APPDIR/usr/share/licenses/simple-download-manager/LICENSE"
install -Dm644 "$ROOT_DIR/pkgbuild/simple-download-manager.desktop" "$APPDIR/usr/share/applications/simple-download-manager.desktop"
install -Dm644 "$ROOT_DIR/pkgbuild/simple-download-manager.svg" "$APPDIR/usr/share/icons/hicolor/scalable/apps/simple-download-manager.svg"

if command -v linuxdeploy >/dev/null 2>&1; then
    export QMAKE="${QMAKE:-qmake6}"
    linuxdeploy --appdir "$APPDIR" --plugin qt --output appimage
    mv Simple_Download_Manager*.AppImage "$OUT_DIR/SimpleDownloadManager-${PKG_VER}-$(uname -m).AppImage"
    echo "Built $OUT_DIR/SimpleDownloadManager-${PKG_VER}-$(uname -m).AppImage"
else
    echo "linuxdeploy not found; staged AppDir at $APPDIR"
fi
