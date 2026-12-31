#!/usr/bin/env bash
set -euo pipefail

# Helper to build a Debian package (.deb) directly
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_VER="1.5.3"
ARCH=$(dpkg --print-architecture 2>/dev/null || uname -m)
if [ "$ARCH" = "x86_64" ]; then ARCH="amd64"; fi

TARGET_DIR="$ROOT_DIR/build/debian/simple-download-manager_${PKG_VER}_${ARCH}"
rm -rf "$TARGET_DIR"
mkdir -p "$TARGET_DIR/DEBIAN"
mkdir -p "$TARGET_DIR/usr/bin"
mkdir -p "$TARGET_DIR/usr/share/simple-download-manager"
mkdir -p "$TARGET_DIR/usr/share/applications"
mkdir -p "$TARGET_DIR/usr/share/icons/hicolor/scalable/apps"
mkdir -p "$TARGET_DIR/usr/share/doc/simple-download-manager"

# Ensure binary is built
"$ROOT_DIR/bin/build"

# Copy files
install -m755 "$ROOT_DIR/build/simple-download-manager" "$TARGET_DIR/usr/bin/simple-download-manager"
install -m755 "$ROOT_DIR/data/integrated-downloader.sh" "$TARGET_DIR/usr/share/simple-download-manager/integrated-downloader.sh"
install -m644 "$ROOT_DIR/pkgbuild/simple-download-manager.desktop" "$TARGET_DIR/usr/share/applications/simple-download-manager.desktop"
install -m644 "$ROOT_DIR/pkgbuild/simple-download-manager.svg" "$TARGET_DIR/usr/share/icons/hicolor/scalable/apps/simple-download-manager.svg"
install -m644 "$ROOT_DIR/LICENSE" "$TARGET_DIR/usr/share/doc/simple-download-manager/copyright"

# Write control file
cat <<EOF > "$TARGET_DIR/DEBIAN/control"
Package: simple-download-manager
Version: ${PKG_VER}
Section: net
Priority: optional
Architecture: ${ARCH}
Maintainer: SanthoshKumar G <gskumar25792@gmail.com>
Depends: libc6, libqt6core6t64 | libqt6core6, libqt6gui6t64 | libqt6gui6, libqt6widgets6t64 | libqt6widgets6, libqt6network6t64 | libqt6network6, libqt6quick6, libqt6quickcontrols2-6, qml6-module-qtquick, qml6-module-qtquick-window, qml6-module-qtquick-controls, qml6-module-qtquick-dialogs, qml6-module-qtquick-layouts, qml6-module-qtquick-templates, qml6-module-qtqml-models, qml6-module-qtqml-workerscript, aria2, curl, jq, ffmpeg, libnotify-bin, nodejs
Suggests: yt-dlp
Description: Simple Download Manager desktop GUI and CLI
 A one-window Qt 6 / QML desktop download manager and JSON CLI wrapper
 supporting HTTP(S), FTP, magnet, .torrent, and yt-dlp media downloads.
EOF

dpkg-deb --build --root-owner-group "$TARGET_DIR" "$ROOT_DIR/build/simple-download-manager_${PKG_VER}_${ARCH}.deb"
echo "Generated: $ROOT_DIR/build/simple-download-manager_${PKG_VER}_${ARCH}.deb"
