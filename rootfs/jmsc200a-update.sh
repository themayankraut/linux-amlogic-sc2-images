#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# sudo ./update.sh [--media] [BUNDLE_DIR] on a confirmed beta2 installation.
set -euo pipefail
export PATH=/usr/local/sbin:/usr/sbin:/sbin:/usr/local/bin:/usr/bin:/bin LC_ALL=C
umask 022
die() { echo "ERROR: $*" >&2; exit 1; }
media=no
if [[ ${1:-} == --media ]]; then media=yes; shift; fi
(( $# <= 1 && EUID == 0 )) || die "usage: sudo $0 [--media] [BUNDLE_DIR]"
cd "${1:-$(dirname "$0")}"
B=$PWD
K=/usr/local/sbin/jmsc200a-kernel
[[ $(stat -f -c %T /) == btrfs && -x $K && -b /dev/jmsc200a-boot ]] ||
	die "run on the installed JMSC200A Debian system"
[[ -f /run/jmsc200a-boot-ok ]] || die "boot not confirmed; wait two minutes and retry"
exec 9>/run/jmsc200a-update.lock
flock -n 9 || die "another update is running"
exec > >(tee -a /var/log/jmsc200a-update.log) 2>&1
echo "=== JMSC200A update $(date -Is) ==="
RUN=$(uname -r)
[[ $RUN == 7.3.9-jmsc200a && -d /lib/modules/$RUN/kernel ]] || die "expected beta2, running $RUN"
status=$("$K" status) || die "cannot verify kernel status"
grep -qx 'trial kernel: none' <<<"$status" || die "a trial kernel is already pending"
grep -Eq '^good kernel on cache: [1-9][0-9]* bytes, md5 [a-f0-9]{32}$' <<<"$status" ||
	die "no known-good kernel on cache"
sha256sum -c --quiet --strict SHA256SUMS || die "bundle files are damaged"
REL=$(cat RELEASE)
VER=$(cat VERSION)
[[ $REL != "$RUN" && $REL != */* && $VER =~ ^[a-zA-Z0-9.-]+$ ]] || die "invalid version or release"
for f in boot-ml.img "modules-$REL.tar.gz" RELEASE VERSION update.sh check.sh files/*; do
	[[ -f $f && ! -L $f ]] && grep -Fxq "  $f" < <(cut -c65- SHA256SUMS) ||
		die "missing or unchecked bundle file: $f"
done
echo "$VER: $RUN -> $REL"
M=/lib/modules
U=/etc/systemd/system
W=$U/multi-user.target.wants
mask=/run/systemd/system/tee-supplicant.service
masked=no
T=$(mktemp -d "$M/.update.XXXXXXXX")
declare -a undo=()
committed=no
led=no
tmp=
unmask() {
	if [[ $masked == yes ]]; then
		rm -f "$mask"
		masked=no
	fi
}
finish() {
	rc=$?
	trap - EXIT
	trap '' HUP INT TERM
	set +e
	[[ -z $tmp ]] || rm -f "$tmp"
	failed=no
	if [[ $committed == no ]]; then
		echo "Update aborted; rolling back staged files and modules."
		for ((i=${#undo[@]}-1; i>=0; i--)); do
			dst=${undo[i]}
			if [[ -e $T/old$i || -L $T/old$i ]]; then
				mv -Tf "$T/old$i" "$dst" || failed=yes
			else
				rm -f "$dst" || failed=yes
			fi
		done
		if [[ -e $T/publishing && ! -e $T/$REL ]]; then
			mv -T "$M/$REL" "$T/$REL" || failed=yes
		fi
		if [[ -d $T/previous ]]; then mv -T "$T/previous" "$M/$REL" || failed=yes; fi
		[[ $led == no ]] || echo "Debian package changes may remain; use the before-update snapshot for full rollback."
	fi
	unmask
	if [[ -d /run/systemd/system ]]; then systemctl daemon-reload; fi
	[[ $led == no ]] || bash files/jmsc200a-led.sh default
	if [[ $failed == no ]]; then rm -rf "$T"; else echo "ROLLBACK FAILED: backups retained in $T"; fi
	echo "Update exit $rc ($(date -Is))"
	exit "$rc"
}
trap finish EXIT
trap 'exit 1' HUP INT TERM
bash check.sh "$T"
[[ ! -L $M/$REL && ( ! -e $M/$REL || -d $M/$REL ) ]] || die "unexpected module destination"
grep -aqF '/dev/mmcblk%urpmb' files/tee-supplicant || die "missing non-emulating supplicant"

# Save the original before each rename. The snapshot also covers apt/dpkg
# state; never attempt to undo Debian maintainer scripts by deleting files.
save() {
	local dst=$1
	mkdir -p "$(dirname "$dst")"
	if [[ -e $dst || -L $dst ]]; then
		[[ ! -d $dst || -L $dst ]] || die "directory at $dst"
		cp -aT "$dst" "$T/old${#undo[@]}"
	fi
	undo+=("$dst")
}
put() {
	local src=$1 dst=$2 mode=${3:-644}
	save "$dst"
	tmp=$(mktemp "$dst.XXXXXXXX")
	install -m "$mode" "$src" "$tmp"
	mv -Tf "$tmp" "$dst"
	tmp=
}
link() {
	local target=$1 dst=$2
	save "$dst"
	ln -s "$target" "$T/link"
	mv -Tf "$T/link" "$dst"
}
installed() { [[ $(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null) == installed ]]; }

led=yes
bash files/jmsc200a-led.sh update
/usr/local/sbin/jmsc200a-snapshot before-update || die "before-update snapshot failed"
if ! grep -rqs 'trixie-backports' /etc/apt/sources.list /etc/apt/sources.list.d/; then
	echo 'deb http://deb.debian.org/debian trixie-backports main' > "$T/backports"
	put "$T/backports" /etc/apt/sources.list.d/jmsc200a-backports.list
fi
put files/jmsc200a-mesa-backports.pref /etc/apt/preferences.d/jmsc200a-mesa-backports

# Debian's tee-supplicant postinst enables AND starts its emulating binary.
# Remember the original enablement and prevent starts until the drop-in is live.
save "$W/tee-supplicant.service"
if [[ -d /run/systemd/system ]]; then
	ln -s /dev/null "$mask" || die "existing runtime tee override"
	masked=yes
	systemctl daemon-reload
fi
packages=()
for p in python3 dmsetup tee-supplicant alsa-utils; do
	installed "$p" || packages+=("$p")
done
# Keep headless servers small. Upgrade existing stacks automatically, or
# install both with --media. Debian >=1.26.5 includes the crop fix.
if [[ $media == yes ]] || installed libva2; then
	installed jmsc200a-libva-v4l2-request || packages+=(./files/jmsc200a-libva-v4l2-request.deb)
fi
gst=gstreamer1.0-plugins-bad
if [[ $media == yes ]] || installed "$gst"; then
	installed gstreamer1.0-tools || packages+=(gstreamer1.0-tools)
	installed "$gst" || packages+=("$gst")
	if ! installed jmsc200a-gst-v4l2codecs-fix; then
		version=$(dpkg-query -W -f='${Version}' "$gst" 2>/dev/null || :)
		if [[ -z $version ]] || dpkg --compare-versions "$version" lt 1.26.5~; then
			apt-get update
			refreshed=yes
			candidate=$(apt-cache policy "$gst" | awk '/Candidate:/ {print $2}')
			if dpkg --compare-versions "$candidate" ge 1.26.5~; then
				[[ -z $version ]] || packages+=("$gst")
			else
				packages+=(./files/jmsc200a-gst-v4l2codecs-fix.deb)
			fi
		fi
	fi
fi
if (( ${#packages[@]} )); then
	[[ ${refreshed:-no} == yes ]] || apt-get update
	DEBIAN_FRONTEND=noninteractive apt-get -y --no-remove --no-install-recommends install "${packages[@]}"
fi
[[ -f /usr/lib/systemd/system/tee-supplicant.service ]] || die "missing Debian tee unit"
# libva cannot find the decoder's driver by itself (it picks drivers by the GPU's name)
if installed jmsc200a-libva-v4l2-request; then
	put files/50-jmsc200a-vaapi.conf /etc/environment.d/50-jmsc200a-vaapi.conf
	put files/jmsc200a-vaapi.sh /etc/profile.d/jmsc200a-vaapi.sh
fi
for s in led audio usb-mode; do put "files/jmsc200a-$s.sh" "/usr/local/sbin/jmsc200a-$s" 755; done
for s in button vendorfw; do put "files/jmsc200a-$s.py" "/usr/local/sbin/jmsc200a-$s" 755; done
link /usr/local/sbin/jmsc200a-led /usr/lib/systemd/system-shutdown/jmsc200a-led
for s in 61-jmsc200a-tee 90-jmsc200a-led 91-jmsc200a-audio; do
	put "files/$s.rules" "/etc/udev/rules.d/$s.rules"
done
put files/jmsc200a-logind.conf /etc/systemd/logind.conf.d/50-jmsc200a-pinhole.conf
put files/jmsc200a-cpufreq.conf /etc/tmpfiles.d/jmsc200a-cpufreq.conf
put files/jmsc200a-vdec.conf /etc/modprobe.d/jmsc200a-vdec.conf
put files/tee-supplicant /usr/local/sbin/tee-supplicant 755
put files/optee-client-LICENSE /usr/local/share/doc/optee-client/LICENSE
put files/jmsc200a-tee-supplicant.conf "$U/tee-supplicant.service.d/50-jmsc200a.conf"
put files/axg-sound-card.conf /usr/share/alsa/cards/axg-sound-card.conf
for s in 51-jmsc200a-bluetooth 52-jmsc200a-hdmi-passthrough; do
	put "files/$s.conf" "/etc/wireplumber/wireplumber.conf.d/$s.conf"
done
for s in boot-ok button vendorfw vdec usb-mode; do
	put "files/jmsc200a-$s.service" "$U/jmsc200a-$s.service"
done
for s in button vendorfw vdec usb-mode; do
	link "$U/jmsc200a-$s.service" "$W/jmsc200a-$s.service"
done
# OTG USB port mode (host by default); NetworkManager leaves usb0 to jmsc200a-usb-mode
put files/jmsc200a-usb0-nm.conf /etc/NetworkManager/conf.d/50-jmsc200a-usb0.conf
link /usr/lib/systemd/system/tee-supplicant.service "$W/tee-supplicant.service"
echo "Server services installed for next boot; vendorfw copies the decoder firmware after the kernel step (or at boot)."
if [[ -d $M/$REL ]]; then mv -T "$M/$REL" "$T/previous"; fi
touch "$T/publishing"
mv -T "$T/$REL" "$M/$REL"
depmod -a "$REL"
[[ -s $M/$REL/modules.dep ]] || die "empty module dependencies"
sync
echo "Installed modules $REL; kept $RUN"
# No interruptible rollback between writing the trial and recording success.
trap '' HUP INT TERM
"$K" install "$B/boot-ml.img" || die "kernel install failed; check jmsc200a-kernel status before rebooting"
committed=yes
# Copy the video decoder files from this box's Android vendor partition now
# (read-only; never fatal). If the running kernel lacks device-mapper, the
# service runs again at the next boot while a file is still missing.
if [[ -d /run/systemd/system ]]; then
	echo "Video decoder firmware: jmsc200a-vendorfw (reads Android's vendor partition read-only)"
	systemctl start jmsc200a-vendorfw.service ||
		echo "note: jmsc200a-vendorfw did not finish now; it runs again at the next boot"
	journalctl -b -u jmsc200a-vendorfw --no-pager -o cat -n 6 2>/dev/null || :
fi
echo "Restart with sudo reboot. After two minutes check sudo jmsc200a-kernel status."
