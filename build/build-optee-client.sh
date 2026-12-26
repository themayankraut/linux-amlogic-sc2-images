#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Cross-build tee-supplicant (optee_client 4.5.0) for arm64 WITHOUT RPMB
# emulation, for the main root filesystem (/usr/local/sbin/tee-supplicant).
#
# Why not Debian's tee-supplicant: Debian builds optee_client with the
# upstream default RPMB_EMU=ON. That supplicant answers OP-TEE's RPMB requests
# from an in-memory fake, so the box's OP-TEE (Amlogic, 3.8) gets no secure
# storage and refuses to open the video decoder's trusted application
# (TEE_ERROR_STORAGE_NOT_AVAILABLE). Built with RPMB_EMU=OFF, the supplicant
# hands OP-TEE's frames to the eMMC's real RPMB partition (/dev/mmcblk<N>rpmb).
# The frames are authenticated with the RPMB key that only the secure world
# holds; the supplicant only forwards them. Tested on the box (VDEC run 12).
#
#   build-optee-client.sh OUT_DIR
#     writes OUT_DIR/tee-supplicant (arm64, stripped) and
#     OUT_DIR/optee-client-LICENSE (BSD-2-Clause, shipped with the binary)
#   DL_DIR (environment, optional): source tarball cache (default OUT_DIR/.dl)
#   CROSS_COMPILE (environment, optional): default aarch64-linux-gnu-
# Needs: aarch64-linux-gnu-gcc, cmake (installed with apt if missing and run
# as root), curl. Same source + same compiler = byte-identical binary.
set -euo pipefail
VER=4.5.0
URL=https://github.com/OP-TEE/optee_client/archive/refs/tags/$VER.tar.gz
SHA256=ac6dc2c0c253ea228ea230e537211a45475771050faf4e66fe64321de3a0a652
log() { echo "[optee-client $(date +%H:%M:%S)] $*"; }
die() { echo "build-optee-client: $*" >&2; exit 1; }

[ $# = 1 ] || die "usage: build-optee-client.sh OUT_DIR"
mkdir -p "$1"
OUT=$(readlink -f "$1")
DL=${DL_DIR:-$OUT/.dl}
CROSS=${CROSS_COMPILE:-aarch64-linux-gnu-}
command -v "${CROSS}gcc" >/dev/null || die "${CROSS}gcc missing (apt install gcc-aarch64-linux-gnu)"
if ! command -v cmake >/dev/null; then
	if [ "$(id -u)" != 0 ] || ! command -v apt-get >/dev/null; then die "cmake missing (apt install cmake)"; fi
	log "installing cmake"
	DEBIAN_FRONTEND=noninteractive apt-get install -y -q cmake >/dev/null
fi

TB=$DL/optee_client-$VER.tar.gz
mkdir -p "$DL"
if [ ! -f "$TB" ] || ! echo "$SHA256  $TB" | sha256sum -c --quiet - 2>/dev/null; then
	log "download $URL"
	rm -f "$TB" "$TB.part"
	curl -fsSL --retry 3 -o "$TB.part" "$URL" || die "download failed"
	mv "$TB.part" "$TB"
fi
echo "$SHA256  $TB" | sha256sum -c --quiet - || { rm -f "$TB"; die "checksum mismatch for $TB (removed)"; }

W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
tar -C "$W" -xzf "$TB"
S=$W/optee_client-$VER
[ -f "$S/tee-supplicant/src/rpmb.c" ] || die "unexpected source layout"

log "configure (RPMB_EMU=OFF)"
# Everything except RPMB_EMU and the plugin loader stays at the upstream
# defaults, as on the box test. No plugins are used, so the supplicant does
# not dlopen() anything. TAs come from /lib/optee_armtz; REE-FS data (not
# used by the decoder) goes to Debian's directory.
cmake -S "$S" -B "$W/build" -Wno-dev \
	-DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
	-DCMAKE_C_COMPILER="${CROSS}gcc" \
	-DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_C_FLAGS="-O2 -fstack-protector-strong -D_FORTIFY_SOURCE=2 -ffile-prefix-map=$W=." \
	-DCMAKE_EXE_LINKER_FLAGS="-Wl,-z,relro,-z,now" \
	-DCMAKE_INSTALL_PREFIX=/usr/local \
	-DRPMB_EMU=OFF \
	-DCFG_TEE_SUPP_PLUGINS=OFF \
	-DWITH_TEEACL=OFF \
	-DCFG_TEE_CLIENT_LOAD_PATH=/lib \
	-DCFG_TEE_FS_PARENT_PATH=/var/lib/optee-client/data/tee >/dev/null
log "build"
cmake --build "$W/build" --target tee-supplicant -j"$(nproc)" >/dev/null
B=$W/build/tee-supplicant/tee-supplicant
"${CROSS}strip" -o "$OUT/tee-supplicant" "$B"
chmod 755 "$OUT/tee-supplicant"
install -m 644 "$S/LICENSE" "$OUT/optee-client-LICENSE"

# The point of this build: real RPMB, no emulation.
file -b "$OUT/tee-supplicant" | grep -q 'ELF 64-bit LSB .*ARM aarch64' ||
	die "not an arm64 executable: $(file -b "$OUT/tee-supplicant")"
grep -aq 'ioctl_emu' "$B" && die "tee-supplicant still contains the RPMB emulation"
grep -aq '/dev/mmcblk%urpmb' "$OUT/tee-supplicant" || die "tee-supplicant has no real RPMB access"
# libteec is linked in statically; only the C library is needed on the box
need=$("${CROSS}readelf" -d "$OUT/tee-supplicant" | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p' | tr '\n' ' ')
case " $need" in *libteec*) die "tee-supplicant needs libteec.so: $need" ;; esac
glibc=$("${CROSS}objdump" -T "$OUT/tee-supplicant" | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -n 1)
log "tee-supplicant: needs $need($glibc; Debian 13 has GLIBC_2.41)"
log "sha256 $(sha256sum "$OUT/tee-supplicant" | cut -d' ' -f1)"
