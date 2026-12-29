#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Build the kernel update bundle for installed systems.
#   build-update.sh VERSION KERNEL_DIR BOOT_ML_IMG OUT_DIR
#     KERNEL_DIR:  holds exactly one modules-<release>.tar.gz (same build as the image)
#     BOOT_ML_IMG: boot-ml.img of the release (kernel + initramfs)
#     TOOLS_DIR and UPDATE_DEBS: build-optee-client and GST/libva outputs
# Writes OUT_DIR/jmsc200a-linux-update-VERSION.tar.gz and its .sha256.
set -euo pipefail
VER=$1; K=$(readlink -f "$2"); IMG=$(readlink -f "$3"); OUT=$(readlink -f "$4")
SRC=$(cd "$(dirname "$0")/.." && pwd)
case "$VER" in *[!0-9A-Za-z.-]*|'') echo "bad version"; exit 1 ;; esac
shopt -s nullglob
MT=("$K"/modules-*.tar.gz)
[ ${#MT[@]} = 1 ] || { echo "need exactly one modules tar in $K"; exit 1; }
REL=$(basename "${MT[0]}" .tar.gz); REL=${REL#modules-}
NAME=jmsc200a-linux-update-$VER
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
# Reproducible archive: the same files give the same bytes (sorted names, fixed owner, modes
# and times, gzip without name or time), so the server and the Desktop build of a release
# make one identical bundle. File times: SOURCE_DATE_EPOCH, or the kernel modules tar's time
# (both builds of a release use the same kernel directory).
EPOCH=${SOURCE_DATE_EPOCH:-$(stat -c %Y "${MT[0]}")}
case "$EPOCH" in '' | *[!0-9]*) echo "bad SOURCE_DATE_EPOCH"; exit 1 ;; esac
pack() { # writes $OUT/$NAME.tar.gz from $T/$NAME
	mkdir -p "$OUT"
	tar -C "$T" --format=gnu --sort=name --owner=0 --group=0 --numeric-owner \
		--mode='u+rwX,go+rX,go-w' --mtime="@$EPOCH" -cf - "$NAME" | gzip -n -9 > "$OUT/$NAME.tar.gz"
}
S=$T/$NAME
mkdir "$S"
install -m 644 "$IMG" "$S/boot-ml.img"
install -m 644 "${MT[0]}" "$S/"
echo "$REL" > "$S/RELEASE"
echo "$VER" > "$S/VERSION"
install -m 755 "$SRC/rootfs/jmsc200a-update.sh" "$S/update.sh"
sed 's/\r$//' "$SRC/rootfs/jmsc200a-check-update.sh" > "$S/check.sh"
mkdir "$T/stage"
(cd "$S" && bash check.sh "$T/stage")
# 0.1.0-beta3.1 updates a beta3 installation (server or Desktop): kernel + device tree as a trial
# (same release name; the installed modules stay, modcmp.py checks they are the same code),
# firmware-realtek from Debian, and this release's tools for the rescue and the main system.
if [ "$VER" = 0.1.0-beta3.1 ]; then
	: "${TOOLS_DIR:?TOOLS_DIR with the arm64 jmsc200a-env}"
	[ -f "$K/fire.dtb" ] || { echo "missing $K/fire.dtb"; exit 1; }
	file -b "$TOOLS_DIR/jmsc200a-env" | grep -q 'ELF 64-bit LSB .*ARM aarch64.*statically linked' ||
		{ echo "need the static arm64 jmsc200a-env in TOOLS_DIR"; exit 1; }
	install -m 644 "$K/fire.dtb" "$S/fire.dtb"
	sed 's/\r$//' "$SRC/rootfs/jmsc200a-update-beta3.sh" > "$S/update.sh"; chmod 755 "$S/update.sh"
	sed 's/\r$//' "$SRC/tools/jmsc200a-modcmp.py" > "$S/modcmp.py"
	mkdir "$S/box"
	install -m 755 "$TOOLS_DIR/jmsc200a-env" "$S/box/jmsc200a-env"
	for n in kernel trial-repair debug autoinstall emmc-id boot-ok; do
		sed 's/\r$//' "$SRC/rootfs/jmsc200a-$n.sh" > "$S/box/jmsc200a-$n"; chmod 755 "$S/box/jmsc200a-$n"
	done
	cat > "$S/README.txt" <<EOF
JMSC200A Linux $VER update for beta3 installations (server and Desktop)

Kernel $REL with its device tree (tried first, the old one is restored automatically if
it does not start completely), Debian's firmware-realtek (needs Internet) and this release's
tools for the main and the rescue system. The boot settings are not changed. Read
docs/UPDATES.md ("Beta3 to beta3.1") in the release first. Check the outer SHA256, then:

  tar -xzf $NAME.tar.gz
  cd $NAME
  sudo ./update.sh --check
  sudo ./update.sh
  sudo reboot          (only if update.sh says so)

Log: /var/log/jmsc200a-update.log. Before-update snapshot: sudo jmsc200a-rollback --list.
EOF
	( cd "$S" && sha256sum boot-ml.img fire.dtb "modules-$REL.tar.gz" RELEASE VERSION update.sh check.sh modcmp.py \
		README.txt box/* > SHA256SUMS )
	pack
	( cd "$OUT" && sha256sum "$NAME.tar.gz" > "$NAME.tar.gz.sha256" && cat "$NAME.tar.gz.sha256" )
	exit 0
fi
# system files of this release, installed by update.sh (HDMI audio routing, Mesa pin, CPU frequency rate limit)
mkdir "$S/files"
for f in jmsc200a-audio.sh 91-jmsc200a-audio.rules jmsc200a-mesa-backports.pref jmsc200a-cpufreq.conf; do
	sed 's/\r$//' "$SRC/rootfs/$f" > "$S/files/$f"
done
# front LED, reset pinhole, video decoder (firmware from the box's Android,
# tee-supplicant without RPMB emulation); TOOLS_DIR is set by build-release.sh
for f in jmsc200a-led.sh 90-jmsc200a-led.rules jmsc200a-logind.conf jmsc200a-button.py jmsc200a-button.service \
	jmsc200a-boot-ok.service jmsc200a-vendorfw.py jmsc200a-vendorfw.service jmsc200a-vdec.service \
	jmsc200a-vdec.conf jmsc200a-tee-supplicant.conf 61-jmsc200a-tee.rules \
	jmsc200a-usb-mode.sh jmsc200a-usb-mode.service jmsc200a-usb0-nm.conf; do
	sed 's/\r$//' "$SRC/rootfs/$f" > "$S/files/$f"
done
for f in axg-sound-card.conf 51-jmsc200a-bluetooth.conf 52-jmsc200a-hdmi-passthrough.conf \
	50-jmsc200a-vaapi.conf jmsc200a-vaapi.sh; do
	sed 's/\r$//' "$SRC/rootfs/media/$f" > "$S/files/$f"
done
: "${TOOLS_DIR:?run build-optee-client.sh}" "${UPDATE_DEBS:?build the GST and libva packages first}"
install -m 755 "$TOOLS_DIR/tee-supplicant" "$S/files/tee-supplicant"
install -m 644 "$TOOLS_DIR/optee-client-LICENSE" "$S/files/optee-client-LICENSE"
file -b "$S/files/tee-supplicant" | grep -q 'ELF 64-bit LSB .*ARM aarch64' &&
	grep -aqF '/dev/mmcblk%urpmb' "$S/files/tee-supplicant" &&
	! grep -aqF ioctl_emu "$S/files/tee-supplicant" ||
	{ echo "need arm64 tee-supplicant built with RPMB_EMU=OFF"; exit 1; }
for p in jmsc200a-gst-v4l2codecs-fix jmsc200a-libva-v4l2-request; do
	debs=("$UPDATE_DEBS"/"$p"_*_arm64.deb)
	[[ ${#debs[@]} == 1 && $(dpkg-deb -f "${debs[0]}" Package) == "$p" &&
		$(dpkg-deb -f "${debs[0]}" Architecture) == arm64 ]] ||
		{ echo "need exactly one arm64 $p in $UPDATE_DEBS"; exit 1; }
	install -m 644 "${debs[0]}" "$S/files/$p.deb"
done
sed -i 's/\r$//' "$S/update.sh"
cat > "$S/README.txt" <<EOF
JMSC200A Linux $VER kernel update (kernel $REL)

TEST ONLY: do not install on hardware until the beta2 shared device-tree
compatibility gate in docs/UPDATES.md has been resolved.

For a confirmed beta2 Server installation. Verify the outer SHA256 first.
Needs Internet for Debian dependencies. Adds the crop fix for existing
GStreamer plugins-bad (<1.26.5), and the VA-API driver if libva2 is present.
Use sudo ./update.sh --media to install both stacks on a bare server too
(about 633 MB additional space on a clean beta2). No desktop is installed.
On reboot vendorfw reads the box's Android vendor firmware if missing;
the non-emulating supplicant forwards authenticated OP-TEE RPMB requests.
Read docs/UPDATES.md in the release before you start.

  tar -xzf $NAME.tar.gz
  cd $NAME
  sudo ./update.sh
  sudo reboot

The old kernel stays installed and is restored automatically if the new
one does not start completely. Kernel fallback does not undo userspace.
See /var/log/jmsc200a-update.log and the before-update snapshot for recovery.
EOF
( cd "$S" && sha256sum boot-ml.img "modules-$REL.tar.gz" RELEASE VERSION update.sh check.sh README.txt files/* > SHA256SUMS )
pack
( cd "$OUT" && sha256sum "$NAME.tar.gz" > "$NAME.tar.gz.sha256" && cat "$NAME.tar.gz.sha256" )
