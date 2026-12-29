#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Build FFmpeg 9.0.2 with the V4L2 Request API hwaccels (H.264, HEVC, VP8,
# VP9, AV1, MPEG-2, VC-1) for Kodi on the box, as a private copy in
# /opt/jmsc200a-media (Debian's FFmpeg 7.1 in /usr stays untouched).
#
# Source: Christian Hewitt's "armsoc-9.0.2" FFmpeg branch, the exact
# commit LibreELEC master builds for its Amlogic images (same sha256 as
# LibreELEC's packages/multimedia/ffmpeg/package.mk). It carries the
# v4l2-request series by Jonas Karlman, Jernej Skrabec and Boris Brezillon
# (not merged upstream; used by LibreELEC since 2018) plus Amlogic NV12M
# capture formats and the V4L2 deinterlace filter. Kodi 22 (Piers) bundles
# FFmpeg 9.0.2 itself, so the API matches.
# License of the result: GPL-3.0-or-later (--enable-gpl --enable-version3);
# no --enable-nonfree, so the binaries may be redistributed with source.
#
#   build-ffmpeg-v4l2request.sh BUILD_CHROOT OUT_DIR [--configure-only]
#     OUT_DIR gets jmsc200a-ffmpeg-v4l2request_<ver>_arm64.deb (runtime
#     libraries, ffmpeg/ffprobe, headers and .pc files for building Kodi);
#     the build root keeps an installed copy in /opt for build-kodi.sh.
#   DL_DIR (environment, optional): source cache (default OUT_DIR/.dl)
# Time through qemu-user on an 8-thread x86-64 PC: configure ~3 min,
# full build ~60-90 min. Natively on an 8-core arm64 machine: ~5 min.
set -euo pipefail
COMMIT=ad8c2e36ee2d5a30442f6e4ca0e82df2622f8958
URL=https://github.com/chewitt/ffmpeg/archive/$COMMIT.tar.gz
SHA256=eed6678e9a1877a5bd36b7ea85c510a41f17c172f045153ec8f177bf477f4fc1
PREFIX=/opt/jmsc200a-media
PKG=jmsc200a-ffmpeg-v4l2request
VER=9.0.2+armsoc${COMMIT:0:7}-5jmsc1
log() { echo "[ffmpeg $(date +%H:%M:%S)] $*"; }
die() { echo "build-ffmpeg-v4l2request: $*" >&2; exit 1; }

