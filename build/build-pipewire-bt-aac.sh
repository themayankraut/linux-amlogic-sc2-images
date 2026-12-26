#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Build PipeWire's Bluetooth AAC codec module for the desktop image's
# PipeWire (Debian 13: pipewire 1.4.2-1) as a separate, optional package:
#   jmsc200a-pipewire-bt-aac_1.4.2-1jmsc2_arm64.deb
#     /usr/lib/aarch64-linux-gnu/spa-0.2/bluez5/libspa-codec-bluez5-aac.so
#
# Why separate: Debian builds PipeWire without AAC because the AAC encoder
# library (Fraunhofer FDK AAC, libfdk-aac) is non-free. The module itself is
# PipeWire code (MIT license) and contains no FDK code; it links to Debian's
# non-free libfdk-aac2t64 at run time. The package is never part of an image:
# users install it with "jmsc200a-bt-aac install", which shows the FDK
# license first and takes libfdk-aac2t64 from Debian's non-free archive.
# Built from Debian's own source package (pinned .dsc; dpkg-source checks
# the tarballs against it) so the module matches Debian's PipeWire exactly.
#
#   build-pipewire-bt-aac.sh BUILD_CHROOT OUT_DIR
#   DL_DIR (environment, optional): source cache (default OUT_DIR/.dl)
# Build time: about 10 minutes through qemu-user (one module only).
set -euo pipefail
PWVER=1.4.2-1
DSC_URL=http://deb.debian.org/debian/pool/main/p/pipewire/pipewire_$PWVER.dsc
DSC_SHA256=602242d6287b6813c9c3f04307b438ad12cc257e5d7703afe22ace8b41b3645f
PKG=jmsc200a-pipewire-bt-aac
VER=$PWVER"jmsc2"
log() { echo "[pipewire-bt-aac $(date +%H:%M:%S)] $*"; }
die() { echo "build-pipewire-bt-aac: $*" >&2; exit 1; }

