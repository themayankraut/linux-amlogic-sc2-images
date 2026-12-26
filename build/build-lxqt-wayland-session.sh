#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Build lxqt-wayland-session 0.1.1 (LXQt's Wayland session start script,
# session entry and labwc defaults) as a Debian package for the desktop image.
#
# Why: Debian 13 ships LXQt 2.1 but no lxqt-wayland-session (Debian packages
# 0.4.x from forky on, which needs LXQt 2.4). 0.1.x is the upstream release
# made for LXQt 2.1 (LXQT_MINIMUM_VERSION 2.1.0). Mostly scripts and
# configuration; the package is architecture-independent.
#
#   build-lxqt-wayland-session.sh BUILD_CHROOT OUT_DIR
#     OUT_DIR gets jmsc200a-lxqt-wayland-session_0.1.1-1jmsc1_all.deb
#   DL_DIR (environment, optional): source cache (default OUT_DIR/.dl)
# Build time: a few minutes through qemu-user (mostly build dependencies).
set -euo pipefail
VER_UP=0.1.1
URL=https://github.com/lxqt/lxqt-wayland-session/releases/download/$VER_UP/lxqt-wayland-session-$VER_UP.tar.xz
SHA256=34e9441a7d4bdf243e4a380a10d00e746e4ef43a1a6ccda1c8e6c6bc3c513fbc
PKG=jmsc200a-lxqt-wayland-session
VER=$VER_UP-1jmsc1
log() { echo "[lxqt-wayland-session $(date +%H:%M:%S)] $*"; }
die() { echo "build-lxqt-wayland-session: $*" >&2; exit 1; }

[ $# = 2 ] || die "usage: build-lxqt-wayland-session.sh BUILD_CHROOT OUT_DIR"
. "$(dirname "$0")/lib-arm64-chroot.sh"
CH=$(readlink -f "$1"); mkdir -p "$2"; OUT=$(readlink -f "$2")
DL=${DL_DIR:-$OUT/.dl}
mkdir -p "$DL"
trap 'ac_umount "$CH"' EXIT

TB=$DL/lxqt-wayland-session-$VER_UP.tar.xz
if [ ! -f "$TB" ] || ! echo "$SHA256  $TB" | sha256sum -c --quiet - 2>/dev/null; then
	log "download $URL"
	curl -fsSL --retry 3 -o "$TB.part" "$URL" && mv "$TB.part" "$TB"
fi
echo "$SHA256  $TB" | sha256sum -c --quiet - || { rm -f "$TB"; die "checksum mismatch for $TB"; }
SOURCE_DATE_EPOCH=$(date -d 2024-11-20 +%s)
export SOURCE_DATE_EPOCH

log "build root packages"
ac_ensure "$CH" build-essential cmake pkgconf lxqt-build-tools liblxqt-dev qt6-base-dev \
	qt6-tools-dev qt6-tools-dev-tools qt6-l10n-tools libkf6windowsystem-dev xdg-user-dirs
B=/build/lxqt-wayland-session
rm -rf "$CH$B"; mkdir -p "$CH$B/src"
tar -C "$CH$B/src" --strip-components=1 -xJf "$TB"
ac_run "$CH" sh -ec "cmake -S $B/src -B $B/build -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_BUILD_TYPE=Release >/dev/null
	cmake --build $B/build >/dev/null
	DESTDIR=$B/root cmake --install $B/build >/dev/null"
R=$CH$B/root
[ -x "$R/usr/bin/startlxqtwayland" ] || die "startlxqtwayland not installed"
[ -f "$R/usr/share/wayland-sessions/lxqt-wayland.desktop" ] || die "session entry missing"
[ -d "$R/usr/share/lxqt/wayland/labwc" ] || die "labwc defaults missing"

D=$R/usr/share/doc/$PKG
mkdir -p "$D" "$R/DEBIAN"
for f in COPYING COPYING.LESSER LICENSE LICENSE.BSD LICENSE.GPLv2 LICENSE.MIT CHANGELOG; do
	[ ! -f "$CH$B/src/$f" ] || install -m 644 "$CH$B/src/$f" "$D/$f"
done
printf 'lxqt-wayland-session %s (%s, sha256 %s)\nLicense: see LICENSE (LGPL-2.1+, GPL-2, BSD, MIT parts)\n' \
	"$VER_UP" "$URL" "$SHA256" > "$D/copyright"
size=$(du -sk --exclude=DEBIAN "$R" | cut -f1)
cat > "$R/DEBIAN/control" <<EOF
Package: $PKG
Version: $VER
Architecture: all
Maintainer: JMSC200A Linux images <noreply@invalid>
Installed-Size: $size
Depends: labwc, lxqt-session (>= 2.1), swaybg
Provides: lxqt-wayland-session
Conflicts: lxqt-wayland-session
Section: x11
Priority: optional
Homepage: https://github.com/lxqt/lxqt-wayland-session
Description: LXQt Wayland session (labwc) for LXQt 2.1
 startlxqtwayland, the "LXQt (Wayland)" session entry for display managers
 and default labwc configuration, upstream release $VER_UP built for the
 JMSC200A desktop image.
EOF
ac_deb "$R" "$OUT/${PKG}_${VER}_all.deb"
log "$(sha256sum "$OUT/${PKG}_${VER}_all.deb")"