[ $# -ge 2 ] || die "usage: build-ffmpeg-v4l2request.sh BUILD_CHROOT OUT_DIR [--configure-only]"
. "$(dirname "$0")/lib-arm64-chroot.sh"
CH=$(readlink -f "$1"); mkdir -p "$2"; OUT=$(readlink -f "$2")
ONLY_CONF=0; [ "${3:-}" = --configure-only ] && ONLY_CONF=1
DL=${DL_DIR:-$OUT/.dl}
mkdir -p "$DL"
trap 'ac_umount "$CH"' EXIT

TB=$DL/ffmpeg-chewitt-${COMMIT:0:8}.tar.gz
if [ ! -f "$TB" ] || ! echo "$SHA256  $TB" | sha256sum -c --quiet - 2>/dev/null; then
	log "download $URL"
	curl -fsSL --retry 3 -o "$TB.part" "$URL" && mv "$TB.part" "$TB"
fi
echo "$SHA256  $TB" | sha256sum -c --quiet - || { rm -f "$TB"; die "checksum mismatch for $TB"; }
SOURCE_DATE_EPOCH=$(date -d 2026-10-27 +%s)		# date of the pinned commit
export SOURCE_DATE_EPOCH

log "build root packages"
ac_ensure "$CH" build-essential pkgconf libudev-dev libdrm-dev libdav1d-dev libgnutls28-dev \
	libxml2-dev zlib1g-dev libbz2-dev
B=/build/ffmpeg
rm -rf "$CH$B"; mkdir -p "$CH$B"
tar -C "$CH$B" --strip-components=1 -xzf "$TB"
# JMSC200A fixes (patch headers say why): H.264 scaling-matrix flag only for real matrices,
# AV1 and VP9 V4L2 request hwaccels not offered (AV1 and VP9 in software)
PATCHES=
for p in "$(dirname "$0")"/patches/ffmpeg-v4l2request/*.patch; do
	log "patch $(basename "$p")"
	patch -d "$CH$B" -p1 --forward --batch < "$p" >/dev/null || die "patch failed: $p"
	PATCHES="$PATCHES $(basename "$p")"
done

log "configure"
ac_run "$CH" sh -ec "cd $B
	echo 'armsoc-9.0.2-${COMMIT:0:7}' > VERSION
	./configure --prefix=$PREFIX --libdir=$PREFIX/lib --shlibdir=$PREFIX/lib \
		--extra-version=jmsc200a --extra-ldflags='-Wl,-rpath,$PREFIX/lib' \
		--enable-shared --disable-static --enable-pic \
		--enable-gpl --enable-version3 --disable-doc --disable-ffplay \
		--enable-v4l2-request --enable-libudev --enable-libdrm --enable-v4l2-m2m \
		--enable-hwaccels --enable-libdav1d --enable-gnutls --enable-libxml2 \
		--enable-zlib --enable-bzlib --disable-vulkan --disable-vaapi --disable-vdpau \
		--disable-debug --enable-stripping > configure.log 2>&1 || { tail -30 configure.log; exit 1; }"
grep -q '^#define CONFIG_H264_V4L2REQUEST_HWACCEL 1' "$CH$B/config_components.h" ||
	die "v4l2-request hwaccels not enabled (see $CH$B/configure.log)"
log "enabled v4l2-request hwaccels: $(grep -o 'CONFIG_[A-Z0-9]*_V4L2REQUEST_HWACCEL 1' "$CH$B/config_components.h" | cut -d_ -f2 | tr '\n' ' ')"
if [ $ONLY_CONF = 1 ]; then
	# headers + pkg-config files in the build root, enough for "build-kodi.sh --configure-only"
	ac_run "$CH" sh -ec "cd $B; make install-headers >/dev/null
		mkdir -p $PREFIX/lib/pkgconfig; cp lib*/lib*.pc $PREFIX/lib/pkgconfig/"
	log "configure-only: headers and .pc files in $CH$PREFIX (no libraries); stopping here"
	exit 0
fi

J=${JOBS:-$(nproc)}		# JOBS=N limits parallel compiles (shared build machine)
log "build ($J jobs)"
ac_run "$CH" sh -ec "cd $B; make -j$J >make.log 2>&1 || { tail -40 make.log; exit 1; }
	rm -rf $B/root; make install DESTDIR=$B/root >/dev/null; make install >/dev/null"
R=$CH$B/root
file -b "$R$PREFIX/lib/libavcodec.so."*.*.* | grep -q 'ARM aarch64' || die "libavcodec not arm64"
D=$R/usr/share/doc/$PKG
mkdir -p "$D" "$R/DEBIAN"
install -m 644 "$CH$B/COPYING.GPLv3" "$D/COPYING.GPLv3"
for p in "$(dirname "$0")"/patches/ffmpeg-v4l2request/*.patch; do install -m 644 "$p" "$D/"; done
cat > "$D/copyright" <<EOF
FFmpeg 9.0.2 + V4L2 Request API hwaccels, chewitt/ffmpeg commit $COMMIT
($URL, sha256 $SHA256) with JMSC200A patches:$PATCHES
License: GPL-3.0-or-later (built with --enable-gpl --enable-version3)
Installed in $PREFIX for Kodi; Debian's FFmpeg is not replaced.
EOF
size=$(du -sk --exclude=DEBIAN "$R" | cut -f1)
cat > "$R/DEBIAN/control" <<EOF
Package: $PKG
Version: $VER
Architecture: arm64
Maintainer: JMSC200A Linux images <noreply@invalid>
Installed-Size: $size
Depends: libc6, libudev1, libdrm2, libdav1d7, libgnutls30t64, libxml2, zlib1g, libbz2-1.0
Section: video
Priority: optional
Description: FFmpeg with V4L2 stateless (request API) hardware decoding
 Private FFmpeg in $PREFIX used by the JMSC200A Kodi build: H.264, HEVC,
 VP9, AV1 and MPEG-2 on the box's hardware decoder, frames as DRM PRIME.
EOF
ac_deb "$R" "$OUT/${PKG}_${VER}_arm64.deb"
log "$(sha256sum "$OUT/${PKG}_${VER}_arm64.deb")"
