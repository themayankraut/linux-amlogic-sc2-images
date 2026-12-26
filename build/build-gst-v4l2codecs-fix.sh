#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Build the fixed GStreamer V4L2 stateless decoder plugin (libgstv4l2codecs.so)
# for Debian 13 as a small package that diverts Debian's copy:
#   jmsc200a-gst-v4l2codecs-fix_1.26.2-3+deb13u4+jmsc1_arm64.deb
#
# Why: GStreamer 1.26.2 (Debian 13) copies every HEVC frame that has a
# conformance window - all 1080p HEVC (1088 lines coded, 1080 shown) - through
# the CPU in v4l2slh265dec. Upstream fixed it in 1.26.5 (e7be87b3,
# "v4l2codecs: h265dec: Avoid cropping for zero top/left alignments";
# build/patches/gst/). The plugin is built from Debian's own source package
# of the version Debian 13 installs (pinned .dsc; includes Debian's security
# patches) plus that one patch, so it matches the installed GStreamer.
#
# How it stays in place (no apt version pin, so Debian security updates of
# gst-plugins-bad keep installing):
#   - preinst diverts Debian's /usr/lib/<triplet>/gstreamer-1.0/libgstv4l2codecs.so
#     to /usr/lib/<triplet>/jmsc200a-gst-diverted/ (outside the plugin path),
#     so a Debian update of gstreamer1.0-plugins-bad 1.26.2-* replaces only
#     the diverted copy and the fixed plugin stays active;
#   - Depends: gstreamer1.0-plugins-bad (<< 1.26.5~): once Debian ships a
#     fixed version (>= 1.26.5), apt can only install it by removing this
#     package (full-upgrade does that; postrm removes the diversion), so the
#     fixed Debian plugin wins;
#   - a dpkg file trigger logs a notice whenever Debian updates the diverted
#     copy, as a reminder to rebuild this package for that version.
#
#   build-gst-v4l2codecs-fix.sh BUILD_CHROOT OUT_DIR
#   DL_DIR (environment, optional): source cache (default OUT_DIR/.dl)
# Build time: about 10 minutes through qemu-user (one plugin only).
set -euo pipefail
DEBVER=1.26.2-3+deb13u4
DSC=gst-plugins-bad1.0_$DEBVER.dsc
DSC_SHA256=be97c7d91fd5efa2d25b015e3f3a887dac6196ad874a05cefa6ed5a1af10732c
POOLS="http://security.debian.org/debian-security/pool/updates/main/g/gst-plugins-bad1.0
 http://deb.debian.org/debian/pool/main/g/gst-plugins-bad1.0"
PATCH=$(cd "$(dirname "$0")" && pwd)/patches/gst/0001-v4l2codecs-h265dec-Avoid-cropping-for-zero-top-left.patch
PATCH_SHA256=ff27f60a9b4ab830622d6e8a7c953fd8d664cbaee1a5dd16cad4f460413f0635
PKG=jmsc200a-gst-v4l2codecs-fix
VER=$DEBVER+jmsc1
TRIPLET=aarch64-linux-gnu
PLUGIN=/usr/lib/$TRIPLET/gstreamer-1.0/libgstv4l2codecs.so
DIVERTED=/usr/lib/$TRIPLET/jmsc200a-gst-diverted/libgstv4l2codecs.so
log() { echo "[gst-v4l2codecs-fix $(date +%H:%M:%S)] $*"; }
die() { echo "build-gst-v4l2codecs-fix: $*" >&2; exit 1; }

