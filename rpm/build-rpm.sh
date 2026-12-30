#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_VER="1.4.5"

# Ensure binary is built
"$ROOT_DIR/bin/build"

RPM_TOP="$ROOT_DIR/build/rpmbuild"
rm -rf "$RPM_TOP"
mkdir -p "$RPM_TOP"/{BUILD,RPMS,SOURCES,SPECS,SRPMS}

cp "$ROOT_DIR/rpm/simple-download-manager.spec" "$RPM_TOP/SPECS/"

# Create source archive for rpmbuild
tar --transform "s,^\.,simple-download-manager-${PKG_VER}," --exclude-vcs --exclude="./build" --exclude="./pkgbuild/pkg" --exclude="./pkgbuild/src" --exclude="./pkgbuild/*.pkg.tar.*" -czf "$RPM_TOP/SOURCES/simple-download-manager-${PKG_VER}.tar.gz" -C "$ROOT_DIR" .

if command -v rpmbuild >/dev/null 2>&1; then
    rpmbuild --define "_topdir $RPM_TOP" -bb "$RPM_TOP/SPECS/simple-download-manager.spec"
    echo "RPM package generated successfully in: $RPM_TOP/RPMS/"
else
    echo "Error: 'rpmbuild' not found. Install rpm-build (Fedora/RHEL) or rpm (openSUSE) to generate RPM packages." >&2
    exit 1
fi
