#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Install this project's scripts, units and the env tool into the two root
# filesystems (called by build-rootfs.sh, and by build-release.sh when it
# reuses already built root filesystems).
#   refresh-scripts.sh REPO_DIR TOOLS_DIR ROOTFS_DIR
set -euo pipefail
REPO=$1; T=$2; RS=$3/rescue; M=$3/main
U=etc/systemd/system
W=$U/multi-user.target.wants

for D in "$RS" "$M"; do
	mkdir -p "$D/usr/local/sbin" "$D/$W" "$D/var/lib/jmsc200a"
	cat > "$D/etc/issue" <<'EOF'
Debian GNU/Linux 13 for the JMSC200A (unofficial) - \n
Ethernet IPv4: \4{end0}    Host: \n.local
EOF
	install -m 755 "$T/jmsc200a-env" "$D/usr/local/sbin/jmsc200a-env"
	mkdir -p "$D/etc/tmpfiles.d"
	install -m 644 "$REPO/rootfs/jmsc200a-cpufreq.conf" "$D/etc/tmpfiles.d/jmsc200a-cpufreq.conf"
	for s in rollback kernel boot restore-stock emmc-id; do
		install -m 755 "$REPO/rootfs/jmsc200a-$s.sh" "$D/usr/local/sbin/jmsc200a-$s"
	done
done

# rescue system
printf '%s\n\n' 'Rescue: log in as root with the password chosen during installation.' >> "$RS/etc/issue"
install -m 755 "$REPO/rootfs/jmsc200a-stage2.sh" "$RS/usr/local/sbin/jmsc200a-stage2"
for s in autoinstall trial-repair debug; do
	install -m 755 "$REPO/rootfs/jmsc200a-$s.sh" "$RS/usr/local/sbin/jmsc200a-$s"
	install -m 644 "$REPO/rootfs/jmsc200a-$s.service" "$RS/$U/jmsc200a-$s.service"
	ln -sf "/$U/jmsc200a-$s.service" "$RS/$W/jmsc200a-$s.service"
done

# main system
printf '%s\n\n' 'Log in with the username and password chosen during installation.' >> "$M/etc/issue"
for s in boot-ok snapshot update; do
	install -m 755 "$REPO/rootfs/jmsc200a-$s.sh" "$M/usr/local/sbin/jmsc200a-$s"
done
install -m 755 "$REPO/rootfs/jmsc200a-audio.sh" "$M/usr/local/sbin/jmsc200a-audio"
mkdir -p "$M/etc/udev/rules.d"
install -m 644 "$REPO/rootfs/91-jmsc200a-audio.rules" "$M/etc/udev/rules.d/91-jmsc200a-audio.rules"
install -m 644 "$REPO/rootfs/jmsc200a-boot-ok.service" "$M/$U/jmsc200a-boot-ok.service"
install -m 644 "$REPO/rootfs/jmsc200a-boot-ok.timer" "$M/$U/jmsc200a-boot-ok.timer"
rm -f "$M/$W/jmsc200a-boot-ok.service"
mkdir -p "$M/$U/timers.target.wants"
ln -sf "/$U/jmsc200a-boot-ok.timer" "$M/$U/timers.target.wants/jmsc200a-boot-ok.timer"
mkdir -p "$M/etc/apt/apt.conf.d"
install -m 644 "$REPO/rootfs/95jmsc200a-snapshot.apt.conf" "$M/etc/apt/apt.conf.d/95jmsc200a-snapshot"

# front LED (both systems): udev shows the boot state, systemd-shutdown shows red;
# logind leaves the pinhole's KEY_RESTART to jmsc200a-button (main system)
for D in "$RS" "$M"; do
	install -m 755 "$REPO/rootfs/jmsc200a-led.sh" "$D/usr/local/sbin/jmsc200a-led"
	mkdir -p "$D/etc/udev/rules.d" "$D/usr/lib/systemd/system-shutdown" "$D/etc/systemd/logind.conf.d"
	sed 's/\r$//' "$REPO/rootfs/90-jmsc200a-led.rules" > "$D/etc/udev/rules.d/90-jmsc200a-led.rules"
	ln -sf /usr/local/sbin/jmsc200a-led "$D/usr/lib/systemd/system-shutdown/jmsc200a-led"
	install -m 644 "$REPO/rootfs/jmsc200a-logind.conf" "$D/etc/systemd/logind.conf.d/50-jmsc200a-pinhole.conf"
done
# main system: pinhole daemon; video decoder = firmware from the box's Android,
# tee-supplicant without RPMB emulation (build-optee-client.sh), then the module
[ -f "$T/tee-supplicant" ] || { echo "missing $T/tee-supplicant (build/build-optee-client.sh)"; exit 1; }
install -m 755 "$T/tee-supplicant" "$M/usr/local/sbin/tee-supplicant"
mkdir -p "$M/usr/local/share/doc/optee-client"
install -m 644 "$T/optee-client-LICENSE" "$M/usr/local/share/doc/optee-client/LICENSE"
install -m 755 "$REPO/rootfs/jmsc200a-button.py" "$M/usr/local/sbin/jmsc200a-button"
install -m 755 "$REPO/rootfs/jmsc200a-vendorfw.py" "$M/usr/local/sbin/jmsc200a-vendorfw"
for s in button vendorfw vdec; do
	install -m 644 "$REPO/rootfs/jmsc200a-$s.service" "$M/$U/jmsc200a-$s.service"
	ln -sf "/$U/jmsc200a-$s.service" "$M/$W/jmsc200a-$s.service"
done
# OTG USB port: host by default, "jmsc200a-usb-mode device" = USB network to a PC
# (server and desktop; the desktop is built on this main root filesystem)
install -m 755 "$REPO/rootfs/jmsc200a-usb-mode.sh" "$M/usr/local/sbin/jmsc200a-usb-mode"
sed 's/\r$//' "$REPO/rootfs/jmsc200a-usb-mode.service" > "$M/$U/jmsc200a-usb-mode.service"
ln -sf "/$U/jmsc200a-usb-mode.service" "$M/$W/jmsc200a-usb-mode.service"
mkdir -p "$M/etc/NetworkManager/conf.d"
sed 's/\r$//' "$REPO/rootfs/jmsc200a-usb0-nm.conf" > "$M/etc/NetworkManager/conf.d/50-jmsc200a-usb0.conf"
mkdir -p "$M/etc/modprobe.d" "$M/$U/tee-supplicant.service.d"
install -m 644 "$REPO/rootfs/jmsc200a-vdec.conf" "$M/etc/modprobe.d/jmsc200a-vdec.conf"
install -m 644 "$REPO/rootfs/jmsc200a-tee-supplicant.conf" "$M/$U/tee-supplicant.service.d/50-jmsc200a.conf"
sed 's/\r$//' "$REPO/rootfs/61-jmsc200a-tee.rules" > "$M/etc/udev/rules.d/61-jmsc200a-tee.rules"
# HDMI passthrough card configuration (hdmi:/iec958: set the IEC958 status), as the beta3 update installs it
mkdir -p "$M/usr/share/alsa/cards"
sed 's/\r$//' "$REPO/rootfs/media/axg-sound-card.conf" > "$M/usr/share/alsa/cards/axg-sound-card.conf"
if [ -f "$M/usr/lib/systemd/system/tee-supplicant.service" ]; then
	ln -sf /usr/lib/systemd/system/tee-supplicant.service "$M/$W/tee-supplicant.service"
fi
echo "scripts installed into $RS and $M"
