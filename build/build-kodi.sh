#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Build Kodi 22 "Piers" for the box: GBM (runs straight on KMS, no desktop
# needed), GLES (panfrost), linked against the private FFmpeg with the V4L2
# Request hwaccels (build-ffmpeg-v4l2request.sh), installed in
# /opt/jmsc200a-media. Decoded frames reach the display as DRM PRIME
# buffers without a copy (the Desktop image renders them with EGL: Kodi's
# direct-to-plane output shows green video on this hardware, beta4), the
# path LibreELEC uses on Amlogic.
#
# Why Kodi 22 and not Debian's Kodi 21.2: Kodi only learned the V4L2 Request
# hwdevice of the current FFmpeg series in xbmc PR #25467 (merged Dec 2024,
# master/Piers only, not backported to Omega). Kodi 22 also bundles FFmpeg
# 9.0.2 itself, the base of the FFmpeg build above.
# Pinned to 22.0rc2-Piers until the final 22.0 is tagged (then update TAG
# and SHA256).
#
#   build-kodi.sh BUILD_CHROOT OUT_DIR [--configure-only]
#     needs FFmpeg in BUILD_CHROOT/opt/jmsc200a-media (run
#     build-ffmpeg-v4l2request.sh first; with --configure-only its headers
#     are enough). OUT_DIR gets jmsc200a-kodi_<ver>_arm64.deb.
#   DL_DIR (environment, optional): source cache (default OUT_DIR/.dl)
# Time through qemu-user on an 8-thread x86-64 PC: packages ~20 min,
# configure ~10 min, build 5-8 hours. Natively on an 8-core arm64 machine
# (e.g. a cloud VM or CI runner with the same build root): ~40 min.
set -euo pipefail
TAG=22.0rc2-Piers
URL=https://github.com/xbmc/xbmc/archive/refs/tags/$TAG.tar.gz
SHA256=e704ca70bcccd41baf409f6d54119add52a03f34e6eea3f11c6304f1553b4397
PREFIX=/opt/jmsc200a-media
PKG=jmsc200a-kodi
VER=22.0~rc2-1jmsc1
log() { echo "[kodi $(date +%H:%M:%S)] $*"; }
die() { echo "build-kodi: $*" >&2; exit 1; }

