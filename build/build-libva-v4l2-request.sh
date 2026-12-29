#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Build the VA-API driver for V4L2 stateless decoders (megi's
# libva-v4l2_request, GPL-3.0-or-later) as a Debian package for the box.
#
# Why: with this one driver, unmodified Debian programs that speak VA-API
# (mpv --hwdec=vaapi, ffmpeg -hwaccel vaapi, Firefox, Brave, Kodi 21)
# reach the box's stateless decoder (/dev/video0, aml-vdec-drv). Debian 13's
# FFmpeg has no v4l2-request hwaccel, and nothing else has to be rebuilt.
# Decoded frames are exported as dma-bufs (zero-copy display).
#
#   build-libva-v4l2-request.sh BUILD_CHROOT OUT_DIR
#     BUILD_CHROOT: arm64 trixie build root (created if missing, see
#                   lib-arm64-chroot.sh); OUT_DIR gets
#                   jmsc200a-libva-v4l2-request_<ver>_arm64.deb
#   DL_DIR (environment, optional): source cache (default OUT_DIR/.dl)
# Build time: about 2 minutes through qemu-user.
set -euo pipefail
SRC_URL=https://xff.cz/git/libva-v4l2_request
TAG=1.2
COMMIT=0a5aa2b3a78094bca2c4e8d79315bc6b6444ce57
# sha256 of "git archive --format=tar $COMMIT" (the source tree itself)
TREE_SHA256=f67d592e6472e865299db5a9e169bc35d396b5fadd953f6a44e0a2960172520d
PKG=jmsc200a-libva-v4l2-request
VER=$TAG-5jmsc1
log() { echo "[libva-v4l2-request $(date +%H:%M:%S)] $*"; }
die() { echo "build-libva-v4l2-request: $*" >&2; exit 1; }

[ $# = 2 ] || die "usage: build-libva-v4l2-request.sh BUILD_CHROOT OUT_DIR"
. "$(dirname "$0")/lib-arm64-chroot.sh"
CH=$(readlink -f "$1"); mkdir -p "$2"; OUT=$(readlink -f "$2")
DL=${DL_DIR:-$OUT/.dl}
mkdir -p "$DL"
trap 'ac_umount "$CH"' EXIT

# xff.cz serves git over "dumb" HTTP: no shallow clone, no tarball endpoint.
# The pinned commit and the sha256 of its tree are the integrity check.
G=$DL/libva-v4l2_request.git
if ! git -C "$G" cat-file -e "$COMMIT^{commit}" 2>/dev/null; then
	log "fetch $SRC_URL"
	rm -rf "$G"
	git clone -q --bare "$SRC_URL" "$G"
fi
got=$(git -C "$G" archive --format=tar "$COMMIT" | sha256sum | cut -d' ' -f1)
[ "$got" = "$TREE_SHA256" ] || die "source tree checksum mismatch ($got)"
SOURCE_DATE_EPOCH=$(git -C "$G" log -1 --format=%ct "$COMMIT")
export SOURCE_DATE_EPOCH

log "build root packages"
ac_ensure "$CH" build-essential meson ninja-build pkgconf libva-dev libdrm-dev
B=/build/libva-v4l2-request
rm -rf "$CH$B"; mkdir -p "$CH$B/src"
git -C "$G" archive --format=tar "$COMMIT" | tar -C "$CH$B/src" -xf -
# JMSC200A fixes: H.264 flat scaling matrix, HEVC on aml-vdec-drv (patch headers say why)
PATCHES=
for p in "$(dirname "$0")"/patches/libva-v4l2-request/*.patch; do
	log "patch $(basename "$p")"
	patch -d "$CH$B/src" -p1 --forward --batch < "$p" >/dev/null || die "patch failed: $p"
	PATCHES="$PATCHES $(basename "$p")"
done

log "meson build (release)"
ac_run "$CH" sh -ec "cd $B/src
	meson setup ../build --prefix=/usr --buildtype=release -Db_ndebug=true >/dev/null
	ninja -C ../build >/dev/null
	DESTDIR=$B/root ninja -C ../build install >/dev/null"
R=$CH$B/root
so=$(find "$R" -name 'v4l2_request_drv_video.so' | head -n 1)
[ -n "$so" ] || die "driver not built"
file -b "$so" | grep -q 'ARM aarch64' || die "not arm64: $(file -b "$so")"
# codecs compiled in = stateless controls found in the uAPI headers
grep -E 'HAVE_V4L2_CTRL_[A-Z0-9]+ 1' "$CH$B/build/config.h" | sed 's/^/  /' || true

log "package"
D=$R/usr/share/doc/$PKG
mkdir -p "$D" "$R/DEBIAN"
install -m 644 "$CH$B/src/COPYING" "$D/COPYING"
install -m 644 "$CH$B/src/README" "$D/README"
for p in "$(dirname "$0")"/patches/libva-v4l2-request/*.patch; do install -m 644 "$p" "$D/"; done
cat > "$D/copyright" <<EOF
libva-v4l2_request $TAG ($COMMIT) with JMSC200A patches:$PATCHES
Source: $SRC_URL
Copyright: Ondrej Jirman (megi) and contributors; based on bootlin's libva-v4l2-request
License: GPL-3.0-or-later (full text: COPYING)
Built for the JMSC200A images by build/build-libva-v4l2-request.sh.
EOF
size=$(du -sk --exclude=DEBIAN "$R" | cut -f1)
cat > "$R/DEBIAN/control" <<EOF
Package: $PKG
Version: $VER
Architecture: arm64
Maintainer: JMSC200A Linux images <noreply@invalid>
Installed-Size: $size
Depends: libva2 (>= 2.22), libva-drm2, libdrm2, libc6
Section: video
Priority: optional
Homepage: $SRC_URL
Description: VA-API driver for V4L2 stateless video decoders
 Lets VA-API programs (mpv, ffmpeg, Firefox, Brave, Kodi) use the
 JMSC200A's hardware video decoder. Select it with
 LIBVA_DRIVER_NAME=v4l2_request (set system-wide by the JMSC200A images).
EOF
ac_deb "$R" "$OUT/${PKG}_${VER}_arm64.deb"
log "$(sha256sum "$OUT/${PKG}_${VER}_arm64.deb")"