[ $# = 2 ] || die "usage: build-gst-v4l2codecs-fix.sh BUILD_CHROOT OUT_DIR"
. "$(dirname "$0")/lib-arm64-chroot.sh"
CH=$(readlink -f "$1"); mkdir -p "$2"; OUT=$(readlink -f "$2")
DL=${DL_DIR:-$OUT/.dl}/gst-plugins-bad-$DEBVER
mkdir -p "$DL"
trap 'ac_umount "$CH"' EXIT
echo "$PATCH_SHA256  $PATCH" | sha256sum -c --quiet - || die "patch checksum mismatch"

fetch() { # FILE: from the security pool or the main pool
	local p
	[ -f "$DL/$1" ] && return 0
	for p in $POOLS; do curl -fsSL --retry 2 -o "$DL/$1.part" "$p/$1" 2>/dev/null && mv "$DL/$1.part" "$DL/$1" && return 0; done
	die "cannot download $1"
}
fetch "$DSC"
echo "$DSC_SHA256  $DL/$DSC" | sha256sum -c --quiet - || { rm -f "$DL/$DSC"; die ".dsc checksum mismatch"; }
for f in $(sed -n '/^Checksums-Sha256:/,/^[A-Z]/{/^ /p}' "$DL/$DSC" | awk '{print $3}'); do fetch "$f"; done
SOURCE_DATE_EPOCH=$(date -d 2026-12-01 +%s)
export SOURCE_DATE_EPOCH

log "build root packages"
ac_ensure "$CH" build-essential dpkg-dev meson ninja-build pkgconf patch libgstreamer1.0-dev \
	libgstreamer-plugins-base1.0-dev libgstreamer-plugins-bad1.0-dev libgudev-1.0-dev libdrm-dev
have=$(ac_run "$CH" dpkg-query -W -f '${Version}' libgstreamer-plugins-bad1.0-dev)
[ "$have" = "$DEBVER" ] || die "build root has gst-plugins-bad $have, expected $DEBVER (apt-get upgrade the build root)"
B=/build/gst-v4l2codecs-fix
rm -rf "$CH$B"; mkdir -p "$CH$B"
cp "$DL"/* "$CH$B/"
sed 's#subprojects/gst-plugins-bad/##g' "$PATCH" > "$CH$B/e7be87b3.patch"
log "unpack (dpkg-source checks the tarballs), patch, build the v4l2codecs plugin"
ac_run "$CH" sh -ec "cd $B; dpkg-source -x $DSC src >/dev/null; cd src
	patch -p1 --no-backup-if-mismatch < ../e7be87b3.patch
	meson setup ../build -Dauto_features=disabled -Dv4l2codecs=enabled -Dexamples=disabled -Dtests=disabled \
		-Dintrospection=disabled -Dnls=disabled -Dorc=disabled --prefix=/usr --libdir=lib/$TRIPLET \
		--buildtype=plain -Dc_args='-O2 -g0' >../configure.log 2>&1 || { tail -30 ../configure.log; exit 1; }
	ninja -C ../build sys/v4l2codecs/libgstv4l2codecs.so >../build.log 2>&1 || { tail -30 ../build.log; exit 1; }
	strip --strip-unneeded ../build/sys/v4l2codecs/libgstv4l2codecs.so"
grep -q 'GstVideoMeta in a zero-copy' "$CH$B/src/sys/v4l2codecs/gstv4l2codech265dec.c" || die "patch not applied"

R=$CH$B/root
mkdir -p "$R${PLUGIN%/*}" "$R/DEBIAN" "$R/usr/share/doc/$PKG"
install -m 644 "$CH$B/build/sys/v4l2codecs/libgstv4l2codecs.so" "$R$PLUGIN"
install -m 644 "$CH$B/src/COPYING" "$R/usr/share/doc/$PKG/COPYING"
install -m 644 "$PATCH" "$R/usr/share/doc/$PKG/"
cat > "$R/usr/share/doc/$PKG/copyright" <<EOF
libgstv4l2codecs.so from Debian's gst-plugins-bad1.0 $DEBVER source package
(.dsc sha256 $DSC_SHA256) plus upstream commit e7be87b3 (GStreamer 1.26.5).
License: LGPL-2.1-or-later (GStreamer, see COPYING).
Debian's own copy is diverted to $DIVERTED while this package is installed.
EOF
cat > "$R/DEBIAN/preinst" <<EOF
#!/bin/sh
set -e
if [ "\$1" = install ] || [ "\$1" = upgrade ]; then
	mkdir -p ${DIVERTED%/*}
	dpkg-divert --package $PKG --add --rename --divert $DIVERTED $PLUGIN >/dev/null
fi
EOF
cat > "$R/DEBIAN/postrm" <<EOF
#!/bin/sh
set -e
if [ "\$1" = remove ] || [ "\$1" = purge ] || [ "\$1" = abort-install ] || [ "\$1" = disappear ]; then
	dpkg-divert --package $PKG --remove --rename --divert $DIVERTED $PLUGIN >/dev/null
	rmdir ${DIVERTED%/*} 2>/dev/null || :
fi
EOF
cat > "$R/DEBIAN/postinst" <<EOF
#!/bin/sh
set -e
if [ "\$1" = triggered ]; then
	v=\$(dpkg-query -W -f '\${Version}' gstreamer1.0-plugins-bad 2>/dev/null || :)
	msg="$PKG: Debian updated gstreamer1.0-plugins-bad to \$v; the HEVC crop fix ($DEBVER) stays active. Rebuild it for \$v (build/build-gst-v4l2codecs-fix.sh)."
	echo "\$msg"; logger -t $PKG "\$msg" 2>/dev/null || :
fi
EOF
echo "interest-noawait ${DIVERTED%/*}" > "$R/DEBIAN/triggers"
chmod 755 "$R/DEBIAN/preinst" "$R/DEBIAN/postrm" "$R/DEBIAN/postinst"
size=$(du -sk --exclude=DEBIAN "$R" | cut -f1)
cat > "$R/DEBIAN/control" <<EOF
Package: $PKG
Version: $VER
Architecture: arm64
Maintainer: JMSC200A Linux images <noreply@invalid>
Installed-Size: $size
Depends: gstreamer1.0-plugins-bad (>= 1.26.2-3), gstreamer1.0-plugins-bad (<< 1.26.5~),
 libgstreamer-plugins-bad1.0-0 (>= 1.26.2-3), libgstreamer-plugins-bad1.0-0 (<< 1.26.5~),
 libgstreamer1.0-0 (>= 1.26), libgstreamer-plugins-base1.0-0 (>= 1.26), libgudev-1.0-0, libc6
Section: video
Priority: optional
Description: GStreamer V4L2 stateless decoders with the 1.26.5 HEVC crop fix
 Replaces (dpkg-divert) the v4l2codecs plugin of gstreamer1.0-plugins-bad
 1.26.2 with the same plugin plus upstream commit e7be87b3, so 1080p HEVC is
 decoded zero-copy instead of being copied through the CPU. Removed
 automatically in favour of Debian's plugin once Debian ships 1.26.5 or later.
EOF
ac_deb "$R" "$OUT/${PKG}_${VER}_arm64.deb"
log "$(sha256sum "$OUT/${PKG}_${VER}_arm64.deb")"
