#!/usr/bin/env bash
set -euo pipefail

# Helper to build a Debian package (.deb) directly
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_VER="1.2.7"
ARCH=$(dpkg --print-architecture 2>/dev/null || uname -m)
if [ "$ARCH" = "x86_64" ]; then ARCH="amd64"; fi

TARGET_DIR="$ROOT_DIR/build/debian/oma-qdl_${PKG_VER}_${ARCH}"
rm -rf "$TARGET_DIR"
mkdir -p "$TARGET_DIR/DEBIAN"
mkdir -p "$TARGET_DIR/usr/bin"
mkdir -p "$TARGET_DIR/usr/share/oma-qdl"
mkdir -p "$TARGET_DIR/usr/share/applications"
mkdir -p "$TARGET_DIR/usr/share/icons/hicolor/scalable/apps"
mkdir -p "$TARGET_DIR/usr/share/doc/oma-qdl"

# Ensure binary is built
"$ROOT_DIR/bin/build"

# Copy files
install -m755 "$ROOT_DIR/build/oma-qdl" "$TARGET_DIR/usr/bin/oma-qdl"
install -m755 "$ROOT_DIR/data/integrated-downloader.sh" "$TARGET_DIR/usr/share/oma-qdl/integrated-downloader.sh"
install -m644 "$ROOT_DIR/pkgbuild/oma-qdl.desktop" "$TARGET_DIR/usr/share/applications/oma-qdl.desktop"
install -m644 "$ROOT_DIR/pkgbuild/oma-qdl.svg" "$TARGET_DIR/usr/share/icons/hicolor/scalable/apps/oma-qdl.svg"
install -m644 "$ROOT_DIR/LICENSE" "$TARGET_DIR/usr/share/doc/oma-qdl/copyright"

# Write control file
cat <<EOF > "$TARGET_DIR/DEBIAN/control"
Package: oma-qdl
Version: ${PKG_VER}
Section: net
Priority: optional
Architecture: ${ARCH}
Maintainer: SanthoshKumar G <gskumar25792@gmail.com>
Depends: libc6, libqt6core6t64 | libqt6core6, libqt6gui6t64 | libqt6gui6, libqt6quick6, libqt6quickcontrols2-6, qml6-module-qtquick, qml6-module-qtquick-window, qml6-module-qtquick-controls, qml6-module-qtquick-layouts, qml6-module-qtquick-templates, qml6-module-qtqml-models, qml6-module-qtqml-workerscript, aria2, fzf, curl, jq, ffmpeg, libnotify-bin, nodejs
Suggests: yt-dlp
Description: Desktop GUI and CLI wrapper for the Quick Downloader script
 A one-window Qt 6 / QML desktop app and JSON CLI wrapper for the Quick
 Downloader script supporting HTTP(S), FTP, magnet, .torrent, and yt-dlp
 media downloads.
EOF

dpkg-deb --build --root-owner-group "$TARGET_DIR" "$ROOT_DIR/build/oma-qdl_${PKG_VER}_${ARCH}.deb"
echo "Generated: $ROOT_DIR/build/oma-qdl_${PKG_VER}_${ARCH}.deb"