[ $# -ge 2 ] || die "usage: build-kodi.sh BUILD_CHROOT OUT_DIR [--configure-only]"
. "$(dirname "$0")/lib-arm64-chroot.sh"
CH=$(readlink -f "$1"); mkdir -p "$2"; OUT=$(readlink -f "$2")
ONLY_CONF=0; [ "${3:-}" = --configure-only ] && ONLY_CONF=1
# --package-only: package an existing build in BUILD_CHROOT/build/kodi again (no recompile)
PKG_ONLY=0; [ "${3:-}" = --package-only ] && PKG_ONLY=1
DL=${DL_DIR:-$OUT/.dl}
mkdir -p "$DL"
trap 'ac_umount "$CH"' EXIT
[ -f "$CH$PREFIX/lib/pkgconfig/libavcodec.pc" ] || die "no FFmpeg in $CH$PREFIX (build-ffmpeg-v4l2request.sh)"

TB=$DL/kodi-$TAG.tar.gz
if [ ! -f "$TB" ] || ! echo "$SHA256  $TB" | sha256sum -c --quiet - 2>/dev/null; then
	log "download $URL"
	curl -fsSL --retry 3 -o "$TB.part" "$URL" && mv "$TB.part" "$TB"
fi
echo "$SHA256  $TB" | sha256sum -c --quiet - || { rm -f "$TB"; die "checksum mismatch for $TB"; }
SOURCE_DATE_EPOCH=$(date -d 2026-11-10 +%s)		# release date of the tag
export SOURCE_DATE_EPOCH

# Debian kodi 21's Build-Depends without X11/Wayland, MySQL, Java tooling
# that Debian needs only for its repacked source, plus Kodi 22 additions.
# libCEC (HDMI-CEC, TV remote control; the kernel CEC driver is planned for
# beta 4, Kodi's support is built in now): Kodi 22 needs >= 8.1.6,
# Debian 13 has 7.0.0, so Kodi builds its own copy from the tarball pinned
# (SHA512) in tools/depends/target/cec; libp8-platform-dev is its dependency.
# CrossGUID: Debian's package is not accepted by Kodi 22's FindCrossGUID, so
# the internal copy (also pinned in tools/depends) is built. Same for SWIG
# (Python add-on bindings need >= 4.5.0, Debian 13 has 4.3.0).
DEPS="build-essential cmake ninja-build pkgconf autoconf automake libtool gawk gettext gperf
 curl unzip zip swig default-jre-headless python3-dev python3-setuptools nasm
 libasound2-dev libass-dev libavahi-client-dev libbluetooth-dev libbluray-dev libcap-dev
 libcdio-dev libp8-platform-dev libcurl4-gnutls-dev libdav1d-dev libdbus-1-dev
 libdisplay-info-dev libdrm-dev libegl-dev libgles-dev libflatbuffers-dev flatbuffers-compiler
 libfmt-dev libfontconfig-dev libfreetype-dev libfribidi-dev libfstrcmp-dev libgbm-dev
 libgcrypt-dev libgif-dev libgnutls28-dev libgpg-error-dev libhowardhinnant-date-dev
 libinput-dev libiso9660-dev libiso9660++-dev libjpeg-dev liblcms2-dev liblirc-dev libltdl-dev
 liblzo2-dev libmicrohttpd-dev libnfs-dev libpcre2-dev libpipewire-0.3-dev libplist-dev
 libpng-dev libpulse-dev libshairplay-dev libsmbclient-dev libspdlog-dev libsqlite3-dev
 libtag-dev libtinyxml-dev libtinyxml2-dev libudev-dev libudfread-dev libxkbcommon-dev
 libxslt1-dev rapidjson-dev uuid-dev zlib1g-dev libexiv2-dev libunistring-dev
 libharfbuzz-dev libssl-dev nlohmann-json3-dev bison"
B=/build/kodi
if [ $PKG_ONLY = 1 ]; then
	[ -f "$CH$B/build/build.ninja" ] || die "no Kodi build in $CH$B to package"
else
log "build root packages (Kodi build dependencies)"
# shellcheck disable=SC2086
ac_ensure "$CH" $DEPS
rm -rf "$CH$B"; mkdir -p "$CH$B/src"
tar -C "$CH$B/src" --strip-components=1 -xzf "$TB"

log "configure (GBM, GLES, external FFmpeg)"
ac_run "$CH" sh -ec "export PKG_CONFIG_PATH=$PREFIX/lib/pkgconfig
	cmake -S $B/src -B $B/build -G Ninja -Wno-dev \
		-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$PREFIX \
		-DCMAKE_INSTALL_RPATH=$PREFIX/lib -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON \
		-DCORE_PLATFORM_NAME=gbm -DAPP_RENDER_SYSTEM=gles \
		-DENABLE_INTERNAL_FFMPEG=OFF -DFFMPEG_PATH=$PREFIX \
		-DENABLE_VAAPI=OFF -DENABLE_VDPAU=OFF -DENABLE_DVDCSS=OFF \
		-DENABLE_INTERNAL_LIBDVD=ON -DENABLE_TESTING=OFF \
		-DENABLE_CEC=ON -DENABLE_INTERNAL_CEC=ON \
		-DENABLE_INTERNAL_CROSSGUID=ON -DENABLE_INTERNAL_SWIG=ON \
		-DENABLE_INTERNAL_FMT=OFF -DENABLE_INTERNAL_SPDLOG=OFF \
		> $B/configure.log 2>&1 || { tail -40 $B/configure.log; exit 1; }"
grep -iE 'drm ?prime|v4l2|ffmpeg|gbm|gles' "$CH$B/configure.log" | grep -iv 'perform' | head -n 12 | sed 's/^/  /' || true
[ $ONLY_CONF = 1 ] && { log "configure-only: stopping here"; exit 0; }

J=${JOBS:-$(nproc)}		# JOBS=N limits parallel compiles (shared build machine)
log "build ($J jobs; hours under qemu-user)"
ac_run "$CH" sh -ec "cmake --build $B/build -j$J > $B/build.log 2>&1 || { tail -40 $B/build.log; exit 1; }"
fi
ac_run "$CH" sh -ec "rm -rf $B/root; DESTDIR=$B/root cmake --install $B/build >/dev/null"
R=$CH$B/root
file -b "$R$PREFIX/lib/kodi/kodi-gbm" | grep -q 'ARM aarch64' || die "kodi-gbm not built for arm64"
# Kodi's internally built libCEC is linked (NEEDED libcec.so, RUNPATH $PREFIX/lib)
# but not installed by "cmake --install": ship it next to FFmpeg's libraries.
cp -a "$CH$B/build/build/lib"/libcec.so* "$R$PREFIX/lib/"
for lib in $(aarch64-linux-gnu-readelf -d "$R$PREFIX/lib/kodi/kodi-gbm" | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p'); do
	case "$lib" in libcec.so*|libavcodec.so*|libavformat.so*|libavutil.so*|libavfilter.so*|libavdevice.so*|libswscale.so*|libswresample.so*|libpostproc.so*)
		[ -e "$R$PREFIX/lib/$lib" ] || [ -e "$CH$PREFIX/lib/$lib" ] || die "kodi-gbm needs $lib, not packaged" ;;
	esac
done
D=$R/usr/share/doc/$PKG
mkdir -p "$D" "$R/DEBIAN"
install -m 644 "$CH$B/src/LICENSE.md" "$D/LICENSE.md"
cec_src=$(find "$CH$B/build/build" -maxdepth 4 -type d -name 'build-cec' | head -n 1)
[ -z "$cec_src" ] || find "$cec_src" -maxdepth 3 -name COPYING -exec install -m 644 {} "$D/COPYING.libcec" \; -quit
printf 'Kodi %s (%s, sha256 %s), GPL-2.0-or-later.\nBuilt by build/build-kodi.sh against %s.\nIncludes libCEC 8.1.6 (Pulse-Eight, GPL-2.0-or-later), built by Kodi from its pinned tarball.\n' \
	"$TAG" "$URL" "$SHA256" "jmsc200a-ffmpeg-v4l2request" > "$D/copyright"
size=$(du -sk --exclude=DEBIAN "$R" | cut -f1)
# dpkg-shlibdeps wants a debian/control next to it; FFmpeg in /opt is covered by the explicit Depends
mkdir -p "$CH$B/shl/debian"
printf 'Source: kodi\n\nPackage: kodi\nArchitecture: any\n' > "$CH$B/shl/debian/control"
deps=$(ac_run "$CH" sh -c "cd $B/shl && dpkg-shlibdeps -O -l$PREFIX/lib -l$B/root$PREFIX/lib --ignore-missing-info \
	$B/root$PREFIX/lib/kodi/kodi-gbm $B/root$PREFIX/lib/libcec.so 2>/dev/null" | sed -n 's/^shlibs:Depends=//p')
cat > "$R/DEBIAN/control" <<EOF
Package: $PKG
Version: $VER
Architecture: arm64
Maintainer: JMSC200A Linux images <noreply@invalid>
Installed-Size: $size
Depends: jmsc200a-ffmpeg-v4l2request, ${deps:-libc6}
Section: video
Priority: optional
Description: Kodi 22 media center (GBM) with hardware video decoding
 Kodi for the JMSC200A: runs on the TV without a desktop, decodes video in
 the box's hardware decoder and shows it on a video plane (zero-copy).
EOF
ac_deb "$R" "$OUT/${PKG}_${VER}_arm64.deb"
log "$(sha256sum "$OUT/${PKG}_${VER}_arm64.deb")"