[ $# = 2 ] || die "usage: build-pipewire-bt-aac.sh BUILD_CHROOT OUT_DIR"
. "$(dirname "$0")/lib-arm64-chroot.sh"
CH=$(readlink -f "$1"); mkdir -p "$2"; OUT=$(readlink -f "$2")
DL=${DL_DIR:-$OUT/.dl}/pipewire-$PWVER
mkdir -p "$DL"
NF=$CH/etc/apt/sources.list.d/jmsc200a-build-non-free.list
trap 'rm -f "$NF"; ac_umount "$CH"' EXIT

# Debian source package: .dsc pinned here, tarballs checked against the .dsc
dsc=$DL/pipewire_$PWVER.dsc
[ -f "$dsc" ] || curl -fsSL --retry 3 -o "$dsc" "$DSC_URL"
echo "$DSC_SHA256  $dsc" | sha256sum -c --quiet - || { rm -f "$dsc"; die ".dsc checksum mismatch"; }
for f in $(sed -n '/^Checksums-Sha256:/,/^[A-Z]/{/^ /p}' "$dsc" | awk '{print $3}'); do
	[ -f "$DL/$f" ] || curl -fsSL --retry 3 -o "$DL/$f" "${DSC_URL%/*}/$f"
done
SOURCE_DATE_EPOCH=$(date -d 2025-04-01 +%s)
export SOURCE_DATE_EPOCH

log "build root packages (libfdk-aac-dev from Debian non-free, this build root only)"
ac_ensure "$CH"
echo "deb $AC_MIRROR $AC_SUITE non-free" > "$NF"
ac_run "$CH" apt-get update -q >/dev/null
ac_ensure "$CH" build-essential dpkg-dev meson ninja-build pkgconf libfdk-aac-dev libbluetooth-dev \
	libdbus-1-dev libsbc-dev libglib2.0-dev python3
B=/build/pipewire-bt-aac
rm -rf "$CH$B"; mkdir -p "$CH$B"
cp "$DL"/* "$CH$B/"
log "unpack (dpkg-source verifies the tarballs) and configure"
ac_run "$CH" sh -ec "cd $B; dpkg-source -x pipewire_$PWVER.dsc src >/dev/null
	cd src; meson setup ../build -Dauto_features=disabled -Ddbus=enabled -Dspa-plugins=enabled \
		-Dbluez5=enabled -Dbluez5-codec-aac=enabled -Dsession-managers=[] -Dexamples=disabled \
		-Dtests=disabled -Dman=disabled -Ddocs=disabled --prefix=/usr \
		--libdir=lib/aarch64-linux-gnu --buildtype=plain -Dc_args='-O2 -g0' >../configure.log 2>&1 ||
		{ tail -30 ../configure.log; exit 1; }
	ninja -C ../build spa/plugins/bluez5/libspa-codec-bluez5-aac.so >../build.log 2>&1 ||
		{ tail -30 ../build.log; exit 1; }"
so=$CH$B/build/spa/plugins/bluez5/libspa-codec-bluez5-aac.so
[ -f "$so" ] || die "AAC module not built"
R=$CH$B/root
mkdir -p "$R/usr/lib/aarch64-linux-gnu/spa-0.2/bluez5" "$R/DEBIAN"
install -m 644 "$so" "$R/usr/lib/aarch64-linux-gnu/spa-0.2/bluez5/"
aarch64-linux-gnu-strip --strip-unneeded "$R/usr/lib/aarch64-linux-gnu/spa-0.2/bluez5/libspa-codec-bluez5-aac.so" 2>/dev/null ||
	ac_run "$CH" strip --strip-unneeded "$B/root/usr/lib/aarch64-linux-gnu/spa-0.2/bluez5/libspa-codec-bluez5-aac.so"
needs=$(ac_run "$CH" sh -c "readelf -d $B/root/usr/lib/aarch64-linux-gnu/spa-0.2/bluez5/libspa-codec-bluez5-aac.so" |
	sed -n 's/.*Shared library: \[\(.*\)\]/\1/p' | tr '\n' ' ')
case "$needs" in *libfdk-aac*) ;; *) die "module does not link libfdk-aac: $needs" ;; esac
D=$R/usr/share/doc/$PKG
mkdir -p "$D"
install -m 644 "$CH$B/src/COPYING" "$D/COPYING"
cat > "$D/copyright" <<EOF
PipeWire Bluetooth AAC codec module, built from Debian's pipewire $PWVER source
package ($DSC_URL, .dsc sha256 $DSC_SHA256) with -Dbluez5-codec-aac=enabled.

License of this package: MIT (PipeWire, see COPYING). It contains no FDK AAC
code. At run time it uses libfdk-aac2t64 from Debian's non-free archive
(Fraunhofer FDK AAC Codec Library for Android, "Software License for The
Fraunhofer FDK AAC Codec Library for Android"; no patent license is granted
by that license). Installed only on request with jmsc200a-bt-aac.
EOF
size=$(du -sk --exclude=DEBIAN "$R" | cut -f1)
# Fits every Debian revision of the same upstream PipeWire (1.4.2-1 and its
# security/point updates 1.4.2-1+deb13uN): an exact "= 1.4.2-1" would make
# "apt upgrade" keep back Debian's whole PipeWire (and its security fixes).
PWUP=${PWVER%-*}
PWNEXT=$(echo "$PWUP" | awk -F. -v OFS=. '{ $NF = $NF + 1; print }')
cat > "$R/DEBIAN/control" <<EOF
Package: $PKG
Version: $VER
Architecture: arm64
Maintainer: JMSC200A Linux images <noreply@invalid>
Installed-Size: $size
Depends: libspa-0.2-bluetooth (>= $PWVER), libspa-0.2-bluetooth (<< $PWNEXT~), libfdk-aac2t64 (>= 2.0.3), libc6
Section: contrib/sound
Priority: optional
Description: AAC codec for Bluetooth audio in PipeWire (optional)
 PipeWire's A2DP AAC codec module, which Debian does not build because the
 FDK AAC library is non-free. MIT licensed; needs Debian's non-free
 libfdk-aac2t64. Install with: sudo jmsc200a-bt-aac install <this .deb>
EOF
ac_deb "$R" "$OUT/${PKG}_${VER}_arm64.deb"
log "$(sha256sum "$OUT/${PKG}_${VER}_arm64.deb") (needs: $needs)"
